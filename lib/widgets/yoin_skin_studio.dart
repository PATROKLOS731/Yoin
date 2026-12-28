import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../core/theme/yoin_theme.dart';
import '../core/theme/yoin_visual_settings.dart';

/// Draws recessed corner screws on HI-FI hardware deck modules.
class YoinHardwareDeckFrame extends StatelessWidget {
  const YoinHardwareDeckFrame({
    super.key,
    required this.visual,
    required this.accent,
    required this.child,
    this.showScrews = true,
    this.inset = 5.0,
  });

  final YoinVisualSettings visual;
  final Color accent;
  final Widget child;
  final bool showScrews;
  final double inset;

  @override
  Widget build(BuildContext context) {
    if (!visual.isHifi || !showScrews) return child;
    return Stack(
      children: [
        child,
        for (final pos in [
          (inset, inset, null, null),
          (inset, null, inset, null),
          (null, inset, null, inset),
          (null, null, inset, inset),
        ])
          Positioned(
            top: pos.$1,
            left: pos.$2,
            right: pos.$3,
            bottom: pos.$4,
            child: IgnorePointer(
              child: Container(
                width: 6.5,
                height: 6.5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF0E1015),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.28),
                    width: 0.85,
                  ),
                ),
                child: Center(
                  child: Transform.rotate(
                    angle: 0.65,
                    child: Container(
                      width: 3.8,
                      height: 0.9,
                      color: Colors.white.withValues(alpha: 0.34),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Full Player Backdrop tailored radically per skin:
/// - HI-FI: Brushed gunmetal studio faceplate + dot-grid + corner screws + warm orange lamp
/// - LUX: Saturated album-color liquid aurora + heavily blurred cover art
/// - MONO: Pure #000000 OLED + Swiss corner crop-marks & architectural frame
class YoinFullPlayerSkinBackdrop extends StatelessWidget {
  const YoinFullPlayerSkinBackdrop({
    super.key,
    required this.visual,
    required this.colors,
    required this.isPlaying,
    required this.luxFluidLayer,
    this.artBytes,
  });

  final YoinVisualSettings visual;
  final List<Color> colors;
  final bool isPlaying;
  final Widget luxFluidLayer;
  final Uint8List? artBytes;

  @override
  Widget build(BuildContext context) {
    if (visual.isMonolith) {
      return Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Colors.black),
          IgnorePointer(
            child: CustomPaint(
              painter: _MonoArchitecturalFramePainter(isPlaying: isPlaying),
            ),
          ),
        ],
      );
    }

    if (visual.isCyber) {
      return Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF060B1A),
                  Color(0xFF04070E),
                  Color(0xFF12061A),
                ],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-0.55, -0.45),
                radius: 1.0,
                colors: [
                  YoinTheme.cyberCyan.withValues(alpha: isPlaying ? 0.24 : 0.12),
                  Colors.transparent,
                ],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0.65, 0.35),
                radius: 1.0,
                colors: [
                  YoinTheme.cyberMagenta
                      .withValues(alpha: isPlaying ? 0.22 : 0.11),
                  Colors.transparent,
                ],
              ),
            ),
          ),
          const IgnorePointer(
            child: CustomPaint(painter: _CyberGridPainter()),
          ),
        ],
      );
    }

    if (visual.isWarm) {
      return Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFF281D15),
                  Color(0xFF18110C),
                  Color(0xFF0E0A07),
                ],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0.0, -0.35),
                radius: 1.1,
                colors: [
                  YoinTheme.warmBrass.withValues(alpha: isPlaying ? 0.22 : 0.11),
                  Colors.transparent,
                ],
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: YoinTheme.warmBrass.withValues(alpha: 0.28),
                      width: 1.0,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    if (visual.isHifi) {
      return Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFF272C38),
                  Color(0xFF191C24),
                  Color(0xFF111319),
                ],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0.0, -0.45),
                radius: 1.05,
                colors: [
                  YoinTheme.hifiOrange.withValues(alpha: isPlaying ? 0.22 : 0.11),
                  Colors.transparent,
                ],
              ),
            ),
          ),
          const IgnorePointer(
            child: CustomPaint(painter: _HifiFaceplatePainter()),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: IgnorePointer(
                child: YoinHardwareDeckFrame(
                  visual: visual,
                  accent: YoinTheme.hifiOrange,
                  inset: 6,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.15),
                        width: 1.0,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    // LUX: Rich Apple Music / VisionOS liquid aurora + blurred full-bleed cover
    final c1 = colors.isNotEmpty ? colors[0] : const Color(0xFF38BDF8);
    final c2 = colors.length > 1 ? colors[1] : const Color(0xFF818CF8);
    return Stack(
      fit: StackFit.expand,
      children: [
        luxFluidLayer,
        if (artBytes != null)
          Opacity(
            opacity: 0.48,
            child: Transform.scale(
              scale: 1.25,
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(
                  sigmaX: 34,
                  sigmaY: 34,
                  tileMode: TileMode.mirror,
                ),
                child: Image.memory(
                  artBytes!,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                ),
              ),
            ),
          ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                c1.withValues(alpha: 0.20),
                Colors.black.withValues(alpha: 0.34),
                Color.lerp(Colors.black, c2, 0.18)!.withValues(alpha: 0.82),
              ],
              stops: const [0.0, 0.48, 1.0],
            ),
          ),
        ),
      ],
    );
  }
}

