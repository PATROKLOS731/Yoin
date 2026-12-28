import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import '../core/theme/yoin_theme.dart';
import '../core/theme/yoin_visual_settings.dart';

/// Unified physical material spec for all 9 Yoin themes.
class YoinHardwareSpec {
  const YoinHardwareSpec({
    required this.skin,
    required this.surfaceTop,
    required this.surfaceBottom,
    required this.panelTint,
    required this.borderColor,
    required this.accent,
    required this.secondary,
    required this.textPrimary,
    required this.textMuted,
    required this.radius,
    required this.controlRadius,
    required this.borderWidth,
    required this.fontFamily,
    required this.titleFontFamily,
    required this.showScrews,
    required this.uppercaseHeaders,
    required this.stageLabel,
  });

  final YoinSkin skin;
  final Color surfaceTop;
  final Color surfaceBottom;
  final Color panelTint;
  final Color borderColor;
  final Color accent;
  final Color secondary;
  final Color textPrimary;
  final Color textMuted;
  final double radius;
  final double controlRadius;
  final double borderWidth;
  final String? fontFamily;
  final String? titleFontFamily;
  final bool showScrews;
  final bool uppercaseHeaders;
  final String stageLabel;

  static YoinHardwareSpec of(
    YoinVisualSettings visual,
    Color accent,
    List<Color> shaderColors,
  ) {
    final c1 = shaderColors.isNotEmpty ? shaderColors.first : accent;
    final c2 = shaderColors.length > 1 ? shaderColors[1] : accent;

    final base = switch (visual.skin) {
      YoinSkin.hifi => YoinHardwareSpec(
          skin: YoinSkin.hifi,
          surfaceTop: const Color(0xFF282D38),
          surfaceBottom: const Color(0xFF151820),
          panelTint: const Color(0xFF1B1F29),
          borderColor: Colors.white.withValues(alpha: 0.16),
          accent: YoinTheme.hifiOrange,
          secondary: const Color(0xFFFFB020),
          textPrimary: Colors.white,
          textMuted: Colors.white60,
          radius: 8,
          controlRadius: 6,
          borderWidth: 1.1,
          fontFamily: 'monospace',
          titleFontFamily: null,
          showScrews: true,
          uppercaseHeaders: true,
          stageLabel: 'HI-FI // STUDIO RACK',
        ),
      YoinSkin.editorial => YoinHardwareSpec(
          skin: YoinSkin.editorial,
          surfaceTop: Color.lerp(const Color(0xFF101426), c1, 0.14)!,
          surfaceBottom: const Color(0xFF070912),
          panelTint: Colors.white.withValues(alpha: 0.06),
          borderColor: Colors.white.withValues(alpha: 0.14),
          accent: accent,
          secondary: c2,
          textPrimary: Colors.white,
          textMuted: Colors.white60,
          radius: 22,
          controlRadius: 16,
          borderWidth: 1.0,
          fontFamily: null,
          titleFontFamily: null,
          showScrews: false,
          uppercaseHeaders: false,
          stageLabel: 'LUX // CHAMELEON GLASS',
        ),
      YoinSkin.monolith => const YoinHardwareSpec(
          skin: YoinSkin.monolith,
          surfaceTop: Color(0xFF000000),
          surfaceBottom: Color(0xFF000000),
          panelTint: Color(0xFF000000),
          borderColor: Color(0x66FFFFFF),
          accent: Colors.white,
          secondary: YoinTheme.monoRed,
          textPrimary: Colors.white,
          textMuted: Color(0x99FFFFFF),
          radius: 0,
          controlRadius: 0,
          borderWidth: 1.2,
          fontFamily: 'monospace',
          titleFontFamily: 'monospace',
          showScrews: false,
          uppercaseHeaders: true,
          stageLabel: 'MONOLITH // SWISS OLED',
        ),
      YoinSkin.cyber => YoinHardwareSpec(
          skin: YoinSkin.cyber,
          surfaceTop: const Color(0xFF0A1228),
          surfaceBottom: const Color(0xFF040710),
          panelTint: const Color(0xFF071022),
          borderColor: YoinTheme.cyberCyan.withValues(alpha: 0.45),
          accent: YoinTheme.cyberCyan,
          secondary: YoinTheme.cyberMagenta,
          textPrimary: Colors.white,
          textMuted: const Color(0xFF88B4C8),
          radius: 5,
          controlRadius: 4,
          borderWidth: 1.1,
          fontFamily: 'monospace',
          titleFontFamily: 'monospace',
          showScrews: false,
          uppercaseHeaders: true,
          stageLabel: '// CYBERDECK_OS',
        ),
      YoinSkin.warm => YoinHardwareSpec(
          skin: YoinSkin.warm,
          surfaceTop: const Color(0xFF2B1F16),
          surfaceBottom: const Color(0xFF130D09),
          panelTint: const Color(0xFF1F1610),
          borderColor: YoinTheme.warmBrass.withValues(alpha: 0.44),
          accent: YoinTheme.warmBrass,
          secondary: const Color(0xFFFF8F00),
          textPrimary: YoinTheme.warmCream,
          textMuted: const Color(0xB8E6C9A2),
          radius: 14,
          controlRadius: 12,
          borderWidth: 1.1,
          fontFamily: null,
          titleFontFamily: 'serif',
          showScrews: false,
          uppercaseHeaders: false,
          stageLabel: 'ANALOG // WALNUT DECK',
        ),
      YoinSkin.phosphor => YoinHardwareSpec(
          skin: YoinSkin.phosphor,
          surfaceTop: const Color(0xFF041409),
          surfaceBottom: const Color(0xFF010703),
          panelTint: const Color(0xFF031007),
          borderColor: YoinTheme.phosphorGreen.withValues(alpha: 0.50),
          accent: YoinTheme.phosphorGreen,
          secondary: const Color(0xFF00C853),
          textPrimary: const Color(0xFFD8FFE4),
          textMuted: const Color(0x9900FF66),
          radius: 2,
          controlRadius: 2,
          borderWidth: 1.1,
          fontFamily: 'monospace',
          titleFontFamily: 'monospace',
          showScrews: false,
          uppercaseHeaders: true,
          stageLabel: '[ CRT_SYS // 60HZ ]',
        ),
      YoinSkin.synthwave => YoinHardwareSpec(
          skin: YoinSkin.synthwave,
          surfaceTop: const Color(0xFF1D0933),
          surfaceBottom: const Color(0xFF090314),
          panelTint: const Color(0xFF140624),
          borderColor: YoinTheme.synthPink.withValues(alpha: 0.50),
          accent: YoinTheme.synthPink,
          secondary: YoinTheme.synthCyan,
          textPrimary: Colors.white,
          textMuted: const Color(0xB8C7A8FF),
          radius: 10,
          controlRadius: 8,
          borderWidth: 1.2,
          fontFamily: 'monospace',
          titleFontFamily: null,
          showScrews: false,
          uppercaseHeaders: true,
          stageLabel: 'OUTRUN // SYNTH-DECK',
        ),
      YoinSkin.obsidianGold => YoinHardwareSpec(
          skin: YoinSkin.obsidianGold,
          surfaceTop: const Color(0xFF16120B),
          surfaceBottom: const Color(0xFF060503),
          panelTint: const Color(0xFF100D08),
          borderColor: YoinTheme.gold24k.withValues(alpha: 0.44),
          accent: YoinTheme.gold24k,
          secondary: const Color(0xFFFFF3C4),
          textPrimary: const Color(0xFFFFF7E0),
          textMuted: const Color(0xA6D9C28E),
          radius: 16,
          controlRadius: 12,
          borderWidth: 1.0,
          fontFamily: 'monospace',
          titleFontFamily: 'serif',
          showScrews: false,
          uppercaseHeaders: false,
          stageLabel: 'ATELIER // 24K MASTER',
        ),
      YoinSkin.bloodMoon => YoinHardwareSpec(
          skin: YoinSkin.bloodMoon,
          surfaceTop: const Color(0xFF150307),
          surfaceBottom: const Color(0xFF050102),
          panelTint: const Color(0xFF0F0205),
          borderColor: YoinTheme.bloodCrimson.withValues(alpha: 0.55),
          accent: YoinTheme.bloodCrimson,
          secondary: const Color(0xFF8A0318),
          textPrimary: Colors.white,
          textMuted: const Color(0xA6E08E98),
          radius: 3,
          controlRadius: 2,
          borderWidth: 1.1,
          fontFamily: 'monospace',
          titleFontFamily: 'monospace',
          showScrews: false,
          uppercaseHeaders: true,
          stageLabel: 'ECLIPSE // NOIR_HUD',
        ),
    };
    final customAcc = visual.minimalMode ? null : visual.customAccent;
    final resolvedFont = visual.resolveFontFamily(base.fontFamily);
    final resolvedTitleFont = visual.resolveFontFamily(base.titleFontFamily);
    final forceSans = !visual.minimalMode &&
        visual.fontOverride == YoinFontOverride.sans;

    if (customAcc == null &&
        resolvedFont == base.fontFamily &&
        resolvedTitleFont == base.titleFontFamily &&
        !forceSans) {
      return base;
    }

    return YoinHardwareSpec(
      skin: base.skin,
      surfaceTop: base.surfaceTop,
      surfaceBottom: base.surfaceBottom,
      panelTint: base.panelTint,
      borderColor: customAcc != null
          ? customAcc.withValues(
              alpha: base.skin == YoinSkin.monolith ? 0.55 : 0.42,
            )
          : base.borderColor,
      accent: customAcc ?? base.accent,
      secondary: customAcc != null
          ? (Color.lerp(customAcc, Colors.white, 0.28) ?? customAcc)
          : base.secondary,
      textPrimary: base.textPrimary,
      textMuted: base.textMuted,
      radius: base.radius,
      controlRadius: base.controlRadius,
      borderWidth: base.borderWidth,
      fontFamily: resolvedFont,
      titleFontFamily: resolvedTitleFont,
      showScrews: base.showScrews,
      uppercaseHeaders: forceSans ? false : base.uppercaseHeaders,
      stageLabel: base.stageLabel,
    );

  }
}

