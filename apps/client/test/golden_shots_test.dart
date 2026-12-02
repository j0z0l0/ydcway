// 出图脚本：不占用显卡，直接用 Flutter 自带的离屏渲染把四页排成图。
// 用法：flutter test test/golden_shots_test.dart --update-goldens --dart-define=NW_GOLDEN=1
// 平时 `flutter test` 会跳过这个文件，不会因为图片差异报错。
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ydcway/data/demo_data.dart';
import 'package:ydcway/state/app_state.dart';
import 'package:ydcway/theme/nw_theme.dart';
import 'package:ydcway/ui/shell.dart';

// --dart-define 传进来的是字符串，不能当 bool 用。
const bool _on = String.fromEnvironment('NW_GOLDEN') == '1';

Future<void> _loadFont(String family, String path) async {
  final file = File(path);
  if (!file.existsSync()) return;
  final bytes = await file.readAsBytes();
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.view(bytes.buffer)));
  await loader.load();
}

void main() {
  setUpAll(() async {
    // 正文字体：测试环境没有系统字体，借本机微软雅黑顶上，出图才不是方块。
    await _loadFont('Roboto', r'C:\Windows\Fonts\msyh.ttc');
    await _loadFont('NwSerif', 'assets/fonts/NwSerif-Regular.otf');
    await _loadFont('NwSerif', 'assets/fonts/NwSerif-SemiBold.otf');
  });

  final shots = <String, int>{
    '01-首页': 0,
    '02-节点': 1,
    '03-记录': 2,
    '04-设置': 3,
  };

  for (final entry in shots.entries) {
    testWidgets('出图 ${entry.key}', (tester) async {
      tester.view.devicePixelRatio = 2.0;
      tester.view.physicalSize = const Size(784, 1688);
      addTearDown(tester.view.reset);

      final state = AppState();
      seedDemoInto(state, now: DateTime(2026, 11, 18, 20, 10));

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildNwTheme(),
          home: NwShell(state: state, initialTab: entry.value),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 400));

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/${entry.key}.png'),
      );
      state.dispose();
    }, skip: !_on);
  }
}
