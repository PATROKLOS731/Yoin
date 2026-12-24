import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import '../core/theme/yoin_theme.dart';
import '../core/theme/yoin_visual_settings.dart';
import '../engine/folder_scanner.dart';
import '../engine/yoin_audio_fft.dart';
import 'track_thumbnail.dart';
import 'yoin_tactile_chrome.dart';
import 'yoin_theme_fx_overlay.dart';

enum _MobileStageTab { stage, lyrics, queue }

class YoinMobileFullPlayer extends StatefulWidget {
  const YoinMobileFullPlayer({
    super.key,
    required this.track,
    required this.title,
    required this.subtitle,
    required this.folderLabel,
    required this.artBytes,
    required this.shaderColors,
    required this.isPlaying,
    required this.isShuffle,
    required this.repeatMode,
    required this.isFavorite,
    required this.accent,
    required this.secondaryAccent,
    required this.visual,
    required this.queue,
    required this.currentIndex,
    required this.positionListenable,
    required this.durationListenable,
    required this.onTogglePlay,
    required this.onNext,
    required this.onPrev,
    required this.onSeek,
    required this.onToggleShuffle,
    required this.onCycleRepeat,
    required this.onToggleFavorite,
    required this.onSelectQueueIndex,
    required this.onCycleSkin,
    required this.onCollapse,
    required this.onOpenTools,
    required this.onOpenSyncEditor,
    required this.lyricsWidget,
    this.immersiveLyricsBuilder,
  });

  final YoinTrack track;
  final String title;
  final String subtitle;
  final String folderLabel;
  final Uint8List? artBytes;
  final List<Color> shaderColors;
  final bool isPlaying;
  final bool isShuffle;
  final PlaylistMode repeatMode;
  final bool isFavorite;
  final Color accent;
  final Color secondaryAccent;
  final YoinVisualSettings visual;
  final List<YoinTrack> queue;
  final int currentIndex;
  final ValueListenable<Duration> positionListenable;
  final ValueListenable<Duration> durationListenable;
  final VoidCallback onTogglePlay;
  final VoidCallback onNext;
  final VoidCallback onPrev;
  final ValueChanged<Duration> onSeek;
  final VoidCallback onToggleShuffle;
  final VoidCallback onCycleRepeat;
  final VoidCallback onToggleFavorite;
  final ValueChanged<int> onSelectQueueIndex;
  final VoidCallback onCycleSkin;
  final VoidCallback onCollapse;
  final VoidCallback onOpenTools;
  final VoidCallback onOpenSyncEditor;
  final Widget lyricsWidget;
  final Widget Function(VoidCallback onExit)? immersiveLyricsBuilder;

  @override
  State<YoinMobileFullPlayer> createState() => _YoinMobileFullPlayerState();
}

