import 'dart:math';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import '../../engine/native_fft_engine.dart';

class _RingFrameState extends ChangeNotifier {
  final List<double> bars = List<double>.filled(64, 0.06);
  final List<double> peaks = List<double>.filled(64, 0.06);
  double energy = 0.0;
  double pulse = 0.0;

  void stepRealFft({required bool isPlaying, required double bassBoost}) {
    final targetEnergy = isPlaying ? 1.0 : 0.0;
    energy += (targetEnergy - energy) * (isPlaying ? 0.25 : 0.12);

    final liveBands = NativeFftEngine.instance.bands.value;
    final bass = NativeFftEngine.instance.bassEnergy.value;
    final boost = 1.0 + (bassBoost / 12.0) * 0.45;
    pulse += ((bass * boost).clamp(0.0, 1.0) * energy - pulse) * 0.35;

    const count = 64;
    for (var i = 0; i < count; i++) {
      // Mirror spectrum around ring so left & right feel balanced
      final srcIdx = i < count ~/ 2 ? i * 2 : (count - 1 - i) * 2;
      final sample = liveBands[srcIdx.clamp(0, 63)];
      final target = (0.05 + sample * 1.15 * energy).clamp(0.04, 1.0);
      bars[i] += (target - bars[i]) * 0.42;

      if (bars[i] > peaks[i]) {
        peaks[i] = bars[i];
      } else {
        peaks[i] = (peaks[i] - 0.018).clamp(bars[i], 1.0);
      }
    }
    notifyListeners();
  }

  void stepFallback({
    required double timeSec,
    required bool isPlaying,
    required double trackPhase,
    required double bassFactor,
    required int seedHash,
  }) {
    final targetEnergy = isPlaying ? 1.0 : 0.0;
    energy += (targetEnergy - energy) * (isPlaying ? 0.14 : 0.09);

    final bpmFreq = 1.85 + ((seedHash % 7) * 0.16);
    final beatPhase = trackPhase * bpmFreq * 2 * pi;
    final kick = pow((0.5 + 0.5 * sin(beatPhase)), 3.2).toDouble();
    pulse = kick * energy;

    const count = 64;
    for (var i = 0; i < count; i++) {
      final symIdx = i < count ~/ 2 ? i : (count - 1 - i);
      final bandNorm = symIdx / (count / 2);
      final h1 = sin(bandNorm * 11.0 + timeSec * 4.8 + (seedHash % 13));
      final h2 = cos(bandNorm * 23.0 - trackPhase * 7.5 + i * 0.35);
      final bassWeight = (1.0 - bandNorm).clamp(0.0, 1.0);
      final rawAmp = (0.2 + 0.45 * (0.5 + 0.5 * h1) + 0.35 * (0.5 + 0.5 * h2)) *
          (0.65 + 0.65 * kick * bassWeight * bassFactor);
      final target = (0.06 + rawAmp * 0.94 * energy).clamp(0.05, 1.0);
      bars[i] += (target - bars[i]) * 0.28;
      if (bars[i] > peaks[i]) {
        peaks[i] = bars[i];
      } else {
        peaks[i] = (peaks[i] - 0.015).clamp(bars[i], 1.0);
      }
    }
    notifyListeners();
  }
}

class AudioRingVisualizer extends StatefulWidget {
  const AudioRingVisualizer({
    super.key,
    required this.child,
    required this.enabled,
    required this.isPlaying,
    required this.isCircular,
    required this.accentColor,
    required this.secondaryColor,
    required this.seed,
    required this.bassBoost,
    required this.positionNotifier,
    this.artRadius = 29,
  });

  final Widget child;
  final bool enabled;
  final bool isPlaying;
  final bool isCircular;
  final Color accentColor;
  final Color secondaryColor;
  final String seed;
  final double bassBoost;
  final ValueNotifier<Duration> positionNotifier;
  final double artRadius;

  @override
  State<AudioRingVisualizer> createState() => _AudioRingVisualizerState();
}

class _AudioRingVisualizerState extends State<AudioRingVisualizer>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _frame = _RingFrameState();
  int _lastMs = 0;

  @override
  void initState() {
    super.initState();
    if (widget.enabled) {
      NativeFftEngine.instance.ensureStarted();
    }
    _ticker = createTicker((elapsed) {
      if (!widget.enabled) return;
      final ms = elapsed.inMilliseconds;
      if (ms - _lastMs < 22) return;
      _lastMs = ms;

      if (!widget.isPlaying && _frame.energy < 0.01) return;

      if (NativeFftEngine.instance.isLive.value) {
        _frame.stepRealFft(
          isPlaying: widget.isPlaying,
          bassBoost: widget.bassBoost,
        );
      } else {
        final seedHash = widget.seed.codeUnits
            .fold<int>(19, (acc, c) => (acc * 31 + c) & 0x7FFFFFFF);
        final posSec = widget.positionNotifier.value.inMilliseconds / 1000.0;
        final bassFactor = 1.0 + (widget.bassBoost / 12.0) * 0.65;
        _frame.stepFallback(
          timeSec: ms / 1000.0,
          isPlaying: widget.isPlaying,
          trackPhase: posSec,
          bassFactor: bassFactor,
          seedHash: seedHash,
        );
      }
    })..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return Padding(
        padding: const EdgeInsets.all(22),
        child: widget.child,
      );
    }

    return RepaintBoundary(
      child: CustomPaint(
        painter: _RingVisualizerPainter(
          frame: _frame,
          isCircular: widget.isCircular,
          accentColor: widget.accentColor,
          secondaryColor: widget.secondaryColor,
          artRadius: widget.artRadius,
        ),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: widget.child,
        ),
      ),
    );
  }
}

