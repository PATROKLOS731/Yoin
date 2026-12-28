import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import '../../engine/yoin_audio_fft.dart';

class _ShaderState extends ChangeNotifier {
  double time = 0;
  double energy = 0.2;
  double bass = 0.0;
  double mid = 0.0;
  double treble = 0.0;
  Color colorA = const Color(0xFF4F46E5);
  Color colorB = const Color(0xFF0EA5E9);
  Color colorC = const Color(0xFFEC4899);

  void tick(
    double newTime,
    bool playing,
    Color targetA,
    Color targetB,
    Color targetC,
  ) {
    final fft = YoinAudioFft.instance;
    final double rawBass;
    final double rawMid;
    final double rawTreble;

    if (fft.isLive) {
      rawBass = (fft.bass * 1.25).clamp(0.0, 1.0);
      rawMid = (fft.mid * 1.20).clamp(0.0, 1.0);
      rawTreble = (fft.treble * 1.25).clamp(0.0, 1.0);
    } else if (playing) {
      rawBass = 0.16 + 0.10 * (0.5 + 0.5 * math.sin(newTime * 2.4));
      rawMid = 0.14 + 0.08 * (0.5 + 0.5 * math.cos(newTime * 1.9));
      rawTreble = 0.10 + 0.07 * (0.5 + 0.5 * math.sin(newTime * 3.1 + 1.1));
    } else {
      rawBass = 0.0;
      rawMid = 0.0;
      rawTreble = 0.0;
    }

    // Fast attack on kicks, silky exponential decay
    bass += (rawBass - bass) * (rawBass > bass ? 0.36 : 0.14);
    mid += (rawMid - mid) * (rawMid > mid ? 0.30 : 0.12);
    treble += (rawTreble - treble) * (rawTreble > treble ? 0.30 : 0.12);

    final targetEnergy = playing ? (0.72 + bass * 0.45).clamp(0.0, 1.2) : 0.14;
    energy += (targetEnergy - energy) * 0.10;
    colorA = Color.lerp(colorA, targetA, 0.07) ?? targetA;
    colorB = Color.lerp(colorB, targetB, 0.07) ?? targetB;
    colorC = Color.lerp(colorC, targetC, 0.07) ?? targetC;
    time = newTime;
    notifyListeners();
  }
}

class FluidBackground extends StatefulWidget {
  const FluidBackground({
    super.key,
    this.isPlaying = false,
    this.colorA = const Color(0xFF4F46E5),
    this.colorB = const Color(0xFF0EA5E9),
    this.colorC = const Color(0xFFEC4899),
  });

  final bool isPlaying;
  final Color colorA;
  final Color colorB;
  final Color colorC;

  @override
  State<FluidBackground> createState() => _FluidBackgroundState();
}

class _FluidBackgroundState extends State<FluidBackground>
    with SingleTickerProviderStateMixin {
  ui.FragmentShader? _shader;
  late final Ticker _ticker;
  final _shaderState = _ShaderState();
  int _lastTickMs = 0;

  @override
  void initState() {
    super.initState();
    _shaderState.colorA = widget.colorA;
    _shaderState.colorB = widget.colorB;
    _shaderState.colorC = widget.colorC;
    YoinAudioFft.instance.attach(isPlaying: widget.isPlaying);
    _loadShader();
    _ticker = createTicker((elapsed) {
      final ms = elapsed.inMilliseconds;
      // 60fps reactive shader while playing, 20fps low-power drift when paused
      final minStep = widget.isPlaying ? 16 : 48;
      if (ms - _lastTickMs < minStep) return;
      _lastTickMs = ms;
      _shaderState.tick(
        ms / 1000.0,
        widget.isPlaying,
        widget.colorA,
        widget.colorB,
        widget.colorC,
      );
    })..start();
  }

  @override
  void didUpdateWidget(covariant FluidBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying) {
      YoinAudioFft.instance.setPlaying(widget.isPlaying);
    }
  }

  Future<void> _loadShader() async {
    final program = await ui.FragmentProgram.fromAsset('shaders/yoin_mesh.frag');
    if (!mounted) return;
    setState(() => _shader = program.fragmentShader());
  }

  @override
  void dispose() {
    YoinAudioFft.instance.detach();
    _ticker.dispose();
    _shaderState.dispose();
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shader = _shader;
    if (shader == null) {
      return const ColoredBox(color: Color(0xFF07080D));
    }
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          CustomPaint(
            painter: _MeshPainter(shader: shader, state: _shaderState),
            size: Size.infinite,
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.0, 0.42, 1.0],
                colors: [
                  Color(0x8008090E),
                  Color(0xAD08090E),
                  Color(0xDB06070B),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MeshPainter extends CustomPainter {
  _MeshPainter({required this.shader, required this.state})
      : super(repaint: state);

  final ui.FragmentShader shader;
  final _ShaderState state;

  @override
  void paint(Canvas canvas, Size size) {
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, state.time)
      ..setFloat(3, state.energy)
      ..setFloat(4, state.colorA.r)
      ..setFloat(5, state.colorA.g)
      ..setFloat(6, state.colorA.b)
      ..setFloat(7, state.colorB.r)
      ..setFloat(8, state.colorB.g)
      ..setFloat(9, state.colorB.b)
      ..setFloat(10, state.colorC.r)
      ..setFloat(11, state.colorC.g)
      ..setFloat(12, state.colorC.b)
      ..setFloat(13, state.bass)
      ..setFloat(14, state.mid)
      ..setFloat(15, state.treble);

    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _MeshPainter old) => old.shader != shader;
}