class _CyberGridPainter extends CustomPainter {
  const _CyberGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final scan = Paint()
      ..color = YoinTheme.cyberCyan.withValues(alpha: 0.045)
      ..strokeWidth = 1.0;
    for (double y = 0; y < size.height; y += 5.0) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), scan);
    }
    final frame = Paint()
      ..color = YoinTheme.cyberMagenta.withValues(alpha: 0.55)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    const m = 12.0;
    const l = 18.0;
    canvas.drawLine(const Offset(m, m), const Offset(m + l, m), frame);
    canvas.drawLine(const Offset(m, m), const Offset(m, m + l), frame);
    canvas.drawLine(
      Offset(size.width - m, size.height - m),
      Offset(size.width - m - l, size.height - m),
      frame,
    );
    canvas.drawLine(
      Offset(size.width - m, size.height - m),
      Offset(size.width - m, size.height - m - l),
      frame,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _HifiFaceplatePainter extends CustomPainter {
  const _HifiFaceplatePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final dot = Paint()..color = Colors.white.withValues(alpha: 0.085);
    const step = 20.0;
    for (double y = 10; y < size.height; y += step) {
      for (double x = 10; x < size.width; x += step) {
        canvas.drawCircle(Offset(x, y), 0.9, dot);
      }
    }
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.028)
      ..strokeWidth = 1.0;
    for (double y = 0; y < size.height; y += 6.0) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _MonoArchitecturalFramePainter extends CustomPainter {
  const _MonoArchitecturalFramePainter({required this.isPlaying});
  final bool isPlaying;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white.withValues(alpha: 0.28)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    const m = 10.0;
    const len = 18.0;
    canvas.drawLine(const Offset(m, m), const Offset(m + len, m), p);
    canvas.drawLine(const Offset(m, m), const Offset(m, m + len), p);
    canvas.drawLine(
        Offset(size.width - m, m), Offset(size.width - m - len, m), p);
    canvas.drawLine(
        Offset(size.width - m, m), Offset(size.width - m, m + len), p);
    canvas.drawLine(
        Offset(m, size.height - m), Offset(m + len, size.height - m), p);
    canvas.drawLine(
        Offset(m, size.height - m), Offset(m, size.height - m - len), p);
    canvas.drawLine(Offset(size.width - m, size.height - m),
        Offset(size.width - m - len, size.height - m), p);
    canvas.drawLine(Offset(size.width - m, size.height - m),
        Offset(size.width - m, size.height - m - len), p);

    if (isPlaying) {
      final redDot = Paint()..color = YoinTheme.monoRed;
      canvas.drawRect(Rect.fromLTWH(size.width - m - 5, m + 4, 5, 5), redDot);
    }
  }

  @override
  bool shouldRepaint(covariant _MonoArchitecturalFramePainter oldDelegate) =>
      oldDelegate.isPlaying != isPlaying;
}
class YoinSkinBadge extends StatelessWidget {
  const YoinSkinBadge({
    super.key,
    required this.label,
    required this.visual,
    required this.accent,
    this.active = true,
  });

  final String label;
  final YoinVisualSettings visual;
  final Color accent;
  final bool active;

