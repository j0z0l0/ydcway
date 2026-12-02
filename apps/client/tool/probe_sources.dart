// 手动验证脚本，print 就是它的输出方式。
// ignore_for_file: avoid_print

import 'dart:io';

import 'package:ydcway/data/free_nodes.dart';

Future<void> main() async {
  for (final s in freeNodeSources) {
    stdout.write('开始 ${s.name} … ');
    await stdout.flush();
    final sw = Stopwatch()..start();
    final body = await fetchSourceBody(s.url, const Duration(seconds: 12));
    print('${body == null ? "拿不到" : "${body.length} 字符"}，${sw.elapsedMilliseconds}ms');
  }
}