/// Subtle procedural film-grain / brushed-metal noise overlay.
class YoinGrainOverlay extends StatelessWidget {
  const YoinGrainOverlay({super.key, this.opacity = 0.032});
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: IgnorePointer(
        child: CustomPaint(painter: _GrainPainter(opacity: opacity)),
      ),
    );
  }
}

class _GrainPainter extends CustomPainter {
  const _GrainPainter({required this.opacity});
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.white.withValues(alpha: opacity);
    const step = 18.0;
    int seed = 1337;
    for (double y = 0; y < size.height; y += step) {
      for (double x = 0; x < size.width; x += step) {
        seed = (seed * 1103515245 + 12345) & 0x7fffffff;
        final dx = (seed % 15).toDouble();
        seed = (seed * 1103515245 + 12345) & 0x7fffffff;
        final dy = (seed % 15).toDouble();
        canvas.drawRect(Rect.fromLTWH(x + dx, y + dy, 1.2, 1.2), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GrainPainter old) => old.opacity != opacity;
}

/// Machined hex screw studs for HI-FI Studio Rack panels.
class YoinHardwareScrews extends StatelessWidget {
  const YoinHardwareScrews({super.key, this.inset = 7});
  final double inset;

  Widget _screw() => Container(
        width: 5.5,
        height: 5.5,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xFF0E1015),
          border: Border.all(color: Colors.white.withValues(alpha: 0.24), width: 0.8),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        children: [
          Positioned(left: inset, top: inset, child: _screw()),
          Positioned(right: inset, top: inset, child: _screw()),
          Positioned(left: inset, bottom: inset, child: _screw()),
          Positioned(right: inset, bottom: inset, child: _screw()),
        ],
      ),
    );
  }
}

