import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../../theme/nw_theme.dart';

Color regionColor(String key) {
  const table = {
    'jp': Color(0xFF9C7A52),
    'sg': Color(0xFF2F6B58),
    'us': Color(0xFF3F5385),
    'hk': Color(0xFF7A6A55),
    'tw': Color(0xFF7B5A8C),
    'kr': Color(0xFF4E7180),
    'de': Color(0xFF6B6250),
    'gb': Color(0xFF5D6B7A),
  };
  return table[key] ?? const Color(0xFFC9BFAD);
}

/// 一行小标题：左边稀疏字距的说明，右边可选动作。
class SectionHead extends StatelessWidget {
  const SectionHead({super.key, required this.label, this.trailing, this.top = 15});

  final String label;
  final Widget? trailing;
  final double top;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: top, bottom: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(label, style: NwText.sectionLabel),
          const Spacer(),
          ?trailing,
        ],
      ),
    );
  }
}

class TextLink extends StatelessWidget {
  const TextLink({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.only(bottom: 1),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: NwColors.accentLight)),
        ),
        child: Text(label, style: NwText.link),
      ),
    );
  }
}

/// 指标的六格：两行三列，靠细线分隔，不用卡片。
class MetricBand extends StatelessWidget {
  const MetricBand({super.key, required this.metrics});

  final List<MetricItem> metrics;

  @override
  Widget build(BuildContext context) {
    final first = metrics.take(3).toList();
    final second = metrics.skip(3).take(3).toList();
    return Container(
      margin: const EdgeInsets.only(top: 13),
      decoration: const BoxDecoration(
        border: Border(
          top: BorderSide(color: NwColors.hairline),
          bottom: BorderSide(color: NwColors.hairline),
        ),
      ),
      child: Column(
        children: [
          _Row(items: first, topBorder: false),
          _Row(items: second, topBorder: true),
        ],
      ),
    );
  }
}

class MetricItem {
  const MetricItem({
    required this.label,
    required this.value,
    this.unit,
    this.tight = false,
    this.good = false,
  });

  final String label;
  final String value;
  final String? unit;
  final bool tight;
  final bool good;
}

class _Row extends StatelessWidget {
  const _Row({required this.items, required this.topBorder});

  final List<MetricItem> items;
  final bool topBorder;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: topBorder
            ? const Border(top: BorderSide(color: NwColors.hairlineSoft))
            : null,
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < items.length; i++)
              Expanded(
                flex: i == 0 ? 100 : 78,
                child: Container(
                  padding: EdgeInsets.only(
                    left: i == 0 ? 0 : 12,
                    right: 6,
                    top: 8,
                    bottom: 9,
                  ),
                  decoration: BoxDecoration(
                    border: i == 0
                        ? null
                        : const Border(
                            left: BorderSide(color: NwColors.hairlineSoft),
                          ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.start,
                    children: [
                      Text(
                        items[i].label,
                        style: NwText.metricKey,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 5),
                      _Value(item: items[i]),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Value extends StatelessWidget {
  const _Value({required this.item});

  final MetricItem item;

  @override
  Widget build(BuildContext context) {
    final style = (item.tight ? NwText.metricValueTight : NwText.metricValue)
        .copyWith(color: item.good ? NwColors.accent : NwColors.inkBody);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Flexible(
          child: Text(
            item.value,
            style: style,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (item.unit != null)
          Padding(
            padding: const EdgeInsets.only(left: 2),
            child: Text(
              item.unit!,
              style: const TextStyle(fontSize: 10, color: NwColors.faint),
            ),
          ),
      ],
    );
  }
}

/// 今日用量：最近 12 小时，每小时一根。
class UsageChart extends StatelessWidget {
  const UsageChart({super.key, required this.hourly, required this.total});

  final List<int> hourly;
  final int total;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final values = <int>[];
    final labels = <String>[];
    for (var i = 11; i >= 0; i--) {
      final t = now.subtract(Duration(hours: i));
      values.add(hourly.length > t.hour ? hourly[t.hour] : 0);
      labels.add(t.hour.toString().padLeft(2, '0'));
    }
    final peak = values.fold<int>(0, math.max);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text('今日用量', style: NwText.sectionLabel),
            const Spacer(),
            Text(
              formatBytes(total),
              style: NwText.metricValueTight.copyWith(fontSize: 12.5, color: const Color(0xFF4A423A)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          height: 34,
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: NwColors.hairline)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < values.length; i++) ...[
                if (i > 0) const SizedBox(width: 5),
                Expanded(child: _Bar(value: values[i], peak: peak)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            for (var i = 0; i < labels.length; i++) ...[
              if (i > 0) const SizedBox(width: 5),
              Expanded(
                child: Text(
                  i % 4 == 0 ? labels[i] : '',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 9,
                    height: 1.2,
                    color: Color(0xFFB7AB98),
                    letterSpacing: 0.6,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ],
        ),
        if (total <= 0)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('连上以后，这里按小时长出柱子', style: NwText.quiet),
          ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.value, required this.peak});

  final int value;
  final int peak;

  @override
  Widget build(BuildContext context) {
    final ratio = peak <= 0 ? 0.0 : value / peak;
    // 没数据的日子不画"假柱子"：只用最浅的底色标出 24 个格子，说明这里还没量。
    final color = peak <= 0
        ? NwColors.hairlineSoft
        : ratio >= 0.66
        ? NwColors.accent
        : ratio >= 0.33
        ? NwColors.accentMid
        : NwColors.accentWash;
    return FractionallySizedBox(
      heightFactor: ratio <= 0 ? 0.06 : (0.12 + ratio * 0.88),
      alignment: Alignment.bottomCenter,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(1)),
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

/// 节点一行：左边一道矿物色细条，右边延迟。
class NodeRow extends StatelessWidget {
  const NodeRow({
    super.key,
    required this.node,
    required this.isCurrent,
    required this.onTap,
    this.onLongPress,
  });

  final NodeEntry node;
  final bool isCurrent;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final delay = node.effectiveDelayMs;
    final dead = node.missing || node.lastResult == 'dead';
    // 四态（评估 10 C-1）：失效 / 未测（排上队还没轮到＝待测）/ 延迟数字。
    final label = dead
        ? '失效'
        : delay != null
        ? '$delay 毫秒'
        : (node.pendingProbe || isCurrent)
        ? '待测'
        : '未测';
    final labelColor = dead
        ? NwColors.danger
        : delay == null
        ? NwColors.faint
        : isCurrent
        ? NwColors.accent
        : delay < 300
        ? NwColors.accent
        : delay < 1000
        ? NwColors.inkQuiet
        : NwColors.accentMid;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      splashColor: Colors.transparent,
      highlightColor: const Color(0x0A2F6B58),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Color(0xFFEBE4D6))),
        ),
        child: Row(
          children: [
            Container(
              width: 2,
              height: 30,
              decoration: BoxDecoration(
                color: regionColor(node.regionKey),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    node.name,
                    style: NwText.nodeName.copyWith(
                      color: isCurrent ? NwColors.accent : NwColors.ink,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${node.regionLabel} · ${node.protocol} · ${node.host}',
                    style: NwText.nodeSub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (isCurrent)
              Container(
                margin: const EdgeInsets.only(right: 8),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  border: Border.all(color: const Color(0xFFBCD0C6)),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: const Text(
                  '当前',
                  style: TextStyle(fontSize: 9.5, letterSpacing: 1, color: NwColors.accent),
                ),
              ),
            Text(
              label,
              style: NwText.delay.copyWith(color: labelColor),
            ),
          ],
        ),
      ),
    );
  }
}
