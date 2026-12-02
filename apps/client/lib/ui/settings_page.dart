import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../engine/build_info.dart';
import '../engine/vpn_bridge.dart';
import '../state/app_state.dart';
import '../theme/nw_theme.dart';
import 'nodes_page.dart';
import 'subscriptions_sheet.dart';
import 'widgets/nw_widgets.dart';

/// 公开源码地址（GPL-3.0 要求分发时指明获取源码的位置）。
const String kSourceUrl = 'https://github.com/j0z0l0/ydcway';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.state});

  final AppState state;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _diagnostics = false;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final nodeCount = state.data.nodes.length;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(26, 12, 26, 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('这里', style: NwText.eyebrow),
          const SizedBox(height: 7),
          Text('设置', style: NwText.title),
          const SizedBox(height: 7),
          Text('数据只存在这台设备上', style: NwText.meta),

          const SectionHead(label: '节点'),
          _Row(
            label: '已存节点',
            value: '$nodeCount 条',
          ),
          _Row(
            label: '添加节点',
            value: '粘贴链接',
            onTap: () => showAddNodesSheet(context, state),
          ),
          _Row(
            label: '订阅管理',
            value: '${state.data.subscriptions.length} 个来源',
            onTap: () => showSubscriptionsSheet(context, state),
          ),

          const SectionHead(label: '连接'),
          _Row(label: '连接引擎', value: engineDisplayName(state.status.engineVersion)),
          _Row(
            label: '当前状态',
            value: state.connected
                ? '已连接 ${formatShortDuration(state.connectedFor)}'
                : '未连接',
            valueColor: state.connected ? NwColors.accent : null,
          ),
          _Row(
            label: '本次流量',
            value: formatBytes(state.sessionBytes),
          ),
          _Row(
            label: '国内网站直连',
            value: state.smartSplit ? '开 · 只让国外走节点' : '关 · 全部走节点',
            valueColor: state.smartSplit ? NwColors.accent : null,
            onTap: () => state.setSmartSplit(!state.smartSplit),
          ),

          const SectionHead(label: '数据'),
          _Row(
            label: '清空连接记录',
            value: '${state.data.sessions.length} 条',
            onTap: () => _confirm(
              title: '清空连接记录',
              body: '记录会全部删掉，节点不受影响。',
              action: state.clearSessions,
            ),
          ),
          _Row(
            label: '清空全部本地数据',
            value: '节点也会删',
            danger: true,
            onTap: () => _confirm(
              title: '清空全部本地数据',
              body: '节点、记录、用量都会删掉，删了找不回来。',
              action: state.clearEverything,
            ),
          ),

          const SectionHead(label: '关于'),
          _Row(label: '版本', value: nwVersionLabel),
          _Row(label: '许可与来源', value: '查看', onTap: () => _openLicense(context)),

          const SectionHead(label: '诊断'),
          _Row(
            label: '展开细节',
            value: _diagnostics ? '收起' : '展开',
            onTap: () => setState(() => _diagnostics = !_diagnostics),
          ),
          if (_diagnostics) _Diagnostics(state: state),

          const SizedBox(height: 18),
          Text(
            'ydcway 只是一个本地工具：节点是你自己加的，记录留在这台设备上，'
            '没有任何账号、也没有云端同步。',
            style: NwText.quiet,
          ),
        ],
      ),
    );
  }

  Future<void> _confirm({
    required String title,
    required String body,
    required VoidCallback action,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NwColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        title: Text(title, style: const TextStyle(fontSize: 15, letterSpacing: 0.6, color: NwColors.ink)),
        content: Text(body, style: NwText.quiet.copyWith(fontSize: 12)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('算了', style: TextStyle(color: NwColors.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确定', style: TextStyle(color: NwColors.danger)),
          ),
        ],
      ),
    );
    if (ok == true) action();
  }

  void _openLicense(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const LicensePage()),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.label,
    required this.value,
    this.onTap,
    this.danger = false,
    this.valueColor,
  });

  final String label;
  final String value;
  final VoidCallback? onTap;
  final bool danger;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Color(0xFFEBE4D6))),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  letterSpacing: 0.4,
                  color: danger ? NwColors.danger : NwColors.inkBody,
                ),
              ),
            ),
            Text(
              value,
              style: TextStyle(
                fontSize: 12,
                color: valueColor ?? NwColors.muted,
                letterSpacing: 0.3,
              ),
            ),
            if (onTap != null)
              const Padding(
                padding: EdgeInsets.only(left: 6),
                child: Text('›', style: TextStyle(fontSize: 14, color: NwColors.label)),
              ),
          ],
        ),
      ),
    );
  }
}

