import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ydcway/data/demo_data.dart';
import 'package:ydcway/state/app_state.dart';
import 'package:ydcway/theme/nw_theme.dart';
import 'package:ydcway/ui/shell.dart';

/// 用样本数据把四个页签都渲染一遍：没有真机时，这是"有数据才出现"的版式的最后一道防线。
void main() {
  for (var tab = 0; tab < 4; tab++) {
    testWidgets('页签 $tab 用样本数据能正常渲染', (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      final state = AppState()..data = buildDemoData(DateTime.now());

      await tester.pumpWidget(
        MaterialApp(
          theme: buildNwTheme(),
          home: NwShell(state: state, initialTab: tab),
        ),
      );
      await tester.pump(const Duration(milliseconds: 32));

      expect(tester.takeException(), isNull);
      state.dispose();
    });
  }
}