/// Smoothly transitioning album-art chameleon ambient backdrop.
class YoinChameleonBackdrop extends StatelessWidget {
  const YoinChameleonBackdrop({
    super.key,
    required this.primary,
    required this.secondary,
    required this.isPlaying,
    this.isMonolith = false,
  });

  final Color primary;
  final Color secondary;
  final bool isPlaying;
  final bool isMonolith;

  @override
  Widget build(BuildContext context) {
    if (isMonolith) {
      return const ColoredBox(color: Colors.black);
    }
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-0.72, -0.68),
                radius: 1.45,
                colors: [
                  primary.withValues(alpha: isPlaying ? 0.24 : 0.14),
                  secondary.withValues(alpha: isPlaying ? 0.10 : 0.05),
                  const Color(0xFF06070B),
                ],
                stops: const [0.0, 0.48, 1.0],
              ),
            ),
          ),
          Positioned(
            right: -140,
            bottom: -140,
            width: 560,
            height: 560,
            child: IgnorePointer(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 120, sigmaY: 120),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 900),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: secondary.withValues(alpha: isPlaying ? 0.16 : 0.07),
                  ),
                ),
              ),
            ),
          ),
          const YoinGrainOverlay(opacity: 0.028),
        ],
      ),
    );
  }
}

/// Tactile OLED telemetry pill (e.g. FLAC • LOSSLESS).
class YoinOledBadge extends StatelessWidget {
  const YoinOledBadge({
    super.key,
    required this.label,
    required this.accent,
    this.active = false,
    this.radius = 4,
  });