class _RingVisualizerPainter extends CustomPainter {
  _RingVisualizerPainter({
    required this.frame,
    required this.isCircular,
    required this.accentColor,
    required this.secondaryColor,
    required this.artRadius,
  }) : super(repaint: frame);

  final _RingFrameState frame;
  final bool isCircular;
  final Color accentColor;
  final Color secondaryColor;
  final double artRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const pad = 22.0;
    const count = 64;
    const maxBarLen = 20.0;

    final auraPaint = Paint()
      ..color = accentColor.withValues(alpha: 0.14 + frame.pulse * 0.22)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6 + frame.pulse * 6;

    final innerRect = Rect.fromLTWH(
      pad - 2,
      pad - 2,
      size.width - (pad - 2) * 2,
      size.height - (pad - 2) * 2,
    );

    if (isCircular) {
      final baseR = (min(size.width, size.height) / 2) - pad + 4;
      canvas.drawCircle(center, baseR + 2, auraPaint);

      final barPaint = Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3.0;
      final dotPaint = Paint();

      for (var i = 0; i < count; i++) {
        final angle = (i / count) * 2 * pi - pi / 2;
        final amp = frame.bars[i];
        final peak = frame.peaks[i];
        final len = 3.0 + amp * maxBarLen;
        final peakLen = 4.0 + peak * maxBarLen;

        final blend = 0.5 + 0.5 * sin(angle * 2);
        final col = Color.lerp(accentColor, secondaryColor, blend) ?? accentColor;

        final cosA = cos(angle);
        final sinA = sin(angle);
        final p1 = Offset(center.dx + cosA * baseR, center.dy + sinA * baseR);
        final p2 = Offset(
          center.dx + cosA * (baseR + len),
          center.dy + sinA * (baseR + len),
        );

        barPaint.color = col.withValues(alpha: (0.38 + amp * 0.62).clamp(0.0, 1.0));
        canvas.drawLine(p1, p2, barPaint);

        if (frame.energy > 0.08) {
          final pDot = Offset(
            center.dx + cosA * (baseR + peakLen + 2.5),
            center.dy + sinA * (baseR + peakLen + 2.5),
          );
          dotPaint.color = Colors.white.withValues(alpha: 0.72 * frame.energy);
          canvas.drawCircle(pDot, 1.4, dotPaint);
        }
      }
      return;
    }

    final rrect = RRect.fromRectAndRadius(
      innerRect.inflate(3),
      Radius.circular(artRadius + 3),
    );
    canvas.drawRRect(rrect, auraPaint);

    final path = Path()..addRRect(rrect);
    final metrics = path.computeMetrics().toList();
    if (metrics.isEmpty) return;
    final metric = metrics.first;
    final totalLen = metric.length;

    final barPaint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.8;
    final dotPaint = Paint();

    for (var i = 0; i < count; i++) {
      final dist = (i / count) * totalLen;
      final tangent = metric.getTangentForOffset(dist);
      if (tangent == null) continue;

      final pos = tangent.position;
      final outVec = pos - center;
      final mag = outVec.distance;
      if (mag <= 0.001) continue;
      final dir = outVec / mag;

      final amp = frame.bars[i];
      final peak = frame.peaks[i];
      final len = 2.5 + amp * (maxBarLen - 2);
      final peakLen = 3.5 + peak * (maxBarLen - 2);

      final blend = i / count;
      final col = Color.lerp(accentColor, secondaryColor, (sin(blend * 2 * pi) + 1) / 2) ??
          accentColor;

      barPaint.color = col.withValues(alpha: (0.36 + amp * 0.64).clamp(0.0, 1.0));
      canvas.drawLine(pos, pos + dir * len, barPaint);

      if (frame.energy > 0.08) {
        dotPaint.color = Colors.white.withValues(alpha: 0.68 * frame.energy);
        canvas.drawCircle(pos + dir * (peakLen + 2.2), 1.3, dotPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _RingVisualizerPainter old) =>
      old.isCircular != isCircular ||
      old.accentColor != accentColor ||
      old.secondaryColor != secondaryColor;
}