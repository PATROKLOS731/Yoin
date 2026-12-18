import 'package:material_ui/material_ui.dart';
import 'dart:math';
import 'package:flutter/scheduler.dart';
import '../../core/theme/yoin_theme.dart';
import '../../engine/native_fft_engine.dart';

enum FftStripStyle { hifiLed, monolithBrutal, cyberNeon, warmAnalog, luxAurora }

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

    switch (style) {
      case FftStripStyle.hifiLed:
        // 3-zone studio rack LED meter: emerald -> tungsten amber -> hot orange-red
        const rows = 8;
        final cellH = (size.height - (rows - 1) * 2) / rows;
        final barW = (slot - 3).clamp(2.0, 8.0);
        final dimPaint = Paint()..color = Colors.white.withValues(alpha: 0.07);
        final lowPaint = Paint()..color = const Color(0xFF22C55E);
        final midPaint = Paint()..color = const Color(0xFFFFB020);
        final hotPaint = Paint()..color = YoinTheme.hifiOrange;
        final peakPaint = Paint()..color = Colors.white.withValues(alpha: 0.85);

        for (var c = 0; c < cols; c++) {
          final litRows = (state.levels[c] * rows).round().clamp(0, rows);
          final peakRow =
              (state.peaks[c] * (rows - 1)).round().clamp(0, rows - 1);
          final x = c * slot + (slot - barW) / 2;

          for (var r = 0; r < rows; r++) {
            final y = size.height - ((r + 1) * cellH + r * 2);
            final rect = Rect.fromLTWH(x, y, barW, cellH);
            if (r < litRows) {
              final paint = r >= rows - 2
                  ? hotPaint
                  : (r >= rows - 4 ? midPaint : lowPaint);
              canvas.drawRect(rect, paint);
            } else if (r == peakRow && state.energy > 0.08) {
              canvas.drawRect(rect, peakPaint);
            } else {
              canvas.drawRect(rect, dimPaint);
            }
          }
        }
        return;

      case FftStripStyle.cyberNeon:
        // Dual-tone cyan -> magenta neon cyberdeck spectrum with bloom & glitch caps
        final barW = (slot * 0.56).clamp(2.0, 5.0);
        final glowPaint = Paint()
          ..color = YoinTheme.cyberMagenta.withValues(alpha: 0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
        final capPaint = Paint()..color = YoinTheme.cyberCyan;
        final scanPaint = Paint()
          ..color = Colors.black.withValues(alpha: 0.45)
          ..strokeWidth = 1.2;

        for (var c = 0; c < cols; c++) {
          final h =
              (state.levels[c] * (size.height - 4)).clamp(3.0, size.height);
          final x = c * slot + (slot - barW) / 2;
          final rect = Rect.fromLTWH(x, size.height - h, barW, h);
          final t = c / (cols - 1);
          final col = Color.lerp(
            YoinTheme.cyberCyan,
            YoinTheme.cyberMagenta,
            t,
          )!;
          if (state.levels[c] > 0.45) {
            canvas.drawRect(rect.inflate(1.2), glowPaint);
          }
          canvas.drawRect(rect, Paint()..color = col);

          if (state.energy > 0.08) {
            final py = size.height - (state.peaks[c] * (size.height - 4));
            canvas.drawRect(
              Rect.fromLTWH(x - 0.5, py - 2.5, barW + 1.0, 2.0),
              capPaint,
            );
          }
        }
        for (double y = 3; y < size.height; y += 5) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), scanPaint);
        }
        return;

      case FftStripStyle.warmAnalog:
        // Vintage walnut/brass VU bars with phosphor bloom and analog dB reference lines
        final barW = (slot * 0.54).clamp(2.2, 5.2);
        final rulePaint = Paint()
          ..color = YoinTheme.warmBrass.withValues(alpha: 0.16)
          ..strokeWidth = 0.8;
        canvas.drawLine(
          Offset(0, size.height * 0.33),
          Offset(size.width, size.height * 0.33),
          rulePaint,
        );
        canvas.drawLine(
          Offset(0, size.height * 0.66),
          Offset(size.width, size.height * 0.66),
          rulePaint,
        );

        final glowPaint = Paint()
          ..color = YoinTheme.warmBrass.withValues(alpha: 0.28)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
        final grad = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            YoinTheme.warmBrass.withValues(alpha: 0.65),
            YoinTheme.warmBrass,
            YoinTheme.warmCream,
          ],
        );

        for (var c = 0; c < cols; c++) {
          final h =
              (state.levels[c] * (size.height - 4)).clamp(3.0, size.height);
          final x = c * slot + (slot - barW) / 2;
          final rect = Rect.fromLTWH(x, size.height - h, barW, h);
          final rrect = RRect.fromRectAndCorners(
            rect,
            topLeft: const Radius.circular(3),
            topRight: const Radius.circular(3),
          );
          if (state.levels[c] > 0.35) {
            canvas.drawRRect(rrect, glowPaint);
          }
          canvas.drawRRect(
            rrect,
            Paint()..shader = grad.createShader(rect),
          );
          if (state.energy > 0.08) {
            final py = size.height - (state.peaks[c] * (size.height - 4));
            canvas.drawCircle(
              Offset(x + barW / 2, py - 2.0),
              1.4,
              Paint()..color = YoinTheme.warmCream.withValues(alpha: 0.85),
            );
          }
        }
        return;

      case FftStripStyle.luxAurora:
        // Soft liquid-glass pill bars tinted with dynamic album accent
        final barW = (slot * 0.46).clamp(2.2, 4.4);
        final glowPaint = Paint()
          ..color = accent.withValues(alpha: 0.32)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9);

        for (var c = 0; c < cols; c++) {
          final h =
              (state.levels[c] * (size.height - 4)).clamp(4.0, size.height);
          final x = c * slot + (slot - barW) / 2;
          final rect = Rect.fromLTWH(x, size.height - h, barW, h);
          final rrect = RRect.fromRectAndRadius(rect, Radius.circular(barW));
          canvas.drawRRect(rrect, glowPaint);
          canvas.drawRRect(
            rrect,
            Paint()
              ..shader = LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [
                  accent.withValues(alpha: 0.35),
                  accent,
                  Colors.white.withValues(alpha: 0.90),
                ],
              ).createShader(rect),
          );
        }
        return;

      case FftStripStyle.monolithBrutal:
        // Monolith Brutal Spectrum: razor-sharp Swiss bars + signal-red bass & peaks
        final barW = (slot * 0.42).clamp(1.4, 3.6);
        final barPaint = Paint()..color = Colors.white;
        final redPaint = Paint()..color = YoinTheme.monoRed;
        final basePaint = Paint()
          ..color = Colors.white.withValues(alpha: 0.28)
          ..strokeWidth = 1;

        canvas.drawLine(
          Offset(0, size.height - 0.5),
          Offset(size.width, size.height - 0.5),
          basePaint,
        );

        for (var c = 0; c < cols; c++) {
          final h =
              (state.levels[c] * (size.height - 4)).clamp(2.0, size.height);
          final x = c * slot + (slot - barW) / 2;
          canvas.drawRect(
            Rect.fromLTWH(x, size.height - h, barW, h),
            c < 6 ? redPaint : barPaint,
          );
          if (state.energy > 0.08) {
            final py = size.height - (state.peaks[c] * (size.height - 4));
            canvas.drawRect(
              Rect.fromLTWH(x, py - 2, barW, 1.5),
              redPaint,
            );
          }
        }
        return;
    }
  }

  @override
  bool shouldRepaint(covariant _StripPainter old) =>
      old.accent != accent || old.style != style;
}