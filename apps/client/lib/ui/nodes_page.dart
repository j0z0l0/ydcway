import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/nw_theme.dart';
import 'free_nodes_sheet.dart';
import 'node_detail_sheet.dart';
import 'subscriptions_sheet.dart';
import 'widgets/nw_widgets.dart';

class NodesPage extends StatefulWidget {
  const NodesPage({super.key, required this.state});

  final AppState state;

  @override
  State<NodesPage> createState() => _NodesPageState();
}

class _NodesPageState extends State<NodesPage> {
  String _filter = 'all';
  bool _sortByDelay = false;
  bool _hideMissing = true;

  /// 默认只看精选（最快 10 条 + 各国前 3）；点「看全部」翻回全量。
  bool _curated = true;

  /// 失效：来源清单里没了，或实测测不通。
  static bool _isDead(NodeEntry node) =>
      node.missing || node.lastResult == 'dead';

  @override
  void initState() {
    super.initState();
    // 进节点页就把没测过、结果过期的补测一遍（连着时只记着，断开后补）。
    unawaited(widget.state.autoProbePending());
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final pool = _sortByDelay ? state.nodesByQuality : state.nodesByRecency;
    // 失效 = 来源清单里没了，或实测测不通（自动实测的失败结果归这里）。
    // 默认收起来但不删：点开「看全部」还能一条条重新实测。
    final anyMissing = pool.any(_isDead);
    final fullList = _hideMissing ? pool.where((n) => !_isDead(n)).toList() : pool;
    // 精选清单：最快 10 条 + 各国前 3（正在用的永远保留）。
    // 清单还没结果（空）时退回全量，交给状态行说明。
    final curated = state.curatedNodes;
    final curationToggleable = curated.isNotEmpty && curated.length < fullList.length;
    final showCurated = _curated && curationToggleable;
    final all = showCurated ? curated : fullList;

    final subs = state.data.subscriptions;
    final filters = <_Filter>[
      _Filter('all', '全部', all.length),
      if (all.where((n) => n.sourceId == 'manual').isNotEmpty)
        _Filter('src:manual', '手动', all.where((n) => n.sourceId == 'manual').length),
      if (all.where((n) => n.sourceId == 'free').isNotEmpty)
        _Filter('src:free', '免费', all.where((n) => n.sourceId == 'free').length),
      for (final sub in subs)
        if (all.where((n) => n.sourceId == sub.id).isNotEmpty)
          _Filter('src:${sub.id}', sub.name, all.where((n) => n.sourceId == sub.id).length),
      for (final key in ['jp', 'sg', 'us', 'hk', 'tw', 'kr', 'de', 'gb'])
        if (all.where((n) => n.regionKey == key).isNotEmpty)
          _Filter(key, regionLabels[key] ?? '', all.where((n) => n.regionKey == key).length),
      if (all.where((n) => n.regionKey == 'other').isNotEmpty)
        _Filter('other', '其他', all.where((n) => n.regionKey == 'other').length),
      _Filter('fav', '收藏', all.where((n) => n.favorite).length),
    ];

    final visible = switch (_filter) {
      'all' => all,
      'fav' => all.where((n) => n.favorite).toList(),
      _ => _filter.startsWith('src:')
          ? all.where((n) => n.sourceId == _filter.substring(4)).toList()
          : all.where((n) => n.regionKey == _filter).toList(),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(26, 12, 26, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('本机', style: NwText.eyebrow),
              const SizedBox(height: 7),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text('节点', style: NwText.title),
                  const Spacer(),
                  TextLink(label: '订阅', onTap: () => showSubscriptionsSheet(context, state)),
                  const SizedBox(width: 14),
                  TextLink(label: '添加', onTap: () => showAddNodesSheet(context, state)),
                ],
              ),
              const SizedBox(height: 7),
              Text(
                all.isEmpty
                    ? '支持分享链接 / 订阅地址 / Clash 配置'
                    : '共 ${all.length} 条，正在用 ${state.currentNode?.name ?? '未选'}',
                style: NwText.meta,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (state.probeStatus != null) ...[
                const SizedBox(height: 5),
                Text(
                  state.probeStatus!,
                  style: NwText.meta.copyWith(color: NwColors.faint),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              const SizedBox(height: 12),
            ],
          ),
        ),
        SizedBox(
          height: 24,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 26),
            itemCount: filters.length,
            separatorBuilder: (_, _) => const SizedBox(width: 16),
            itemBuilder: (context, i) {
              final f = filters[i];
              final active = _filter == f.key;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _filter = f.key),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      f.label,
                      style: TextStyle(
                        fontSize: 11.5,
                        letterSpacing: 0.8,
                        color: active ? NwColors.accent : NwColors.label,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      height: 1,
                      width: active ? 18 : 0,
                      color: NwColors.accent,
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        if (anyMissing || all.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(26, 6, 26, 0),
            child: Row(
              children: [
                TextLink(
                  label: _sortByDelay ? '按延迟排序' : '按最近使用排序',
                  onTap: () => setState(() => _sortByDelay = !_sortByDelay),
                ),
                const Spacer(),
                if (curationToggleable)
                  TextLink(
                    label: _curated ? '只看最快的，点开看全部' : '正在看全部，点这回到最快的',
                    onTap: () => setState(() => _curated = !_curated),
                  )
                else if (anyMissing)
                  TextLink(
                    label: _hideMissing ? '隐藏了失效节点，点开看全部' : '失效节点已混在列表里，点这隐藏',
                    onTap: () => setState(() => _hideMissing = !_hideMissing),
                  ),
              ],
            ),
          ),
        Expanded(
          child: visible.isEmpty
              ? _Empty(
                  filter: _filter,
                  state: state,
                  allHidden: _hideMissing && pool.isNotEmpty,
                )
              : ListView.builder(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(26, 8, 26, 24),
                  itemCount: visible.length + 2,
                  itemBuilder: (context, i) {
                    if (i == visible.length) {
                      return _AddRow(
                        onTap: () => showAddNodesSheet(context, state),
                      );
                    }
                    if (i == visible.length + 1) {
                      return _FindRow(
                        onTap: () => showFreeNodesSheet(context, state),
                      );
                    }
                    final node = visible[i];
                    return NodeRow(
                      node: node,
                      isCurrent: node.id == state.data.currentNodeId,
                      onTap: () => _onTap(node),
                      onLongPress: () => _onHold(node),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _onTap(NodeEntry node) async {
    final state = widget.state;
    final wasConnected = state.connected;
    final sameNode = node.id == state.data.currentNodeId;
    final switched = await state.selectNode(node.id);
    if (!wasConnected) {
      await state.connect();
      return;
    }
    if (sameNode || switched) return;
    // 连接中点别的节点：selectNode 已走引擎内秒切（select 组，评估 10 C-5）；
    // 秒切失败（返回 false）才退回断开重连的老路。
    await state.disconnect();
    await state.connect();
  }

  Future<void> _onHold(NodeEntry node) async {
    final state = widget.state;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: NwColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 6),
              child: Row(
                children: [
                  Expanded(child: Text(node.name, style: NwText.nodeName)),
                  Text(node.regionLabel, style: NwText.nodeSub),
                ],
              ),
            ),
            _SheetAction(
              label: '看详情 / 重新实测',
              onTap: () {
                Navigator.of(sheetContext).pop();
                showNodeDetailSheet(context, state, node);
              },
            ),
            _SheetAction(
              label: node.favorite ? '取消收藏' : '收藏',
              onTap: () {
                state.toggleFavorite(node.id);
                Navigator.of(sheetContext).pop();
              },
            ),
            _SheetAction(
              label: '删除这条节点',
              danger: true,
              onTap: () {
                state.removeNode(node.id);
                Navigator.of(sheetContext).pop();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _Filter {
  const _Filter(this.key, this.label, this.count);
  final String key;
  final String label;
  final int count;
}

class _SheetAction extends StatelessWidget {
  const _SheetAction({required this.label, required this.onTap, this.danger = false});

  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: NwColors.hairlineSoft)),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            letterSpacing: 0.6,
            color: danger ? NwColors.danger : NwColors.inkBody,
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.filter, required this.state, this.allHidden = false});

  final String filter;
  final AppState state;

  /// 不是真的没有节点，是这批全被判失效、默认收起来了。
  final bool allHidden;

  @override
  Widget build(BuildContext context) {
    final isAll = filter == 'all';
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 24, 26, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            allHidden
                ? '这一批现在都连不上'
                : (isAll ? '还没有节点' : '这一类还没有节点'),
            style: NwText.title.copyWith(fontSize: 20, letterSpacing: 1.0),
          ),
          const SizedBox(height: 10),
          Text(
            allHidden
                ? '测不通的先收起来了（没有删）。点上面那句「点开看全部」就能看到它们，进去还能单条重测。'
                : isAll
                ? '把机场或节点分享出来的那串链接粘进来，一条一条加，加完点「连接」就能走。'
                : '把筛选切回「全部」，或者再加一条属于这一类的节点。',
            style: NwText.quiet,
          ),
          if (isAll && !allHidden) ...[
            const SizedBox(height: 16),
            SizedBox(
              width: 140,
              height: 40,
              child: OutlinedButton(
                onPressed: () => showAddNodesSheet(context, state),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: NwColors.accentLight),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
                  foregroundColor: NwColors.accent,
                ),
                child: const Text('添加节点', style: TextStyle(fontSize: 12.5, letterSpacing: 2)),
              ),
            ),
            const SizedBox(height: 10),
            TextLink(
              label: '或者找几个公开免费节点',
              onTap: () => showFreeNodesSheet(context, state),
            ),
          ],
        ],
      ),
    );
  }
}

