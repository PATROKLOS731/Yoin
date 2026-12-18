import 'dart:async';
import 'package:material_ui/material_ui.dart';

class YoinMarqueeText extends StatefulWidget {
  const YoinMarqueeText({
    super.key,
    required this.text,
    required this.style,
    this.velocity = 34.0,
    this.pauseDuration = const Duration(milliseconds: 2200),
    this.gap = 42.0,
  });

  final String text;
  final TextStyle style;
  final double velocity;
  final Duration pauseDuration;
  final double gap;

  @override
  State<YoinMarqueeText> createState() => _YoinMarqueeTextState();
}

class _YoinMarqueeTextState extends State<YoinMarqueeText> {
  final _ctrl = ScrollController();
  Timer? _pauseTimer;
  int _cycleToken = 0;

  @override
  void initState() {
    super.initState();
    _restartCycle();
  }

  @override
  void didUpdateWidget(covariant YoinMarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text || oldWidget.style != widget.style) {
      _restartCycle();
    }
  }

  void _restartCycle() {
    _pauseTimer?.cancel();
    final token = ++_cycleToken;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || token != _cycleToken) return;
      if (_ctrl.hasClients) _ctrl.jumpTo(0.0);
      _scheduleLoop(token);
    });
  }

  void _scheduleLoop(int token) {
    _pauseTimer?.cancel();
    _pauseTimer = Timer(widget.pauseDuration, () async {
      if (!mounted || token != _cycleToken || !_ctrl.hasClients) return;
      final maxExtent = _ctrl.position.maxScrollExtent;
      if (maxExtent <= 2.0) return;

      final ms = ((maxExtent / widget.velocity) * 1000).round().clamp(1500, 30000);
      try {
        await _ctrl.animateTo(
          maxExtent,
          duration: Duration(milliseconds: ms),
          curve: Curves.linear,
        );
      } catch (_) {
        return;
      }

      if (!mounted || token != _cycleToken) return;
      _pauseTimer = Timer(const Duration(milliseconds: 900), () {
        if (!mounted || token != _cycleToken || !_ctrl.hasClients) return;
        _ctrl.jumpTo(0.0);
        _scheduleLoop(token);
      });
    });
  }

  @override
  void dispose() {
    _cycleToken++;
    _pauseTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final tp = TextPainter(
          text: TextSpan(text: widget.text, style: widget.style),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();

        // Fits cleanly -> zero marquee overhead
        if (tp.width <= constraints.maxWidth) {
          return Text(
            widget.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: widget.style,
          );
        }

        return ShaderMask(
          shaderCallback: (bounds) => const LinearGradient(
            colors: [
              Colors.transparent,
              Colors.white,
              Colors.white,
              Colors.transparent,
            ],
            stops: [0.0, 0.012, 0.93, 1.0],
          ).createShader(bounds),
          blendMode: BlendMode.dstIn,
          child: SingleChildScrollView(
            controller: _ctrl,
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            child: Row(
              children: [
                Text(widget.text, maxLines: 1, style: widget.style),
                SizedBox(width: widget.gap),
                Text(widget.text, maxLines: 1, style: widget.style),
                SizedBox(width: widget.gap),
              ],
            ),
          ),
        );
      },
    );
  }
}