  final String label;
  final Color accent;
  final bool active;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: active
              ? accent.withValues(alpha: 0.62)
              : Colors.white.withValues(alpha: 0.16),
          width: 0.9,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(
              shape: radius == 0 ? BoxShape.rectangle : BoxShape.circle,
              color: active ? accent : Colors.white38,
              boxShadow: active
                  ? [BoxShadow(color: accent.withValues(alpha: 0.85), blurRadius: 6)]
                  : null,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
              color: active ? Colors.white : Colors.white60,
            ),
          ),
        ],
      ),
    );
  }
}

/// Physical-feeling mechanical toggle/transport button with LED state dot.
class YoinMechanicalButton extends StatefulWidget {
  const YoinMechanicalButton({
    super.key,
    required this.icon,
    required this.onTap,
    required this.spec,
    this.active = false,
    this.primary = false,
    this.size = 34,
    this.iconSize = 18,
    this.tooltip,
    this.badge,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final YoinHardwareSpec spec;
  final bool active;
  final bool primary;
  final double size;
  final double iconSize;
  final String? tooltip;
  final String? badge;

  @override
  State<YoinMechanicalButton> createState() => _YoinMechanicalButtonState();
}

class _YoinMechanicalButtonState extends State<YoinMechanicalButton> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.spec;
    final isMono = s.skin == YoinSkin.monolith;
    final radius = widget.primary && !isMono && s.skin != YoinSkin.phosphor && s.skin != YoinSkin.bloodMoon
        ? 999.0
        : s.controlRadius;

    final Color bg;
    final Color fg;
    final Color border;
    if (widget.primary) {
      bg = s.accent;
      fg = (s.skin == YoinSkin.bloodMoon || s.skin == YoinSkin.synthwave)
          ? Colors.white
          : Colors.black;
      border = s.accent;
    } else if (widget.active) {
      bg = isMono ? Colors.white : s.accent.withValues(alpha: 0.18);
      fg = isMono ? Colors.black : s.accent;
      border = s.accent.withValues(alpha: 0.72);
    } else {
      bg = _hover ? Colors.white.withValues(alpha: 0.10) : Colors.white.withValues(alpha: 0.04);
      fg = _hover ? s.textPrimary : s.textPrimary.withValues(alpha: 0.76);
      border = _hover ? s.borderColor : Colors.white.withValues(alpha: 0.10);
    }

    Widget btn = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() {
        _hover = false;
        _pressed = false;
      }),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _pressed ? 0.92 : (_hover ? 1.05 : 1.0),
          duration: const Duration(milliseconds: 110),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: border, width: widget.primary ? 1.2 : 1.0),
              boxShadow: widget.primary
                  ? [
                      BoxShadow(
                        color: s.accent.withValues(alpha: _hover ? 0.58 : 0.36),
                        blurRadius: _hover ? 22 : 14,
                      ),
                    ]
                  : null,
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(widget.icon, size: widget.iconSize, color: fg),
                if (widget.badge != null)
                  Positioned(
                    right: 3,
                    bottom: 2,
                    child: Text(
                      widget.badge!,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 8,
                        fontWeight: FontWeight.w900,
                        color: fg,
                      ),
                    ),
                  ),
                if (widget.active && !widget.primary && !isMono)
                  Positioned(
                    bottom: 3,
                    child: Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: s.accent,
                        boxShadow: [BoxShadow(color: s.accent, blurRadius: 6)],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    if (widget.tooltip != null) {
      btn = Tooltip(message: widget.tooltip!, child: btn);
    }
    return btn;
  }
}

