import 'dart:typed_data';
import 'dart:ui';
import 'package:material_ui/material_ui.dart';

class CanvasMotionBackground extends StatefulWidget {
  const CanvasMotionBackground({
    super.key,
    required this.artBytes,
    required this.isPlaying,
  });

  final Uint8List artBytes;
  final bool isPlaying;

  @override
  State<CanvasMotionBackground> createState() => _CanvasMotionBackgroundState();
}

class _CanvasMotionBackgroundState extends State<CanvasMotionBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    if (widget.isPlaying) _ctrl.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant CanvasMotionBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_ctrl.isAnimating) {
      _ctrl.repeat(reverse: true);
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
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, _) {
        final t = Curves.easeInOutSine.transform(_ctrl.value);
        final scale = 1.12 + 0.16 * t;
        final dx = (t - 0.5) * 28;
        final dy = (0.5 - t) * 22;
        return Stack(
          fit: StackFit.expand,
          children: [
            Transform.translate(
              offset: Offset(dx, dy),
              child: Transform.scale(
                scale: scale,
                child: Image.memory(
                  widget.artBytes,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                ),
              ),
            ),
            BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 22.0, sigmaY: 22.0),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.56),
                      Colors.black.withValues(alpha: 0.48),
                      Colors.black.withValues(alpha: 0.94),
                    ],
                    stops: const [0.0, 0.45, 1.0],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}