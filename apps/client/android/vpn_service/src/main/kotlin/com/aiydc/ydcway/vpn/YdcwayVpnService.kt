package com.aiydc.ydcway.vpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.util.Log

/**
 * NW-005 PoC: the smallest possible VpnService that
 * 1. is started/stopped by explicit intents,
 * 2. establishes a TUN interface and releases it,
 * 3. survives as a foreground service,
 * 4. handles system revocation,
 * 5. exposes a platform-neutral state for the Flutter probe UI.
 *
 * SAFETY: the PoC only routes a dummy subnet (10.9.0.0/24). It never
 * touches the phone's real traffic — full traffic routing is NW-009.
 */
class YdcwayVpnService : VpnService() {

    companion object {
        private const val TAG = "ydcwayVpn"
        const val ACTION_START = "com.aiydc.ydcway.vpn.START"
        const val ACTION_STOP = "com.aiydc.ydcway.vpn.STOP"
        const val EXTRA_LINKS = "links"
        const val EXTRA_SPLIT = "split"

        // START_STICKY 重启时按这份链接恢复连接；用户主动断开/撤销时清掉。
        private const val LAST_LINKS_FILE = "last_links.txt"
        private const val LAST_SPLIT_FILE = "last_split.txt"
        private const val GEO_DATA_FILE = "geoip.metadb"

        private const val CHANNEL_ID = "ydcway_vpn_probe"
        private const val NOTIFICATION_ID = 4101

        // Probe state (process-wide, read by the platform channel).
        @Volatile var state: String = "idle"
        @Volatile var lastError: String? = null
        @Volatile var tunFd: Int = -1
        @Volatile var establishedAtMillis: Long = 0L
        @Volatile var establishCount: Int = 0
        @Volatile var releaseCount: Int = 0
        @Volatile var revokeCount: Int = 0

        // NW-009 engine state (in-process mihomo via gomobile AAR).
        @Volatile var engineState: String = "stopped"
        @Volatile var engineError: String? = null
        @Volatile var engineVersion: String = ""
    }

    private var tun: ParcelFileDescriptor? = null
    private var engineStarted = false
    private var currentLinks: String? = null

