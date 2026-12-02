import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'ctrl_secret.dart';
import 'vpn_status.dart';

/// 电脑版的连接引擎。
///
/// 和手机版不同的地方只有一处：手机是把系统流量接管进隧道，电脑版是把系统代理
/// 指向本机的 17890 口——浏览器和大多数常用软件会自动跟着走，不装网卡驱动、
/// 不需要管理员权限。关闭时把原来的代理设置一字不差地放回去。
class DesktopEngine {
  DesktopEngine._();

  static final DesktopEngine instance = DesktopEngine._();

  static const int mixedPort = 17890;
  static const int controllerPort = 39090;

  Process? _process;
  DateTime? _startedAt;
  String? _version;
  String? _lastError;
  bool _proxyApplied = false;

  /// 当前引擎用途：'conn' = 正常连接（改系统代理），'probe' = 临时实测。
  /// 两者共用同一对端口，互斥；状态查询只认连接。
  String? _mode;

  bool get supported => Platform.isWindows;
  bool get running => _process != null;

  /// e2e/诊断用：引擎数据目录与最近一次错误。
  String get dataDirPath => _dataDir().path;
  String? get lastError => _lastError;

  // ---------------------------------------------------------------- 路径

  /// 引擎文件（nwcfg.exe / mihomo.exe / geoip）放在哪。
  ///
  /// 正式版放在 exe 同级的 ydcway_runtime 里；开发时直接指向仓库的 dist 目录，
  /// 免得每次调试都要复制一遍 60MB 的内核。
  Directory? _runtimeDir() {
    final exeDir = File(Platform.resolvedExecutable).parent;
    final candidates = <Directory>[
      Directory('${exeDir.path}${Platform.pathSeparator}ydcway_runtime'),
      exeDir,
      Directory('${Directory.current.path}${Platform.pathSeparator}dist${Platform.pathSeparator}desktop${Platform.pathSeparator}runtime'),
      Directory('${Directory.current.path}${Platform.pathSeparator}apps'
          '${Platform.pathSeparator}client${Platform.pathSeparator}build'
          '${Platform.pathSeparator}windows${Platform.pathSeparator}x64'
          '${Platform.pathSeparator}runner${Platform.pathSeparator}Release'
          '${Platform.pathSeparator}ydcway_runtime'),
    ];
    for (final dir in candidates) {
      final nwcfg = File('${dir.path}${Platform.pathSeparator}nwcfg.exe');
      final mihomo = File('${dir.path}${Platform.pathSeparator}mihomo.exe');
      if (nwcfg.existsSync() && mihomo.existsSync()) return dir;
    }
    return null;
  }

