import 'package:material_ui/material_ui.dart';

/// 设计定稿的配色与字体。所有界面只从这两个对象取值，避免散落的硬编码。
class NwColors {
  const NwColors._();

  // 纸面
  static const page = Color(0xFFDDD8CD);
  static const surface = Color(0xFFF7F3EA);
  static const surfaceTop = Color(0xFFFDFAF4);

  // 墨色：标题最深，正文次之，注释最浅
  static const ink = Color(0xFF221D18);
  static const inkBody = Color(0xFF332C25);
  static const inkQuiet = Color(0xFF7A7062);

  // 辅助文字
  static const muted = Color(0xFF8D8172);
  static const faint = Color(0xFFA19584);
  static const label = Color(0xFFB0A390);

  // 线与底
  static const hairline = Color(0xFFE2DACB);
  static const hairlineSoft = Color(0xFFECE5D7);

  // 主色
  static const accent = Color(0xFF2F6B58);
  static const accentDeep = Color(0xFF265647);
  static const accentLight = Color(0xFFC3D3CB);
  static const accentWash = Color(0xFFD2D9C8);
  static const accentMid = Color(0xFF9DB29C);

  // 状态
  static const danger = Color(0xFFB4553F);
  static const idle = Color(0xFFC3B9A8);
}

/// 衬线只用于品牌、标题、数字；正文一律系统黑体，读起来才不像海报。
class NwFonts {
  const NwFonts._();

  static const serif = 'NwSerif';
}

class NwText {
  const NwText._();

  static const brand = TextStyle(
    fontFamily: NwFonts.serif,
    fontSize: 15,
    height: 1.1,
    letterSpacing: 4.6,
    fontWeight: FontWeight.w600,
    color: NwColors.ink,
  );

  static const eyebrow = TextStyle(
    fontSize: 10,
    height: 1.2,
    letterSpacing: 3.0,
    color: NwColors.label,
  );

  static const title = TextStyle(
    fontFamily: NwFonts.serif,
    fontSize: 30,
    height: 1.25,
    letterSpacing: 1.6,
    fontWeight: FontWeight.w600,
    color: NwColors.ink,
  );

  static const titleOff = TextStyle(
    fontFamily: NwFonts.serif,
    fontSize: 30,
    height: 1.25,
    letterSpacing: 1.6,
    fontWeight: FontWeight.w600,
    color: NwColors.faint,
  );

  static const meta = TextStyle(
    fontSize: 12,
    height: 1.5,
    letterSpacing: 0.6,
    color: NwColors.muted,
  );

  static const metricKey = TextStyle(
    fontSize: 9.5,
    height: 1.2,
    letterSpacing: 1.9,
    color: NwColors.label,
  );

  static const metricValue = TextStyle(
    fontFamily: NwFonts.serif,
    fontSize: 15,
    height: 1.3,
    letterSpacing: 0.2,
    color: NwColors.inkBody,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const metricValueTight = TextStyle(
    fontFamily: NwFonts.serif,
    fontSize: 12,
    height: 1.3,
    letterSpacing: -0.1,
    color: NwColors.inkBody,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const quiet = TextStyle(
    fontSize: 10.5,
    height: 1.85,
    letterSpacing: 0.3,
    color: NwColors.faint,
  );

  static const sectionLabel = TextStyle(
    fontSize: 10,
    height: 1.2,
    letterSpacing: 2.8,
    color: NwColors.label,
  );

  static const link = TextStyle(
    fontSize: 11,
    height: 1.4,
    color: NwColors.accent,
    letterSpacing: 0.3,
  );

  static const nodeName = TextStyle(
    fontFamily: NwFonts.serif,
    fontSize: 14.5,
    height: 1.35,
    letterSpacing: 0.6,
    fontWeight: FontWeight.w600,
    color: NwColors.ink,
  );

  static const nodeSub = TextStyle(
    fontSize: 10.5,
    height: 1.45,
    letterSpacing: 0.4,
    color: NwColors.label,
  );

  static const delay = TextStyle(
    fontSize: 12.5,
    height: 1.3,
    letterSpacing: 0.2,
    color: NwColors.inkQuiet,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const ringNumber = TextStyle(
    fontFamily: NwFonts.serif,
    fontSize: 30,
    height: 1.1,
    letterSpacing: 0.6,
    color: NwColors.accent,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const ringLabel = TextStyle(
    fontSize: 10,
    height: 1.2,
    letterSpacing: 2.4,
    color: NwColors.faint,
  );

  static const button = TextStyle(
    fontFamily: NwFonts.serif,
    fontSize: 13,
    height: 1.2,
    letterSpacing: 3.1,
    fontWeight: FontWeight.w600,
    color: Color(0xFFF8F5EC),
  );

  static const navLabel = TextStyle(
    fontSize: 10.5,
    height: 1.2,
    letterSpacing: 1.9,
    color: NwColors.label,
  );
}

ThemeData buildNwTheme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    scaffoldBackgroundColor: NwColors.surface,
    colorScheme: ColorScheme.fromSeed(
      seedColor: NwColors.accent,
      surface: NwColors.surface,
      brightness: Brightness.light,
    ),
    splashFactory: NoSplash.splashFactory,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: NwColors.inkBody,
      displayColor: NwColors.ink,
    ),
    dividerColor: NwColors.hairline,
    inputDecorationTheme: const InputDecorationTheme(
      isDense: true,
      filled: false,
      border: UnderlineInputBorder(
        borderSide: BorderSide(color: NwColors.hairline),
      ),
      enabledBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: NwColors.hairline),
      ),
      focusedBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: NwColors.accent),
      ),
      hintStyle: TextStyle(fontSize: 12, color: NwColors.label),
      labelStyle: TextStyle(fontSize: 12, color: NwColors.muted),
    ),
  );
}

/// 纸面背景：顶部一层很淡的光，加一层几乎看不见的颗粒。
/// 颗粒用绘制而不是图片，省掉资源，也不会在高分屏上糊。
class PaperBackground extends StatelessWidget {
  const PaperBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -0.95),
          radius: 1.05,
          colors: [NwColors.surfaceTop, NwColors.surface, Color(0xFFF1ECE1)],
          stops: [0.0, 0.55, 1.0],
        ),
      ),
      child: CustomPaint(painter: _GrainPainter(), child: child),
    );
  }
}

class _GrainPainter extends CustomPainter {
  static const _seed = 20261118;

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = _Rand(_seed);
    final paint = Paint()..strokeWidth = 1;
    final count = (size.width * size.height / 260).round().clamp(0, 2200);
    for (var i = 0; i < count; i++) {
      final dx = rnd.next() * size.width;
      final dy = rnd.next() * size.height;
      final a = 0.012 + rnd.next() * 0.028;
      paint.color = const Color(0xFF5A4A36).withValues(alpha: a);
      canvas.drawCircle(Offset(dx, dy), 0.7, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _Rand {
  _Rand(this._state);
  int _state;

  double next() {
    _state = (_state * 1103515245 + 12345) & 0x7FFFFFFF;
    return _state / 0x7FFFFFFF;
  }
}