class _YoinMobileFullPlayerState extends State<YoinMobileFullPlayer>
    with TickerProviderStateMixin {
  late final AnimationController _fastAnim;
  late final AnimationController _slowAnim;
  final ScrollController _queueScroll = ScrollController();
  _MobileStageTab _tab = _MobileStageTab.stage;
  bool _immersiveLyrics = false;

  @override
  void initState() {
    super.initState();
    YoinAudioFft.instance.attach(isPlaying: widget.isPlaying);
    _fastAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();
    _slowAnim = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 16),
    )..repeat();
  }

  @override
  void didUpdateWidget(covariant YoinMobileFullPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying) {
      YoinAudioFft.instance.setPlaying(widget.isPlaying);
    }
  }

  @override
  void dispose() {
    YoinAudioFft.instance.detach();
    _fastAnim.dispose();
    _slowAnim.dispose();
    _queueScroll.dispose();
    super.dispose();
  }

  void _selectTab(_MobileStageTab next) {
    if (_tab == next) return;
    HapticFeedback.selectionClick();
    setState(() => _tab = next);
    if (next == _MobileStageTab.queue && widget.currentIndex > 2) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_queueScroll.hasClients) {
          final target = ((widget.currentIndex - 2) * 58.0)
              .clamp(0.0, _queueScroll.position.maxScrollExtent);
          _queueScroll.animateTo(
            target,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
  }

  Widget _buildArtCore(double artSize, double radius, YoinHardwareSpec spec) {
    final skin = spec.skin;
    return GestureDetector(
      onHorizontalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0.0;
        if (v < -340) {
          HapticFeedback.lightImpact();
          widget.onNext();
        } else if (v > 340) {
          HapticFeedback.lightImpact();
          widget.onPrev();
        }
      },
      child: AnimatedBuilder(
        animation: Listenable.merge([_fastAnim, _slowAnim, YoinAudioFft.instance]),
        builder: (_, child) {
          final fft = YoinAudioFft.instance;
          final bassBoost = fft.isLive
              ? fft.bass
              : (widget.isPlaying
                  ? (0.5 + 0.5 * math.sin(_fastAnim.value * 2 * math.pi)) * 0.20
                  : 0.0);
          final scale = 1.0 + bassBoost * 0.048;
          final matrix = Matrix4.identity()
            ..scaleByDouble(scale, scale, 1.0, 1.0);
          if (skin == YoinSkin.warm && widget.isPlaying) {
            matrix.rotateZ(_slowAnim.value * 2 * math.pi);
          }

          return Transform(
            transform: matrix,
            alignment: Alignment.center,
            child: Container(
              width: artSize,
              height: artSize,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(radius),
                boxShadow: skin == YoinSkin.monolith
                    ? null
                    : [
                        BoxShadow(
                          color: spec.accent.withValues(
                            alpha: widget.isPlaying ? 0.44 : 0.16,
                          ),
                          blurRadius:
                              widget.isPlaying ? (34 + bassBoost * 46) : 22,
                          spreadRadius:
                              widget.isPlaying ? (1 + bassBoost * 8) : 0,
                        ),
                        if (skin == YoinSkin.synthwave || skin == YoinSkin.cyber)
                          BoxShadow(
                            color: spec.secondary.withValues(alpha: 0.30),
                            blurRadius: 62,
                            offset: const Offset(8, 8),
                          ),
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.78),
                          blurRadius: 28,
                          offset: const Offset(0, 14),
                        ),
                      ],
                border: Border.all(
                  color: skin == YoinSkin.editorial
                      ? Colors.white.withValues(alpha: 0.24)
                      : spec.accent.withValues(alpha: 0.72),
                  width: skin == YoinSkin.monolith ? 1.6 : 1.3,
                ),
              ),
              child: child,
            ),
          );
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Stack(
            fit: StackFit.expand,
            children: [
              widget.artBytes != null
                  ? Image.memory(
                      widget.artBytes!,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                    )
                  : TrackThumbnail(
                      track: widget.track,
                      size: artSize,
                      radius: radius,
                    ),
              if (skin == YoinSkin.phosphor)
                ColoredBox(
                  color: YoinTheme.phosphorGreen.withValues(alpha: 0.14),
                ),
              if (skin == YoinSkin.warm)
                Center(
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFF140F0B),
                      border: Border.all(color: YoinTheme.warmBrass, width: 2.4),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStageInstrument(YoinHardwareSpec spec, double artSize) {
    final skin = spec.skin;

    // 1. WARM: Turntable + Pivoting Tonearm + Dual Stereo Analog VU Meters
    if (skin == YoinSkin.warm) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: artSize + 64,
            height: artSize + 20,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: artSize + 20,
                  height: artSize + 20,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF120D09),
                    border: Border.all(
                      color: YoinTheme.warmBrass.withValues(alpha: 0.50),
                      width: 2.0,
                    ),
                  ),
                ),
                _buildArtCore(artSize, 999.0, spec),
                Positioned(
                  right: 2,
                  top: 4,
                  child: IgnorePointer(
                    child: AnimatedRotation(
                      turns: widget.isPlaying ? 0.065 : 0.0,
                      duration: const Duration(milliseconds: 650),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: SizedBox(
                        width: 30,
                        height: artSize * 0.72,
                        child: CustomPaint(painter: _MobTonearmPainter()),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          RepaintBoundary(
            child: SizedBox(
              width: artSize + 58,
              height: 54,
              child: AnimatedBuilder(
                animation: Listenable.merge([_fastAnim, YoinAudioFft.instance]),
                builder: (_, _) => CustomPaint(
                  painter: _MobDualVuPainter(
                    t: _fastAnim.value,
                    isPlaying: widget.isPlaying,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    // 2. SYNTHWAVE: Twin Vertical 16-Segment Neon EQ Towers flanking 3D Art
    if (skin == YoinSkin.synthwave) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          RepaintBoundary(
            child: SizedBox(
              width: 26,
              height: artSize,
              child: AnimatedBuilder(
                animation: Listenable.merge([_fastAnim, YoinAudioFft.instance]),
                builder: (_, _) => CustomPaint(
                  painter: _MobNeonTowerPainter(
                    t: _fastAnim.value,
                    isPlaying: widget.isPlaying,
                    topColor: YoinTheme.synthCyan,
                    botColor: YoinTheme.synthPink,
                    phaseOffset: 0.0,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          _buildArtCore(artSize, 12.0, spec),
          const SizedBox(width: 14),
          RepaintBoundary(
            child: SizedBox(
              width: 26,
              height: artSize,
              child: AnimatedBuilder(
                animation: Listenable.merge([_fastAnim, YoinAudioFft.instance]),
                builder: (_, _) => CustomPaint(
                  painter: _MobNeonTowerPainter(
                    t: _fastAnim.value,
                    isPlaying: widget.isPlaying,
                    topColor: YoinTheme.synthPink,
                    botColor: YoinTheme.synthCyan,
                    phaseOffset: 1.7,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    // 3. PHOSPHOR CRT: Monitor Bezel + Dual-Channel Oscilloscope
    if (skin == YoinSkin.phosphor) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF020B05),
              border: Border.all(
                color: YoinTheme.phosphorGreen.withValues(alpha: 0.62),
                width: 1.4,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildArtCore(artSize, 2.0, spec),
                const SizedBox(height: 8),
                SizedBox(
                  width: artSize,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '> CH-A // 48.0KHZ',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 9.0,
                          color: YoinTheme.phosphorGreen.withValues(alpha: 0.85),
                        ),
                      ),
                      Text(
                        widget.isPlaying ? 'LOCKED' : 'STANDBY',
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 9.0,
                          fontWeight: FontWeight.w900,
                          color: YoinTheme.phosphorGreen,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          RepaintBoundary(
            child: SizedBox(
              width: artSize + 32,
              height: 48,
              child: AnimatedBuilder(
                animation: Listenable.merge([_fastAnim, YoinAudioFft.instance]),
                builder: (_, _) => CustomPaint(
                  painter: _MobOscilloscopePainter(
                    t: _fastAnim.value,
                    isPlaying: widget.isPlaying,
                    color: YoinTheme.phosphorGreen,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    // 4. BLOOD MOON: Tactical Corner Reticles + Seismic Heartbeat Wave
    if (skin == YoinSkin.bloodMoon) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: artSize + 28,
            height: artSize + 28,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _MobReticlePainter(color: YoinTheme.bloodCrimson),
                  ),
                ),
                _buildArtCore(artSize, 2.0, spec),
              ],
            ),
          ),
          const SizedBox(height: 14),
          RepaintBoundary(
            child: SizedBox(
              width: artSize + 44,
              height: 46,
              child: AnimatedBuilder(
                animation: Listenable.merge([_fastAnim, YoinAudioFft.instance]),
                builder: (_, _) => CustomPaint(
                  painter: _MobHeartbeatPainter(
                    t: _fastAnim.value,
                    isPlaying: widget.isPlaying,
                    color: YoinTheme.bloodCrimson,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    // 5. OBSIDIAN GOLD: Double 24K Hairline Pedestal + Triple Liquid Gold Ribbon
    if (skin == YoinSkin.obsidianGold) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: YoinTheme.gold24k.withValues(alpha: 0.48),
                width: 1.0,
              ),
            ),
            child: _buildArtCore(artSize, 16.0, spec),
          ),
          const SizedBox(height: 14),
          RepaintBoundary(
            child: SizedBox(
              width: artSize + 48,
              height: 44,
              child: AnimatedBuilder(
                animation: Listenable.merge([_fastAnim, YoinAudioFft.instance]),
                builder: (_, _) => CustomPaint(
                  painter: _MobLiquidRibbonPainter(
                    t: _fastAnim.value,
                    isPlaying: widget.isPlaying,
                    primary: YoinTheme.gold24k,
                    secondary: const Color(0xFFFFF3C4),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    // 6. HI-FI: Brushed Rack Faceplate + Corner Screws + 3-Zone Studio LED Analyzer
    if (skin == YoinSkin.hifi) {
      return Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF282D38), Color(0xFF151820)],
          ),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
        ),
        child: Stack(
          children: [
            const Positioned.fill(child: YoinHardwareScrews(inset: 0)),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildArtCore(artSize, 6.0, spec),
                const SizedBox(height: 14),
                RepaintBoundary(
                  child: SizedBox(
                    width: artSize + 14,
                    height: 42,
                    child: AnimatedBuilder(
                      animation:
                          Listenable.merge([_fastAnim, YoinAudioFft.instance]),
                      builder: (_, _) => CustomPaint(
                        painter: _MobHifiLedPainter(
                          t: _fastAnim.value,
                          isPlaying: widget.isPlaying,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    // 7. MONOLITH: Swiss OLED Wireframe Ledger + Razor Barcode Spectrum
    if (skin == YoinSkin.monolith) {
      final idxStr = (widget.currentIndex >= 0 ? widget.currentIndex + 1 : 1)
          .toString()
          .padLeft(2, '0');
      final totStr = widget.queue.length.toString().padLeft(2, '0');
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.black,
          border:
              Border.all(color: Colors.white.withValues(alpha: 0.55), width: 1.2),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  color: widget.isPlaying ? YoinTheme.monoRed : Colors.white38,
                ),
                const SizedBox(width: 7),
                Text(
                  'INDEX $idxStr // $totStr',
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.8,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _buildArtCore(artSize, 0.0, spec),
            const SizedBox(height: 12),
            RepaintBoundary(
              child: SizedBox(
                width: artSize,
                height: 34,
                child: AnimatedBuilder(
                  animation:
                      Listenable.merge([_fastAnim, YoinAudioFft.instance]),
                  builder: (_, _) => CustomPaint(
                    painter: _MobBarMeterPainter(
                      skin: skin,
                      t: _fastAnim.value,
                      isPlaying: widget.isPlaying,
                      accent: Colors.white,
                      secondary: YoinTheme.monoRed,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    // 8. CYBER & LUX: 3D Art Card + Neon Peak Spectrum / Liquid Chameleon Ribbon
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildArtCore(artSize + 10, spec.radius, spec),
        const SizedBox(height: 14),
        RepaintBoundary(
          child: SizedBox(
            width: artSize + 44,
            height: 44,
            child: AnimatedBuilder(
              animation: Listenable.merge([_fastAnim, YoinAudioFft.instance]),
              builder: (_, _) => CustomPaint(
                painter: skin == YoinSkin.editorial
                    ? _MobLiquidRibbonPainter(
                        t: _fastAnim.value,
                        isPlaying: widget.isPlaying,
                        primary: spec.accent,
                        secondary: spec.secondary,
                      )
                    : _MobBarMeterPainter(
                        skin: skin,
                        t: _fastAnim.value,
                        isPlaying: widget.isPlaying,
                        accent: spec.accent,
                        secondary: spec.secondary,
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildGlassPane(YoinHardwareSpec spec, {required Widget child}) {
    final isMono = spec.skin == YoinSkin.monolith;
    return ClipRRect(
      borderRadius: BorderRadius.circular(spec.radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: isMono ? 0 : 28,
          sigmaY: isMono ? 0 : 28,
        ),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                spec.surfaceTop.withValues(alpha: isMono ? 1.0 : 0.66),
                spec.surfaceBottom.withValues(alpha: isMono ? 1.0 : 0.82),
              ],
            ),
            borderRadius: BorderRadius.circular(spec.radius),
            border: Border.all(
              color: spec.borderColor,
              width: spec.borderWidth,
            ),
          ),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: child,
        ),
      ),
    );
  }

  Widget _buildQueueDrawer(YoinHardwareSpec spec) {
    if (widget.queue.isEmpty) {
      return Center(
        child: Text(
          'Queue is empty.',
          style: TextStyle(fontFamily: 'monospace', color: spec.textMuted),
        ),
      );
    }

    final isMono = spec.skin == YoinSkin.monolith;
    final thumbR = isMono ? 0.0 : 8.0;

    return ListView.builder(
      controller: _queueScroll,
      physics: const BouncingScrollPhysics(),
      itemCount: widget.queue.length,
      itemBuilder: (_, idx) {
        final t = widget.queue[idx];
        final isActive = idx == widget.currentIndex;
        final ext = t.extension.replaceAll('.', '').toUpperCase();

        return GestureDetector(
          onTap: () {
            HapticFeedback.selectionClick();
            widget.onSelectQueueIndex(idx);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: isActive
                  ? (isMono ? Colors.white : spec.accent.withValues(alpha: 0.16))
                  : Colors.white.withValues(alpha: 0.03),
              borderRadius: BorderRadius.circular(spec.controlRadius),
              border: Border.all(
                color: isActive
                    ? spec.accent.withValues(alpha: 0.60)
                    : Colors.transparent,
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 24,
                  child: isActive
                      ? Icon(
                          widget.isPlaying
                              ? Icons.graphic_eq_rounded
                              : Icons.pause_rounded,
                          size: 15,
                          color: isMono ? Colors.black : spec.accent,
                        )
                      : Text(
                          (idx + 1).toString().padLeft(2, '0'),
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: spec.textMuted.withValues(alpha: 0.72),
                          ),
                        ),
                ),
                const SizedBox(width: 6),
                TrackThumbnail(track: t, size: 36, radius: thumbR),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: spec.titleFontFamily,
                          fontSize: 12.5,
                          fontWeight:
                              isActive ? FontWeight.w800 : FontWeight.w600,
                          color: isActive
                              ? (isMono ? Colors.black : spec.accent)
                              : spec.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        t.artistOverride ?? 'Local Track',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: spec.fontFamily,
                          fontSize: 10.5,
                          color: isActive && isMono
                              ? Colors.black87
                              : spec.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  ext,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 9.0,
                    fontWeight: FontWeight.w700,
                    color: isActive
                        ? (isMono ? Colors.black : spec.accent)
                        : spec.textMuted.withValues(alpha: 0.55),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final spec = YoinHardwareSpec.of(
      widget.visual,
      widget.accent,
      widget.shaderColors,
    );
    final isMono = spec.skin == YoinSkin.monolith;
    final ext = widget.track.extension.replaceAll('.', '').toUpperCase();
    final isLossless = ext == 'FLAC' || ext == 'WAV' || ext == 'ALAC';

    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Blurred Album-Art Chameleon Backdrop
          if (!isMono && widget.artBytes != null)
            Positioned.fill(
              child: RepaintBoundary(
                child: IgnorePointer(
                  child: Opacity(
                    opacity: spec.skin == YoinSkin.phosphor ? 0.14 : 0.30,
                    child: ImageFiltered(
                      imageFilter: ImageFilter.blur(sigmaX: 80, sigmaY: 80),
                      child: Image.memory(
                        widget.artBytes!,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // 2. Theme-Specific Backdrop Shader (Outrun Sunset / Gold Spotlight / Orbs)
          Positioned.fill(
            child: RepaintBoundary(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: Listenable.merge([_slowAnim, YoinAudioFft.instance]),
                  builder: (_, _) => CustomPaint(
                    painter: _MobBackdropPainter(
                      skin: spec.skin,
                      slowT: _slowAnim.value,
                      isPlaying: widget.isPlaying,
                      accent: spec.accent,
                      secondary: spec.secondary,
                    ),
                  ),
                ),
              ),
            ),
          ),

          // 3. Global RTX Theme FX Overlay
          Positioned.fill(
            child: RepaintBoundary(
              child: YoinThemeFxOverlay(
                visual: widget.visual,
                isPlaying: widget.isPlaying,
              ),
            ),
          ),

          if (!isMono) const Positioned.fill(child: YoinGrainOverlay(opacity: 0.025)),

          if (_immersiveLyrics && widget.immersiveLyricsBuilder != null)
            Positioned.fill(
              child: widget.immersiveLyricsBuilder!(
                () => setState(() => _immersiveLyrics = false),
              ),
            )
          else
          // 4. Portrait 3-Zone Studio Architecture
          SafeArea(
            child: Column(
              children: [
                // TOP HARDWARE BAR
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
                  child: Row(
                    children: [
                      YoinMechanicalButton(
                        icon: Icons.keyboard_arrow_down_rounded,
                        spec: spec,
                        size: 36,
                        iconSize: 22,
                        tooltip: 'Collapse',
                        onTap: widget.onCollapse,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              spec.stageLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 8.8,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.3,
                                color: spec.accent,
                              ),
                            ),
                            Text(
                              spec.uppercaseHeaders
                                  ? widget.folderLabel.toUpperCase()
                                  : widget.folderLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: spec.fontFamily,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: spec.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      // 1-Tap Live Theme Switcher
                      GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          widget.onCycleSkin();
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: isMono
                                ? Colors.white
                                : spec.accent.withValues(alpha: 0.16),
                            borderRadius:
                                BorderRadius.circular(spec.controlRadius),
                            border: Border.all(
                              color: spec.accent.withValues(alpha: 0.70),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.auto_awesome_rounded,
                                size: 13,
                                color: isMono ? Colors.black : spec.accent,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                widget.visual.skinShortLabel,
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1.0,
                                  color:
                                      isMono ? Colors.black : spec.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      YoinMechanicalButton(
                        icon: Icons.tune_rounded,
                        spec: spec,
                        size: 36,
                        iconSize: 18,
                        tooltip: 'Sound Lab & Tools',
                        onTap: widget.onOpenTools,
                      ),
                    ],
                  ),
                ),

                if (isMono)
                  Divider(
                    height: 1,
                    thickness: 1,
                    color: Colors.white.withValues(alpha: 0.30),
                  ),

                // 3-WAY STAGE | LYRICS | UP NEXT SWITCHER + OLED STATUS
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
                  child: Row(
                    children: [
                      _MobTabPill(
                        label: 'STAGE',
                        icon: Icons.graphic_eq_rounded,
                        active: _tab == _MobileStageTab.stage,
                        spec: spec,
                        onTap: () => _selectTab(_MobileStageTab.stage),
                      ),
                      const SizedBox(width: 6),
                      _MobTabPill(
                        label: 'LYRICS',
                        icon: Icons.lyrics_rounded,
                        active: _tab == _MobileStageTab.lyrics,
                        spec: spec,
                        onTap: () => _selectTab(_MobileStageTab.lyrics),
                      ),
                      const SizedBox(width: 6),
                      _MobTabPill(
                        label: 'QUEUE',
                        icon: Icons.queue_music_rounded,
                        active: _tab == _MobileStageTab.queue,
                        spec: spec,
                        onTap: () => _selectTab(_MobileStageTab.queue),
                      ),
                      const Spacer(),
                      ListenableBuilder(
                        listenable: YoinAudioFft.instance,
                        builder: (_, _) => YoinOledBadge(
                          label: YoinAudioFft.instance.isLive
                              ? 'FFT • $ext'
                              : (isLossless ? '$ext • HI-RES' : ext),
                          accent: spec.accent,
                          active: YoinAudioFft.instance.isLive || widget.isPlaying,
                          radius: isMono ? 0 : 4,
                        ),
                      ),
                    ],
                  ),
                ),

                // HERO CENTERPIECE (STAGE INSTRUMENT / LYRICS / QUEUE)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: switch (_tab) {
                        _MobileStageTab.stage => LayoutBuilder(
                            key: ValueKey('stage_${spec.skin.name}'),
                            builder: (_, box) {
                              final artSize = math
                                  .min(box.maxWidth * 0.66, box.maxHeight * 0.60)
                                  .clamp(145.0, 260.0);
                              return Center(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: _buildStageInstrument(spec, artSize),
                                ),
                              );
                            },
                          ),
                        _MobileStageTab.lyrics => _buildGlassPane(
                            spec,
                            child: Column(
                              key: const ValueKey('mob_lyrics'),
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      'SYNCED LYRICS',
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.2,
                                        color: spec.accent,
                                      ),
                                    ),
                                    const Spacer(),
                                    if (widget.immersiveLyricsBuilder != null) ...[
                                      GestureDetector(
                                        onTap: () {
                                          HapticFeedback.selectionClick();
                                          setState(() => _immersiveLyrics = true);
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: spec.accent
                                                .withValues(alpha: 0.16),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                            border: Border.all(
                                              color: spec.accent
                                                  .withValues(alpha: 0.55),
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.open_in_full_rounded,
                                                size: 11.5,
                                                color: spec.accent,
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                'IMMERSIVE',
                                                style: TextStyle(
                                                  fontFamily: 'monospace',
                                                  fontSize: 9.0,
                                                  fontWeight: FontWeight.w900,
                                                  color: spec.accent,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                    ],
                                    GestureDetector(
                                      onTap: widget.onOpenSyncEditor,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.edit_note_rounded,
                                            size: 16,
                                            color: spec.textMuted,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'SYNC',
                                            style: TextStyle(
                                              fontFamily: 'monospace',
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w800,
                                              color: spec.textMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Divider(
                                  height: 1,
                                  color: spec.borderColor.withValues(alpha: 0.4),
                                ),
                                const SizedBox(height: 6),
                                Expanded(child: widget.lyricsWidget),
                              ],
                            ),
                          ),
                        _MobileStageTab.queue => _buildGlassPane(
                            spec,
                            child: Column(
                              key: const ValueKey('mob_queue'),
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      'UP NEXT (${widget.queue.length})',
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.2,
                                        color: spec.accent,
                                      ),
                                    ),
                                    const Spacer(),
                                    Text(
                                      widget.currentIndex >= 0
                                          ? 'TRK ${(widget.currentIndex + 1).toString().padLeft(2, '0')}'
                                          : '',
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                        color: spec.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Divider(
                                  height: 1,
                                  color: spec.borderColor.withValues(alpha: 0.4),
                                ),
                                const SizedBox(height: 6),
                                Expanded(child: _buildQueueDrawer(spec)),
                              ],
                            ),
                          ),
                      },
                    ),
                  ),
                ),

                // BOTTOM INTEGRATED HARDWARE CONSOLE DECK
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(spec.radius),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(
                        sigmaX: isMono ? 0 : 28,
                        sigmaY: isMono ? 0 : 28,
                      ),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 280),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              spec.surfaceTop
                                  .withValues(alpha: isMono ? 1.0 : 0.88),
                              spec.surfaceBottom
                                  .withValues(alpha: isMono ? 1.0 : 0.95),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(spec.radius),
                          border: Border.all(
                            color: spec.borderColor,
                            width: spec.borderWidth,
                          ),
                        ),
                        child: Stack(
                          children: [
                            if (spec.showScrews)
                              const Positioned.fill(
                                child: YoinHardwareScrews(inset: 6),
                              ),
                            Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 12, 16, 14),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // Track Meta + Favorite
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              spec.uppercaseHeaders
                                                  ? widget.title.toUpperCase()
                                                  : widget.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontFamily:
                                                    spec.titleFontFamily,
                                                fontSize: 16,
                                                fontWeight: FontWeight.w900,
                                                color: spec.textPrimary,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              spec.uppercaseHeaders
                                                  ? widget.subtitle
                                                      .toUpperCase()
                                                  : widget.subtitle,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontFamily: spec.fontFamily,
                                                fontSize: 11.5,
                                                color: spec.textMuted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      YoinMechanicalButton(
                                        icon: widget.isFavorite
                                            ? Icons.favorite_rounded
                                            : Icons.favorite_border_rounded,
                                        active: widget.isFavorite,
                                        spec: spec,
                                        size: 36,
                                        iconSize: 18,
                                        tooltip: 'Favorite',
                                        onTap: () {
                                          HapticFeedback.selectionClick();
                                          widget.onToggleFavorite();
                                        },
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),

                                  // Theme-Morphed Interactive Waveform Scrubber
                                  YoinWaveformScrubber(
                                    positionListenable:
                                        widget.positionListenable,
                                    durationListenable:
                                        widget.durationListenable,
                                    accent: spec.accent,
                                    secondary: spec.secondary,
                                    skin: spec.skin,
                                    seed: widget.track.path,
                                    onSeek: widget.onSeek,
                                    height: 28,
                                  ),
                                  const SizedBox(height: 12),

                                  // Muscle-Memory Mechanical Transport Deck
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      YoinMechanicalButton(
                                        icon: Icons.shuffle_rounded,
                                        active: widget.isShuffle,
                                        spec: spec,
                                        size: 38,
                                        iconSize: 18,
                                        tooltip: 'Shuffle',
                                        onTap: () {
                                          HapticFeedback.selectionClick();
                                          widget.onToggleShuffle();
                                        },
                                      ),
                                      YoinMechanicalButton(
                                        icon: Icons.skip_previous_rounded,
                                        spec: spec,
                                        size: 44,
                                        iconSize: 24,
                                        tooltip: 'Previous',
                                        onTap: () {
                                          HapticFeedback.lightImpact();
                                          widget.onPrev();
                                        },
                                      ),
                                      YoinMechanicalButton(
                                        icon: widget.isPlaying
                                            ? Icons.pause_rounded
                                            : Icons.play_arrow_rounded,
                                        primary: true,
                                        spec: spec,
                                        size: 56,
                                        iconSize: 30,
                                        tooltip: 'Play / Pause',
                                        onTap: () {
                                          HapticFeedback.mediumImpact();
                                          widget.onTogglePlay();
                                        },
                                      ),
                                      YoinMechanicalButton(
                                        icon: Icons.skip_next_rounded,
                                        spec: spec,
                                        size: 44,
                                        iconSize: 24,
                                        tooltip: 'Next',
                                        onTap: () {
                                          HapticFeedback.lightImpact();
                                          widget.onNext();
                                        },
                                      ),
                                      YoinMechanicalButton(
                                        icon: widget.repeatMode ==
                                                PlaylistMode.single
                                            ? Icons.repeat_one_rounded
                                            : Icons.repeat_rounded,
                                        active: widget.repeatMode !=
                                            PlaylistMode.none,
                                        spec: spec,
                                        size: 38,
                                        iconSize: 18,
                                        tooltip: 'Repeat',
                                        onTap: () {
                                          HapticFeedback.selectionClick();
                                          widget.onCycleRepeat();
                                        },
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MobTabPill extends StatelessWidget {
  const _MobTabPill({
    required this.label,
    required this.icon,
    required this.active,
    required this.spec,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool active;
  final YoinHardwareSpec spec;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isMono = spec.skin == YoinSkin.monolith;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: active
              ? (isMono ? Colors.white : spec.accent.withValues(alpha: 0.20))
              : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(spec.controlRadius),
          border: Border.all(
            color: active
                ? spec.accent.withValues(alpha: 0.72)
                : Colors.white.withValues(alpha: 0.12),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 12.5,
              color: active
                  ? (isMono ? Colors.black : spec.accent)
                  : spec.textMuted,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
                color: active
                    ? (isMono ? Colors.black : spec.textPrimary)
                    : spec.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// MOBILE PORTRAIT INSTRUMENT PAINTERS (LIVE FFT DRIVEN)
// =============================================================================

class _MobBackdropPainter extends CustomPainter {
  _MobBackdropPainter({
    required this.skin,
    required this.slowT,
    required this.isPlaying,
    required this.accent,
    required this.secondary,
  });

  final YoinSkin skin;
  final double slowT;
  final bool isPlaying;
  final Color accent;
  final Color secondary;

  @override
  void paint(Canvas canvas, Size size) {
    if (skin == YoinSkin.monolith) return;
    final fft = YoinAudioFft.instance;
    final bass = fft.isLive ? fft.bass : (isPlaying ? 0.22 : 0.0);
    final treble = fft.isLive ? fft.treble : (isPlaying ? 0.18 : 0.0);
    final angle = slowT * 2 * math.pi;

    if (skin == YoinSkin.synthwave) {
      final sunC = Offset(size.width * 0.5, size.height * 0.36);
      final sunR = (size.width * 0.36) * (1.0 + bass * 0.08);
      canvas.drawCircle(
        sunC,
        sunR,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              const Color(0xFFFFD166).withValues(alpha: 0.34 + bass * 0.16),
              YoinTheme.synthPink.withValues(alpha: 0.28 + treble * 0.12),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: sunC, radius: sunR)),
      );
      final sliceP = Paint()
        ..color = const Color(0xFF0A0414).withValues(alpha: 0.65);
      for (int i = 0; i < 6; i++) {
        final y = sunC.dy + i * (sunR * 0.14);
        canvas.drawRect(
          Rect.fromLTWH(sunC.dx - sunR, y, sunR * 2, 2.8 + i * 1.3),
          sliceP,
        );
      }
    }

    if (skin == YoinSkin.obsidianGold) {
      final cone = Path()
        ..moveTo(size.width * 0.5, 0)
        ..lineTo(size.width * 0.06, size.height * 0.72)
        ..lineTo(size.width * 0.94, size.height * 0.72)
        ..close();
      canvas.drawPath(
        cone,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              YoinTheme.gold24k.withValues(alpha: 0.22 + bass * 0.15),
              Colors.transparent,
            ],
          ).createShader(Offset.zero & size),
      );
    }

    final orb1 = Offset(
      size.width * (0.30 + math.cos(angle) * 0.18),
      size.height * (0.28 + math.sin(angle) * 0.14),
    );
    final orb2 = Offset(
      size.width * (0.70 - math.cos(angle * 0.8) * 0.18),
      size.height * (0.58 - math.sin(angle * 0.8) * 0.14),
    );
    canvas.drawCircle(
      orb1,
      140 + bass * 60,
      Paint()
        ..color =
            accent.withValues(alpha: isPlaying ? (0.14 + bass * 0.14) : 0.07)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 95),
    );
    canvas.drawCircle(
      orb2,
      150 + treble * 50,
      Paint()
        ..color = secondary
            .withValues(alpha: isPlaying ? (0.12 + treble * 0.12) : 0.06)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 100),
    );
  }

  @override
  bool shouldRepaint(covariant _MobBackdropPainter old) => true;
}

class _MobHifiLedPainter extends CustomPainter {
  _MobHifiLedPainter({required this.t, required this.isPlaying});
  final double t;
  final bool isPlaying;

  @override
  void paint(Canvas canvas, Size size) {
    final fft = YoinAudioFft.instance;
    const cols = 22;
    const rows = 7;
    final colW = size.width / cols;
    final cellH = (size.height - (rows - 1) * 2) / rows;
    final barW = (colW - 3).clamp(2.2, 7.0);
    final phase = t * 2 * math.pi;

    for (var c = 0; c < cols; c++) {
      final double level;
      final double peakLevel;
      if (fft.isLive) {
        final bIdx = (c * 2 + 1).clamp(0, YoinAudioFft.bandCount - 1);
        level = fft.bands[bIdx];
        peakLevel = fft.peaks[bIdx];
      } else {
        final centerW = 1.0 - ((c - (cols - 1) / 2).abs() / (cols / 2));
        final wave = ((math.sin(phase * 2 + c * 0.45) +
                    math.cos(phase * 3 - c * 0.25)) *
                0.5)
            .abs();
        level = isPlaying ? (wave * (0.4 + centerW * 0.6)) : 0.0;
        peakLevel = level;
      }

      final lit = (level * rows).round().clamp(isPlaying ? 1 : 0, rows);
      final peakRow = (peakLevel * (rows - 1)).round().clamp(0, rows - 1);
      final x = c * colW + (colW - barW) / 2;

      for (var r = 0; r < rows; r++) {
        final y = size.height - ((r + 1) * cellH + r * 2);
        final rect = Rect.fromLTWH(x, y, barW, cellH);
        final Color col;
        if (r < lit) {
          col = r >= rows - 2
              ? YoinTheme.hifiOrange
              : (r >= rows - 4
                  ? const Color(0xFFFFB020)
                  : const Color(0xFF22C55E));
        } else if (fft.isLive && r == peakRow && peakLevel > 0.14) {
          col = Colors.white.withValues(alpha: 0.85);
        } else {
          col = Colors.white.withValues(alpha: 0.07);
        }
        canvas.drawRect(rect, Paint()..color = col);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MobHifiLedPainter old) => true;
}

class _MobTonearmPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final base = Offset(size.width * 0.5, 12);
    final tip = Offset(size.width * 0.25, size.height - 10);
    canvas.drawCircle(base, 10, Paint()..color = YoinTheme.warmBrass);
    canvas.drawCircle(base, 4.5, Paint()..color = const Color(0xFF1A120C));
    canvas.drawLine(
      base,
      tip,
      Paint()
        ..color = const Color(0xFFE0D5C5)
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: tip, width: 11, height: 18),
        const Radius.circular(3),
      ),
      Paint()..color = YoinTheme.warmBrass,
    );
  }

  @override
  bool shouldRepaint(covariant _MobTonearmPainter old) => false;
}

class _MobDualVuPainter extends CustomPainter {
  _MobDualVuPainter({required this.t, required this.isPlaying});
  final double t;
  final bool isPlaying;

  @override
  void paint(Canvas canvas, Size size) {
    final fft = YoinAudioFft.instance;
    final w = (size.width - 12) / 2;
    _drawGauge(
      canvas,
      Rect.fromLTWH(0, 0, w, size.height),
      0.0,
      fft.isLive ? fft.vuLeft : null,
      'L',
    );
    _drawGauge(
      canvas,
      Rect.fromLTWH(w + 12, 0, w, size.height),
      1.3,
      fft.isLive ? fft.vuRight : null,
      'R',
    );
  }

  void _drawGauge(
    Canvas canvas,
    Rect rect,
    double offset,
    double? liveLevel,
    String ch,
  ) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(8)),
      Paint()..color = const Color(0xFF1E1610),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(8)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = YoinTheme.warmBrass.withValues(alpha: 0.45),
    );

    final pivot = Offset(rect.center.dx, rect.bottom - 5);
    final r = rect.height * 0.72;
    canvas.drawArc(
      Rect.fromCircle(center: pivot, radius: r),
      -math.pi * 0.82,
      math.pi * 0.46,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = YoinTheme.warmBrass.withValues(alpha: 0.45),
    );
    canvas.drawArc(
      Rect.fromCircle(center: pivot, radius: r),
      -math.pi * 0.36,
      math.pi * 0.18,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.3
        ..color = const Color(0xFFFF4D2E).withValues(alpha: 0.75),
    );

    final double level;
    if (liveLevel != null) {
      level = liveLevel.clamp(0.03, 0.98);
    } else {
      final phase = t * 2 * math.pi + offset;
      level = isPlaying
          ? (0.35 + ((math.sin(phase * 2) + math.cos(phase * 3)) * 0.25).abs())
              .clamp(0.1, 0.92)
          : 0.06;
    }

    final needleAngle = -math.pi * 0.82 + level * (math.pi * 0.64);
    final tip = Offset(
      pivot.dx + math.cos(needleAngle) * (r + 3),
      pivot.dy + math.sin(needleAngle) * (r + 3),
    );
    canvas.drawLine(
      pivot,
      tip,
      Paint()
        ..color = level > 0.76 ? const Color(0xFFFF4D2E) : YoinTheme.warmCream
        ..strokeWidth = 1.7
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(pivot, 3.2, Paint()..color = YoinTheme.warmBrass);

    final tp = TextPainter(
      text: TextSpan(
        text: ch,
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 8.0,
          fontWeight: FontWeight.w800,
          color: YoinTheme.warmBrass.withValues(alpha: 0.72),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(rect.left + 7, rect.top + 5));
  }

  @override
  bool shouldRepaint(covariant _MobDualVuPainter old) => true;
}

class _MobNeonTowerPainter extends CustomPainter {
  _MobNeonTowerPainter({
    required this.t,
    required this.isPlaying,
    required this.topColor,
    required this.botColor,
    required this.phaseOffset,
  });
  final double t;
  final bool isPlaying;
  final Color topColor;
  final Color botColor;
  final double phaseOffset;

  @override
  void paint(Canvas canvas, Size size) {
    final fft = YoinAudioFft.instance;
    const segs = 16;
    final segH = (size.height - (segs - 1) * 3.5) / segs;

    final double energy;
    final double peakE;
    if (fft.isLive) {
      if (phaseOffset < 0.5) {
        energy = (fft.bass * 0.72 + fft.mid * 0.28).clamp(0.0, 1.0);
        peakE = fft.peaks[3].clamp(energy, 1.0);
      } else {
        energy = (fft.mid * 0.52 + fft.treble * 0.48).clamp(0.0, 1.0);
        peakE = fft.peaks[28].clamp(energy, 1.0);
      }
    } else {
      final phase = t * 2 * math.pi + phaseOffset;
      energy = isPlaying
          ? (0.28 +
              ((math.sin(phase * 2) + math.cos(phase * 3)) * 0.5).abs() * 0.72)
          : 0.08;
      peakE = energy;
    }

    final lit = (energy * segs).round().clamp(isPlaying ? 1 : 0, segs);
    final peakIdx = (peakE * (segs - 1)).round().clamp(0, segs - 1);

    for (var i = 0; i < segs; i++) {
      final y = size.height - ((i + 1) * segH + i * 3.5);
      final frac = i / (segs - 1);
      final c = Color.lerp(botColor, topColor, frac)!;
      final isLit = i < lit;
      final isPeak = fft.isLive && i == peakIdx && peakE > 0.12;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(2, y, size.width - 4, segH),
          const Radius.circular(2),
        ),
        Paint()
          ..color = isPeak
              ? Colors.white
              : c.withValues(alpha: isLit ? 0.94 : 0.12),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MobNeonTowerPainter old) => true;
}

class _MobOscilloscopePainter extends CustomPainter {
  _MobOscilloscopePainter({
    required this.t,
    required this.isPlaying,
    required this.color,
  });
  final double t;
  final bool isPlaying;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final fft = YoinAudioFft.instance;
    final mid = size.height * 0.5;
    final phase = t * 2 * math.pi;

    final gridP = Paint()
      ..color = color.withValues(alpha: 0.14)
      ..strokeWidth = 0.8;
    canvas.drawLine(Offset(0, mid), Offset(size.width, mid), gridP);
    for (double x = 0; x <= size.width; x += size.width / 8) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridP);
    }

    for (int ch = 0; ch < 2; ch++) {
      final path = Path();
      if (fft.isLive) {
        final count = YoinAudioFft.waveCount;
        final step = size.width / (count - 1);
        for (int i = 0; i < count; i++) {
          final srcIdx = (ch == 0) ? i : (i + 3) % count;
          final env = math.sin((i / (count - 1)) * math.pi);
          final y = mid -
              fft.wave[srcIdx] * (size.height * 0.45) * (0.35 + env * 0.65);
          final x = i * step;
          if (i == 0) {
            path.moveTo(x, y);
          } else {
            path.lineTo(x, y);
          }
        }
      } else {
        for (double x = 0; x <= size.width; x += 2.5) {
          final norm = x / size.width;
          final env = math.sin(norm * math.pi);
          final amp = isPlaying
              ? (math.sin(phase * (3 + ch) + norm * (14 + ch * 5)) *
                      math.cos(phase * 2 - norm * 6)) *
                  (size.height * 0.42) *
                  env
              : 0.5;
          final y = mid + amp;
          if (x == 0) {
            path.moveTo(x, y);
          } else {
            path.lineTo(x, y);
          }
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = ch == 0 ? 2.1 : 1.2
          ..color = color.withValues(alpha: ch == 0 ? 0.95 : 0.42),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MobOscilloscopePainter old) => true;
}

class _MobReticlePainter extends CustomPainter {
  _MobReticlePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color.withValues(alpha: 0.85)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;
    const len = 18.0;
    canvas.drawPath(Path()..moveTo(0, len)..lineTo(0, 0)..lineTo(len, 0), p);
    canvas.drawPath(
      Path()
        ..moveTo(size.width - len, 0)
        ..lineTo(size.width, 0)
        ..lineTo(size.width, len),
      p,
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, size.height - len)
        ..lineTo(0, size.height)
        ..lineTo(len, size.height),
      p,
    );
    canvas.drawPath(
      Path()
        ..moveTo(size.width - len, size.height)
        ..lineTo(size.width, size.height)
        ..lineTo(size.width, size.height - len),
      p,
    );
  }

  @override
  bool shouldRepaint(covariant _MobReticlePainter old) => false;
}

class _MobHeartbeatPainter extends CustomPainter {
  _MobHeartbeatPainter({
    required this.t,
    required this.isPlaying,
    required this.color,
  });
  final double t;
  final bool isPlaying;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final fft = YoinAudioFft.instance;
    final mid = size.height * 0.5;
    final path = Path();

    if (fft.isLive) {
      final count = YoinAudioFft.waveCount;
      final step = size.width / (count - 1);
      final gain = 0.65 + fft.bass * 1.15;
      for (int i = 0; i < count; i++) {
        final norm = i / (count - 1);
        final env = math.sin(norm * math.pi);
        final sample = fft.wave[i] * gain * env;
        final spike = (sample.abs() > 0.14)
            ? sample * size.height * 0.48
            : sample * size.height * 0.18;
        final x = i * step;
        final y = mid - spike;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
    } else {
      final sweep = t;
      for (double x = 0; x <= size.width; x += 2.0) {
        final norm = x / size.width;
        final dist = ((norm - sweep + 1.0) % 1.0);
        double spike = 0.0;
        if (isPlaying) {
          if (dist < 0.06) {
            spike = math.sin((dist / 0.06) * math.pi * 2) * (size.height * 0.44);
          } else if (dist < 0.14) {
            spike = math.sin(((dist - 0.06) / 0.08) * math.pi * 2) *
                (size.height * 0.16);
          }
        }
        final y = mid - spike;
        if (x == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _MobHeartbeatPainter old) => true;
}

class _MobLiquidRibbonPainter extends CustomPainter {
  _MobLiquidRibbonPainter({
    required this.t,
    required this.isPlaying,
    required this.primary,
    required this.secondary,
  });
  final double t;
  final bool isPlaying;
  final Color primary;
  final Color secondary;

  @override
  void paint(Canvas canvas, Size size) {
    final fft = YoinAudioFft.instance;
    final mid = size.height * 0.5;
    final phase = t * 2 * math.pi;
    final energies = fft.isLive
        ? [
            0.25 + fft.bass * 1.45,
            0.20 + fft.mid * 1.35,
            0.16 + fft.treble * 1.25,
          ]
        : [
            isPlaying ? 1.0 : 0.12,
            isPlaying ? 0.78 : 0.08,
            isPlaying ? 0.55 : 0.06,
          ];

    for (int layer = 0; layer < 3; layer++) {
      final path = Path();
      for (double x = 0; x <= size.width; x += 3) {
        final norm = x / size.width;
        final env = math.sin(norm * math.pi);
        double waveOffset = 0.0;
        if (fft.isLive) {
          final wi = (norm * (YoinAudioFft.waveCount - 1))
              .round()
              .clamp(0, YoinAudioFft.waveCount - 1);
          waveOffset = fft.wave[wi] * 9.0 * env;
        }
        final amp = math.sin(phase * 2 + norm * (8 + layer * 2) + layer) *
                (13.0 - layer * 2.5) *
                energies[layer] *
                env +
            waveOffset * (layer == 0 ? 1.0 : 0.45);
        final y = (mid + amp).clamp(2.0, size.height - 2.0);
        if (x == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.3 - layer * 0.6
          ..color = (layer == 0 ? primary : secondary)
              .withValues(alpha: 0.85 - layer * 0.24),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MobLiquidRibbonPainter old) => true;
}

class _MobBarMeterPainter extends CustomPainter {
  _MobBarMeterPainter({
    required this.skin,
    required this.t,
    required this.isPlaying,
    required this.accent,
    required this.secondary,
  });
  final YoinSkin skin;
  final double t;
  final bool isPlaying;
  final Color accent;
  final Color secondary;

  @override
  void paint(Canvas canvas, Size size) {
    final fft = YoinAudioFft.instance;
    const bars = 32;
    final midY = size.height * 0.80;
    final step = size.width / bars;
    final phase = t * 2 * math.pi;

    for (var i = 0; i < bars; i++) {
      final x = i * step + step * 0.5;
      final double level;
      final double peak;
      if (fft.isLive) {
        final bIdx = ((i * (YoinAudioFft.bandCount - 6)) / bars)
            .round()
            .clamp(0, YoinAudioFft.bandCount - 1);
        level = fft.bands[bIdx];
        peak = fft.peaks[bIdx];
      } else {
        final centerW = 1.0 - ((i - (bars - 1) / 2).abs() / (bars / 2));
        final wave = ((math.sin(phase * 2 + i * 0.36) +
                    math.cos(phase * 3 - i * 0.2)) *
                0.5)
            .abs();
        level = isPlaying ? (wave * (0.35 + centerW * 0.65)) : 0.0;
        peak = level;
      }

      final h = 2.5 + level * (size.height * 0.70);
      final col = Color.lerp(accent, secondary, i / (bars - 1))!;
      canvas.drawLine(
        Offset(x, midY),
        Offset(x, midY - h),
        Paint()
          ..color = col.withValues(alpha: (isPlaying || fft.isLive) ? 0.94 : 0.25)
          ..strokeWidth = skin == YoinSkin.monolith ? 2.0 : 2.8
          ..strokeCap =
              skin == YoinSkin.monolith ? StrokeCap.square : StrokeCap.round,
      );

      if (fft.isLive && skin == YoinSkin.cyber && peak > 0.12) {
        final py = midY - (2.5 + peak * (size.height * 0.70)) - 3.0;
        canvas.drawRect(
          Rect.fromCenter(center: Offset(x, py), width: 3.2, height: 1.8),
          Paint()..color = Colors.white.withValues(alpha: 0.9),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MobBarMeterPainter old) => true;
}