  /// 配置、日志、geoip 放这。用户目录，安装目录只读也能跑。
  Directory _dataDir() {
    final base = Platform.environment['LOCALAPPDATA'] ?? Directory.current.path;
    final dir = Directory('$base${Platform.pathSeparator}ydcway${Platform.pathSeparator}engine');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  File _settingsFile() =>
      File('${_dataDir().path}${Platform.pathSeparator}settings.json');

  File _proxyBackupFile() =>
      File('${_dataDir().path}${Platform.pathSeparator}proxy_backup.json');

  // ------------------------------------------------------------ 分流设置

  /// 智能分流：国内网站直连，国外走节点。默认开——免费节点都在境外，
  /// 全走节点会让微信、银行、支付这类应用变慢甚至被拦。
  bool smartSplit = true;

  Future<void> loadSettings() async {
    try {
      final f = _settingsFile();
      if (!f.existsSync()) return;
      final map = jsonDecode(await f.readAsString());
      if (map is Map && map['smartSplit'] is bool) {
        smartSplit = map['smartSplit'] as bool;
      }
    } catch (_) {
      // 设置读不出来就用默认值，不拦启动
    }
  }

  Future<void> setSmartSplit(bool value) async {
    smartSplit = value;
    try {
      await _settingsFile().writeAsString(jsonEncode({'smartSplit': value}));
    } catch (_) {
      // 写不进去也不影响本次连接
    }
  }

  // ---------------------------------------------------------------- 生命周期

  /// 启动前检查：上次如果是被强杀的，系统代理还指着已经没了的端口，
  /// 那用户会觉得「上不了网」。这里在启动连接前把旧设置清掉。
  Future<void> repairIfStale() async {
    if (!supported) return;
    if (await _controllerVersion() != null) return; // 引擎还在，不动
    final backup = _proxyBackupFile();
    if (backup.existsSync()) {
      await _restoreProxy();
      return;
    }
    // 备份没了但代理还指着我们（比如手动删过文件），也要关掉，
    // 否则用户会觉得「连不上网，还查不出原因」。
    final server = _regQuery('ProxyServer') ?? '';
    if (server.contains('127.0.0.1:$mixedPort')) {
      _regSet('ProxyEnable', '0', 'REG_DWORD');
      _regDelete('ProxyServer');
      _refreshProxy();
    }
  }

  /// [split] 为 false 时内核按 global 模式起：全部流量走节点。
  Future<bool> start(String link, {bool split = true}) async {
    if (!supported) return false;
    if (smartSplit != split) await setSmartSplit(split);
    await stop();
    return _launch(link, applyProxy: true, mode: 'conn');
  }

  /// 只做实测：起一个不接管系统代理的临时引擎，量完 [stopProbe] 就停。
  ///
  /// 与正常连接互斥——两者共用同一个混合口/控制口，同时跑会互相顶掉
  /// （与安卓端 MainActivity 的 established 判定同口径）。
  Future<bool> startProbe(String links) async {
    if (!supported) return false;
    if (_process != null) return false;
    return _launch(links, applyProxy: false, mode: 'probe');
  }

  /// 只在「实测中」才真正停：用户在实测期间点了「连接」，这里不能把
  /// 刚建立的真实连接顺手杀掉（实测收尾的 probeStop 与连接并发竞态）。
  Future<void> stopProbe() async {
    if (!supported) return;
    if (_mode == 'probe') {
      await stop();
    }
  }

  Future<bool> _launch(String links, {required bool applyProxy, required String mode}) async {
    _lastError = null;
    final runtime = _runtimeDir();
    if (runtime == null) {
      _lastError = '缺少连接组件，重新安装一次就好';
      return false;
    }
    final data = _dataDir();
    final sep = Platform.pathSeparator;

    try {
      // 1) 把链接换成引擎认识的配置（先解析成 IP，避免引擎自己去查自己的域名）
      final linksFile = File('${data.path}${sep}current.txt');
      await linksFile.writeAsString(links);
      final cfgFile = File('${data.path}${sep}config.yaml');
      final nwcfg = await Process.run(
        '${runtime.path}${sep}nwcfg.exe',
        [
          '-links', linksFile.path,
          '-out', cfgFile.path,
          '-port', '$mixedPort',
          '-ctrl', '$controllerPort',
          '-mode', smartSplit ? 'split' : 'global',
          // 控制口密钥：首次由 nwcfg 随机生成落盘，此后沿用（评估 08 E-2）
          '-secret-file', '${data.path}${sep}ctrl_secret.txt',
        ],
      ).timeout(const Duration(seconds: 20));
      if (nwcfg.exitCode != 0) {
        _lastError = (nwcfg.stderr as String).trim();
        return false;
      }

      // 2) 国内 IP 库：放在本机，就不用连网下载，断网也能启动
      final geo = File('${data.path}${sep}geoip.metadb');
      final bundledGeo = File('${runtime.path}${sep}data${sep}geoip.metadb');
      if (!geo.existsSync() && bundledGeo.existsSync()) {
        await bundledGeo.copy(geo.path);
      }

      // 3) 起内核
      final log = File('${data.path}${sep}engine.log');
      final proc = await Process.start(
        '${runtime.path}${sep}mihomo.exe',
        ['-d', data.path, '-f', cfgFile.path],
        workingDirectory: data.path,
      );
      proc.stdout.listen((_) {}, onError: (_) {});
      final sink = log.openWrite();
      proc.stderr.listen(sink.add, onError: (_) {});
      _process = proc;
      _startedAt = DateTime.now();
      _mode = mode;
      unawaited(proc.exitCode.then((code) {
        if (_process == proc) {
          _process = null;
          _version = null;
          _mode = null;
        }
      }));

      // 4) 等控制口起来（内核加载配置要一两秒）
      for (var i = 0; i < 40; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        final version = await _controllerVersion();
        if (version != null) {
          _version = version;
          if (applyProxy) {
            await _applyProxy();
          }
          return true;
        }
        if (!running) break;
      }
      _lastError = '连接引擎没有起来';
      await stop();
      return false;
    } catch (e) {
      _lastError = e.toString();
      await stop();
      return false;
    }
  }

  Future<void> stop() async {
    final proc = _process;
    _process = null;
    _startedAt = null;
    _version = null;
    _mode = null;
    if (proc != null) {
      try {
        proc.kill();
      } catch (_) {
        // 已经退出
      }
      // 给内核 1.5 秒自己收尾，再确认端口松开
      await Future<void>.delayed(const Duration(milliseconds: 300));
      Process.runSync('taskkill', ['/F', '/T', '/PID', '${proc.pid}']);
    }
    if (_proxyApplied || _proxyBackupFile().existsSync()) {
      await _restoreProxy();
    }
  }

  Future<VpnStatus> status() async {
    if (!supported) return VpnStatus.idle;
    // 实测用的临时引擎不算「连接」：状态轮询只认 conn 模式，
    // 否则实测期间首页会误显示已连接。
    if (_process == null || _mode != 'conn') {
      return VpnStatus(
        state: 'idle',
        fd: null,
        error: _lastError,
        connectedSeconds: 0,
        engineState: 'stopped',
        engineError: null,
        engineVersion: null,
        establishCount: 0,
      );
    }
    final ok = await _controllerVersion() != null;
    final seconds = _startedAt == null
        ? 0
        : DateTime.now().difference(_startedAt!).inSeconds;
    return VpnStatus(
      state: ok ? 'running' : 'starting',
      fd: null,
      error: _lastError,
      connectedSeconds: seconds,
      engineState: ok ? 'running' : 'starting',
      engineError: null,
      engineVersion: _version,
      establishCount: 1,
    );
  }

  // ---------------------------------------------------------------- 系统代理

  Future<void> _applyProxy() async {
    final backup = _proxyBackupFile();
    if (!backup.existsSync()) {
      final enable = _regQuery('ProxyEnable') ?? '0';
      final server = _regQuery('ProxyServer') ?? '';
      final override = _regQuery('ProxyOverride') ?? '';
      await backup.writeAsString(jsonEncode({
        'enable': enable,
        'server': server,
        'override': override,
      }));
    }
    _regSet('ProxyEnable', '1', 'REG_DWORD');
    _regSet('ProxyServer', '127.0.0.1:$mixedPort', 'REG_SZ');
    _regSet('ProxyOverride', '<local>;127.*;10.*;172.16.*;192.168.*', 'REG_SZ');
    _refreshProxy();
    _proxyApplied = true;
  }

  Future<void> _restoreProxy() async {
    try {
      final backup = _proxyBackupFile();
      if (backup.existsSync()) {
        final map = jsonDecode(await backup.readAsString());
        final enable = (map is Map ? map['enable'] : null)?.toString() ?? '0';
        final server = (map is Map ? map['server'] : null)?.toString() ?? '';
        final override = (map is Map ? map['override'] : null)?.toString() ?? '';
        _regSet('ProxyEnable', enable == '1' ? '1' : '0', 'REG_DWORD');
        if (server.isNotEmpty) {
          _regSet('ProxyServer', server, 'REG_SZ');
        } else {
          _regDelete('ProxyServer');
        }
        if (override.isNotEmpty) {
          _regSet('ProxyOverride', override, 'REG_SZ');
        } else {
          _regDelete('ProxyOverride');
        }
        backup.deleteSync();
      } else {
        _regSet('ProxyEnable', '0', 'REG_DWORD');
      }
      _refreshProxy();
    } catch (_) {
      // 还原失败也不能抛：下一次启动会再试一次
    }
    _proxyApplied = false;
  }

  String? _regQuery(String name) {
    try {
      final r = Process.runSync('reg', [
        'query',
        r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
        '/v', name,
      ]);
      if (r.exitCode != 0) return null;
      final line = (r.stdout as String)
          .split('\n')
          .where((l) => l.contains(name))
          .firstOrNull;
      if (line == null) return null;
      final parts = line.trim().split(RegExp(r'\s{2,}'));
      return parts.isEmpty ? null : parts.last.trim();
    } catch (_) {
      return null;
    }
  }

  void _regDelete(String name) {
    Process.runSync('reg', [
      'delete',
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
      '/v', name, '/f',
    ]);
  }

  void _regSet(String name, String value, String type) {
    Process.runSync('reg', [
      'add',
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
      '/v', name, '/t', type, '/d', value, '/f',
    ]);
  }

  /// 写完注册表要让系统广播一次，否则浏览器还捧着旧的代理设置不放。
  void _refreshProxy() {
    try {
      final wininet = DynamicLibrary.open('wininet.dll');
      final setOption = wininet.lookupFunction<
          Int32 Function(IntPtr, Uint32, Pointer<Void>, Uint32),
          int Function(int, int, Pointer<Void>, int)>('InternetSetOptionW');
      const settingsChanged = 39;
      const refresh = 37;
      final none = Pointer<Void>.fromAddress(0);
      setOption(0, settingsChanged, none, 0);
      setOption(0, refresh, none, 0);
    } catch (_) {
      // 广播失败不影响写进去的设置，下次打开浏览器也会读到
    }
  }

  // ---------------------------------------------------------------- 查询

  Future<String?> _controllerVersion() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final req = await client
          .getUrl(Uri.parse('http://127.0.0.1:$controllerPort/version'))
          .timeout(const Duration(seconds: 2));
      final secret = await CtrlSecret.load();
      if (secret.isNotEmpty) {
        req.headers.add('Authorization', 'Bearer $secret');
      }
      final res = await req.close().timeout(const Duration(seconds: 2));
      if (res.statusCode != 200) return null;
      final text = await res.transform(utf8.decoder).join();
      final map = jsonDecode(text);
      final v = map is Map ? map['version']?.toString() : null;
      return (v == null || v.isEmpty) ? 'mihomo' : v;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
