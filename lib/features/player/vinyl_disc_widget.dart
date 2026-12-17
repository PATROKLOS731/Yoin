import 'dart:math';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import '../../engine/folder_scanner.dart';
import '../../widgets/track_thumbnail.dart';

class VinylDiscWidget extends StatefulWidget {
  const VinylDiscWidget({
    super.key,
    required this.size,
    required this.isPlaying,
    required this.accentColor,
    required this.track,
    this.artBytes,
    this.showTonearm = true,
  });

  final double size;
  final bool isPlaying;
  final Color accentColor;
  final YoinTrack track;
  final Uint8List? artBytes;
  final bool showTonearm;

  @override
  State<VinylDiscWidget> createState() => _VinylDiscWidgetState();
}

class _VinylDiscWidgetState extends State<VinylDiscWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinCtrl;

  @override
  void initState() {
    super.initState();
    _spinCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    if (widget.isPlaying) _spinCtrl.repeat();
  }

  @override
  void didUpdateWidget(covariant VinylDiscWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_spinCtrl.isAnimating) {
      _spinCtrl.repeat();
    } else if (!widget.isPlaying && _spinCtrl.isAnimating) {
      _spinCtrl.stop(canceled: false);
    }
  }

  @override
  void dispose() {
    _spinCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final labelSize = widget.size * 0.50;

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          // Rotating Vinyl Platter
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _spinCtrl,
              builder: (_, child) => Transform.rotate(
                angle: _spinCtrl.value * 2 * pi,
                child: child,
              ),
              child: Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.72),
                      blurRadius: 32,
                      offset: const Offset(0, 14),
                    ),
                  ],
                ),
                child: CustomPaint(
                  painter: _VinylGroovesPainter(accentColor: widget.accentColor),
                  child: Center(
                    child: Container(
                      width: labelSize,
                      height: labelSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: widget.accentColor.withValues(alpha: 0.55),
                          width: 2.2,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (widget.artBytes != null)
                            Image.memory(
                              widget.artBytes!,
                              fit: BoxFit.cover,
                              gaplessPlayback: true,
                            )
                          else
                            TrackThumbnail(
                              track: widget.track,
                              size: labelSize,
                              radius: labelSize / 2,
                            ),
                          // Center metal spindle hole
                          Center(
                            child: Container(
                              width: widget.size * 0.075,
                              height: widget.size * 0.075,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFF0A0B10),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.4),
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Sleek Animated Turntable Tonearm (Drops onto groove when playing!)
          if (widget.showTonearm)
            Positioned(
              top: -6,
              right: 2,
              child: IgnorePointer(
                child: AnimatedRotation(
                  turns: widget.isPlaying ? 0.065 : -0.025,
                  alignment: const Alignment(0.0, -0.78),
                  duration: const Duration(milliseconds: 520),
                  curve: Curves.easeOutCubic,
                  child: SizedBox(
                    width: 44,
                    height: widget.size * 0.48,
                    child: CustomPaint(
                      painter: _TonearmPainter(accentColor: widget.accentColor),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _VinylGroovesPainter extends CustomPainter {
  _VinylGroovesPainter({required this.accentColor});
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2;

    // Deep obsidian vinyl base
    final basePaint = Paint()
      ..shader = const RadialGradient(
        colors: [
          Color(0xFF1A1C24),
          Color(0xFF0C0D12),
          Color(0xFF050608),
        ],
        stops: [0.45, 0.78, 1.0],
      ).createShader(Rect.fromCircle(center: c, radius: r));
    canvas.drawCircle(c, r, basePaint);

    // Anisotropic dual specular light sheen across grooves
    final sheenPaint = Paint()
      ..shader = SweepGradient(
        colors: [
          Colors.transparent,
          Colors.white.withValues(alpha: 0.14),
          Colors.transparent,
          Colors.transparent,
          Colors.white.withValues(alpha: 0.11),
          Colors.transparent,
        ],
        stops: const [0.0, 0.12, 0.25, 0.50, 0.62, 0.78],
      ).createShader(Rect.fromCircle(center: c, radius: r));
    canvas.drawCircle(c, r - 1, sheenPaint);

    // Concentric micro-grooves
    final groovePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.75;

    final startR = r * 0.55;
    final endR = r * 0.96;
    const steps = 16;
    for (var i = 0; i < steps; i++) {
      final frac = i / steps;
      final gr = startR + frac * (endR - startR);
      groovePaint.color =
          Colors.white.withValues(alpha: i.isEven ? 0.08 : 0.035);
      canvas.drawCircle(c, gr, groovePaint);
    }

    // Crisp outer rim highlight
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = Colors.white.withValues(alpha: 0.18);
    canvas.drawCircle(c, r - 0.7, rimPaint);
  }

  @override
  bool shouldRepaint(covariant _VinylGroovesPainter old) =>
      old.accentColor != accentColor;
}

class _TonearmPainter extends CustomPainter {
  _TonearmPainter({required this.accentColor});
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final pivot = Offset(size.width * 0.55, size.height * 0.12);
    final elbow = Offset(size.width * 0.52, size.height * 0.74);
    final stylus = Offset(size.width * 0.22, size.height * 0.94);

    // Pivot mount
    canvas.drawCircle(
      pivot,
      11,
      Paint()..color = const Color(0xFF1A1E2E),
    );
    canvas.drawCircle(
      pivot,
      11,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = Colors.white.withValues(alpha: 0.28),
    );

    // Metallic arm shaft
    final armPath = Path()
      ..moveTo(pivot.dx, pivot.dy)
      ..lineTo(elbow.dx, elbow.dy)
      ..lineTo(stylus.dx, stylus.dy);
    canvas.drawPath(
      armPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.white.withValues(alpha: 0.82),
    );

    // Cartridge headshell + glowing accent tip
    canvas.drawCircle(
      pivot,
      4.5,
      Paint()..color = Colors.white.withValues(alpha: 0.85),
    );
    canvas.drawCircle(
      stylus,
      4.2,
      Paint()..color = accentColor,
    );
  }

  @override
  bool shouldRepaint(covariant _TonearmPainter old) =>
      old.accentColor != accentColor;
}