  @override
  Widget build(BuildContext context) {
    if (visual.isMonolith) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.black,
          border: Border.all(color: Colors.white, width: 1.2),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 5,
              height: 5,
              color: YoinTheme.monoRed,
            ),
            const SizedBox(width: 5),
            Text(
              label.toUpperCase(),
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 9.5,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.2,
                color: active ? Colors.black : Colors.white,
              ),
            ),
          ],
        ),
      );
    }

    if (visual.isCyber) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
        decoration: ShapeDecoration(
          color: const Color(0xFF071124),
          shape: BeveledRectangleBorder(
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(6),
              bottomRight: Radius.circular(6),
            ),
            side: BorderSide(
              color: active ? YoinTheme.cyberCyan : YoinTheme.cyberMagenta,
              width: 1.2,
            ),
          ),
          shadows: [
            BoxShadow(
              color: (active ? YoinTheme.cyberCyan : YoinTheme.cyberMagenta)
                  .withValues(alpha: 0.35),
              blurRadius: 10,
            ),
          ],
        ),
        child: Text(
          '// ${label.toUpperCase()}',
          style: const TextStyle(
            fontFamily: 'monospace',
            fontSize: 9.5,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.1,
            color: YoinTheme.cyberCyan,
          ),
        ),
      );
    }

    if (visual.isWarm) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFF261C14),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: YoinTheme.warmBrass.withValues(alpha: 0.78),
            width: 1.1,
          ),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontFamily: 'serif',
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
            color: YoinTheme.warmCream,
          ),
        ),
      );
    }

    if (visual.isHifi) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
        decoration: BoxDecoration(
          color: const Color(0xFF12151C),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(
            color: accent.withValues(alpha: 0.72),
            width: 1.1,
          ),
          boxShadow: [
            BoxShadow(
              color: accent.withValues(alpha: 0.25),
              blurRadius: 8,
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 5.5,
              height: 5.5,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: accent,
                boxShadow: [
                  BoxShadow(color: accent.withValues(alpha: 0.9), blurRadius: 6),
                ],
              ),
            ),
            const SizedBox(width: 5),
            Text(
              label.toUpperCase(),
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 9.5,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.0,
                color: accent,
              ),
            ),
          ],
        ),
      );
    }

    // LUX liquid glass pill
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        gradient: LinearGradient(
          colors: [
            accent.withValues(alpha: 0.36),
            Colors.white.withValues(alpha: 0.12),
          ],
        ),
        border: Border.all(
          color: accent.withValues(alpha: 0.60),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.28),
            blurRadius: 12,
          ),
        ],
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.3,
          color: Colors.white,
        ),
      ),
    );
  }
}

class YoinSkinModeSwitcher extends StatelessWidget {
  const YoinSkinModeSwitcher({
    super.key,
    required this.visual,
    required this.accent,
    required this.onCycle,
  });

  final YoinVisualSettings visual;
  final Color accent;
  final VoidCallback onCycle;

  @override
  Widget build(BuildContext context) {
    final name = switch (visual.skin) {
      YoinSkin.hifi => 'HI-FI',
      YoinSkin.editorial => 'LUX',
      YoinSkin.monolith => 'MONO',
      YoinSkin.cyber => 'CYBER',
      YoinSkin.phosphor => 'CRT',
      YoinSkin.synthwave => 'SYNTH',
      YoinSkin.obsidianGold => 'GOLD',
      YoinSkin.bloodMoon => 'BLOOD',
      YoinSkin.warm => 'WARM',
    };

    return GestureDetector(
      onTap: () {
        HapticFeedback.mediumImpact();
        onCycle();
      },
      child: YoinSkinBadge(
        label: name,
        visual: visual,
        accent: accent,
        active: true,
      ),
    );
  }
}

/// Interactive 5-Card Live Architectural Skin Gallery for Settings.
class YoinSkinGalleryPicker extends StatelessWidget {
  const YoinSkinGalleryPicker({
    super.key,
    required this.visual,
    required this.accent,
    required this.onSelect,
  });

  final YoinVisualSettings visual;
  final Color accent;
  final ValueChanged<YoinSkin> onSelect;