    override fun onCreate() {
        super.onCreate()
        createChannel()
        Log.i(TAG, "service created")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                Log.i(TAG, "stop requested")
                releaseTun("stop requested")
                stopSelf()
                return START_NOT_STICKY
            }
            else -> {
                startForeground(NOTIFICATION_ID, buildNotification("ydcway 正在连接…"))
                // 系统杀进程后 START_STICKY 重启：intent 是 null，按上次保存的链接恢复；
                // 恢复不了就停掉——空挂着会建一条不代理任何流量的 TUN，通知却显示运行中。
                intent?.getBooleanExtra(EXTRA_SPLIT, readSavedSplit())?.let { saveSplit(it) }
                val links = intent?.getStringExtra(EXTRA_LINKS) ?: readSavedLinks()
                if (links.isNullOrBlank()) {
                    Log.w(TAG, "start without links (sticky restart?), stopping")
                    stopSelf()
                    return START_NOT_STICKY
                }
                establishTun(links)
                return START_STICKY
            }
        }
    }

    private fun readSavedLinks(): String? = runCatching {
        java.io.File(filesDir, LAST_LINKS_FILE)
            .takeIf { it.exists() }?.readText()?.trim()
    }.getOrNull().takeIf { !it.isNullOrBlank() }

    /** 国内直连是否开启。默认开：免费节点都在境外，全走节点会让支付、银行这类应用变慢甚至被拦。 */
    private fun readSavedSplit(): Boolean = runCatching {
        java.io.File(filesDir, LAST_SPLIT_FILE)
            .takeIf { it.exists() }?.readText()?.trim() == "1"
    }.getOrDefault(true)

    private fun saveSplit(split: Boolean) {
        runCatching { java.io.File(filesDir, LAST_SPLIT_FILE).writeText(if (split) "1" else "0") }
    }

    /**
     * 国内 IP 库：从安装包 assets 复制一份到私有目录，引擎启动时按 home 目录找它。
     * 没有这个文件，GEOIP,CN 规则会去联网下载，弱网下会把连接卡住甚至直接失败，
     * 所以只有本地有库时才启用 IP 级分流（引擎侧也做了同样的判断）。
     */
    private fun ensureGeoData() {
        val dst = java.io.File(filesDir, GEO_DATA_FILE)
        if (dst.exists() && dst.length() > 0) return
        runCatching {
            assets.open(GEO_DATA_FILE).use { input ->
                dst.outputStream().use { output -> input.copyTo(output) }
            }
            Log.i(TAG, "geo data copied " + dst.length() + " bytes")
        }.onFailure { Log.w(TAG, "geo data copy failed: " + it.message) }
    }

    private fun saveLinks(links: String) {
        runCatching { java.io.File(filesDir, LAST_LINKS_FILE).writeText(links) }
    }

    private fun clearSavedLinks() {
        runCatching { java.io.File(filesDir, LAST_LINKS_FILE).delete() }
    }

    private fun establishTun(links: String) {
        val split = readSavedSplit()
        // 已经连着的时候再点「连接」并换了节点：先停掉旧的，再按新节点重来，
        // 否则用户以为换了节点，实际还在用上一条。
        if (tun != null && links != currentLinks) {
            Log.i(TAG, "switch node, rebuilt tun")
            releaseTun("switch node")
        }
        if (tun != null) {
            Log.i(TAG, "already established, fd=$tunFd")
            return
        }
        state = "establishing"
        lastError = null
        try {
            val builder = Builder()
                .setSession("ydcway")
                .setMtu(1500)
                .setBlocking(false)
            // 全量接管（IPv4 + IPv6）：mihomo tun 的 IPv4 取 fake-ip-range 的 /30，DNS 指向 .2。
            // 不加 IPv6 路由的话，直连 IPv6 字面量的流量会绕过隧道（真实泄漏面）。
            builder.addAddress("198.18.0.1", 30)
                .addAddress("fdfe:dcba:9876::1", 126)
                .addRoute("0.0.0.0", 0)
                .addRoute("::", 0)
                .addDnsServer("198.18.0.2")
                .addDnsServer("223.5.5.5")
                // 本应用自身排除在 VPN 之外，避免引擎出站流量绕回 TUN 形成环路
                .addDisallowedApplication(packageName)
            val fd = builder.establish()
            if (fd == null) {
                state = "error"
                lastError = "establish() returned null (authorization missing or revoked)"
                Log.e(TAG, lastError!!)
            } else {
                // 关闭权暂时留在 PFD 手里：只有引擎启动成功之后才 detachFd()，
                // 把 fd 交给引擎（引擎停止时会自己关掉它）。先 detach 再启动的话，
                // 引擎起不来就没有人关 fd，这条隧道会一直占着系统 VPN，
                // 全机流量黑屏、别的 VPN 应用也接管不了（2026-11-19 真机事故）。
                tun = fd
                tunFd = fd.fd
                establishedAtMillis = SystemClock.elapsedRealtime()
                establishCount += 1
                state = "established"
                Log.i(TAG, "established fd=$tunFd mtu=1500 count=$establishCount")
                currentLinks = links
                saveLinks(links)
                showNotification("ydcway 正在连接…")
                if (startEngine(links, fd, split)) {
                    fd.detachFd() // 所有权交给引擎；之后 PFD.close() 变成空操作
                    showNotification("ydcway 已连接 · 流量经节点转发")
                } else {
                    // 引擎没起来：立刻释放隧道，别把系统 VPN 空挂着。
                    // state 保持 error，releaseTun 不再覆盖成 released，界面能显示真实原因。
                    state = "error"
                    lastError = engineError
                    releaseTun("engine start failed")
                    showNotification("ydcway 连接失败，已释放隧道")
                }
            }
        } catch (t: Throwable) {
            state = "error"
            lastError = "${t.javaClass.simpleName}: ${t.message}"
            Log.e(TAG, "establish failed", t)
        }
    }

    /** NW-009：把 VpnService 的 fd 交给内嵌的 mihomo（同进程，tun.file-descriptor）。
     *  fd 的关闭权此时仍在 PFD 手里：只有引擎启动成功后，调用方才 detachFd() 把
     *  fd 交给引擎（引擎停止时自己关掉它）。引擎起不来时调用方必须 releaseTun，
     *  否则建好的会话继续占着系统 VPN，全机流量黑屏。
     *  @return 引擎是否接管了 fd。 */
    private fun startEngine(links: String, fd: ParcelFileDescriptor, split: Boolean): Boolean {
        engineState = "starting"
        engineError = null
        try {
            ensureGeoData()
            // home 目录交给引擎：它在那里找 geoip.metadb，找不到就只剩域名规则
            val yaml = ydcwaycore.Ydcwaycore.buildConfig(
                links, fd.fd.toLong(), split, filesDir.absolutePath
            )
            engineVersion = ydcwaycore.Ydcwaycore.version()
            ydcwaycore.Ydcwaycore.start(yaml)
            engineStarted = true
            engineState = "running"
            Log.i(TAG, "engine started version=$engineVersion")
            return true
        } catch (t: Throwable) {
            engineState = "error"
            engineError = "${t.javaClass.simpleName}: ${t.message}"
            Log.e(TAG, "engine start failed", t)
            return false
        }
    }

    private fun stopEngine() {
        if (!engineStarted) return
        try {
            ydcwaycore.Ydcwaycore.stop()
            Log.i(TAG, "engine stopped")
        } catch (t: Throwable) {
            Log.w(TAG, "engine stop failed: ${t.message}")
        }
        engineStarted = false
        engineState = "stopped"
    }

    @Synchronized
    private fun releaseTun(reason: String) {
        stopEngine()
        val current = tun
        tun = null
        if (current != null) {
            try {
                // 引擎模式下这个 PFD 已经 detach 过，close() 是空操作；
                // 真正关掉 fd 的是上面 stopEngine()。
                current.close()
                Log.i(TAG, "released fd=${current.fd} reason=$reason")
            } catch (t: Throwable) {
                Log.w(TAG, "close failed: ${t.message}")
            }
        }
        tun = null
        currentLinks = null
        tunFd = -1
        establishedAtMillis = 0L
        // 用户断开/系统撤销后不再自动恢复连接，清掉恢复用的链接。
        clearSavedLinks()
        if (state != "error") state = "released"
        releaseCount += 1
    }

    /** System revoked the authorization (user cleared it or another VPN took over). */
    override fun onRevoke() {
        revokeCount += 1
        Log.w(TAG, "revoked by system (count=$revokeCount)")
        releaseTun("revoked")
        stopSelf()
    }

    override fun onDestroy() {
        releaseTun("service destroyed")
        Log.i(TAG, "service destroyed")
        super.onDestroy()
    }

    // ---- foreground notification ------------------------------------------
    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "ydcway 连接服务",
                NotificationManager.IMPORTANCE_LOW,
            ).apply { description = "ydcway 代理连接的前台服务" }
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    private fun buildNotification(content: String): Notification {
        val builder: Notification.Builder =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(this, CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(this)
            }
        val intent = Intent(this, Class.forName("com.aiydc.ydcway.MainActivity")).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val pending = PendingIntent.getActivity(
            this, 0, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return builder
            .setContentTitle("ydcway")
            .setContentText(content)
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentIntent(pending)
            .setOngoing(true)
            .build()
    }

    /** 连接状态变化时刷新前台通知文案（建立/断开）。 */
    private fun showNotification(content: String) {
        runCatching {
            getSystemService(NotificationManager::class.java)
                .notify(NOTIFICATION_ID, buildNotification(content))
        }
    }
}
