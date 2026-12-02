import '../data/models.dart';

/// 引擎里给这条节点起的名字。规则必须和引擎侧一致（主机里的冒号换成下划线），
/// 否则延迟数会记到别的节点头上（8155469 的教训）。
/// 单独放纯 Dart 文件，让桌面工具脚本不经 Flutter 也能复用同一份实现。
String probeName(NodeEntry node) =>
    'nw-${node.host.replaceAll(':', '_')}-${node.port}';
