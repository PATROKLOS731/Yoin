import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

class _ShaderState extends ChangeNotifier {
  double time = 0;
  double energy = 0.2;
  Color colorA = const Color(0xFF4F46E5);
  Color colorB = const Color(0xFF0EA5E9);
  Color colorC = const Color(0xFFEC4899);

  void tick(double newTime, bool playing, Color targetA, Color targetB, Color targetC) {
    final targetEnergy = playing ? 1.0 : 0.15;
    energy += (targetEnergy - energy) * 0.08;
    colorA = Color.lerp(colorA, targetA, 0.08) ?? targetA;
    colorB = Color.lerp(colorB, targetB, 0.08) ?? targetB;
    colorC = Color.lerp(colorC, targetC, 0.08) ?? targetC;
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
    _loadShader();
    _ticker = createTicker((elapsed) {
      final ms = elapsed.inMilliseconds;
      // Throttle smooth ambient shader to ~24fps (75% less GPU work, zero setState)
      if (ms - _lastTickMs < 42) return;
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

  Future<void> _loadShader() async {
    final program = await ui.FragmentProgram.fromAsset('shaders/yoin_mesh.frag');
    if (!mounted) return;
    setState(() => _shader = program.fragmentShader());
  }

  @override
  void dispose() {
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
                  Color(0x8C08090E),
                  Color(0xB808090E),
                  Color(0xE006070B),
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
      ..setFloat(12, state.colorC.b);

    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _MeshPainter old) => old.shader != shader;
}