class _Diagnostics extends StatelessWidget {
  const _Diagnostics({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final s = state.status;
    final rows = <(String, String)>[
      ('状态', s.state),
      ('引擎', s.engineState),
      ('TUN', s.fd == null ? '无' : 'fd ${s.fd}'),
      ('建立次数', '${s.establishCount}'),
      ('连接时长', '${s.connectedSeconds} 秒'),
      ('错误', (s.engineError ?? s.error ?? '无')),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 62,
                    child: Text(row.$1, style: NwText.metricKey.copyWith(letterSpacing: 1.2)),
                  ),
                  Expanded(
                    child: Text(
                      row.$2,
                      style: const TextStyle(fontSize: 11.5, height: 1.5, color: NwColors.muted),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class LicensePage extends StatelessWidget {
  const LicensePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: NwColors.surface,
      appBar: AppBar(
        backgroundColor: NwColors.surface,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, size: 16, color: NwColors.inkBody),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          '许可与来源',
          style: TextStyle(fontSize: 14, letterSpacing: 2, color: NwColors.ink),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(26, 8, 26, 30),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('开源许可', style: NwText.sectionLabel),
            const SizedBox(height: 8),
            Text(
              '本应用是开源软件，按 GNU 通用公共许可证第 3 版（GPL-3.0）发布。'
              '你可以自由使用、查看、修改和再分发它；再分发时须同样以 GPL-3.0 提供源码。',
              style: NwText.quiet.copyWith(fontSize: 12),
            ),
            const SizedBox(height: 8),
            Text(
              '源码：$kSourceUrl',
              style: NwText.quiet.copyWith(fontSize: 12),
            ),
            const SizedBox(height: 10),
            _LicenseRow(
              label: 'GPL-3.0 全文',
              asset: 'licenses/GPL-3.0.txt',
            ),
            _LicenseRow(
              label: '第三方组件声明',
              asset: 'licenses/THIRD_PARTY_NOTICES.md',
            ),
            _LicenseRow(
              label: '字体许可（SIL OFL 1.1）',
              asset: 'licenses/OFL-NotoSerifSC.txt',
            ),
            const SizedBox(height: 18),
            Text('连接引擎', style: NwText.sectionLabel),
            const SizedBox(height: 8),
            Text(
              '连接由 mihomo 内核完成，版本固定在 1.19.34。它按 GPL-3.0 发布，'
              '本项目没有修改它的行为，只按原样打包进安装包。'
              '本项目是独立项目，与 mihomo 的维护方 MetaCubeX 无隶属或背书关系。',
              style: NwText.quiet.copyWith(fontSize: 12),
            ),
            const SizedBox(height: 18),
            Text('节点来源', style: NwText.sectionLabel),
            const SizedBox(height: 8),
            Text(
              '资源中心里的免费节点来自互联网公开列表，未经本项目审核，'
              '不保证可用、速度或安全，请自行判断后再连接。'
              '获取这些列表时会访问第三方站点，对方可能看到你的网络地址。',
              style: NwText.quiet.copyWith(fontSize: 12),
            ),
            const SizedBox(height: 18),
            Text('你的数据', style: NwText.sectionLabel),
            const SizedBox(height: 8),
            Text(
              '节点链接、连接记录、用量统计都写在本机的一个文件里，没有上传，也没有账号能同步。'
              '在设置里可以随时清空。',
              style: NwText.quiet.copyWith(fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

/// 开源说明页里指向许可证原文的一行，点开看全文。
class _LicenseRow extends StatelessWidget {
  const _LicenseRow({required this.label, required this.asset});

  final String label;
  final String asset;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => LicenseTextPage(title: label, asset: asset)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(label, style: NwText.quiet.copyWith(fontSize: 12)),
            ),
            const Icon(Icons.chevron_right, size: 16, color: NwColors.faint),
          ],
        ),
      ),
    );
  }
}

/// 许可证原文页：直接从打包进应用的文本文件读。
class LicenseTextPage extends StatelessWidget {
  const LicenseTextPage({super.key, required this.title, required this.asset});

  final String title;
  final String asset;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: NwColors.surface,
      appBar: AppBar(
        backgroundColor: NwColors.surface,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, size: 16, color: NwColors.inkBody),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          title,
          style: const TextStyle(fontSize: 14, letterSpacing: 2, color: NwColors.ink),
        ),
      ),
      body: FutureBuilder<String>(
        future: DefaultAssetBundle.of(context).loadString(asset),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Text('读不到许可文本', style: NwText.quiet),
            );
          }
          final text = snapshot.data;
          if (text == null) {
            return const Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)));
          }
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
            child: SelectableText(
              text,
              style: NwText.quiet.copyWith(fontSize: 11, height: 1.6),
            ),
          );
        },
      ),
    );
  }
}