  static const _items = [
    (
      YoinSkin.hifi,
      'HI-FI',
      'Studio Rack',
      Color(0xFF1D212B),
      Color(0xFFFF5500),
      Color(0xFF2C3240),
    ),
    (
      YoinSkin.editorial,
      'LUX',
      'Liquid Glass',
      Color(0xFF0A0F24),
      Color(0xFF38BDF8),
      Color(0xFF1E2B52),
    ),
    (
      YoinSkin.monolith,
      'MONO',
      'Swiss OLED',
      Color(0xFF000000),
      Color(0xFFFFFFFF),
      Color(0xFFD71921),
    ),
    (
      YoinSkin.cyber,
      'CYBER',
      'Neon HUD',
      Color(0xFF050A18),
      Color(0xFF00F5D4),
      Color(0xFFFF2A85),
    ),
    (
      YoinSkin.warm,
      'WARM',
      'Walnut Vinyl',
      Color(0xFF1C140E),
      Color(0xFFE6A23C),
      Color(0xFFF4E8D4),
    ),
    (
      YoinSkin.phosphor,
      'CRT',
      'Phosphor OS',
      Color(0xFF030D06),
      Color(0xFF00FF66),
      Color(0xFF00C853),
    ),
    (
      YoinSkin.synthwave,
      'SYNTH',
      'Outrun Grid',
      Color(0xFF140624),
      Color(0xFFFF2A9D),
      Color(0xFF00E5FF),
    ),
    (
      YoinSkin.obsidianGold,
      'GOLD',
      '24K Atelier',
      Color(0xFF120E08),
      Color(0xFFFFD166),
      Color(0xFFFFF3C4),
    ),
    (
      YoinSkin.bloodMoon,
      'BLOOD',
      'Crimson Noir',
      Color(0xFF140306),
      Color(0xFFFF1E38),
      Color(0xFF8A0318),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 138,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: _items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (_, i) {
          final item = _items[i];
          final skin = item.$1;
          final label = item.$2;
          final sub = item.$3;
          final bg = item.$4;
          final primary = item.$5;
          final secondary = item.$6;
          final selected = visual.skin == skin;

          final Decoration cardDeco = switch (skin) {
            YoinSkin.cyber || YoinSkin.phosphor || YoinSkin.synthwave || YoinSkin.obsidianGold || YoinSkin.bloodMoon => ShapeDecoration(
                color: bg,
                shape: BeveledRectangleBorder(
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(12),
                    bottomRight: Radius.circular(12),
                  ),
                  side: BorderSide(
                    color: selected
                        ? secondary
                        : primary.withValues(alpha: 0.45),
                    width: selected ? 1.8 : 1.0,
                  ),
                ),
                shadows: [
                  BoxShadow(
                    color: (selected ? secondary : primary)
                        .withValues(alpha: selected ? 0.36 : 0.16),
                    blurRadius: 14,
                  ),
                ],
              ),
            YoinSkin.monolith => BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.zero,
                border: Border.all(
                  color: selected
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.35),
                  width: selected ? 2.0 : 1.0,
                ),
              ),
            YoinSkin.warm => BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF2D2118), Color(0xFF140F0B)],
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: selected
                      ? primary
                      : primary.withValues(alpha: 0.35),
                  width: selected ? 1.8 : 1.0,
                ),
              ),
            YoinSkin.hifi => BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF2C313E), Color(0xFF191D26)],
                ),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: selected
                      ? primary
                      : Colors.white.withValues(alpha: 0.18),
                  width: selected ? 1.8 : 1.0,
                ),
              ),
            YoinSkin.editorial => BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    primary.withValues(alpha: 0.30),
                    secondary.withValues(alpha: 0.35),
                    bg,
                  ],
                ),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: selected
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.24),
                  width: selected ? 1.8 : 1.0,
                ),
              ),
          };

          return GestureDetector(
            onTap: () {
              HapticFeedback.mediumImpact();
              onSelect(skin);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: 112,
              padding: const EdgeInsets.all(10),
              decoration: cardDeco,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Mini architectural preview stage
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(
                          alpha: skin == YoinSkin.editorial ? 0.26 : 0.45,
                        ),
                        borderRadius: BorderRadius.circular(
                          skin == YoinSkin.monolith
                              ? 0
                              : (skin == YoinSkin.cyber
                                  ? 2
                                  : (skin == YoinSkin.editorial ? 12 : 6)),
                        ),
                        border: Border.all(
                          color: primary.withValues(alpha: 0.32),
                          width: 0.8,
                        ),
                      ),
                      child: Row(
                        children: [
                          // Mini cover/disc geometry preview
                          Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              shape: skin == YoinSkin.warm
                                  ? BoxShape.circle
                                  : BoxShape.rectangle,
                              borderRadius: skin == YoinSkin.warm
                                  ? null
                                  : BorderRadius.circular(
                                      skin == YoinSkin.monolith
                                          ? 0
                                          : (skin == YoinSkin.editorial
                                              ? 8
                                              : 3),
                                    ),
                              gradient: LinearGradient(
                                colors: [primary, secondary],
                              ),
                            ),
                            child: Center(
                              child: Container(
                                width: skin == YoinSkin.warm ? 7 : 6,
                                height: skin == YoinSkin.warm ? 7 : 6,
                                decoration: BoxDecoration(
                                  shape: skin == YoinSkin.monolith
                                      ? BoxShape.rectangle
                                      : BoxShape.circle,
                                  color: skin == YoinSkin.monolith
                                      ? secondary
                                      : Colors.black.withValues(alpha: 0.72),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  height: 4.5,
                                  width: double.infinity,
                                  color: skin == YoinSkin.warm
                                      ? secondary
                                      : Colors.white.withValues(alpha: 0.85),
                                ),
                                const SizedBox(height: 5),
                                Container(
                                  height: 3,
                                  width: 28,
                                  color: primary.withValues(alpha: 0.85),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          skin == YoinSkin.cyber ? '//$label' : label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: skin == YoinSkin.warm
                                ? 'serif'
                                : (skin == YoinSkin.editorial
                                    ? null
                                    : 'monospace'),
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            letterSpacing: skin == YoinSkin.monolith ? 0.9 : 0.2,
                            color: selected
                                ? primary
                                : (skin == YoinSkin.warm
                                    ? YoinTheme.warmCream
                                    : Colors.white),
                          ),
                        ),
                      ),
                      if (selected)
                        Icon(
                          Icons.check_circle_rounded,
                          size: 14,
                          color: primary,
                        ),
                    ],
                  ),
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: skin == YoinSkin.warm ? 'serif' : null,
                      fontSize: 10,
                      color: Colors.white.withValues(alpha: 0.56),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

