import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../theme/nw_theme.dart';
import 'widgets/nw_widgets.dart';

class RecordsPage extends StatelessWidget {
  const RecordsPage({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final sessions = state.data.sessions;
    final totalBytes = sessions.fold<int>(0, (sum, s) => sum + s.bytes);
    final groups = <String, List<SessionRecord>>{};
    for (final s in sessions) {
      groups.putIfAbsent(NwData.dayKey(s.startedAt), () => []).add(s);
    }
    final days = groups.keys.toList()..sort((a, b) => b.compareTo(a));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(26, 12, 26, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('流水', style: NwText.eyebrow),
              const SizedBox(height: 7),
              Text('连接记录', style: NwText.title),
              const SizedBox(height: 7),
              Text(
                sessions.isEmpty
                    ? '还没有连过'
                    : '共 ${sessions.length} 次 · 累计 ${formatBytes(totalBytes)}',
                style: NwText.meta,
              ),
            ],
          ),
        ),
        Expanded(
          child: sessions.isEmpty
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(26, 26, 26, 0),
                  child: Text(
                    '每次连接和断开都会记一行，只存在这台设备上，不会上传。',
                    style: NwText.quiet,
                  ),
                )
              : ListView.builder(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(26, 6, 26, 26),
                  itemCount: days.length,
                  itemBuilder: (context, i) {
                    final day = days[i];
                    final items = groups[day]!;
                    final dayBytes = items.fold<int>(0, (s, e) => s + e.bytes);
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SectionHead(
                          label: _dayLabel(day),
                          trailing: Text(formatBytes(dayBytes), style: NwText.nodeSub),
                          top: i == 0 ? 10 : 20,
                        ),
                        for (final s in items) _RecordRow(record: s),
                      ],
                    );
                  },
                ),
        ),
        if (sessions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(26, 2, 26, 14),
            child: Text(
              '只记在这台设备上，不上传。',
              style: NwText.meta.copyWith(color: NwColors.faint),
            ),
          ),
      ],
    );
  }

  String _dayLabel(String key) {
    final today = NwData.dayKey(DateTime.now());
    final yesterday = NwData.dayKey(DateTime.now().subtract(const Duration(days: 1)));
    if (key == today) return '今天';
    if (key == yesterday) return '昨天';
    final parts = key.split('-');
    if (parts.length == 3) return '${parts[1]} 月 ${parts[2]} 日';
    return key;
  }
}

class _RecordRow extends StatelessWidget {
  const _RecordRow({required this.record});

  final SessionRecord record;

  @override
  Widget build(BuildContext context) {
    final start = record.startedAt;
    final time = '${start.hour.toString().padLeft(2, '0')}:${start.minute.toString().padLeft(2, '0')}';
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: NwColors.hairlineSoft)),
      ),
      child: Row(
        children: [
          Container(
            width: 2,
            height: 26,
            decoration: BoxDecoration(
              color: regionColor(record.regionKey),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  record.nodeName,
                  style: NwText.nodeName.copyWith(fontSize: 13.5),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  '$time 起 · ${formatShortDuration(record.duration)}'
                  '${record.clean ? '' : ' · 意外断开'}',
                  style: NwText.nodeSub.copyWith(
                    color: record.clean ? NwColors.label : NwColors.danger,
                  ),
                ),
              ],
            ),
          ),
          Text(formatBytes(record.bytes), style: NwText.delay),
        ],
      ),
    );
  }
}
