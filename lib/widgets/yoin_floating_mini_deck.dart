import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import '../core/theme/yoin_theme.dart';
import '../core/theme/yoin_visual_settings.dart';
import '../engine/folder_scanner.dart';
import '../engine/yoin_audio_fft.dart';
import 'yoin_tactile_chrome.dart';
import 'yoin_window_titlebar.dart';

/// Compact 412x96px always-on-top floating hardware deck for Windows desktop.
class YoinFloatingMiniDeck extends StatefulWidget {
  const YoinFloatingMiniDeck({
    super.key,
    required this.track,
    required this.artBytes,
    required this.shaderColors,
    required this.visual,
    required this.accent,
    required this.isPlaying,
    required this.isFavorite,
    required this.positionListenable,
    required this.durationListenable,
    required this.volumeStream,
    required this.initialVolume,
    required this.onVolumeChanged,
    required this.onTogglePlay,
    required this.onNext,
    required this.onPrev,
    required this.onSeek,
    required this.onToggleFavorite,
    required this.onCycleSkin,
    required this.onExitMiniMode,
  });

  final YoinTrack? track;
  final Uint8List? artBytes;
  final List<Color> shaderColors;
  final YoinVisualSettings visual;
  final Color accent;
  final bool isPlaying;
  final bool isFavorite;
  final ValueListenable<Duration> positionListenable;
  final ValueListenable<Duration> durationListenable;
  final Stream<double> volumeStream;
  final double initialVolume;
  final ValueChanged<double> onVolumeChanged;
  final VoidCallback onTogglePlay;
  final VoidCallback onNext;
  final VoidCallback onPrev;
  final ValueChanged<Duration> onSeek;
  final VoidCallback onToggleFavorite;
  final VoidCallback onCycleSkin;
  final VoidCallback onExitMiniMode;

  @override
  State<YoinFloatingMiniDeck> createState() => _YoinFloatingMiniDeckState();
}

