// 手动验证脚本，print 就是它的输出方式。
// ignore_for_file: avoid_print

import 'package:ydcway/data/free_nodes.dart';

/// 手动验证：真跑一遍「找公开免费节点」的完整链路。
/// 不进 App、不写文件，只打印抓到的条数和几条可用节点。
Future<void> main() async {
  final watch = Stopwatch()..start();
  final result = await discoverFreeNodes(
    limit: 30,
    onProgress: (m) => print('  [$m]'),
  );
  print('----');
  print('来源有回应 ${result.sourcesOk}/${result.sourcesTried}');
  print('候选 ${result.candidates} 条，可用 ${result.alive.length} 条，'
      '耗时 ${watch.elapsed.inSeconds}s');
  if (result.fatal != null) print('失败原因：${result.fatal}');
  for (final n in result.alive.take(6)) {
    print('  ${n.name}  ${n.protocol}  ${n.host}:${n.port}');
  }
}
