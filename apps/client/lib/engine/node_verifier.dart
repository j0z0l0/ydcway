import 'dart:async';

import '../data/models.dart';
import 'engine_probe.dart';
import 'proxy_names.dart';
import 'vpn_bridge.dart';

export 'proxy_names.dart';

/// 用引擎本身去量一批公开节点：每条给出延迟或失败原因，调用方自己决定
/// 留谁、标谁失效（评估 10 C-1：失败不再静默丢）。
///
/// 不起 VPN、不接管手机流量：引擎只在本机开一个代理口，量完就停。
/// 调用方负责在连着的状态下别调它（临时引擎和正在用的引擎是同一个，会互相顶掉）。
/// [whileProbing] 在引擎还开着的时候执行——带宽实测（C-2）必须在
/// probeStop 之前做，否则流量走不到被测的那条线上。
Future<Map<int, NodeVerify>> verifyNodes(
  List<NodeEntry> nodes, {
  void Function(String message)? onProgress,
  Future<void> Function(EngineProbe probe)? whileProbing,
  bool Function()? shouldAbort,
}) async {
  if (nodes.isEmpty || !VpnBridge.supported) return {};
  final bridge = VpnBridge();
  final links = [for (final node in nodes) node.raw];
  final started = await bridge.probeStart(links.join('\n'));
  if (!started) return {};
  final probe = EngineProbe();
  try {
    var ready = false;
    for (var i = 0; i < 24; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (await probe.proxyCount() > 0) {
        ready = true;
        break;
      }
    }
    if (!ready) return {};
    onProgress?.call('正在实测这 ${nodes.length} 条…');

    final results = <int, NodeVerify>{};
    const batch = 12;
    for (var start = 0; start < nodes.length; start += batch) {
      // 用户点了连接：立刻收手，后面的批次不再量（引擎在 finally 里停掉）。
      if (shouldAbort?.call() ?? false) break;
      final end = (start + batch < nodes.length) ? start + batch : nodes.length;
      final futures = <Future<void>>[];
      for (var i = start; i < end; i++) {
        futures.add(() async {
          results[i] = await probe.verifyOne(probeName(nodes[i]));
        }());
      }
      await Future.wait(futures);
      onProgress?.call('实测 $end / ${nodes.length}…');
    }
    if (whileProbing != null) {
      await whileProbing(probe);
    }
    return results;
  } finally {
    await bridge.probeStop();
  }
}
