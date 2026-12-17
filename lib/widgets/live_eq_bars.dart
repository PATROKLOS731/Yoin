import 'dart:math';
import 'package:material_ui/material_ui.dart';

class LiveEqBars extends StatefulWidget {
  const LiveEqBars({
    super.key,
    required this.isPlaying,
    this.color = Colors.cyanAccent,
  });

  final bool isPlaying;
  final Color color;

  @override
  State<LiveEqBars> createState() => _LiveEqBarsState();
}

class _LiveEqBarsState extends State<LiveEqBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.isPlaying) _ctrl.repeat();
  }

  @override
  void didUpdateWidget(covariant LiveEqBars oldWidget) {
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
    return SizedBox(
      width: 18,
      height: 16,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (_, _) {
          final t = _ctrl.value * 2 * pi;
          final heights = widget.isPlaying
              ? [
                  0.35 + 0.65 * (0.5 + 0.5 * sin(t)),
                  0.35 + 0.65 * (0.5 + 0.5 * sin(t + 2.1)),
                  0.35 + 0.65 * (0.5 + 0.5 * sin(t + 4.2)),
                ]
              : [0.32, 0.55, 0.28];

          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: heights
                .map((h) => Container(
                      width: 3.5,
                      height: 16 * h,
                      decoration: BoxDecoration(
                        color: widget.color,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ))
                .toList(),
          );
        },
      ),
    );
  }
}