BoxDecoration yoinSkinSurfaceDecoration({
  required YoinVisualSettings visual,
  required Color accent,
  bool selected = false,
}) {
  if (visual.minimalMode) {
    return BoxDecoration(
      color: const Color(0xFF0F0F13),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: const Color(0xFF1F1F26)),
    );
  }
  if (visual.isMonolith) {
    return BoxDecoration(
      color: selected ? Colors.white : Colors.black,
      borderRadius: BorderRadius.zero,
      border: Border.all(
        color: selected ? Colors.white : Colors.white.withValues(alpha: 0.42),
        width: selected ? 1.5 : 1.0,
      ),
    );
  }

  if (visual.isCyber) {
    return BoxDecoration(
      borderRadius: BorderRadius.circular(4),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: selected
            ? const [Color(0xFF150B29), Color(0xFF07162E)]
            : const [Color(0xFF0A1328), Color(0xFF050A17)],
      ),
      border: Border.all(
        color: selected
            ? YoinTheme.cyberMagenta
            : YoinTheme.cyberCyan.withValues(alpha: 0.50),
        width: selected ? 1.5 : 1.0,
      ),
      boxShadow: [
        BoxShadow(
          color: (selected ? YoinTheme.cyberMagenta : YoinTheme.cyberCyan)
              .withValues(alpha: selected ? 0.30 : 0.14),
          blurRadius: selected ? 16 : 10,
          offset: const Offset(0, 3),
        ),
      ],
    );
  }

  if (visual.isWarm) {
    return BoxDecoration(
      borderRadius: BorderRadius.circular(14),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: selected
            ? const [Color(0xFF3A291C), Color(0xFF211710)]
            : const [Color(0xFF281E16), Color(0xFF19120D)],
      ),
      border: Border.all(
        color: selected
            ? YoinTheme.warmBrass
            : YoinTheme.warmBrass.withValues(alpha: 0.34),
        width: selected ? 1.4 : 1.0,
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.48),
          blurRadius: 12,
          offset: const Offset(0, 4),
        ),
      ],
    );
  }

  if (visual.isHifi) {
    return BoxDecoration(
      borderRadius: BorderRadius.circular(8),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: selected
            ? [
                Color.lerp(const Color(0xFF2B303D), accent, 0.24)!,
                const Color(0xFF1A1E27),
              ]
            : const [
                Color(0xFF272C37),
                Color(0xFF1C2029),
              ],
      ),
      border: Border.all(
        color: selected
            ? accent.withValues(alpha: 0.85)
            : Colors.white.withValues(alpha: 0.16),
        width: selected ? 1.2 : 1.0,
      ),
      boxShadow: [
        BoxShadow(
          color: selected
              ? accent.withValues(alpha: 0.22)
              : Colors.black.withValues(alpha: 0.42),
          blurRadius: selected ? 12 : 8,
          offset: const Offset(0, 3),
        ),
      ],
    );
  }

  // LUX liquid glass
  return BoxDecoration(
    borderRadius: BorderRadius.circular(22),
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: selected
          ? [
              accent.withValues(alpha: 0.30),
              accent.withValues(alpha: 0.10),
            ]
          : [
              Colors.white.withValues(alpha: 0.12),
              Colors.white.withValues(alpha: 0.03),
            ],
    ),
    border: Border.all(
      color: selected
          ? accent.withValues(alpha: 0.65)
          : Colors.white.withValues(alpha: 0.18),
      width: 1.0,
    ),
    boxShadow: selected
        ? [
            BoxShadow(
              color: accent.withValues(alpha: 0.28),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ]
        : [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
  );
}

