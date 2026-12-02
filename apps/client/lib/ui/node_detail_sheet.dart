import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/nw_theme.dart';

/// 节点详情（评估 10 C-4，轻量版）：协议/来源/实测状态/出口能力一目了然，
/// 外加收藏、重新实测（延迟+带宽）、删除。ASN、IP 类型、风险情报按 PRD 排 V1.1。
Future<void> showNodeDetailSheet(BuildContext context, AppState state, NodeEntry node) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: NwColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
    ),
    builder: (_) => _NodeDetailSheet(state: state, node: node),
  );
}

class _NodeDetailSheet extends StatefulWidget {
  const _NodeDetailSheet({required this.state, required this.node});

  final AppState state;
  final NodeEntry node;

  @override
  State<_NodeDetailSheet> createState() => _NodeDetailSheetState();
}

class _NodeDetailSheetState extends State<_NodeDetailSheet> {
  bool _testing = false;
  String? _message;

  Future<void> _retest() async {
    setState(() {
      _testing = true;
      _message = '起临时引擎实测这条…';
    });
    final msg = await widget.state.retestNode(widget.node.id);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _message = msg;
    });
  }

  @override
  Widget build(BuildContext context) {
    final node = widget.node;
    final sourceLabel = _sourceLabel(node.sourceId, widget.state);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(node.name, style: NwText.nodeName.copyWith(fontSize: 16)),
            const SizedBox(height: 4),
            Text('${node.regionLabel} · ${node.protocol}', style: NwText.nodeSub),
            const SizedBox(height: 12),
            _Row('来源', sourceLabel),
            _Row('延迟', node.effectiveDelayMs == null ? '未测' : '${node.effectiveDelayMs} 毫秒'),
            _Row('带宽', node.downloadKbps == null ? '未测' : '${node.downloadKbps} KB/s'),
            _Row('最近实测', _testLine(node)),
            _Row(
              '状态',
              node.missing || node.lastResult == 'dead'
                  ? '失效（来源清单里已消失或测不通）'
                  : node.pendingProbe
                  ? '待测（排上队了，这轮实测跑到就会更新）'
                  : node.qualityLabel,
            ),
            if (node.missing) ...[
              const SizedBox(height: 8),
              Text('这条来自的订阅/清单已经找不到它了，先别用；刷新订阅或删掉都行。', style: NwText.quiet),
            ],
            if (_message != null) ...[
              const SizedBox(height: 8),
              Text(_message!, style: TextStyle(fontSize: 12, color: NwColors.inkBody)),
            ],
            const SizedBox(height: 14),
            SizedBox(
              height: 42,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: NwColors.accent,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
                ),
                onPressed: _testing ? null : _retest,
                child: Text(
                  _testing ? '实测中…' : '重新实测（延迟 + 带宽）',
                  style: const TextStyle(fontSize: 13, letterSpacing: 2, color: Color(0xFFF8F5EC)),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      widget.state.toggleFavorite(node.id);
                      Navigator.of(context).pop();
                    },
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: NwColors.accentLight),
                      foregroundColor: NwColors.accent,
                    ),
                    child: Text(
                      node.favorite ? '取消收藏' : '收藏',
                      style: const TextStyle(fontSize: 12.5, letterSpacing: 1),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      widget.state.removeNode(node.id);
                      Navigator.of(context).pop();
                    },
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: NwColors.danger),
                      foregroundColor: NwColors.danger,
                    ),
                    child: const Text('删除', style: TextStyle(fontSize: 12.5, letterSpacing: 1)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _testLine(NodeEntry node) {
  final t = node.lastTestAt;
  if (t == null) return '从没测过';
  final d = DateTime.now().difference(t);
  final ago = d.inMinutes < 1 ? '刚刚' : d.inHours < 1 ? '${d.inMinutes} 分钟前' : '${d.inHours} 小时前';
  return '$ago（超 24 小时会按没测处理）';
}

String _sourceLabel(String sourceId, AppState state) {
  switch (sourceId) {
    case 'manual':
      return '手动粘贴';
    case 'free':
      return '公开免费节点';
    default:
      final sub = state.data.subscriptions
          .where((s) => s.id == sourceId)
          .firstOrNull;
      return sub == null ? '来源已删除' : '订阅 · ${sub.name}';
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 76,
            child: Text(label, style: TextStyle(fontSize: 12, color: NwColors.label)),
          ),
          Expanded(
            child: Text(value, style: TextStyle(fontSize: 12.5, color: NwColors.inkBody)),
          ),
        ],
      ),
    );
  }
}
