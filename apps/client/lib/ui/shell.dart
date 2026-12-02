import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';
import '../theme/nw_theme.dart';
import 'home_page.dart';
import 'nodes_page.dart';
import 'records_page.dart';
import 'settings_page.dart';

class NwShell extends StatefulWidget {
  const NwShell({super.key, required this.state, this.initialTab = 0});

  final AppState state;

  /// 仅用于调试预览指定页签（--dart-define=NW_TAB=1），正常启动恒为 0。
  final int initialTab;

  @override
  State<NwShell> createState() => _NwShellState();
}

class _NwShellState extends State<NwShell> {
  late int _tab = widget.initialTab.clamp(0, _tabs.length - 1);
  String? _shownNotice;
  Timer? _noticeTimer;

  static const _tabs = ['首页', '节点', '记录', '设置'];

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_onState);
  }

  @override
  void dispose() {
    widget.state.removeListener(_onState);
    _noticeTimer?.cancel();
    super.dispose();
  }

  void _onState() {
    final notice = widget.state.notice;
    if (notice == null || notice == _shownNotice) return;
    _shownNotice = notice;
    _noticeTimer?.cancel();
    _noticeTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      widget.state.clearNotice();
      _shownNotice = null;
      setState(() {});
    });
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final notice = state.notice;

    return Scaffold(
      backgroundColor: NwColors.surface,
      body: PaperBackground(
        child: SafeArea(
          bottom: false,
          // 电脑上窗口很宽，内容拉满会散；限一个阅读宽度，手机上比这窄，不受影响。
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
            children: [
              Expanded(
                child: Stack(
                  children: [
                    IndexedStack(
                      index: _tab,
                      children: [
                        HomePage(state: state, onOpenNodes: () => setState(() => _tab = 1)),
                        NodesPage(state: state),
                        RecordsPage(state: state),
                        SettingsPage(state: state),
                      ],
                    ),
                    Positioned(
                      left: 26,
                      right: 26,
                      bottom: 10,
                      child: IgnorePointer(
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 220),
                          opacity: notice == null ? 0 : 1,
                          child: AnimatedSlide(
                            duration: const Duration(milliseconds: 220),
                            offset: notice == null ? const Offset(0, 0.4) : Offset.zero,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                              decoration: BoxDecoration(
                                color: const Color(0xF2262620),
                                borderRadius: BorderRadius.circular(3),
                              ),
                              child: Text(
                                notice ?? '',
                                style: const TextStyle(
                                  fontSize: 12,
                                  height: 1.45,
                                  color: Color(0xFFF3EDE1),
                                  letterSpacing: 0.3,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              _NavBar(
                tabs: _tabs,
                index: _tab,
                onTap: (i) => setState(() => _tab = i),
              ),
            ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavBar extends StatelessWidget {
  const _NavBar({required this.tabs, required this.index, required this.onTap});

  final List<String> tabs;
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    // 系统手势条压在屏幕最下方，安全区高度要整段让出来，否则导航字会被横条穿过。
    final inset = MediaQuery.viewPaddingOf(context).bottom;
    return Container(
      padding: EdgeInsets.only(top: 12, bottom: inset > 0 ? inset + 6 : 14),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xFFE8E1D3))),
      ),
      child: Row(
        children: [
          for (var i = 0; i < tabs.length; i++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onTap(i),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tabs[i],
                      style: NwText.navLabel.copyWith(
                        color: i == index ? NwColors.accent : NwColors.label,
                        fontWeight: i == index ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Container(
                      width: 12,
                      height: 1,
                      color: i == index ? NwColors.accent : Colors.transparent,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
