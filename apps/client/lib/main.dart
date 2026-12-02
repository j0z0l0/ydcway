import 'dart:ui' show AppExitResponse;

import 'package:material_ui/material_ui.dart';

import 'data/demo_data.dart';
import 'state/app_state.dart';
import 'theme/nw_theme.dart';
import 'ui/shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const YdcwayApp());
}

class YdcwayApp extends StatefulWidget {
  const YdcwayApp({super.key});

  @override
  State<YdcwayApp> createState() => _YdcwayAppState();
}

class _YdcwayAppState extends State<YdcwayApp> {
  final AppState _state = AppState();
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    // 点窗口右上角关掉时，先把连接断开、系统代理还原，再真正退出。
    _lifecycle = AppLifecycleListener(
      onResume: () {
        // 从后台回来：清单里没测过、结果过期的顺手补测一遍。
        _state.autoProbePending();
      },
      onExitRequested: () async {
        await _state.shutdown();
        return AppExitResponse.exit;
      },
    );
    // 桌面端没有引擎插件，`--dart-define=NW_DEMO=1` 时灌一批样本数据，
    // 用来在没有真机的情况下核对列表、记录、柱图这些"有数据才出现"的版式。
    if (const String.fromEnvironment('NW_DEMO') == '1' ||
        const bool.fromEnvironment('NW_DEMO')) {
      _seedDemo();
      return;
    }
    _state.init();
  }

  void _seedDemo() {
    debugPrint('NW_DEMO seeded');
    seedDemoInto(_state);
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ydcway',
      debugShowCheckedModeBanner: false,
      theme: buildNwTheme(),
      builder: (context, child) {
        // 版式按定稿尺寸排的，系统字号放太大就会挤，这里收一收。
        final scale = MediaQuery.textScalerOf(context).scale(1.0).clamp(0.9, 1.12);
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: AnimatedBuilder(
        animation: _state,
        builder: (context, _) {
          if (!_state.loaded) return const _Boot();
          return NwShell(
            state: _state,
            initialTab: const int.fromEnvironment('NW_TAB'),
          );
        },
      ),
    );
  }
}

class _Boot extends StatelessWidget {
  const _Boot();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: NwColors.surface,
      body: PaperBackground(
        child: Center(
          child: Text('YDCWAY', style: NwText.brand),
        ),
      ),
    );
  }
}
