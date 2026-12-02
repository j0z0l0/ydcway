import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/nw_theme.dart';
import 'widgets/nw_widgets.dart';

/// 订阅管理面板（评估 10 B-5）：列表、手动刷新、删除、添加并拉取。
/// 拉取有进度；失败原因直接显示在对应条目上，不影响其他订阅与已有节点。
Future<void> showSubscriptionsSheet(BuildContext context, AppState state) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: NwColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
    ),
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.8,
      child: _SubscriptionsSheet(state: state),
    ),
  );
}

class _SubscriptionsSheet extends StatefulWidget {
  const _SubscriptionsSheet({required this.state});

  final AppState state;

  @override
  State<_SubscriptionsSheet> createState() => _SubscriptionsSheetState();
}

class _SubscriptionsSheetState extends State<_SubscriptionsSheet> {
  final _url = TextEditingController();
  final _name = TextEditingController();
  bool _busy = false;
  String? _message;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _message = '正在拉取…';
    });
    final msg = await widget.state.addSubscription(_url.text, name: _name.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = msg;
      final ok = widget.state.data.subscriptions.any((s) => s.lastOk);
      if (msg.startsWith('导入') || msg.startsWith('内容没变')) {
        _url.clear();
        _name.clear();
      } else if (!ok) {
        _error = msg;
      }
    });
  }

  Future<void> _refresh(String id) async {
    setState(() => _message = '正在刷新…');
    final msg = await widget.state.refreshSubscription(id);
    if (!mounted) return;
    setState(() => _message = msg);
  }

  @override
  Widget build(BuildContext context) {
    final subs = widget.state.data.subscriptions;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('订阅', style: TextStyle(fontSize: 15, letterSpacing: 1, color: NwColors.ink)),
            const SizedBox(height: 6),
            Text(
              '粘一个机场或聚合站的订阅地址（https），拉回来的节点带来源标记；'
              '清单里消失的会被标成「失效」，不会删掉。',
              style: NwText.quiet,
            ),
            const SizedBox(height: 14),
            if (subs.isNotEmpty)
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: subs.length,
                  itemBuilder: (context, i) {
                    final sub = subs[i];
                    final nodes = widget.state.data.nodes
                        .where((n) => n.sourceId == sub.id)
                        .length;
                    final when = sub.lastFetchedAt == null
                        ? '还没拉取过'
                        : _shortAgo(sub.lastFetchedAt!);
                    return Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: const BoxDecoration(
                        border: Border(bottom: BorderSide(color: NwColors.hairlineSoft)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  sub.name,
                                  style: NwText.nodeName.copyWith(fontSize: 13),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${sub.lastOk ? '✓' : '✗'} $when · $nodes 条 · ${sub.lastMessage}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: sub.lastOk ? NwColors.inkQuiet : NwColors.danger,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          TextLink(label: '刷新', onTap: () => _refresh(sub.id)),
                          const SizedBox(width: 10),
                          TextLink(
                            label: '删除',
                            onTap: () => _confirmRemove(sub),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            if (subs.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text('还没有订阅。粘贴地址添加一个，或先用「找公开免费节点」。', style: NwText.quiet),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _url,
              style: const TextStyle(fontSize: 12, height: 1.5, color: NwColors.inkBody),
              decoration: const InputDecoration(hintText: 'https://…（订阅地址）'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _name,
              style: const TextStyle(fontSize: 12, height: 1.5, color: NwColors.inkBody),
              decoration: const InputDecoration(hintText: '备注名（可留空，默认用域名）'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                if (_busy)
                  const SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(strokeWidth: 1.6, color: NwColors.accentMid),
                  ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _message ?? '',
                    style: TextStyle(
                      fontSize: 12,
                      color: _error != null ? NwColors.danger : NwColors.inkBody,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 42,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: NwColors.accent,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
                ),
                onPressed: _busy ? null : _add,
                child: Text(
                  _busy ? '拉取中…' : '添加并拉取',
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

  Future<void> _confirmRemove(SubRecord sub) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: NwColors.surface,
        title: const Text('删除这条订阅？', style: TextStyle(fontSize: 16)),
        content: Text(
          '「${sub.name}」的订阅会删掉，拉回来的节点保留但会标成「失效」，可以再手动删。',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('算了'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除', style: TextStyle(color: NwColors.danger)),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      widget.state.removeSubscription(sub.id);
      setState(() => _message = '订阅已删除，节点保留并标成失效');
    }
  }
}

String _shortAgo(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return '刚刚刷新';
  if (d.inMinutes < 60) return '${d.inMinutes} 分钟前刷新';
  if (d.inHours < 24) return '${d.inHours} 小时前刷新';
  return '${d.inDays} 天前刷新';
}
