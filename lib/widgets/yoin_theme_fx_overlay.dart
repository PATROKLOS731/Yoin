import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../core/theme/yoin_theme.dart';
import '../core/theme/yoin_visual_settings.dart';

class YoinThemeFxOverlay extends StatefulWidget {
  const YoinThemeFxOverlay({
    super.key,
    required this.visual,
    required this.isPlaying,
  });

  final YoinVisualSettings visual;
  final bool isPlaying;

  @override
  State<YoinThemeFxOverlay> createState() => _YoinThemeFxOverlayState();
}

class _YoinThemeFxOverlayState extends State<YoinThemeFxOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = widget.visual.skin;
    if (skin != YoinSkin.phosphor &&
        skin != YoinSkin.synthwave &&
        skin != YoinSkin.obsidianGold &&
        skin != YoinSkin.bloodMoon) {
      return const SizedBox.shrink();
    }

    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (_, _) => CustomPaint(
          painter: _ThemeFxPainter(
            skin: skin,
            t: _ctrl.value,
            isPlaying: widget.isPlaying,
          ),
        ),
      ),
    );
  }
}

class _ThemeFxPainter extends CustomPainter {
  _ThemeFxPainter({
    required this.skin,
    required this.t,
    required this.isPlaying,
  });

  final YoinSkin skin;
  final double t;
  final bool isPlaying;

  @override
  void paint(Canvas canvas, Size size) {
    switch (skin) {
      case YoinSkin.phosphor:
        _paintPhosphorCrt(canvas, size);
      case YoinSkin.synthwave:
        _paintSynthwaveGrid(canvas, size);
      case YoinSkin.obsidianGold:
        _paintObsidianGold(canvas, size);
      case YoinSkin.bloodMoon:
        _paintBloodMoon(canvas, size);
      default:
        break;
    }
  }

  void _paintPhosphorCrt(Canvas canvas, Size size) {
    // Subtle CRT horizontal scanlines
    final linePaint = Paint()
      ..color = YoinTheme.phosphorGreen.withValues(alpha: 0.045)
      ..strokeWidth = 1.0;
    for (double y = 0; y < size.height; y += 4.0) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
    }
    // Moving CRT refresh beam
    final beamY = t * size.height;
    final beamPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          YoinTheme.phosphorGreen.withValues(alpha: isPlaying ? 0.09 : 0.04),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, beamY - 40, size.width, 80));
    canvas.drawRect(Rect.fromLTWH(0, beamY - 40, size.width, 80), beamPaint);
  }

  void _paintSynthwaveGrid(Canvas canvas, Size size) {
    final horizonY = size.height * 0.68;
    // Neon horizon glow
    final glowPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          YoinTheme.synthPink.withValues(alpha: isPlaying ? 0.16 : 0.08),
          YoinTheme.synthCyan.withValues(alpha: isPlaying ? 0.10 : 0.05),
        ],
      ).createShader(Rect.fromLTWH(0, horizonY - 90, size.width, size.height - horizonY + 90));
    canvas.drawRect(Rect.fromLTWH(0, horizonY - 90, size.width, size.height - horizonY + 90), glowPaint);

    // Perspective vertical lines
    final gridPaint = Paint()
      ..color = YoinTheme.synthCyan.withValues(alpha: 0.14)
      ..strokeWidth = 1.0;
    final cx = size.width * 0.5;
    for (int i = -10; i <= 10; i++) {
      final topX = cx + i * 38.0;
      final botX = cx + i * 165.0;
      canvas.drawLine(Offset(topX, horizonY), Offset(botX, size.height), gridPaint);
    }

    // Scrolling horizontal perspective lines
    final hPaint = Paint()
      ..color = YoinTheme.synthPink.withValues(alpha: 0.16)
      ..strokeWidth = 1.0;
    for (int i = 0; i < 8; i++) {
      final frac = ((i / 8.0) + t) % 1.0;
      final y = horizonY + (frac * frac) * (size.height - horizonY);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), hPaint);
    }
  }

  void _paintObsidianGold(Canvas canvas, Size size) {
    // Floating 24K gold dust motes
    for (int i = 0; i < 28; i++) {
      final s1 = ((i * 7919) % 1000) / 1000.0;
      final s2 = ((i * 3571) % 1000) / 1000.0;
      final y = (1.0 - ((s2 + t * (0.4 + s1 * 0.6)) % 1.0)) * size.height;
      final x = s1 * size.width + math.sin(t * 2 * math.pi + i) * 14.0;
      final alpha = math.sin((y / size.height) * math.pi).clamp(0.0, 1.0) * 0.42;
      final p = Paint()..color = YoinTheme.gold24k.withValues(alpha: alpha);
      canvas.drawCircle(Offset(x, y), 1.2 + (i % 3) * 0.6, p);
    }
  }

  void _paintBloodMoon(Canvas canvas, Size size) {
    // Pulsing crimson top & bottom edge aura
    final pulse = 0.5 + 0.5 * math.sin(t * 2 * math.pi);
    final edgeAlpha = (isPlaying ? 0.14 : 0.07) + pulse * 0.06;
    final paint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.0, -0.9),
        radius: 1.1,
        colors: [
          YoinTheme.bloodCrimson.withValues(alpha: edgeAlpha),
          Colors.transparent,
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant _ThemeFxPainter old) => true;
}