import 'dart:math';
import 'package:material_ui/material_ui.dart';

class WaveformSeekbar extends StatefulWidget {
  const WaveformSeekbar({
    super.key,
    required this.seed,
    required this.progress,
    required this.isPlaying,
    required this.accentColor,
    required this.onSeekFraction,
    this.pinFractions = const [],
    this.loopStartFraction,
    this.loopEndFraction,
  });

  final String seed;
  final double progress;
  final bool isPlaying;
  final Color accentColor;
  final ValueChanged<double> onSeekFraction;
  final List<double> pinFractions;
  final double? loopStartFraction;
  final double? loopEndFraction;

  @override
  State<WaveformSeekbar> createState() => _WaveformSeekbarState();
}

class _WaveformSeekbarState extends State<WaveformSeekbar> {
  double? _dragFraction;
  String? _cachedSeed;
  List<double> _cachedBars = const [];

  List<double> _barsFor(String seed) {
    if (_cachedSeed == seed && _cachedBars.isNotEmpty) return _cachedBars;
    final h = seed.codeUnits
        .fold<int>(17, (a, b) => (a * 31 + b) & 0x7FFFFFFF);
    final rng = Random(h);
    const count = 48;
    _cachedSeed = seed;
    _cachedBars = List.generate(count, (i) {
      final env = sin((i / (count - 1)) * pi);
      final raw = 0.22 + rng.nextDouble() * 0.78;
      return (raw * (0.45 + 0.55 * env)).clamp(0.18, 1.0);
    });
    return _cachedBars;
  }

  void _handleGesture(Offset localPos, double width) {
    final f = (localPos.dx / width).clamp(0.0, 1.0);
    setState(() => _dragFraction = f);
  }

  void _commit() {
    final f = _dragFraction;
    setState(() => _dragFraction = null);
    if (f != null) widget.onSeekFraction(f);
  }

  @override
  Widget build(BuildContext context) {
    final bars = _barsFor(widget.seed);
    final activeFrac = (_dragFraction ?? widget.progress).clamp(0.0, 1.0);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) {
            final f = (d.localPosition.dx / width).clamp(0.0, 1.0);
            widget.onSeekFraction(f);
          },
          onHorizontalDragStart: (d) => _handleGesture(d.localPosition, width),
          onHorizontalDragUpdate: (d) => _handleGesture(d.localPosition, width),
          onHorizontalDragEnd: (_) => _commit(),
          child: RepaintBoundary(
            child: SizedBox(
              height: 46,
              width: width,
              child: CustomPaint(
                painter: _WavePainter(
                  bars: bars,
                  progress: activeFrac,
                  accentColor: widget.accentColor,
                  pinFractions: widget.pinFractions,
                  loopStart: widget.loopStartFraction,
                  loopEnd: widget.loopEndFraction,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter({
    required this.bars,
    required this.progress,
    required this.accentColor,
    required this.pinFractions,
    this.loopStart,
    this.loopEnd,
  });

  final List<double> bars;
  final double progress;
  final Color accentColor;
  final List<double> pinFractions;
  final double? loopStart;
  final double? loopEnd;

  @override
  void paint(Canvas canvas, Size size) {
    // Draw A-B Loop / Highlight band behind waveform
    if (loopStart != null) {
      final xA = loopStart!.clamp(0.0, 1.0) * size.width;
      if (loopEnd != null && loopEnd! > loopStart!) {
        final xB = loopEnd!.clamp(0.0, 1.0) * size.width;
        final region = RRect.fromRectAndRadius(
          Rect.fromLTRB(xA, 2, xB, size.height - 2),
          const Radius.circular(8),
        );
        canvas.drawRRect(
          region,
          Paint()..color = accentColor.withValues(alpha: 0.18),
        );
        final edgePaint = Paint()
          ..color = accentColor
          ..strokeWidth = 2.0;
        canvas.drawLine(Offset(xA, 2), Offset(xA, size.height - 2), edgePaint);
        canvas.drawLine(Offset(xB, 2), Offset(xB, size.height - 2), edgePaint);
      } else {
        canvas.drawLine(
          Offset(xA, 2),
          Offset(xA, size.height - 2),
          Paint()
            ..color = accentColor
            ..strokeWidth = 2.0,
        );
      }
    }

    final count = bars.length;
    final slot = size.width / count;
    final barW = (slot * 0.56).clamp(2.2, 5.0);
    final midY = size.height / 2;

    final activePaint = Paint()..color = Colors.white;
    final inactivePaint = Paint()..color = Colors.white.withValues(alpha: 0.24);
    final headPaint = Paint()..color = accentColor;

    final headIdx = (progress * count).floor().clamp(0, count - 1);

    for (var i = 0; i < count; i++) {
      final frac = i / count;
      final h = bars[i] * (size.height - 10);
      final x = i * slot + (slot - barW) / 2;
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(x + barW / 2, midY),
          width: barW,
          height: h,
        ),
        const Radius.circular(99),
      );
      final paint = i == headIdx
          ? headPaint
          : (frac <= progress ? activePaint : inactivePaint);
      canvas.drawRRect(rect, paint);
    }

    if (pinFractions.isNotEmpty) {
      final glowPaint = Paint()
        ..color = Colors.amberAccent.withValues(alpha: 0.35);
      final dotPaint = Paint()..color = Colors.amberAccent;
      for (final f in pinFractions) {
        final px = (f.clamp(0.0, 1.0)) * size.width;
        canvas.drawCircle(Offset(px, 4), 5.5, glowPaint);
        canvas.drawCircle(Offset(px, 4), 2.8, dotPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _WavePainter old) =>
      old.progress != progress ||
      old.bars != bars ||
      old.accentColor != accentColor ||
      old.pinFractions != pinFractions ||
      old.loopStart != loopStart ||
      old.loopEnd != loopEnd;
}