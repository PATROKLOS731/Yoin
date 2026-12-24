import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../core/theme/yoin_theme.dart';
import '../core/theme/yoin_visual_settings.dart';
import '../engine/folder_scanner.dart';
import 'folder_mosaic_art.dart';
import 'yoin_skin_studio.dart';

// =============================================================================
// 1. SPRING-SCALE TACTILE PRESS WRAPPER
// =============================================================================
class YoinPressScale extends StatefulWidget {
  const YoinPressScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.96,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;

  @override
  State<YoinPressScale> createState() => _YoinPressScaleState();
}

class _YoinPressScaleState extends State<YoinPressScale> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap != null ? (_) => setState(() => _down = true) : null,
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: _down ? widget.pressedScale : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

// =============================================================================
// 2. LIVE ANIMATED 3-BAR EQUALIZER (FOR ACTIVE TRACKS)
// =============================================================================
class YoinLiveEqBars extends StatefulWidget {
  const YoinLiveEqBars({
    super.key,
    required this.isPlaying,
    required this.color,
    this.size = 18,
  });

  final bool isPlaying;
  final Color color;
  final double size;

  @override
  State<YoinLiveEqBars> createState() => _YoinLiveEqBarsState();
}

class _YoinLiveEqBarsState extends State<YoinLiveEqBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 880),
    );
    if (widget.isPlaying) _ctrl.repeat();
  }

  @override
  void didUpdateWidget(covariant YoinLiveEqBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_ctrl.isAnimating) {
      _ctrl.repeat();
    } else if (!widget.isPlaying && _ctrl.isAnimating) {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (_, _) {
          final t = _ctrl.value * math.pi * 2;
          final h1 = widget.isPlaying
              ? (0.34 + 0.62 * (0.5 + 0.5 * math.sin(t)))
              : 0.30;
          final h2 = widget.isPlaying
              ? (0.38 + 0.60 * (0.5 + 0.5 * math.sin(t + 2.1)))
              : 0.52;
          final h3 = widget.isPlaying
              ? (0.30 + 0.66 * (0.5 + 0.5 * math.sin(t + 4.2)))
              : 0.28;
          final barW = (widget.size * 0.19).clamp(2.2, 4.0);

          return SizedBox(
            width: widget.size,
            height: widget.size,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final frac in [h1, h2, h3])
                  Container(
                    width: barW,
                    height: widget.size * frac,
                    decoration: BoxDecoration(
                      color: widget.color,
                      borderRadius: BorderRadius.circular(2),
                      boxShadow: [
                        BoxShadow(
                          color: widget.color.withValues(alpha: 0.55),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// =============================================================================
// 3. LIVE 3-SKIN AMBIENT BACKDROP (GUNMETAL DECK / LIQUID AURORA / OLED MONO)
// =============================================================================
class YoinAmbientBackdrop extends StatelessWidget {
  const YoinAmbientBackdrop({
    super.key,
    required this.visual,
    required this.colors,
  });

  final YoinVisualSettings visual;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    if (visual.isMonolith) {
      return const ColoredBox(color: Colors.black);
    }

    final c1 = colors.isNotEmpty ? colors.first : const Color(0xFF38BDF8);
    final c2 = colors.length > 1 ? colors[1] : const Color(0xFF818CF8);

    if (visual.isHifi) {
      // HI-FI: Warm anodized gunmetal aluminum chassis + visible micro-grid & power lamp
      return IgnorePointer(
        child: Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFF21252F),
                    Color(0xFF171A22),
                    Color(0xFF12141B),
                  ],
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0.82, -0.92),
                  radius: 1.05,
                  colors: [
                    YoinTheme.hifiOrange.withValues(alpha: 0.24),
                    YoinTheme.hifiOrange.withValues(alpha: 0.05),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
            const CustomPaint(painter: _HardwareMicroGridPainter()),
          ],
        ),
      );
    }

    // LUX: Saturated Apple Music / VisionOS liquid aurora bloom
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Color(0xFF070914)),
          AnimatedContainer(
            duration: const Duration(milliseconds: 650),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-0.80, -0.85),
                radius: 1.25,
                colors: [
                  c1.withValues(alpha: 0.44),
                  c1.withValues(alpha: 0.14),
                  Colors.transparent,
                ],
              ),
            ),
          ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 650),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0.88, 0.05),
                radius: 1.15,
                colors: [
                  c2.withValues(alpha: 0.34),
                  c2.withValues(alpha: 0.10),
                  Colors.transparent,
                ],
              ),
            ),
          ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 650),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-0.35, 0.85),
                radius: 1.05,
                colors: [
                  c1.withValues(alpha: 0.22),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HardwareMicroGridPainter extends CustomPainter {
  const _HardwareMicroGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final dot = Paint()
      ..color = Colors.white.withValues(alpha: 0.095)
      ..style = PaintingStyle.fill;
    const step = 20.0;
    for (double y = 10; y < size.height; y += step) {
      for (double x = 10; x < size.width; x += step) {
        canvas.drawCircle(Offset(x, y), 0.9, dot);
      }
    }
    final grain = Paint()
      ..color = Colors.white.withValues(alpha: 0.025)
      ..strokeWidth = 1.0;
    for (double y = 0; y < size.height; y += 6.0) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grain);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// =============================================================================
// 4. BESPOKE 54-BAR INTERACTIVE WAVEFORM SCRUBBER (DROP-IN SLIDER REPLACEMENT)
// =============================================================================
class YoinWaveformScrubber extends StatefulWidget {
  const YoinWaveformScrubber({
    super.key,
    required this.seed,
    required this.value,
    required this.max,
    required this.activeColor,
    required this.skin,
    this.min = 0.0,
    this.onChanged,
    this.onChangeStart,
    this.onChangeEnd,
    this.height = 46,
  });

  final String seed;
  final double value;
  final double min;
  final double max;
  final Color activeColor;
  final YoinSkin skin;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeStart;
  final ValueChanged<double>? onChangeEnd;
  final double height;

  @override
  State<YoinWaveformScrubber> createState() => _YoinWaveformScrubberState();
}

class _YoinWaveformScrubberState extends State<YoinWaveformScrubber> {
  bool _dragging = false;
  double? _dragValue;
  String? _cachedSeed;
  List<double> _peaks = const [];

  List<double> _peaksFor(String seed) {
    if (_cachedSeed == seed && _peaks.isNotEmpty) return _peaks;
    _cachedSeed = seed;
    final rng = math.Random(seed.hashCode ^ 0x5A3C9);
    const count = 54;
    final raw = List<double>.generate(count, (i) {
      final t = i / (count - 1);
      // Natural musical phrasing envelope (intro -> builds -> chorus -> outro)
      final env = 0.36 +
          0.34 * math.sin(t * math.pi) +
          0.18 * math.sin(t * math.pi * 3.0).abs();
      final detail = 0.45 + rng.nextDouble() * 0.55;
      return (env * detail).clamp(0.14, 1.0);
    });
    // Light smoothing pass so adjacent bars feel organic
    final smoothed = List<double>.generate(count, (i) {
      final prev = i > 0 ? raw[i - 1] : raw[i];
      final next = i < count - 1 ? raw[i + 1] : raw[i];
      return (prev * 0.22 + raw[i] * 0.56 + next * 0.22).clamp(0.15, 1.0);
    });
    _peaks = smoothed;
    return smoothed;
  }

  double _dxToValue(double dx, double width) {
    final safeW = width <= 1 ? 1.0 : width;
    final frac = (dx / safeW).clamp(0.0, 1.0);
    final span = (widget.max - widget.min).clamp(0.0001, double.infinity);
    return widget.min + frac * span;
  }

  @override
  Widget build(BuildContext context) {
    final peaks = _peaksFor(widget.seed);
    final span = (widget.max - widget.min).clamp(0.0001, double.infinity);
    final curVal = _dragging && _dragValue != null ? _dragValue! : widget.value;
    final progress = ((curVal - widget.min) / span).clamp(0.0, 1.0);

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) {
            final raw = _dxToValue(d.localPosition.dx, w);
            final safeMax = widget.max > 2000 ? widget.max - 500 : widget.max;
            final v = raw.clamp(widget.min, safeMax);
            HapticFeedback.selectionClick();
            widget.onChangeStart?.call(v);
            widget.onChanged?.call(v);
            widget.onChangeEnd?.call(v);
          },
          onHorizontalDragStart: (d) {
            final v = _dxToValue(d.localPosition.dx, w);
            HapticFeedback.selectionClick();
            setState(() {
              _dragging = true;
              _dragValue = v;
            });
            widget.onChangeStart?.call(v);
            widget.onChanged?.call(v);
          },
          onHorizontalDragUpdate: (d) {
            final v = _dxToValue(d.localPosition.dx, w);
            setState(() => _dragValue = v);
            widget.onChanged?.call(v);
          },
          onHorizontalDragEnd: (_) {
            final rawEnd = _dragValue ?? widget.value; final safeMax = widget.max > 2000 ? widget.max - 500 : widget.max; final finalV = rawEnd.clamp(widget.min, safeMax);
            setState(() {
              _dragging = false;
              _dragValue = null;
            });
            widget.onChangeEnd?.call(finalV);
          },
          onHorizontalDragCancel: () {
            setState(() {
              _dragging = false;
              _dragValue = null;
            });
          },
          child: SizedBox(
            height: widget.height,
            width: double.infinity,
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _WaveformBarPainter(
                  peaks: peaks,
                  progress: progress,
                  accent: widget.activeColor,
                  skin: widget.skin,
                  dragging: _dragging,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _WaveformBarPainter extends CustomPainter {
  const _WaveformBarPainter({
    required this.peaks,
    required this.progress,
    required this.accent,
    required this.skin,
    required this.dragging,
  });

  final List<double> peaks;
  final double progress;
  final Color accent;
  final YoinSkin skin;
  final bool dragging;

  @override
  void paint(Canvas canvas, Size size) {
    if (peaks.isEmpty || size.width <= 0 || size.height <= 0) return;

    final n = peaks.length;
    final slotW = size.width / n;
    final barW = switch (skin) { YoinSkin.monolith => (slotW * 0.28).clamp(1.4, 2.2), YoinSkin.cyber || YoinSkin.phosphor || YoinSkin.synthwave || YoinSkin.obsidianGold || YoinSkin.bloodMoon => (slotW * 0.42).clamp(1.8, 3.2), YoinSkin.hifi => (slotW * 0.64).clamp(2.2, 4.6), YoinSkin.warm => (slotW * 0.58).clamp(2.2, 4.2), YoinSkin.editorial => (slotW * 0.52).clamp(2.0, 4.0) };
    final radius = switch (skin) {
      YoinSkin.editorial => Radius.circular(barW),
      YoinSkin.warm => Radius.circular(barW * 0.65),
      YoinSkin.hifi => const Radius.circular(1.2),
      YoinSkin.monolith || YoinSkin.cyber || YoinSkin.phosphor || YoinSkin.synthwave || YoinSkin.obsidianGold || YoinSkin.bloodMoon => Radius.zero,
    };

    final playedX = size.width * progress;
    final centerY = size.height / 2;
    final maxBarH = size.height * (dragging ? 0.92 : 0.80);

    final playedPaint = Paint()
      ..color = skin == YoinSkin.monolith
          ? Colors.white
          : (skin == YoinSkin.warm ? YoinTheme.warmBrass : accent)
      ..style = PaintingStyle.fill;

    final unplayedPaint = Paint()
      ..color = (skin == YoinSkin.cyber
              ? YoinTheme.cyberCyan
              : (skin == YoinSkin.warm ? YoinTheme.warmCream : Colors.white))
          .withValues(alpha: skin == YoinSkin.monolith ? 0.22 : 0.17)
      ..style = PaintingStyle.fill;

    final glowColor = switch (skin) {
      YoinSkin.monolith => YoinTheme.monoRed,
      YoinSkin.cyber => YoinTheme.cyberMagenta,
      YoinSkin.phosphor => YoinTheme.phosphorGreen,
      YoinSkin.synthwave => YoinTheme.synthCyan,
      YoinSkin.obsidianGold => YoinTheme.gold24k,
      YoinSkin.bloodMoon => YoinTheme.bloodCrimson,
      YoinSkin.warm => YoinTheme.warmBrass,
      _ => accent,
    };

    final glowPaint = Paint()
      ..color = glowColor.withValues(alpha: dragging ? 0.48 : 0.28)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);

    for (var i = 0; i < n; i++) {
      final cx = i * slotW + slotW / 2;
      final bh = (peaks[i] * maxBarH).clamp(4.0, maxBarH);
      final rect = Rect.fromCenter(
        center: Offset(cx, centerY),
        width: barW,
        height: bh,
      );
      final rrect = RRect.fromRectAndRadius(rect, radius);
      final isPlayed = cx <= playedX;

      if (isPlayed) {
        if ((skin == YoinSkin.editorial || skin == YoinSkin.cyber) &&
            (playedX - cx).abs() < 28) {
          canvas.drawRRect(rrect, glowPaint);
        }
        if (skin == YoinSkin.cyber) {
          final frac = (i / (n - 1)).clamp(0.0, 1.0);
          playedPaint.color = Color.lerp(
            YoinTheme.cyberCyan,
            YoinTheme.cyberMagenta,
            frac,
          )!;
        }
        canvas.drawRRect(rrect, playedPaint);
      } else {
        canvas.drawRRect(rrect, unplayedPaint);
      }
    }

    // Crisp Glowing Playhead Needle
    final needleX = playedX.clamp(2.0, size.width - 2.0);
    final needleH = size.height * (dragging ? 1.0 : 0.90);
    final needleRect = Rect.fromCenter(
      center: Offset(needleX, centerY),
      width: dragging ? 3.2 : 2.2,
      height: needleH,
    );
    final needleColor = switch (skin) {
      YoinSkin.monolith => YoinTheme.monoRed,
      YoinSkin.cyber => YoinTheme.cyberMagenta,
      YoinSkin.phosphor => YoinTheme.phosphorGreen,
      YoinSkin.synthwave => YoinTheme.synthCyan,
      YoinSkin.obsidianGold => YoinTheme.gold24k,
      YoinSkin.bloodMoon => YoinTheme.bloodCrimson,
      YoinSkin.warm => YoinTheme.warmCream,
      _ => Colors.white,
    };
    canvas.drawRect(needleRect.inflate(3), glowPaint);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        needleRect,
        Radius.circular(skin == YoinSkin.monolith ? 0 : 2),
      ),
      Paint()..color = needleColor,
    );
  }

  @override
  bool shouldRepaint(covariant _WaveformBarPainter old) =>
      old.progress != progress ||
      old.accent != accent ||
      old.skin != skin ||
      old.dragging != dragging ||
      old.peaks != peaks;
}

// =============================================================================
// 5. FULL-BLEED BLURRED PARALLAX FOLDER / ALBUM HEADER (3-SKIN ARCHITECTURES)
// =============================================================================
class YoinFullBleedFolderHeader extends StatelessWidget {
  const YoinFullBleedFolderHeader({
    super.key,
    required this.folder,
    required this.trackCount,
    required this.visual,
    required this.accent,
    required this.onPlay,
    required this.onShuffle,
    this.coverPath,
    this.artistSubtitle,
    this.onAutoOrder,
    this.isResolvingOrder = false,
  });

  final YoinFolder folder;
  final int trackCount;
  final YoinVisualSettings visual;
  final Color accent;
  final VoidCallback onPlay;
  final VoidCallback onShuffle;
  final String? coverPath;
  final String? artistSubtitle;
  final VoidCallback? onAutoOrder;
  final bool isResolvingOrder;

  @override
  Widget build(BuildContext context) {
    final isMono = visual.isMonolith;
    final isHifi = visual.isHifi;
    final isMonoFont = isMono || isHifi;
    final ctrlR = YoinTheme.controlRadius(visual);
    final artR = isMono ? 0.0 : (isHifi ? 6.0 : 22.0);
    final title = YoinTheme.cleanFolderLabel(folder.name);
    final hasFileCover = coverPath != null && File(coverPath!).existsSync();

    final Widget heroBody = Padding(
      padding: EdgeInsets.fromLTRB(
        isHifi ? 14 : 14,
        isHifi ? 14 : 10,
        isHifi ? 14 : 14,
        isHifi ? 14 : 10,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: isMono ? 92 : (isHifi ? 90 : 100),
                height: isMono ? 92 : (isHifi ? 90 : 100),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(artR),
                  border: Border.all(
                    color: isMono
                        ? Colors.white
                        : (isHifi
                            ? accent.withValues(alpha: 0.65)
                            : Colors.white.withValues(alpha: 0.30)),
                    width: isMono ? 1.5 : (isHifi ? 1.4 : 1.0),
                  ),
                  boxShadow: isMono
                      ? null
                      : [
                          BoxShadow(
                            color: accent.withValues(
                              alpha: isHifi ? 0.25 : 0.42,
                            ),
                            blurRadius: isHifi ? 14 : 26,
                            offset: const Offset(0, 10),
                          ),
                        ],
                ),
                clipBehavior: Clip.antiAlias,
                child: FolderMosaicArt(
                  folder: folder,
                  accent: accent,
                  size: 100,
                  overrideCoverPath: coverPath,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (isHifi || isMono)
                          Container(
                            width: 6,
                            height: 6,
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              color: isMono ? YoinTheme.monoRed : accent,
                              shape: isMono ? BoxShape.rectangle : BoxShape.circle,
                              boxShadow: isHifi
                                  ? [
                                      BoxShadow(
                                        color: accent.withValues(alpha: 0.9),
                                        blurRadius: 6,
                                      ),
                                    ]
                                  : null,
                            ),
                          ),
                        Text(
                          isMono
                              ? '// ${(artistSubtitle != null && artistSubtitle!.trim().isNotEmpty) ? 'ALBUM ARCHIVE' : 'LOCAL INDEX'}'
                              : (isHifi
                                  ? 'FIELD DECK // ${(artistSubtitle != null && artistSubtitle!.trim().isNotEmpty) ? 'ALBUM' : 'LOCAL'}'
                                  : ((artistSubtitle != null &&
                                          artistSubtitle!.trim().isNotEmpty)
                                      ? 'Album Collection'
                                      : 'Local Library')),
                          style: TextStyle(
                            fontFamily: isMonoFont ? 'monospace' : null,
                            fontSize: 9.5,
                            letterSpacing: isMonoFont ? 1.4 : 0.3,
                            fontWeight: FontWeight.w900,
                            color: isMono ? Colors.white70 : accent,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      (isMono || isHifi) ? title.toUpperCase() : title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: isMonoFont ? 'monospace' : null,
                        fontSize: isMono ? 20.5 : (isHifi ? 19.5 : 23.5),
                        height: 1.12,
                        fontWeight: FontWeight.w900,
                        letterSpacing: isMono ? 0.8 : (isHifi ? 0.3 : -0.7),
                        color: Colors.white,
                      ),
                    ),
                    if (artistSubtitle != null &&
                        artistSubtitle!.trim().isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        isMono ? artistSubtitle!.toUpperCase() : artistSubtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: isMonoFont ? 'monospace' : null,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                      ),
                    ],
                    const SizedBox(height: 5),
                    Text(
                      isMono
                          ? '[ $trackCount ${trackCount == 1 ? 'TRK' : 'TRKS'} ]'
                          : '$trackCount ${trackCount == 1 ? 'TRACK' : 'TRACKS'}'
                              '${folder.subfolders.isNotEmpty ? ' · ${folder.subfolders.length} FOLDERS' : ''}',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10,
                        letterSpacing: 0.8,
                        fontWeight: FontWeight.w700,
                        color: Colors.white.withValues(alpha: 0.60),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                flex: 5,
                child: YoinPressScale(
                  onTap: trackCount > 0 ? onPlay : null,
                  child: Container(
                    height: 38,
                    decoration: BoxDecoration(
                      color: trackCount > 0
                          ? (isMono ? Colors.white : accent)
                          : Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(ctrlR),
                      boxShadow: (isMono || trackCount == 0)
                          ? null
                          : [
                              BoxShadow(
                                color: accent.withValues(alpha: 0.40),
                                blurRadius: 16,
                                offset: const Offset(0, 5),
                              ),
                            ],
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.play_arrow_rounded,
                            color: Colors.black, size: 20),
                        const SizedBox(width: 5),
                        Text(
                          isMonoFont ? 'PLAY ALL' : 'Play',
                          style: TextStyle(
                            fontFamily: isMonoFont ? 'monospace' : null,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: isMonoFont ? 0.8 : 0,
                            color: Colors.black,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 4,
                child: YoinPressScale(
                  onTap: trackCount > 0 ? onShuffle : null,
                  child: Container(
                    height: 38,
                    decoration: BoxDecoration(
                      color: isMono
                          ? Colors.black
                          : (isHifi
                              ? const Color(0xFF14171F)
                              : Colors.white.withValues(alpha: 0.12)),
                      borderRadius: BorderRadius.circular(ctrlR),
                      border: Border.all(
                        color: isMono
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.22),
                        width: isMono ? 1.2 : 1.0,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.shuffle_rounded,
                            color: isMono ? Colors.white : accent, size: 16.5),
                        const SizedBox(width: 5),
                        Text(
                          isMonoFont ? 'SHUFFLE' : 'Shuffle',
                          style: TextStyle(
                            fontFamily: isMonoFont ? 'monospace' : null,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: isMonoFont ? 0.7 : 0,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (onAutoOrder != null || isResolvingOrder) ...[
                const SizedBox(width: 8),
                YoinPressScale(
                  onTap: isResolvingOrder ? null : onAutoOrder,
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: isMono
                          ? Colors.black
                          : (isHifi
                              ? const Color(0xFF14171F)
                              : Colors.white.withValues(alpha: 0.12)),
                      borderRadius: BorderRadius.circular(ctrlR),
                      border: Border.all(
                        color: isMono
                            ? Colors.white
                            : accent.withValues(alpha: 0.60),
                        width: isMono ? 1.2 : 1.0,
                      ),
                    ),
                    child: Center(
                      child: isResolvingOrder
                          ? SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: accent,
                              ),
                            )
                          : Icon(
                              Icons.auto_fix_high_rounded,
                              color: isMono ? Colors.white : accent,
                              size: 18,
                            ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );

    // HI-FI: Recessed hardware chassis faceplate with 4 corner screws
    if (isHifi) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        child: YoinHardwareDeckFrame(
          visual: visual,
          accent: accent,
          inset: 6,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF2B303C), Color(0xFF1C2029)],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.20),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.48),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: heroBody,
          ),
        ),
      );
    }

    // MONO: Stark full-bleed Swiss block with crisp bottom rule
    if (isMono) {
      return Container(
        decoration: const BoxDecoration(
          color: Colors.black,
          border: Border(
            bottom: BorderSide(color: Colors.white, width: 1.5),
          ),
        ),
        child: heroBody,
      );
    }

    // CYBER: Beveled neon HUD deck header
    if (visual.isCyber) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        child: Container(
          decoration: const ShapeDecoration(
            color: Color(0xFF070E1F),
            shape: BeveledRectangleBorder(
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(14),
                bottomRight: Radius.circular(14),
              ),
              side: BorderSide(color: YoinTheme.cyberCyan, width: 1.3),
            ),
          ),
          child: heroBody,
        ),
      );
    }

    // WARM: Walnut listening-room header with brass accent rule
    if (visual.isWarm) {
      return Container(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF281B12), Color(0xFF140F0B)],
          ),
          border: Border(
            bottom: BorderSide(
              color: YoinTheme.warmBrass.withValues(alpha: 0.45),
              width: 1.2,
            ),
          ),
        ),
        child: heroBody,
      );
    }

    // LUX: Seamless alpha-dissolve blurred artwork melting into aurora mesh
    return Stack(
      children: [
        Positioned.fill(
          child: ShaderMask(
            shaderCallback: (bounds) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0.0, 0.45, 0.82, 1.0],
              colors: [
                Color(0xEEFFFFFF),
                Color(0xAAFFFFFF),
                Color(0x30FFFFFF),
                Color(0x00FFFFFF),
              ],
            ).createShader(bounds),
            blendMode: BlendMode.dstIn,
            child: ClipRect(
              child: Opacity(
                opacity: 0.72,
                child: Transform.scale(
                  scale: 1.35,
                  child: ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(
                      sigmaX: 28,
                      sigmaY: 28,
                      tileMode: TileMode.mirror,
                    ),
                    child: hasFileCover
                        ? Image.file(
                            File(coverPath!),
                            fit: BoxFit.cover,
                            cacheWidth: 256,
                          )
                        : FolderMosaicArt(
                            folder: folder,
                            accent: accent,
                            size: 160,
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
        heroBody,
      ],
    );
  }
}