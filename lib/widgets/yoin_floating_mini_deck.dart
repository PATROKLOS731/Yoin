import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../core/theme/yoin_visual_settings.dart';
import '../engine/folder_scanner.dart';
import '../engine/media_name_cleaner.dart';
import '../engine/yoin_audio_fft.dart';
import 'yoin_minimal_mode.dart';
import 'yoin_tactile_chrome.dart';
import 'yoin_window_titlebar.dart';

/// Compact 412x96px always-on-top floating glass mini-pill for Windows desktop.
/// Features drag-anywhere top strip, clickable/draggable edge scrubber, live
/// 16-band mini FFT strip, scroll-wheel & click volume control, and Silent
/// Minimalistic Mode parity.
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
  bool _fftAttached = false;
  bool _showVolume = false;
  double _cachedVolume = 100.0;

  @override
  void initState() {
    super.initState();
    _cachedVolume = widget.initialVolume.clamp(0.0, 100.0);
    YoinWindowController.instance.init();
    _spinCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    _fftFallbackCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _syncAnimationsAndFft();
  }

  void _syncAnimationsAndFft() {
    final minimal = widget.visual.minimalMode;
    if (minimal) {
      if (_fftAttached) {
        YoinAudioFft.instance.detach();
        _fftAttached = false;
      }
      if (_spinCtrl.isAnimating) _spinCtrl.stop(canceled: false);
      if (_fftFallbackCtrl.isAnimating) _fftFallbackCtrl.stop(canceled: false);
      return;
    }

    if (!_fftAttached) {
      YoinAudioFft.instance.attach(isPlaying: widget.isPlaying);
      _fftAttached = true;
    } else {
      YoinAudioFft.instance.setPlaying(widget.isPlaying);
    }

    if (widget.isPlaying) {
      if (!_spinCtrl.isAnimating) _spinCtrl.repeat();
      if (!_fftFallbackCtrl.isAnimating) _fftFallbackCtrl.repeat();
    } else {
      if (_spinCtrl.isAnimating) _spinCtrl.stop(canceled: false);
      if (_fftFallbackCtrl.isAnimating) _fftFallbackCtrl.stop(canceled: false);
    }
  }

  @override
  void didUpdateWidget(covariant YoinFloatingMiniDeck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying ||
        oldWidget.visual.minimalMode != widget.visual.minimalMode) {
      _syncAnimationsAndFft();
    }
  }

  @override
  void dispose() {
    if (_fftAttached) {
      YoinAudioFft.instance.detach();
      _fftAttached = false;
    }
    _spinCtrl.dispose();
    _fftFallbackCtrl.dispose();
    super.dispose();
  }

  String _fmtDur(Duration d) {
    if (d <= Duration.zero) return '0:00';
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _handleWheelVolume(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final delta = event.scrollDelta.dy;
    if (delta.abs() < 2) return;
    final step = delta < 0 ? 5.0 : -5.0;
    final next = (_cachedVolume + step).clamp(0.0, 100.0);
    _cachedVolume = next;
    widget.onVolumeChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final minimal = widget.visual.minimalMode;
    final spec = YoinHardwareSpec.of(
      widget.visual,
      widget.accent,
      widget.shaderColors,
    );
    final isMono = minimal || spec.skin == YoinSkin.monolith;
    final track = widget.track;
    final ctrl = YoinWindowController.instance;

    final parsed = track == null
        ? null
        : MediaNameCleaner.parse(
            track.title,
            knownArtist: track.artistOverride,
          );
    final displayTitle = track == null
        ? 'No track loaded'
        : (track.artistOverride != null ? track.title : parsed!.title);
    final displayArtist = track == null
        ? 'Offline Hi-Fi'
        : (track.artistOverride ?? parsed!.artist ?? 'Local Library');

    final accent = minimal ? YoinMinimalPalette.ink : spec.accent;
    final secondary = minimal ? YoinMinimalPalette.muted : spec.secondary;
    final bgTop = minimal
        ? YoinMinimalPalette.bg
        : spec.surfaceTop.withValues(alpha: isMono ? 1.0 : 0.94);
    final bgBot = minimal
        ? YoinMinimalPalette.surface
        : spec.surfaceBottom.withValues(alpha: isMono ? 1.0 : 0.98);
    final borderCol = minimal
        ? YoinMinimalPalette.border
        : spec.borderColor.withValues(alpha: 0.72);
    final artRadius = minimal
        ? 5.0
        : (spec.skin == YoinSkin.warm ? 999.0 : spec.controlRadius.clamp(4.0, 10.0));

    return Listener(
      onPointerSignal: _handleWheelVolume,
      child: StreamBuilder<double>(
        stream: widget.volumeStream,
        initialData: widget.initialVolume,
        builder: (context, volSnap) {
          final vol = (volSnap.data ?? _cachedVolume).clamp(0.0, 100.0);
          _cachedVolume = vol;

          return Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [bgTop, bgBot],
              ),
              border: Border.all(
                color: borderCol,
                width: minimal ? 1.0 : spec.borderWidth,
              ),
            ),
            child: Stack(
              children: [
                // Ambient top-left glass color bloom (disabled in Mono & Minimal)
                if (!isMono)
                  Positioned(
                    left: -26,
                    top: -26,
                    child: IgnorePointer(
                      child: Container(
                        width: 120,
                        height: 120,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              accent.withValues(
                                alpha: widget.isPlaying ? 0.22 : 0.10,
                              ),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (!isMono)
                  const Positioned.fill(child: YoinGrainOverlay(opacity: 0.025)),
                if (!minimal && spec.showScrews)
                  const Positioned.fill(child: YoinHardwareScrews(inset: 4)),

                Column(
                  children: [
                    // 1. TOP DRAG & UTILITY STRIP (22px)
                    SizedBox(
                      height: 22,
                      child: Row(
                        children: [
                          Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.translucent,
                              onPanStart: (_) => ctrl.startDrag(),
                              onDoubleTap: widget.onExitMiniMode,
                              child: Padding(
                                padding: const EdgeInsets.only(left: 9, right: 4),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 5.5,
                                      height: 5.5,
                                      decoration: BoxDecoration(
                                        shape: isMono
                                            ? BoxShape.rectangle
                                            : BoxShape.circle,
                                        color: widget.isPlaying
                                            ? accent
                                            : (minimal
                                                ? YoinMinimalPalette.dim
                                                : spec.textMuted),
                                        boxShadow: widget.isPlaying && !isMono
                                            ? [
                                                BoxShadow(
                                                  color: accent.withValues(
                                                    alpha: 0.85,
                                                  ),
                                                  blurRadius: 6,
                                                ),
                                              ]
                                            : null,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        minimal
                                            ? 'YOIN · SILENT'
                                            : 'YOIN // ${widget.visual.skinShortLabel}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 8.5,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 1.0,
                                          color: minimal
                                              ? YoinMinimalPalette.muted
                                              : accent,
                                        ),
                                      ),
                                    ),
                                    if (!minimal) ...[
                                      const SizedBox(width: 8),
                                      _MiniGlassFftStrip(
                                        accent: accent,
                                        secondary: secondary,
                                        isPlaying: widget.isPlaying,
                                        fallbackAnim: _fftFallbackCtrl,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (track != null && !minimal)
                            _MiniPillBtn(
                              icon: widget.isFavorite
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              tooltip: widget.isFavorite
                                  ? 'Remove Favorite'
                                  : 'Add Favorite',
                              active: widget.isFavorite,
                              accent: accent,
                              muted: spec.textMuted,
                              onTap: widget.onToggleFavorite,
                            ),
                          if (!minimal)
                            _MiniPillBtn(
                              icon: Icons.auto_awesome_rounded,
                              tooltip: 'Cycle Theme',
                              accent: accent,
                              muted: spec.textMuted,
                              onTap: widget.onCycleSkin,
                            ),
                          _MiniPillBtn(
                            icon: vol <= 1
                                ? Icons.volume_off_rounded
                                : Icons.volume_up_rounded,
                            tooltip: 'Volume (${vol.round()}%) · Scroll wheel adjusts',
                            active: _showVolume,
                            accent: accent,
                            muted: minimal
                                ? YoinMinimalPalette.muted
                                : spec.textMuted,
                            onTap: () =>
                                setState(() => _showVolume = !_showVolume),
                          ),
                          ValueListenableBuilder<bool>(
                            valueListenable: ctrl.isAlwaysOnTop,
                            builder: (_, pinned, _) => _MiniPillBtn(
                              icon: pinned
                                  ? Icons.push_pin_rounded
                                  : Icons.push_pin_outlined,
                              tooltip: pinned
                                  ? 'Unpin Always-on-Top'
                                  : 'Pin Always-on-Top',
                              active: pinned,
                              accent: accent,
                              muted: minimal
                                  ? YoinMinimalPalette.muted
                                  : spec.textMuted,
                              onTap: ctrl.toggleAlwaysOnTop,
                            ),
                          ),
                          _MiniPillBtn(
                            icon: Icons.open_in_full_rounded,
                            tooltip: 'Restore Full Window',
                            accent: accent,
                            muted: minimal
                                ? YoinMinimalPalette.muted
                                : spec.textMuted,
                            onTap: widget.onExitMiniMode,
                          ),
                          const SizedBox(width: 4),
                        ],
                      ),
                    ),

                    // 2. MAIN PILL BODY (Art + Track/Volume + Transport)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(9, 2, 9, 4),
                        child: Row(
                          children: [
                            // Cover art (drag to move, double-tap to expand)
                            GestureDetector(
                              onPanStart: (_) => ctrl.startDrag(),
                              onDoubleTap: widget.onExitMiniMode,
                              child: _buildArtThumb(
                                artRadius: artRadius,
                                accent: accent,
                                isMono: isMono,
                                isWarmSpin:
                                    !minimal && spec.skin == YoinSkin.warm,
                              ),
                            ),
                            const SizedBox(width: 10),

                            // Track Info OR Inline Volume Slider
                            Expanded(
                              child: _showVolume
                                  ? _buildInlineVolume(
                                      context: context,
                                      vol: vol,
                                      accent: accent,
                                      minimal: minimal,
                                    )
                                  : GestureDetector(
                                      behavior: HitTestBehavior.translucent,
                                      onPanStart: (_) => ctrl.startDrag(),
                                      onDoubleTap: widget.onExitMiniMode,
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            displayTitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w800,
                                              color: minimal
                                                  ? YoinMinimalPalette.ink
                                                  : spec.textPrimary,
                                              letterSpacing: -0.1,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  displayArtist,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 10.2,
                                                    fontWeight: FontWeight.w500,
                                                    color: minimal
                                                        ? YoinMinimalPalette
                                                            .muted
                                                        : spec.textMuted,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              ValueListenableBuilder<Duration>(
                                                valueListenable:
                                                    widget.positionListenable,
                                                builder: (_, pos, _) =>
                                                    ValueListenableBuilder<
                                                        Duration>(
                                                  valueListenable:
                                                      widget.durationListenable,
                                                  builder: (_, dur, _) => Text(
                                                    '${_fmtDur(pos)}/${_fmtDur(dur)}',
                                                    style: TextStyle(
                                                      fontFamily: 'monospace',
                                                      fontSize: 9.0,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: (minimal
                                                              ? YoinMinimalPalette
                                                                  .muted
                                                              : accent)
                                                          .withValues(
                                                              alpha: 0.78),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                            ),

                            const SizedBox(width: 8),

                            // Compact Transport Controls
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _MiniTransportBtn(
                                  icon: Icons.skip_previous_rounded,
                                  size: 28,
                                  iconSize: 18,
                                  color: minimal
                                      ? YoinMinimalPalette.muted
                                      : spec.textPrimary.withValues(alpha: 0.85),
                                  onTap: widget.onPrev,
                                ),
                                const SizedBox(width: 4),
                                MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  child: GestureDetector(
                                    onTap: () {
                                      HapticFeedback.lightImpact();
                                      widget.onTogglePlay();
                                    },
                                    child: Container(
                                      width: 34,
                                      height: 34,
                                      decoration: BoxDecoration(
                                        shape: isMono
                                            ? BoxShape.rectangle
                                            : BoxShape.circle,
                                        borderRadius: isMono
                                            ? BorderRadius.circular(
                                                minimal ? 17 : 2,
                                              )
                                            : null,
                                        color: accent,
                                        boxShadow: widget.isPlaying && !isMono
                                            ? [
                                                BoxShadow(
                                                  color: accent.withValues(
                                                    alpha: 0.45,
                                                  ),
                                                  blurRadius: 12,
                                                ),
                                              ]
                                            : null,
                                      ),
                                      child: Icon(
                                        widget.isPlaying
                                            ? Icons.pause_rounded
                                            : Icons.play_arrow_rounded,
                                        size: 20,
                                        color: minimal
                                            ? YoinMinimalPalette.bg
                                            : Colors.black,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                _MiniTransportBtn(
                                  icon: Icons.skip_next_rounded,
                                  size: 28,
                                  iconSize: 18,
                                  color: minimal
                                      ? YoinMinimalPalette.muted
                                      : spec.textPrimary.withValues(alpha: 0.85),
                                  onTap: widget.onNext,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),

                    // 3. BOTTOM CLICKABLE/DRAGGABLE GLASS SCRUBBER (6px hit bar)
                    _MiniEdgeScrubber(
                      positionListenable: widget.positionListenable,
                      durationListenable: widget.durationListenable,
                      onSeek: widget.onSeek,
                      accent: accent,
                      secondary: secondary,
                      minimal: minimal,
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildArtThumb({
    required double artRadius,
    required Color accent,
    required bool isMono,
    required bool isWarmSpin,
  }) {
    final child = Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: const Color(0xFF0C0E14),
        borderRadius: BorderRadius.circular(artRadius),
        border: Border.all(
          color: isMono
              ? Colors.white.withValues(alpha: 0.16)
              : accent.withValues(alpha: widget.isPlaying ? 0.65 : 0.28),
          width: 1.0,
        ),
        boxShadow: widget.isPlaying && !isMono
            ? [
                BoxShadow(
                  color: accent.withValues(alpha: 0.25),
                  blurRadius: 10,
                ),
              ]
            : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: widget.artBytes != null
          ? Image.memory(
              widget.artBytes!,
              fit: BoxFit.cover,
              gaplessPlayback: true,
            )
          : Center(
              child: Icon(
                Icons.music_note_rounded,
                size: 20,
                color: accent.withValues(alpha: 0.7),
              ),
            ),
    );

    if (!isWarmSpin) return child;
    return RotationTransition(turns: _spinCtrl, child: child);
  }

  Widget _buildInlineVolume({
    required BuildContext context,
    required double vol,
    required Color accent,
    required bool minimal,
  }) {
    return Row(
      children: [
        Text(
          'VOL ${vol.round().toString().padLeft(3, ' ')}%',
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
            color: minimal ? YoinMinimalPalette.muted : accent,
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2.5,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
              activeTrackColor: accent,
              inactiveTrackColor: Colors.white.withValues(alpha: 0.16),
              thumbColor: Colors.white,
            ),
            child: Slider(
              value: vol,
              min: 0,
              max: 100,
              onChanged: widget.onVolumeChanged,
            ),
          ),
        ),
      ],
    );
  }
}

class _MiniPillBtn extends StatelessWidget {
  const _MiniPillBtn({
    required this.icon,
    required this.tooltip,
    required this.accent,
    required this.muted,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final Color accent;
  final Color muted;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: 24,
            height: 22,
            child: Center(
              child: Icon(
                icon,
                size: 13.5,
                color: active ? accent : muted.withValues(alpha: 0.85),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniTransportBtn extends StatelessWidget {
  const _MiniTransportBtn({
    required this.icon,
    required this.size,
    required this.iconSize,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final double size;
  final double iconSize;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: SizedBox(
          width: size,
          height: size,
          child: Center(child: Icon(icon, size: iconSize, color: color)),
        ),
      ),
    );
  }
}

class _MiniEdgeScrubber extends StatelessWidget {
  const _MiniEdgeScrubber({
    required this.positionListenable,
    required this.durationListenable,
    required this.onSeek,
    required this.accent,
    required this.secondary,
    required this.minimal,
  });

  final ValueListenable<Duration> positionListenable;
  final ValueListenable<Duration> durationListenable;
  final ValueChanged<Duration> onSeek;
  final Color accent;
  final Color secondary;
  final bool minimal;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Duration>(
      valueListenable: positionListenable,
      builder: (_, pos, _) => ValueListenableBuilder<Duration>(
        valueListenable: durationListenable,
        builder: (_, dur, _) {
          final maxMs = dur.inMilliseconds > 0 ? dur.inMilliseconds : 1;
          final frac = (pos.inMilliseconds / maxMs).clamp(0.0, 1.0);

          return LayoutBuilder(
            builder: (_, box) {
              void seekAt(double dx) {
                if (dur <= Duration.zero || box.maxWidth <= 0) return;
                final f = (dx / box.maxWidth).clamp(0.0, 1.0);
                onSeek(Duration(milliseconds: (maxMs * f).round()));
              }

              return MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => seekAt(d.localPosition.dx),
                  onHorizontalDragUpdate: (d) => seekAt(d.localPosition.dx),
                  child: SizedBox(
                    height: 6,
                    width: double.infinity,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        height: 3.0,
                        width: double.infinity,
                        color: minimal
                            ? YoinMinimalPalette.border
                            : Colors.white.withValues(alpha: 0.10),
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: frac,
                          child: Container(
                            height: 3.0,
                            decoration: BoxDecoration(
                              gradient: minimal
                                  ? null
                                  : LinearGradient(colors: [accent, secondary]),
                              color: minimal ? YoinMinimalPalette.ink : null,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _MiniGlassFftStrip extends StatelessWidget {
  const _MiniGlassFftStrip({
    required this.accent,
    required this.secondary,
    required this.isPlaying,
    required this.fallbackAnim,
  });

  final Color accent;
  final Color secondary;
  final bool isPlaying;
  final Animation<double> fallbackAnim;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: 56,
        height: 12,
        child: ListenableBuilder(
          listenable: Listenable.merge([YoinAudioFft.instance, fallbackAnim]),
          builder: (_, _) => CustomPaint(
            size: const Size(56, 12),
            painter: _MiniGlassFftPainter(
              fft: YoinAudioFft.instance,
              accent: accent,
              secondary: secondary,
              isPlaying: isPlaying,
              phase: fallbackAnim.value * math.pi * 2,
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniGlassFftPainter extends CustomPainter {
  _MiniGlassFftPainter({
    required this.fft,
    required this.accent,
    required this.secondary,
    required this.isPlaying,
    required this.phase,
  });

  final YoinAudioFft fft;
  final Color accent;
  final Color secondary;
  final bool isPlaying;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    const count = 14;
    const gap = 1.5;
    final barW = ((size.width - gap * (count - 1)) / count).clamp(1.5, 4.0);

    for (var i = 0; i < count; i++) {
      final frac = i / (count - 1);
      double v;
      if (fft.isLive) {
        final idx = (i * 4).clamp(0, fft.bands.length - 1);
        v = fft.bands[idx].clamp(0.10, 1.0);
      } else if (isPlaying) {
        v = (0.18 +
                0.62 *
                    (0.5 + 0.5 * math.sin(phase * 1.6 + i * 0.55)) *
                    math.sin(frac * math.pi))
            .clamp(0.12, 0.92);
      } else {
        v = 0.12;
      }

      final bh = (size.height * v).clamp(1.6, size.height);
      final x = i * (barW + gap);
      final col = Color.lerp(accent, secondary, frac) ?? accent;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, size.height - bh, barW, bh),
          const Radius.circular(1),
        ),
        Paint()..color = col.withValues(alpha: isPlaying ? 0.90 : 0.35),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MiniGlassFftPainter old) => true;
}
