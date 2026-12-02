import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/nw_theme.dart';
import 'widgets/connection_ring.dart';
import 'widgets/nw_widgets.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.state, required this.onOpenNodes});

  final AppState state;
  final VoidCallback onOpenNodes;

  @override
  Widget build(BuildContext context) {
    final node = state.currentNode;
    final connected = state.connected;
    final recent = state.nodesByRecency.take(3).toList();

    // 没连着的时候这些指标没有意义（上次留下的数字会让人以为现在还通），一律显示「—」。
    final live = state.connected;
    final metrics = [
      MetricItem(
        label: '延迟',
        value: live ? (state.delayMs?.toString() ?? '—') : '—',
        unit: live && state.delayMs != null ? '毫秒' : null,
        good: live && (state.delayMs ?? 999) < 120,
      ),
      MetricItem(label: '今日', value: formatBytes(state.data.todayBytes())),
      MetricItem(
        label: '出口',
        value: live && state.exit.ip.isNotEmpty ? state.exit.ip : '—',
        tight: true,
      ),
      MetricItem(
        label: '运营商',
        value: live && state.exit.isp.isNotEmpty
            ? _shortOrg(state.exit.isp)
            : '—',
        tight: true,
      ),
      MetricItem(label: '协议', value: node?.protocol ?? '—', tight: true),
      MetricItem(label: '本次', value: formatBytes(state.sessionBytes)),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Head(connected: connected, busy: state.busy),
        Expanded(
          child: ShaderMask(
            shaderCallback: (rect) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.black, Colors.black, Colors.transparent],
              stops: [0.0, 0.94, 1.0],
            ).createShader(rect),
            blendMode: BlendMode.dstIn,
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(26, 12, 26, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(node == null ? '还没有节点' : '当前节点', style: NwText.eyebrow),
                  const SizedBox(height: 7),
                  Builder(builder: (_) {
                    final name = node?.name ?? '先加一条链接';
                    // 免费节点的名字常常是一长串域名，按原字号会顶满整行，长名字收小一点。
                    final long = name.runes.length > 14;
                    final base = node == null ? NwText.titleOff : NwText.title;
                    return Text(
                      name,
                      style: base.copyWith(
                        fontSize: long ? 21 : 30,
                        letterSpacing: long ? 0.4 : 1.6,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    );
                  }),
                  const SizedBox(height: 7),
                  Text(
                    node == null
                        ? '在「节点」里贴一条分享链接，就可以开始'
                        : _metaLine(state, node),
                    style: NwText.meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 10),
                  Center(
                    child: ConnectionRing(connected: connected, duration: state.connectedFor),
                  ),
                  MetricBand(metrics: metrics),
                  _ConnectButton(
                    connected: connected,
                    busy: state.busy,
                    empty: node == null,
                    onTap: () async {
                      if (state.busy) return;
                      if (node == null) {
                        state.notice = '先在「节点」里加一条链接';
                        onOpenNodes();
                        return;
                      }
                      await state.toggle();
                    },
                  ),
                  const SizedBox(height: 15),
                  UsageChart(hourly: state.hourlyBytes, total: state.data.todayBytes()),
                  if (recent.isNotEmpty) ...[
                    SectionHead(
                      label: '接着用',
                      trailing: TextLink(label: '全部', onTap: onOpenNodes),
                    ),
                    for (var i = 0; i < recent.length && i < 3; i++)
                      NodeRow(
                        node: recent[i],
                        isCurrent: recent[i].id == state.data.currentNodeId,
                        onTap: () {
                          state.selectNode(recent[i].id);
                          if (!state.connected) {
                            state.connect();
                          }
                        },
                      ),
                  ] else ...[
                    SectionHead(label: '接着用'),
                    Padding(
                      padding: const EdgeInsets.only(top: 10, bottom: 6),
                      child: Text(
                        '贴一条分享链接，就是一条可用节点。',
                        style: NwText.quiet,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// 运营商全名往往带「Limited / LLC」这类后缀，指标格放不下，去掉后缀再交给省略号。
  String _shortOrg(String raw) {
    var text = raw.trim();
    final tail = RegExp(
      r'\s+(Limited|Ltd\.?|LLC|L\.L\.C\.|Inc\.?|Corp\.?|Corporation|Co\.?|GmbH|Pte\.?|S\.A\.)$',
      caseSensitive: false,
    );
    for (var i = 0; i < 2; i++) {
      text = text.replaceFirst(tail, '');
    }
    return text;
  }

  String _metaLine(AppState state, NodeEntry node) {
    final bits = <String>[node.regionLabel, node.protocol];
    // 出口的城市信息已经在下面「出口」一行里了，副标题重复一遍只会显得啰嗦。
    if (state.connected && state.exit.city.isNotEmpty &&
        !node.name.contains(state.exit.city)) {
      bits.add(state.exit.city);
    }
    if (state.connected && state.delayMs != null) bits.add('${state.delayMs} 毫秒');
    return bits.join(' · ');
  }
}

class _Head extends StatelessWidget {
  const _Head({required this.connected, required this.busy});

  final bool connected;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final text = busy && !connected
        ? '正在连接'
        : connected
        ? '已连接'
        : '未连接';
    final dotColor = connected ? NwColors.accent : NwColors.idle;
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 4, 26, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          const Text('YDCWAY', style: NwText.brand),
          const Spacer(),
          Container(
            width: 5,
            height: 5,
            margin: const EdgeInsets.only(right: 6, bottom: 1),
            decoration: BoxDecoration(
              color: dotColor,
              shape: BoxShape.circle,
              boxShadow: connected
                  ? [BoxShadow(color: NwColors.accent.withValues(alpha: 0.13), spreadRadius: 3)]
                  : null,
            ),
          ),
          Text(
            text,
            style: TextStyle(
              fontSize: 11,
              letterSpacing: 1.1,
              color: connected ? const Color(0xFF4E6B5C) : const Color(0xFF9C9182),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConnectButton extends StatelessWidget {
  const _ConnectButton({
    required this.connected,
    required this.busy,
    required this.empty,
    required this.onTap,
  });

  final bool connected;
  final bool busy;
  final bool empty;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // 一个节点都没有的时候，这颗按钮不该写着"连接"——它现在的作用是带人去找节点。
    final label = empty
        ? '去添加节点'
        : busy
        ? (connected ? '正在断开' : '正在连接')
        : (connected ? '断开连接' : '连接');
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: connected ? Colors.transparent : NwColors.accent,
            borderRadius: BorderRadius.circular(3),
            border: connected ? Border.all(color: NwColors.accentLight) : null,
            boxShadow: connected
                ? null
                : const [BoxShadow(color: NwColors.accentDeep, offset: Offset(0, 3), blurRadius: 0)],
          ),
          child: Text(
            label,
            style: NwText.button.copyWith(
              color: connected ? const Color(0xFF556B5E) : const Color(0xFFF8F5EC),
            ),
          ),
        ),
      ),
    );
  }
}