TextStyle yoinSkinTitleStyle({
  required YoinVisualSettings visual,
  required Color accent,
  double fontSize = 14,
  FontWeight fontWeight = FontWeight.w800,
  bool active = false,
}) {
  return switch (visual.skin) {
    YoinSkin.monolith => TextStyle(
        fontFamily: 'monospace',
        fontSize: fontSize,
        fontWeight: FontWeight.w900,
        letterSpacing: 0.85,
        color: active ? Colors.black : Colors.white,
      ),
    YoinSkin.cyber || YoinSkin.phosphor || YoinSkin.synthwave || YoinSkin.obsidianGold || YoinSkin.bloodMoon => TextStyle(
        fontFamily: 'monospace',
        fontSize: fontSize,
        fontWeight: FontWeight.w900,
        letterSpacing: 0.65,
        color: active ? YoinTheme.cyberMagenta : YoinTheme.cyberCyan,
        shadows: [
          Shadow(
            color: (active ? YoinTheme.cyberMagenta : YoinTheme.cyberCyan)
                .withValues(alpha: 0.40),
            blurRadius: 8,
          ),
        ],
      ),
    YoinSkin.warm => TextStyle(
        fontFamily: 'serif',
        fontSize: fontSize + 0.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.2,
        color: active ? YoinTheme.warmBrass : YoinTheme.warmCream,
      ),
    YoinSkin.hifi => TextStyle(
        fontFamily: 'monospace',
        fontSize: fontSize,
        fontWeight: fontWeight,
        letterSpacing: 0.25,
        color: active ? accent : Colors.white,
      ),
    YoinSkin.editorial => TextStyle(
        fontSize: fontSize,
        fontWeight: fontWeight,
        letterSpacing: -0.25,
        color: active ? accent : Colors.white,
      ),
  };
}

Color yoinSkinBaseBg(YoinVisualSettings visual) => visual.minimalMode ? const Color(0xFF08080A) :  switch (visual.skin) {
      YoinSkin.hifi => YoinTheme.hifiBg,
      YoinSkin.editorial => YoinTheme.obsidian,
      YoinSkin.monolith => Colors.black,
      YoinSkin.cyber => YoinTheme.cyberBg,
      YoinSkin.phosphor => const Color(0xFF020B05),
      YoinSkin.synthwave => const Color(0xFF0D041A),
      YoinSkin.obsidianGold => const Color(0xFF0A0805),
      YoinSkin.bloodMoon => const Color(0xFF0B0204),
      YoinSkin.warm => YoinTheme.warmBg,
    };