/// Tactile physical rotary volume knob (vertical drag, scroll-wheel, & click-to-mute).
class YoinRotaryVolumeKnob extends StatefulWidget {
  const YoinRotaryVolumeKnob({
    super.key,
    required this.volume,
    required this.spec,
    required this.onChanged,
    this.size = 38,
  });

  final double volume; // 0..100
  final YoinHardwareSpec spec;
  final ValueChanged<double> onChanged;
  final double size;

  @override
  State<YoinRotaryVolumeKnob> createState() => _YoinRotaryVolumeKnobState();
}

class _YoinRotaryVolumeKnobState extends State<YoinRotaryVolumeKnob> {
  double? _dragVol;
  double _lastNonZero = 75.0;
  bool _hover = false;

  double get _effectiveVol => (_dragVol ?? widget.volume).clamp(0.0, 100.0);

  void _apply(double next) {
    final v = next.clamp(0.0, 100.0);
    if (v > 0) _lastNonZero = v;
    widget.onChanged(v);
  }

  void _toggleMute() {
    if (_effectiveVol > 0.5) {
      _lastNonZero = _effectiveVol;
      setState(() => _dragVol = 0.0);
      widget.onChanged(0.0);
      Future<void>.delayed(const Duration(milliseconds: 120), () {
        if (mounted) setState(() => _dragVol = null);
      });
    } else {
      final restore = _lastNonZero.clamp(20.0, 100.0);
      setState(() => _dragVol = restore);
      widget.onChanged(restore);
      Future<void>.delayed(const Duration(milliseconds: 120), () {
        if (mounted) setState(() => _dragVol = null);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final vol = _effectiveVol;
    final norm = vol / 100.0;
    final pct = vol.round();

    return Tooltip(
      message: 'Volume $pct% (Drag or Scroll • Click speaker to mute)',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTap: _toggleMute,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Icon(
                pct == 0
                    ? Icons.volume_off_rounded
                    : (pct < 45 ? Icons.volume_down_rounded : Icons.volume_up_rounded),
                size: 16,
                color: pct == 0
                    ? widget.spec.secondary
                    : widget.spec.textMuted,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Listener(
            onPointerSignal: (event) {
              if (event is PointerScrollEvent) {
                final delta = event.scrollDelta.dy < 0 ? 5.0 : -5.0;
                _apply(vol + delta);
              }
            },
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeUpDown,
              onEnter: (_) => setState(() => _hover = true),
              onExit: (_) => setState(() => _hover = false),
              child: GestureDetector(
                onVerticalDragStart: (_) => setState(() => _dragVol = widget.volume),
                onVerticalDragUpdate: (d) {
                  final next = (_effectiveVol - d.delta.dy * 0.85).clamp(0.0, 100.0);
                  setState(() => _dragVol = next);
                  _apply(next);
                },
                onVerticalDragEnd: (_) => setState(() => _dragVol = null),
                child: SizedBox(
                  width: widget.size,
                  height: widget.size,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _RotaryKnobPainter(
                        norm: norm,
                        accent: widget.spec.accent,
                        secondary: widget.spec.secondary,
                        hover: _hover || _dragVol != null,
                        isMono: widget.spec.skin == YoinSkin.monolith,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          SizedBox(
            width: 28,
            child: Text(
              '$pct%',
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                color: _hover ? widget.spec.accent : widget.spec.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RotaryKnobPainter extends CustomPainter {
  const _RotaryKnobPainter({
    required this.norm,
    required this.accent,
    required this.secondary,
    required this.hover,
    required this.isMono,
  });

  final double norm;
  final Color accent;
  final Color secondary;
  final bool hover;
  final bool isMono;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = (size.width / 2) - 2.5;
    final knobR = outerR - 4.5;
    const startAngle = math.pi * 0.75;
    const sweepTotal = math.pi * 1.5;

    // Background arc track
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: outerR),
      startAngle,
      sweepTotal,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.14),
    );

    // Active glowing LED arc
    if (norm > 0.01) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: outerR),
        startAngle,
        sweepTotal * norm,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = hover ? 3.0 : 2.5
          ..strokeCap = StrokeCap.round
          ..color = accent,
      );
    }

    // Physical knurled cap
    canvas.drawCircle(
      center,
      knobR,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isMono
              ? [const Color(0xFF1A1A1A), const Color(0xFF000000)]
              : [const Color(0xFF343946), const Color(0xFF11131A)],
        ).createShader(Rect.fromCircle(center: center, radius: knobR)),
    );
    canvas.drawCircle(
      center,
      knobR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = hover ? accent.withValues(alpha: 0.75) : Colors.white.withValues(alpha: 0.22),
    );

    // Indicator pointer notch
    final angle = startAngle + sweepTotal * norm;
    final p1 = Offset(
      center.dx + math.cos(angle) * (knobR * 0.28),
      center.dy + math.sin(angle) * (knobR * 0.28),
    );
    final p2 = Offset(
      center.dx + math.cos(angle) * (knobR - 2.2),
      center.dy + math.sin(angle) * (knobR - 2.2),
    );
    canvas.drawLine(
      p1,
      p2,
      Paint()
        ..color = norm == 0 ? secondary : accent
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _RotaryKnobPainter old) =>
      old.norm != norm || old.accent != accent || old.hover != hover;
}

/// Interactive click-and-drag 60fps waveform seekbar that morphs visually per theme.
class YoinWaveformScrubber extends StatefulWidget {
  const YoinWaveformScrubber({
    super.key,
    required this.positionListenable,
    required this.durationListenable,
    required this.accent,
    required this.seed,
    required this.onSeek,
    this.secondary,
    this.skin = YoinSkin.editorial,
    this.height = 24,
  });

  final ValueListenable<Duration> positionListenable;
  final ValueListenable<Duration> durationListenable;
  final Color accent;
  final Color? secondary;
  final String seed;
  final ValueChanged<Duration> onSeek;
  final YoinSkin skin;
  final double height;

  @override
  State<YoinWaveformScrubber> createState() => _YoinWaveformScrubberState();
}

class _YoinWaveformScrubberState extends State<YoinWaveformScrubber> {
  double? _dragFraction;
  bool _hovering = false;

  String _fmt(Duration d) {
    final totalSec = d.inSeconds.clamp(0, 359999);
    final m = (totalSec ~/ 60).toString().padLeft(2, '0');
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _seekFromLocalX(double dx, double width, Duration total) {
    if (width <= 0 || total <= Duration.zero) return;
    final frac = (dx / width).clamp(0.0, 1.0);
    setState(() => _dragFraction = frac);
    widget.onSeek(Duration(milliseconds: (total.inMilliseconds * frac).round()));
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Duration>(
      valueListenable: widget.durationListenable,
      builder: (_, total, _) {
        return ValueListenableBuilder<Duration>(
          valueListenable: widget.positionListenable,
          builder: (_, pos, _) {
            final totalMs = total.inMilliseconds;
            final liveFrac =
                totalMs > 0 ? (pos.inMilliseconds / totalMs).clamp(0.0, 1.0) : 0.0;
            final frac = _dragFraction ?? liveFrac;
            final displayPos = _dragFraction != null && totalMs > 0
                ? Duration(milliseconds: (totalMs * _dragFraction!).round())
                : pos;
            final remaining = total > displayPos ? (total - displayPos) : Duration.zero;

            return Row(
              children: [
                Text(
                  _fmt(displayPos),
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white.withValues(alpha: 0.78),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, box) {
                      return MouseRegion(
                        cursor: SystemMouseCursors.click,
                        onEnter: (_) => setState(() => _hovering = true),
                        onExit: (_) => setState(() => _hovering = false),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapDown: (d) =>
                              _seekFromLocalX(d.localPosition.dx, box.maxWidth, total),
                          onTapUp: (_) => setState(() => _dragFraction = null),
                          onHorizontalDragStart: (d) =>
                              _seekFromLocalX(d.localPosition.dx, box.maxWidth, total),
                          onHorizontalDragUpdate: (d) =>
                              _seekFromLocalX(d.localPosition.dx, box.maxWidth, total),
                          onHorizontalDragEnd: (_) =>
                              setState(() => _dragFraction = null),
                          child: SizedBox(
                            height: widget.height,
                            child: RepaintBoundary(
                              child: CustomPaint(
                                painter: _WaveformBarPainter(
                                  fraction: frac,
                                  accent: widget.accent,
                                  secondary: widget.secondary ?? widget.accent,
                                  skin: widget.skin,
                                  seed: widget.seed.hashCode,
                                  hovering: _hovering || _dragFraction != null,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  '-${_fmt(remaining)}',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white.withValues(alpha: 0.48),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _WaveformBarPainter extends CustomPainter {
  const _WaveformBarPainter({
    required this.fraction,
    required this.accent,
    required this.secondary,
    required this.skin,
    required this.seed,
    required this.hovering,
  });

  final double fraction;
  final Color accent;
  final Color secondary;
  final YoinSkin skin;
  final int seed;
  final bool hovering;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height * 0.5;
    final headX = (size.width * fraction).clamp(0.0, size.width);

    // CRT PHOSPHOR: Continuous oscilloscope scrub trace
    if (skin == YoinSkin.phosphor) {
      final played = Path();
      final rest = Path();
      bool startedRest = false;
      for (double x = 0; x <= size.width; x += 2.5) {
        final norm = x / size.width;
        final amp = math.sin(norm * 32 + (seed & 0xFF)) *
            math.cos(norm * 13) *
            (size.height * 0.38);
        final y = midY + amp;
        if (x <= headX) {
          if (x == 0) {
            played.moveTo(x, y);
          } else {
            played.lineTo(x, y);
          }
        } else {
          if (!startedRest) {
            rest.moveTo(x, y);
            startedRest = true;
          } else {
            rest.lineTo(x, y);
          }
        }
      }
      canvas.drawPath(
        rest,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = accent.withValues(alpha: 0.25),
      );
      canvas.drawPath(
        played,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = hovering ? 2.4 : 1.9
          ..color = accent,
      );
      canvas.drawCircle(Offset(headX, midY), hovering ? 4.2 : 3.0, Paint()..color = Colors.white);
      return;
    }

    const bars = 68;
    final step = size.width / bars;
    final playedCount = (bars * fraction).floor();
    final isSquare = skin == YoinSkin.monolith ||
        skin == YoinSkin.hifi ||
        skin == YoinSkin.bloodMoon;

    for (var i = 0; i < bars; i++) {
      final x = i * step + step * 0.5;
      final n = math.sin((i + (seed & 0xFF)) * 0.65) *
          math.cos((i * 0.31) + ((seed >> 4) & 0x3F));
      final amp = 2.8 + (n.abs() * (size.height * 0.40));
      final isPlayed = i <= playedCount;
      final barCol = isPlayed
          ? (skin == YoinSkin.hifi
              ? (amp > size.height * 0.32
                  ? YoinTheme.hifiOrange
                  : (amp > size.height * 0.22
                      ? const Color(0xFFFFB020)
                      : const Color(0xFF22C55E)))
              : Color.lerp(accent, secondary, i / (bars - 1))!)
          : Colors.white.withValues(alpha: hovering ? 0.24 : 0.15);

      canvas.drawLine(
        Offset(x, midY - amp),
        Offset(x, midY + amp),
        Paint()
          ..color = barCol
          ..strokeWidth = isSquare ? 2.0 : (hovering ? 2.6 : 2.2)
          ..strokeCap = isSquare ? StrokeCap.square : StrokeCap.round,
      );
    }

    // Playhead needle
    canvas.drawLine(
      Offset(headX, 1.5),
      Offset(headX, size.height - 1.5),
      Paint()
        ..color = skin == YoinSkin.monolith ? YoinTheme.monoRed : Colors.white
        ..strokeWidth = hovering ? 2.2 : 1.6
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _WaveformBarPainter old) =>
      old.fraction != fraction ||
      old.accent != accent ||
      old.skin != skin ||
      old.hovering != hovering ||
      old.seed != seed;
}