import 'dart:math';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import '../../engine/native_fft_engine.dart';

enum FftStripStyle { hifiLed, monolithBrutal }

class _StripState extends ChangeNotifier {
  final List<double> levels = List<double>.filled(32, 0.05);
  final List<double> peaks = List<double>.filled(32, 0.05);
  double energy = 0.0;

  void step({
    required bool isPlaying,
    required double timeSec,
    required int seedHash,
  }) {
    final targetE = isPlaying ? 1.0 : 0.0;
    energy += (targetE - energy) * (isPlaying ? 0.25 : 0.12);

    final live = NativeFftEngine.instance.isLive.value;
    final rawBands = NativeFftEngine.instance.bands.value;

    for (var i = 0; i < 32; i++) {
      double sample;
      if (live) {
        sample = ((rawBands[i * 2] + rawBands[i * 2 + 1]) * 0.55)
            .clamp(0.0, 1.0);
      } else {
        final w1 = 0.5 + 0.5 * sin(i * 0.42 + timeSec * 5.2 + (seedHash % 9));
        final w2 = 0.5 + 0.5 * cos(i * 0.85 - timeSec * 7.8);
        sample = (0.18 + 0.5 * w1 + 0.32 * w2) * (1.0 - (i / 38.0) * 0.45);
      }
      final target = (0.04 + sample * energy).clamp(0.03, 1.0);
      levels[i] += (target - levels[i]) * 0.42;
      if (levels[i] > peaks[i]) {
        peaks[i] = levels[i];
      } else {
        peaks[i] = (peaks[i] - 0.02).clamp(levels[i], 1.0);
      }
    }
    notifyListeners();
  }
}

class LiveFftBarStrip extends StatefulWidget {
  const LiveFftBarStrip({
    super.key,
    required this.isPlaying,
    required this.accentColor,
    required this.seed,
    required this.style,
    this.height = 42,
  });

  final bool isPlaying;
  final Color accentColor;
  final String seed;
  final FftStripStyle style;
  final double height;

  @override
  State<LiveFftBarStrip> createState() => _LiveFftBarStripState();
}

class _LiveFftBarStripState extends State<LiveFftBarStrip>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _state = _StripState();
  int _lastMs = 0;

  @override
  void initState() {
    super.initState();
    NativeFftEngine.instance.ensureStarted();
    _ticker = createTicker((elapsed) {
      final ms = elapsed.inMilliseconds;
      if (ms - _lastMs < 24) return;
      _lastMs = ms;
      if (!widget.isPlaying && _state.energy < 0.01) return;
      final hash = widget.seed.codeUnits
          .fold<int>(13, (a, b) => (a * 31 + b) & 0x7FFFFFFF);
      _state.step(
        isPlaying: widget.isPlaying,
        timeSec: ms / 1000.0,
        seedHash: hash,
      );
    })..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: CustomPaint(
          painter: _StripPainter(
            state: _state,
            accent: widget.accentColor,
            style: widget.style,
          ),
        ),
      ),
    );
  }
}

class _StripPainter extends CustomPainter {
  _StripPainter({
    required this.state,
    required this.accent,
    required this.style,
  }) : super(repaint: state);

  final _StripState state;
  final Color accent;
  final FftStripStyle style;

  @override
  void paint(Canvas canvas, Size size) {
    const cols = 32;
    final slot = size.width / cols;

    if (style == FftStripStyle.hifiLed) {
      const rows = 8;
      final cellH = (size.height - (rows - 1) * 2) / rows;
      final barW = (slot - 3).clamp(2.0, 8.0);
      final dimPaint = Paint()..color = Colors.white.withValues(alpha: 0.08);
      final litPaint = Paint()..color = accent;
      final hotPaint = Paint()..color = const Color(0xFFFF5500);

      for (var c = 0; c < cols; c++) {
        final litRows = (state.levels[c] * rows).round().clamp(0, rows);
        final peakRow = (state.peaks[c] * (rows - 1)).round().clamp(0, rows - 1);
        final x = c * slot + (slot - barW) / 2;

        for (var r = 0; r < rows; r++) {
          final y = size.height - ((r + 1) * cellH + r * 2);
          final rect = Rect.fromLTWH(x, y, barW, cellH);
          if (r < litRows) {
            canvas.drawRect(rect, r >= rows - 2 ? hotPaint : litPaint);
          } else if (r == peakRow && state.energy > 0.08) {
            canvas.drawRect(
              rect,
              Paint()..color = Colors.white.withValues(alpha: 0.7),
            );
          } else {
            canvas.drawRect(rect, dimPaint);
          }
        }
      }
      return;
    }

    // Monolith Brutal Spectrum: razor-sharp high-contrast vertical bars
    final barW = (slot * 0.48).clamp(1.6, 4.0);
    final barPaint = Paint()..color = Colors.white;
    final accentPaint = Paint()..color = accent;
    final basePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.22)
      ..strokeWidth = 1;

    canvas.drawLine(
      Offset(0, size.height - 0.5),
      Offset(size.width, size.height - 0.5),
      basePaint,
    );

    for (var c = 0; c < cols; c++) {
      final h = (state.levels[c] * (size.height - 4)).clamp(2.0, size.height);
      final x = c * slot + (slot - barW) / 2;
      canvas.drawRect(
        Rect.fromLTWH(x, size.height - h, barW, h),
        c < 6 ? accentPaint : barPaint,
      );
      if (state.energy > 0.08) {
        final py = size.height - (state.peaks[c] * (size.height - 4));
        canvas.drawRect(
          Rect.fromLTWH(x, py - 2, barW, 1.5),
          accentPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StripPainter old) =>
      old.accent != accent || old.style != style;
}