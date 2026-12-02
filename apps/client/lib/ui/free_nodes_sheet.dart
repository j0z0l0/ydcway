import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../engine/node_verifier.dart';

import '../data/free_nodes.dart';
import '../state/app_state.dart';
import '../theme/nw_theme.dart';

/// 资源中心的最小版本：从公开来源抓一批免费节点，试连一遍再交给用户。
///
/// 只在前台跑（用户点开才动），关掉弹层就停，不做后台轮询。
Future<void> showFreeNodesSheet(BuildContext context, AppState state) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: NwColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
    ),
    builder: (_) => _FreeNodesSheet(state: state),
  );
}

class _FreeNodesSheet extends StatefulWidget {
  const _FreeNodesSheet({required this.state});

  final AppState state;

  @override
  State<_FreeNodesSheet> createState() => _FreeNodesSheetState();
}

class _FreeNodesSheetState extends State<_FreeNodesSheet> {
  String _status = '正在准备…';
  FreeNodeDiscovery? _result;
  List<NodeEntry> _alive = const [];
  int _added = -1;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    final result = await discoverFreeNodes(
      onProgress: (message) {
        if (!mounted) return;
        setState(() => _status = message);
      },
    );
    if (!mounted) return;

    var alive = result.alive;
    var measured = false;
    if (alive.isNotEmpty && !widget.state.connected) {
      // 端口通不等于真能用：拿引擎照原样连一遍，只留真能走通的。
      setState(() => _status = '试连通了 ${alive.length} 条，正在逐个实测…');
      final results = await verifyNodes(
        alive,
        onProgress: (message) {
          if (!mounted) return;
          setState(() => _status = message);
        },
      );
      if (!mounted) return;
      if (results.isNotEmpty) {
        final kept = <NodeEntry>[];
        for (var i = 0; i < alive.length; i++) {
          final r = results[i];
          if (r == null || !r.ok) continue;
          alive[i].delayMs = r.delayMs;
          alive[i].lastTestAt = DateTime.now();
          alive[i].lastResult = 'ok';
          kept.add(alive[i]);
        }
        kept.sort((a, b) => (a.delayMs ?? 0).compareTo(b.delayMs ?? 0));
        alive = kept;
        measured = true;
      }
    }

    if (!mounted) return;
    setState(() {
      _result = result;
      _alive = alive;
      _status = result.fatal ??
          (measured
              ? (alive.isEmpty
                  ? '这些公开节点现在都走不通，过一阵再试'
                  : '实测能走通 ${alive.length} 条，按快慢排好了')
              : (widget.state.connected
                  ? '找到 ${alive.length} 条端口通的；断开连接后回来自动实测'
                  : '找到 ${alive.length} 条现在能连的'));
    });
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final done = result != null;
    final alive = _alive;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '公开免费节点',
              style: TextStyle(fontSize: 15, letterSpacing: 1, color: NwColors.ink),
            ),
            const SizedBox(height: 6),
            Text(
              '从几个公开的地方取链接，挨个试连，只留现在能通的。'
              '这些节点来源不明、随时会失效，别用来登录要紧的账号。',
              style: NwText.quiet,
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                if (!done) ...[
                  const SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(strokeWidth: 1.6, color: NwColors.accentMid),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    _status,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: done && result.fatal != null ? NwColors.danger : NwColors.inkBody,
                    ),
                  ),
                ),
              ],
            ),
            if (done && alive.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                '看过 ${result.candidates} 条，'
                '${result.sourcesOk}/${result.sourcesTried} 个来源有回应',
                style: NwText.meta.copyWith(color: NwColors.faint),
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              height: 42,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: NwColors.accent,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
                ),
                onPressed: !done
                    ? null
                    : alive.isEmpty
                        ? () => Navigator.of(context).pop()
                        : () {
                            final before = widget.state.data.nodes.length;
                            final ids = widget.state.addNodeEntries(alive, sourceId: 'free');
                            final added = widget.state.data.nodes.length - before;
                            setState(() => _added = added);
                            // 没连着就把最快的那条选中，回首页点一下就能连；
                            // 否则用户可能正好停在一条坏节点上，点了没反应。
                            if (!widget.state.connected && ids.isNotEmpty) {
                              widget.state.selectNode(ids.first);
                            }
                            // 这批里还没实测的（比如连接中抓的）排队自动实测。
                            unawaited(widget.state.autoProbeAfterImport(ids));
                            widget.state.notice = added == 0
                                ? '这些节点已经在列表里了，已换成最快的那条'
                                : '加进来 $added 条节点，已换成最快的那条';
                            Navigator.of(context).pop();
                          },
                child: Text(
                  !done
                      ? '查找中…'
                      : alive.isEmpty
                          ? '知道了'
                          : _added >= 0
                              ? '已加入'
                              : '加入这 ${alive.length} 条',
                  style: const TextStyle(
                    fontSize: 13,
                    letterSpacing: 2,
                    color: Color(0xFFF8F5EC),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