/// 添加节点的面板：粘一条或一次贴多条。
Future<void> showAddNodesSheet(BuildContext context, AppState state) async {
  final controller = TextEditingController();
  String? error;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: NwColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
    ),
    builder: (sheetContext) {
      return StatefulBuilder(
        builder: (context, setSheetState) {
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom,
            ),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('添加节点', style: TextStyle(fontSize: 15, letterSpacing: 1, color: NwColors.ink)),
                    const SizedBox(height: 6),
                    Text('一条链接一行，可以一次贴多条。链接只存在这台设备上。', style: NwText.quiet),
                    const SizedBox(height: 14),
                    TextField(
                      controller: controller,
                      maxLines: 4,
                      minLines: 3,
                      style: const TextStyle(fontSize: 12, height: 1.5, color: NwColors.inkBody),
                      decoration: const InputDecoration(
                        hintText: 'vless://... 或 trojan://...',
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        TextLink(
                          label: '从剪贴板读取',
                          onTap: () async {
                            final data = await Clipboard.getData(Clipboard.kTextPlain);
                            final text = data?.text ?? '';
                            if (text.isEmpty) return;
                            controller.text = text;
                          },
                        ),
                        const Spacer(),
                        if (error != null)
                          Flexible(
                            child: Text(
                              error!,
                              textAlign: TextAlign.right,
                              style: const TextStyle(fontSize: 11, color: NwColors.danger),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 42,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: NwColors.accent,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
                        ),
                        onPressed: () {
                          final added = state.addNodes(controller.text);
                          if (added == 0) {
                            setSheetState(() => error = '没认出链接，检查一下是不是完整复制');
                            return;
                          }
                          Navigator.of(sheetContext).pop();
                          state.notice = '加进来 $added 条节点';
                        },
                        child: const Text(
                          '加入',
                          style: TextStyle(fontSize: 13, letterSpacing: 3, color: Color(0xFFF8F5EC)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
  controller.dispose();
}

/// 列表末尾的第二行入口：不想自己找节点的人，直接从公开来源抓一批。
class _FindRow extends StatelessWidget {
  const _FindRow({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 46,
        alignment: Alignment.centerLeft,
        child: const Row(
          children: [
            Text('↓', style: TextStyle(fontSize: 13, color: NwColors.accentMid)),
            SizedBox(width: 8),
            Text(
              '一键找公开免费节点',
              style: TextStyle(fontSize: 12.5, letterSpacing: 0.8, color: NwColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// 列表末尾的一行入口：列表短的时候别留一大片空白，也省得回标题栏点「添加」。
class _AddRow extends StatelessWidget {
  const _AddRow({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 52,
        margin: const EdgeInsets.only(top: 4),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: NwColors.hairlineSoft)),
        ),
        alignment: Alignment.centerLeft,
        child: const Row(
          children: [
            Text('＋', style: TextStyle(fontSize: 14, color: NwColors.accentMid)),
            SizedBox(width: 8),
            Text(
              '贴一条新链接',
              style: TextStyle(fontSize: 12.5, letterSpacing: 0.8, color: NwColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}
