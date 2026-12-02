import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../theme/nw_theme.dart';

/// 定稿里的圆环：一圈刻度、一圈进度弧、中间是已连时长。
/// 不用图片、不用渐变，画出来的弧在任何屏上都干净。
class ConnectionRing extends StatelessWidget {
  const ConnectionRing({
    super.key,
    required this.connected,
    required this.duration,
    this.size = 160,
  });

  final bool connected;
  final Duration duration;
  final double size;

  String get _number {
    if (!connected) return '00:00';
    if (duration.inHours > 0) {
      final h = duration.inHours;
      final m = (duration.inMinutes % 60).toString().padLeft(2, '0');
      return '$h:$m';
    }
    final m = duration.inMinutes.toString().padLeft(2, '0');
    final s = (duration.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final progress = connected
        ? ((duration.inSeconds % 3600) / 3600).clamp(0.0, 1.0)
        : 1.0;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size(size, size),
            painter: _RingPainter(progress: progress, connected: connected),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _number,
                style: NwText.ringNumber.copyWith(
                  color: connected ? NwColors.accent : NwColors.faint,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                connected ? '已连时长' : '未连接',
                style: NwText.ringLabel,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.progress, required this.connected});

  final double progress;
  final bool connected;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final scale = size.width / 160;

    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = const Color(0xFFE3DBC9);
    canvas.drawCircle(center, 72 * scale, track);

    // 60 根刻度，5 的倍数稍长，像手表的分钟圈
    final tick = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFFD5CBB7);
    for (var i = 0; i < 60; i++) {
      final angle = (i / 60) * math.pi * 2 - math.pi / 2;
      final long = i % 5 == 0;
      final r1 = (long ? 60.0 : 63.0) * scale;
      final r2 = 66.0 * scale;
      tick.strokeWidth = long ? 1.2 : 0.8;
      canvas.drawLine(
        center + Offset(math.cos(angle) * r1, math.sin(angle) * r1),
        center + Offset(math.cos(angle) * r2, math.sin(angle) * r2),
        tick,
      );
    }

    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2 * scale
      ..strokeCap = StrokeCap.round
      ..color = connected ? NwColors.accent : const Color(0xFFD3C9B6);
    final rect = Rect.fromCircle(center: center, radius: 77 * scale);
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * progress, false, arc);
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.progress != progress || old.connected != connected;
}
