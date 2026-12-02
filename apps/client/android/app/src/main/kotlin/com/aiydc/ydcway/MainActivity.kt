package com.aiydc.ydcway

import android.content.Intent
import android.net.VpnService
import android.os.SystemClock
import com.aiydc.ydcway.vpn.YdcwayVpnService
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * NW-005 probe bridge: Flutter <-> VpnService.
 *
 * Methods:
 *  - prepare() -> Boolean   (system VPN consent flow)
 *  - start()   -> Boolean   (starts the foreground VpnService)
 *  - stop()    -> Boolean
 *  - status()  -> Map(state, fd, error, establishedAtMillis, counts)
 */
class MainActivity : FlutterActivity() {

    private val channelName = "ydcway.vpn/probe"
    private val consentRequestCode = 1001
    private var pendingConsent: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "prepare" -> requestConsent(result)
                    "start" -> {
                        var links = call.argument<String>("links")
                        if (links.isNullOrBlank()) {
                            // Stage 0 调试入口：adb run-as 写入 files/test_link.txt 后可免手打
                            links = runCatching {
                                java.io.File(filesDir, "test_link.txt")
                                    .takeIf { it.exists() }?.readText()?.trim()
                            }.getOrNull()
                        }
                        val intent = Intent(this, YdcwayVpnService::class.java)
                            .setAction(YdcwayVpnService.ACTION_START)
                        if (!links.isNullOrBlank()) {
                            intent.putExtra(YdcwayVpnService.EXTRA_LINKS, links)
                        }
                        // 国内直连开关随连接请求一起下发；缺省沿用上次的选择
                        call.argument<Boolean>("split")?.let {
                            intent.putExtra(YdcwayVpnService.EXTRA_SPLIT, it)
                        }
                        startForegroundService(intent)
                        result.success(true)
                    }
                    "stop" -> {
                        startService(
                            Intent(this, YdcwayVpnService::class.java)
                                .setAction(YdcwayVpnService.ACTION_STOP)
                        )
                        result.success(true)
                    }
                    "probeStart" -> {
                        // 实测一批公开节点：不起 VPN、不接管流量，只在本机开个代理口。
                        if (YdcwayVpnService.state == "established") {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val links = call.argument<String>("links") ?: ""
                        val ok = try {
                            val yaml = ydcwaycore.Ydcwaycore.buildProbeConfig(links)
                            ydcwaycore.Ydcwaycore.start(yaml)
                            true
                        } catch (t: Throwable) {
                            android.util.Log.e("ydcwayProbe", "probe start failed: ${t.message}", t)
                            false
                        }
                        result.success(ok)
                    }
                    "probeStop" -> {
                        runCatching { ydcwaycore.Ydcwaycore.stop() }
                        result.success(true)
                    }
                    "status" -> result.success(statusMap())
                    "readStore" -> result.success(readStore())
                    "writeStore" -> {
                        val text = call.argument<String>("json") ?: ""
                        result.success(writeStore(text))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun requestConsent(result: MethodChannel.Result) {
        val intent = VpnService.prepare(this)
        if (intent == null) {
            result.success(true) // already authorized
        } else {
            pendingConsent = result
            startActivityForResult(intent, consentRequestCode)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == consentRequestCode) {
            pendingConsent?.success(resultCode == RESULT_OK)
            pendingConsent = null
            return
        }
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun statusMap(): Map<String, Any?> = mapOf(
        "state" to YdcwayVpnService.state,
        "fd" to YdcwayVpnService.tunFd,
        "error" to YdcwayVpnService.lastError,
        "establishedAtMillis" to YdcwayVpnService.establishedAtMillis,
        "connectedSeconds" to connectedSeconds(),
        "establishCount" to YdcwayVpnService.establishCount,
        "releaseCount" to YdcwayVpnService.releaseCount,
        "revokeCount" to YdcwayVpnService.revokeCount,
        "engineState" to YdcwayVpnService.engineState,
        "engineError" to YdcwayVpnService.engineError,
        "engineVersion" to YdcwayVpnService.engineVersion,
    )

    private fun connectedSeconds(): Long {
        val started = YdcwayVpnService.establishedAtMillis ?: return 0L
        if (started <= 0L) return 0L
        // establishedAtMillis 记的是开机以来的毫秒数，这里必须用同一个时钟减，
        // 用墙上时间会算出一个天文数字（界面上曾经显示成几万小时）。
        val delta = (SystemClock.elapsedRealtime() - started) / 1000L
        return if (delta > 0L) delta else 0L
    }

    // 线路、记录、用量都写在这一个文件里；先写临时文件再换上，写一半断电也不会把旧数据毁掉。
    private fun storeFile(): java.io.File = java.io.File(filesDir, "ydcway.json")

    private fun readStore(): String? = runCatching {
        storeFile().takeIf { it.exists() }?.readText()
    }.getOrNull()

    private fun writeStore(text: String): Boolean = runCatching {
        val target = storeFile()
        val tmp = java.io.File(filesDir, "ydcway.json.tmp")
        tmp.writeText(text)
        if (target.exists() && !target.delete()) {
            // 删不掉就只好覆盖写，至少内容是对的
            target.writeText(text)
            tmp.delete()
            return@runCatching true
        }
        tmp.renameTo(target)
    }.getOrDefault(false)
}
