// 电脑版端到端验证（可在无 GUI 环境跑）：
//   dart run tool/e2e_desktop.dart
//
// 走真实代码路径验证四件事：
//   1. 桌面「实测」链路（评估 05 §2 的 P0）：临时引擎起来 → 逐节点量延迟 → 停止；
//      全程不碰系统代理（注册表前后一致）。
//   2. 控制口鉴权（评估 08 E-2）：没带 secret 的请求被 401，带 secret 的正常返回。
//   3. 引擎配置里存在 select 组与多节点（评估 10 C-5）。
//   4. select 组切换生效（评估 10 C-5）：切换后组内 now 指向目标节点。
//
// 只读公开免费源，不写 App 数据文件，不改系统设置。
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:io';

import 'package:ydcway/data/free_nodes.dart';
import 'package:ydcway/engine/desktop_engine.dart';
import 'package:ydcway/engine/engine_probe.dart';
import 'package:ydcway/engine/proxy_names.dart';

Future<void> main() async {
  final failures = <String>[];

  // ── 前置：注册表系统代理快照（结束后必须原样） ──────────────────────────
  String reg(String name) {
    final r = Process.runSync('reg', [
      'query',
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
      '/v', name,
    ]);
    return r.exitCode == 0 ? (r.stdout as String) : '';
  }

  final before = <String, String>{
    'ProxyEnable': reg('ProxyEnable'),
    'ProxyServer': reg('ProxyServer'),
    'ProxyOverride': reg('ProxyOverride'),
  };

  // ── 1) 抓公开源，拿几条 TCP 可达的候选 ────────────────────────────────────
  print('[1] 抓取公开免费节点…');
  final discovery = await discoverFreeNodes(limit: 20);
  final alive = discovery.alive;
  if (alive.isEmpty) {
    stderr.writeln('FAIL: 免费源没有可用节点，网络环境可能受限，无法继续 e2e');
    exit(2);
  }
  print('    可用候选 ${alive.length} 条（TCP 口径）');

  // ── 2) 桌面实测：临时引擎 + 逐节点延迟 ────────────────────────────────────
  print('[2] 启动桌面实测（临时引擎，不动系统代理）…');
  final probe = EngineProbe();
  final started = await DesktopEngine.instance.startProbe(
    alive.take(12).map((n) => n.raw).join('\n'),
  );
  if (!started) {
    stderr.writeln('FAIL: startProbe 失败：${DesktopEngine.instance.lastError}');
    exit(1);
  }

  final nodes = alive.take(12).toList();
  final verified = <int, NodeVerify>{};
  const batch = 6;
  for (var start = 0; start < nodes.length; start += batch) {
    final end = (start + batch < nodes.length) ? start + batch : nodes.length;
    final futures = <Future<void>>[];
    for (var i = start; i < end; i++) {
      futures.add(() async {
        verified[i] = await probe.verifyOne(probeName(nodes[i]));
      }());
    }
    await Future.wait(futures);
  }
  final okMs = verified.values.whereType<NodeVerify>().where((v) => v.ok).map((v) => v.delayMs).toList()..sort();
  print('    实测完成：${okMs.length}/${nodes.length} 条有延迟（ms: $okMs）');
  final dead = verified.values.where((v) => !v.ok).map((v) => v.error).toSet();
  if (dead.isNotEmpty) print('    失败原因分类：$dead');
  if (okMs.isEmpty) failures.add('实测全部失败（免费节点可能全挂或链路有问题）');

  // ── 3) 控制口鉴权与配置形态检查 ──────────────────────────────────────────
  print('[3] 控制口鉴权 / select 组检查…');
  final cfg = File(
    '${DesktopEngine.instance.dataDirPath}${Platform.pathSeparator}config.yaml',
  ).readAsStringSync();
  if (!cfg.contains('secret:')) failures.add('config.yaml 缺少 secret（E-2 未生效）');
  if (!cfg.contains('type: select')) failures.add('config.yaml 缺少 select 组（C-5 未生效）');
  if (cfg.contains('nw-node') && !cfg.contains('type: select')) {
    failures.add('仍在用单节点 MATCH 配置');
  }

  final unauthorized = await probe.probeUnauthorized();
  if (!unauthorized) failures.add('无 secret 请求未被拒绝（控制口鉴权未生效）');

  // ── 3b) select 组切换（C-5）。组内成员已登记即可验证 API 切换，
  //        不要求节点活着——延迟通不通是节点质量，不是切换机制问题。
  final target = nodes.firstWhere(
    (n) => probeName(n) != probeName(nodes.first),
    orElse: () => nodes.first,
  );
  final switched = await probe.selectProxy(probeName(target));
  if (!switched) {
    failures.add('select 组切换请求失败（C-5 未生效）');
  } else {
    final now = await probe.currentProxyName();
    if (now != probeName(target)) {
      failures.add('切换后组内选中是 $now，期望 ${probeName(target)}');
    } else {
      print('    select 组切换生效 → $now');
    }
  }

  await DesktopEngine.instance.stopProbe();
  print('    临时引擎已停止');

  // ── 4) 系统代理必须原样 ──────────────────────────────────────────────────
  print('[4] 系统代理还原检查…');
  for (final e in before.entries) {
    final after = reg(e.key);
    if (after != e.value) failures.add('注册表 ${e.key} 被改动');
  }

  if (failures.isEmpty) {
    print('PASS: 桌面实测链路、控制口鉴权、select 组、系统代理还原全部符合预期');
  } else {
    stderr.writeln('FAIL (${failures.length}):');
    for (final f in failures) {
      stderr.writeln('  - $f');
    }
    exit(1);
  }
}