class _YoinFloatingMiniDeckState extends State<YoinFloatingMiniDeck>
    with TickerProviderStateMixin {
  late final AnimationController _spinCtrl;
  late final AnimationController _fftFallbackCtrl;

  @override
  void initState() {
    super.initState();
    YoinWindowController.instance.init();
    YoinAudioFft.instance.attach(isPlaying: widget.isPlaying);
    _spinCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();
    _fftFallbackCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
  }

  @override
  void didUpdateWidget(covariant YoinFloatingMiniDeck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying) {
      YoinAudioFft.instance.setPlaying(widget.isPlaying);
    }
  }

  @override
  void dispose() {
    YoinAudioFft.instance.detach();
    _spinCtrl.dispose();
    _fftFallbackCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spec = YoinHardwareSpec.of(
      widget.visual,
      widget.accent,
      widget.shaderColors,
    );
    final isMono = spec.skin == YoinSkin.monolith;
    final track = widget.track;
    final artR = spec.skin == YoinSkin.warm ? 999.0 : spec.controlRadius;
    final ctrl = YoinWindowController.instance;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            spec.surfaceTop.withValues(alpha: isMono ? 1.0 : 0.96),
            spec.surfaceBottom.withValues(alpha: isMono ? 1.0 : 0.99),
          ],
        ),
        border: Border.all(
          color: spec.borderColor.withValues(alpha: 0.78),
          width: spec.borderWidth,
        ),
      ),
      child: Stack(
        children: [
          if (!isMono) const Positioned.fill(child: YoinGrainOverlay(opacity: 0.028)),
          if (spec.showScrews)
            const Positioned.fill(child: YoinHardwareScrews(inset: 4)),
          Column(
            children: [
              // 1. TOP DRAG & UTILITY STRIP (24px)
              SizedBox(
                height: 24,
                child: Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onPanStart: (_) => ctrl.startDrag(),
                        onDoubleTap: widget.onExitMiniMode,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 10, right: 6),
                          child: Row(
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  shape: isMono
                                      ? BoxShape.rectangle
                                      : BoxShape.circle,
                                  color: widget.isPlaying
                                      ? spec.accent
                                      : spec.textMuted,
                                  boxShadow: widget.isPlaying && !isMono
                                      ? [
                                          BoxShadow(
                                            color: spec.accent
                                                .withValues(alpha: 0.85),
                                            blurRadius: 6,
                                          ),
                                        ]
                                      : null,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'YOIN // ${widget.visual.skinShortLabel}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 8.8,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 1.1,
                                    color: spec.accent,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              _MiniDeckFftBars(
                                spec: spec,
                                isPlaying: widget.isPlaying,
                                fallbackAnim: _fftFallbackCtrl,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (track != null)
                      _MiniCaptionBtn(
                        icon: widget.isFavorite
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        tooltip: widget.isFavorite
                            ? 'Remove Favorite'
                            : 'Add to Favorites',
                        active: widget.isFavorite,
                        spec: spec,
                        onTap: widget.onToggleFavorite,
                      ),
                    _MiniCaptionBtn(
                      icon: Icons.auto_awesome_rounded,
                      tooltip: 'Switch Theme',
                      spec: spec,
                      onTap: widget.onCycleSkin,
                    ),
                    ValueListenableBuilder<bool>(
                      valueListenable: ctrl.isAlwaysOnTop,
                      builder: (_, pinned, _) => _MiniCaptionBtn(
                        icon: pinned
                            ? Icons.push_pin_rounded
                            : Icons.push_pin_outlined,
                        tooltip: pinned
                            ? 'Unpin Always-on-Top'
                            : 'Pin Always-on-Top',
                        active: pinned,
                        spec: spec,
                        onTap: ctrl.toggleAlwaysOnTop,
                      ),
                    ),
                    _MiniCaptionBtn(
                      icon: Icons.open_in_full_rounded,
                      tooltip: 'Restore Full Window',
                      spec: spec,
                      onTap: widget.onExitMiniMode,
                    ),
                    _MiniCaptionBtn(
                      icon: Icons.close_rounded,
                      tooltip: 'Hide to System Tray',
                      isClose: true,
                      spec: spec,
                      onTap: ctrl.close,
                    ),
                  ],
                ),
              ),

              Divider(
                height: 1,
                thickness: 0.8,
                color: spec.borderColor.withValues(alpha: 0.35),
              ),

              // 2. MAIN HARDWARE PLAYBACK ROW
              Expanded(
                child: LayoutBuilder(
                  builder: (_, box) {
                    final showKnob = box.maxWidth >= 355;
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        children: [
                          // Spinning / Bass-Reactive Album Art
                          GestureDetector(
                            onTap: widget.onExitMiniMode,
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: AnimatedBuilder(
                                animation: Listenable.merge(
                                  [_spinCtrl, YoinAudioFft.instance],
                                ),
                                builder: (_, child) {
                                  final fft = YoinAudioFft.instance;
                                  final bass = fft.isLive ? fft.bass : 0.0;
                                  final m = Matrix4.identity();
                                  if (spec.skin == YoinSkin.warm &&
                                      widget.isPlaying) {
                                    m.rotateZ(_spinCtrl.value * 2 * math.pi);
                                  }
                                  return Transform(
                                    transform: m,
                                    alignment: Alignment.center,
                                    child: Container(
                                      width: 44,
                                      height: 44,
                                      clipBehavior: Clip.antiAlias,
                                      decoration: BoxDecoration(
                                        borderRadius:
                                            BorderRadius.circular(artR),
                                        color:
                                            spec.accent.withValues(alpha: 0.14),
                                        border: Border.all(
                                          color: spec.accent.withValues(
                                            alpha: 0.55 + bass * 0.4,
                                          ),
                                          width: 1.1,
                                        ),
                                        boxShadow: isMono
                                            ? null
                                            : [
                                                BoxShadow(
                                                  color: spec.accent.withValues(
                                                    alpha: widget.isPlaying
                                                        ? (0.20 + bass * 0.35)
                                                        : 0.06,
                                                  ),
                                                  blurRadius: 12 + bass * 10,
                                                ),
                                              ],
                                      ),
                                      child: child,
                                    ),
                                  );
                                },
                                child: widget.artBytes != null
                                    ? Image.memory(
                                        widget.artBytes!,
                                        fit: BoxFit.cover,
                                        gaplessPlayback: true,
                                      )
                                    : Icon(
                                        Icons.music_note_rounded,
                                        color: spec.accent,
                                        size: 20,
                                      ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),

                          // Track Title + Artist (Draggable Area)
                          Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.translucent,
                              onPanStart: (_) => ctrl.startDrag(),
                              onDoubleTap: widget.onExitMiniMode,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    track == null
                                        ? 'NO TRACK LOADED'
                                        : (spec.uppercaseHeaders
                                            ? track.title.toUpperCase()
                                            : track.title),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: spec.titleFontFamily,
                                      fontSize: 12.2,
                                      fontWeight: FontWeight.w800,
                                      color: spec.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    track?.artistOverride ?? 'Yoin Hi-Fi',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: spec.fontFamily,
                                      fontSize: 10.2,
                                      color: spec.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),

                          // Tactile Transport Buttons
                          YoinMechanicalButton(
                            icon: Icons.skip_previous_rounded,
                            spec: spec,
                            size: 28,
                            iconSize: 17,
                            tooltip: 'Previous',
                            onTap: widget.onPrev,
                          ),
                          const SizedBox(width: 5),
                          YoinMechanicalButton(
                            icon: widget.isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            primary: true,
                            spec: spec,
                            size: 34,
                            iconSize: 20,
                            tooltip: 'Play / Pause',
                            onTap: widget.onTogglePlay,
                          ),
                          const SizedBox(width: 5),
                          YoinMechanicalButton(
                            icon: Icons.skip_next_rounded,
                            spec: spec,
                            size: 28,
                            iconSize: 17,
                            tooltip: 'Next',
                            onTap: widget.onNext,
                          ),

                          if (showKnob) ...[
                            const SizedBox(width: 8),
                            StreamBuilder<double>(
                              stream: widget.volumeStream,
                              initialData: widget.initialVolume,
                              builder: (_, snap) => YoinRotaryVolumeKnob(
                                volume: (snap.data ?? widget.initialVolume)
                                    .clamp(0.0, 100.0),
                                spec: spec,
                                onChanged: widget.onVolumeChanged,
                                size: 28,
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),

              // 3. RAZOR INTERACTIVE BOTTOM SCRUBBER (8px)
              _MiniRazorScrubber(
                positionListenable: widget.positionListenable,
                durationListenable: widget.durationListenable,
                spec: spec,
                onSeek: widget.onSeek,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniCaptionBtn extends StatefulWidget {
  const _MiniCaptionBtn({
    required this.icon,
    required this.tooltip,
    required this.spec,
    required this.onTap,
    this.active = false,
    this.isClose = false,
  });

  final IconData icon;
  final String tooltip;
  final YoinHardwareSpec spec;
  final VoidCallback onTap;
  final bool active;
  final bool isClose;

  @override
  State<_MiniCaptionBtn> createState() => _MiniCaptionBtnState();
}

class _MiniCaptionBtnState extends State<_MiniCaptionBtn> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.spec;
    final bg = _hover
        ? (widget.isClose
            ? const Color(0xFFE81123)
            : s.accent.withValues(alpha: 0.20))
        : Colors.transparent;
    final fg = _hover
        ? (widget.isClose ? Colors.white : s.accent)
        : (widget.active ? s.accent : s.textPrimary.withValues(alpha: 0.64));

    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 450),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Container(
            width: 28,
            height: 24,
            color: bg,
            child: Icon(widget.icon, size: 12.5, color: fg),
          ),
        ),
      ),
    );
  }
}

class _MiniDeckFftBars extends StatelessWidget {
  const _MiniDeckFftBars({
    required this.spec,
    required this.isPlaying,
    required this.fallbackAnim,
  });

  final YoinHardwareSpec spec;
  final bool isPlaying;
  final Animation<double> fallbackAnim;

  @override
  Widget build(BuildContext context) {
    final fft = YoinAudioFft.instance;
    final isSquare = spec.skin == YoinSkin.monolith ||
        spec.skin == YoinSkin.hifi ||
        spec.skin == YoinSkin.phosphor;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: Listenable.merge([fallbackAnim, fft]),
        builder: (_, _) {
          final live = fft.isLive;
          return Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(8, (i) {
              final double h;
              if (live) {
                final bIdx = (i * 7).clamp(0, YoinAudioFft.bandCount - 1);
                h = (2.5 + fft.bands[bIdx] * 10.5).clamp(2.5, 13.0);
              } else {
                final p = fallbackAnim.value * 2 * math.pi + i * 0.8;
                h = isPlaying ? (3.0 + math.sin(p).abs() * 9.0) : 2.5;
              }
              final c = Color.lerp(spec.accent, spec.secondary, i / 7.0)!;
              return Container(
                width: 2.2,
                height: h,
                margin: const EdgeInsets.symmetric(horizontal: 1.0),
                decoration: BoxDecoration(
                  color: c.withValues(alpha: (isPlaying || live) ? 0.92 : 0.24),
                  borderRadius: BorderRadius.circular(isSquare ? 0 : 1.5),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}

class _MiniRazorScrubber extends StatefulWidget {
  const _MiniRazorScrubber({
    required this.positionListenable,
    required this.durationListenable,
    required this.spec,
    required this.onSeek,
  });

  final ValueListenable<Duration> positionListenable;
  final ValueListenable<Duration> durationListenable;
  final YoinHardwareSpec spec;
  final ValueChanged<Duration> onSeek;

  @override
  State<_MiniRazorScrubber> createState() => _MiniRazorScrubberState();
}

class _MiniRazorScrubberState extends State<_MiniRazorScrubber> {
  double? _dragFrac;
  bool _hover = false;

  void _seekAt(double dx, double width, Duration total) {
    if (width <= 0 || total <= Duration.zero) return;
    final f = (dx / width).clamp(0.0, 1.0);
    setState(() => _dragFrac = f);
    widget.onSeek(Duration(milliseconds: (total.inMilliseconds * f).round()));
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Duration>(
      valueListenable: widget.durationListenable,
      builder: (_, total, _) => ValueListenableBuilder<Duration>(
        valueListenable: widget.positionListenable,
        builder: (_, pos, _) {
          final totMs = total.inMilliseconds;
          final live =
              totMs > 0 ? (pos.inMilliseconds / totMs).clamp(0.0, 1.0) : 0.0;
          final frac = _dragFrac ?? live;

          return LayoutBuilder(
            builder: (_, box) => MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => setState(() => _hover = true),
              onExit: (_) => setState(() => _hover = false),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) =>
                    _seekAt(d.localPosition.dx, box.maxWidth, total),
                onTapUp: (_) => setState(() => _dragFrac = null),
                onHorizontalDragStart: (d) =>
                    _seekAt(d.localPosition.dx, box.maxWidth, total),
                onHorizontalDragUpdate: (d) =>
                    _seekAt(d.localPosition.dx, box.maxWidth, total),
                onHorizontalDragEnd: (_) => setState(() => _dragFrac = null),
                child: SizedBox(
                  height: 8,
                  width: double.infinity,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      height: (_hover || _dragFrac != null) ? 5.0 : 3.0,
                      width: double.infinity,
                      color: Colors.white.withValues(alpha: 0.10),
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: frac,
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: widget.spec.skin == YoinSkin.monolith
                                  ? const [Colors.white, YoinTheme.monoRed]
                                  : [widget.spec.accent, widget.spec.secondary],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}