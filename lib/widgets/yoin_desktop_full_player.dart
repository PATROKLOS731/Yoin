import 'package:shared_preferences/shared_preferences.dart';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import '../core/theme/yoin_theme.dart';
import '../core/theme/yoin_visual_settings.dart';
import '../engine/audio_telemetry.dart';
import '../engine/folder_scanner.dart';
import '../engine/yoin_audio_fft.dart';
import 'track_thumbnail.dart';
import 'yoin_tactile_chrome.dart';
import 'yoin_window_titlebar.dart';
import 'yoin_theme_fx_overlay.dart';
import 'yoin_hardware_decks.dart';
import 'yoin_signal_chain_hud.dart';

class YoinDesktopFullPlayer extends StatefulWidget {
  static bool Function()? escapeIntercept;
  static VoidCallback? cycleDeckShortcut;
  static VoidCallback? toggleImmersiveLyricsShortcut;
  const YoinDesktopFullPlayer({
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
    required this.volumeStream,
    required this.initialVolume,
    required this.onVolumeChanged,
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
    required this.lyricsWidget,
    this.immersiveLyricsBuilder,
    this.audioTelemetry,
    this.onCycleReplayGain,
    this.onScanReplayGain,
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
  final Stream<double> volumeStream;
  final double initialVolume;
  final ValueChanged<double> onVolumeChanged;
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
  final Widget lyricsWidget;
  final Widget Function(VoidCallback onExit)? immersiveLyricsBuilder;
  final AudioTelemetry? audioTelemetry;
  final VoidCallback? onCycleReplayGain;
  final Future<void> Function()? onScanReplayGain;

  @override
  State<YoinDesktopFullPlayer> createState() => _YoinDesktopFullPlayerState();
}

class _YoinDesktopFullPlayerState extends State<YoinDesktopFullPlayer>
    with TickerProviderStateMixin {
  late final AnimationController _fastAnim;
  late final AnimationController _slowAnim;
  final ScrollController _queueScroll = ScrollController();
  Offset _pointerNorm = Offset.zero;
  bool _hoverArt = false;
  bool _showQueue = false;
  bool _immersiveLyrics = false;
  bool _hideRightPanel = false;
  bool _scanningRg = false;
  static const _kDeckPref = 'yoin_deck_mode_v1';
  YoinDeckMode _deckMode = YoinDeckMode.cover;

  Future<void> _loadDeckMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_kDeckPref);
      if (saved != null && mounted) {
        final parsed = YoinDeckMode.values.where((m) => m.name == saved);
        if (parsed.isNotEmpty) {
          setState(() => _deckMode = parsed.first);
        }
      }
    } catch (_) {}
  }

  Future<void> _cycleDeckMode() async {
    const modes = YoinDeckMode.values;
    final next = modes[(modes.indexOf(_deckMode) + 1) % modes.length];
    setState(() => _deckMode = next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kDeckPref, next.name);
    } catch (_) {}
  }

  bool _handleEscape() {
    if (!mounted) return false;
    if (_immersiveLyrics) {
      setState(() => _immersiveLyrics = false);
      return true;
    }
    return false;
  }


  @override
  void initState() {
    YoinDesktopFullPlayer.escapeIntercept = () {
      if (mounted && _immersiveLyrics) {
        setState(() => _immersiveLyrics = false);
        return true;
      }
      return false;
    };
    YoinDesktopFullPlayer.cycleDeckShortcut = _cycleDeckMode;
    YoinDesktopFullPlayer.toggleImmersiveLyricsShortcut = () {
      if (mounted && widget.immersiveLyricsBuilder != null) {
        setState(() => _immersiveLyrics = !_immersiveLyrics);
      }
    };
    super.initState();
    _fastAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();
    YoinAudioFft.instance.attach(isPlaying: widget.isPlaying);
    YoinDesktopFullPlayer.escapeIntercept = _handleEscape;
    _loadDeckMode();
    _slowAnim = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 16),
    )..repeat();
  }

  @override
  void didUpdateWidget(covariant YoinDesktopFullPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying) {
      YoinAudioFft.instance.setPlaying(widget.isPlaying);
    }
  }

  @override
  void dispose() {
    YoinDesktopFullPlayer.escapeIntercept = null;
    YoinDesktopFullPlayer.cycleDeckShortcut = null;
    YoinDesktopFullPlayer.toggleImmersiveLyricsShortcut = null;
    if (YoinDesktopFullPlayer.escapeIntercept == _handleEscape) {
      YoinDesktopFullPlayer.escapeIntercept = null;
    }
    YoinAudioFft.instance.detach();
    _fastAnim.dispose();
    _slowAnim.dispose();
    _queueScroll.dispose();
    super.dispose();
  }

  void _switchRightTab(bool queueTab) {
    if (_showQueue == queueTab) return;
    setState(() => _showQueue = queueTab);
    if (queueTab && widget.currentIndex > 2) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_queueScroll.hasClients) {
          final target = ((widget.currentIndex - 2) * 58.0)
              .clamp(0.0, _queueScroll.position.maxScrollExtent);
          _queueScroll.animateTo(
            target,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
  }

  Widget _buildArtCore(double artSize, double radius, YoinHardwareSpec spec) {
    if (_deckMode != YoinDeckMode.cover) {
      return AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        child: YoinHardwareDeckStage(
          key: ValueKey(_deckMode),
          mode: _deckMode,
          size: artSize,
          artBytes: widget.artBytes,
          title: widget.title,
          subtitle: widget.subtitle,
          isPlaying: widget.isPlaying,
          accent: spec.accent,
          secondaryAccent: spec.secondary,
          positionListenable: widget.positionListenable,
          durationListenable: widget.durationListenable,
          onCycleMode: _cycleDeckMode,
        ),
      );
    }
    final skin = spec.skin;
    return MouseRegion(
      onEnter: (_) => setState(() => _hoverArt = true),
      onExit: (_) => setState(() {
        _hoverArt = false;
        _pointerNorm = Offset.zero;
      }),
      onHover: (ev) {
        final nx = ((ev.localPosition.dx / artSize) - 0.5) * 2;
        final ny = ((ev.localPosition.dy / artSize) - 0.5) * 2;
        setState(() {
          _pointerNorm = Offset(nx.clamp(-1.0, 1.0), ny.clamp(-1.0, 1.0));
        });
      },
      child: AnimatedBuilder(
        animation: Listenable.merge([_fastAnim, _slowAnim, YoinAudioFft.instance]),
        builder: (_, child) {
          final fft = YoinAudioFft.instance;
          final bassBoost = fft.isLive ? fft.bass : (widget.isPlaying ? (0.5 + 0.5 * math.sin(_fastAnim.value * 2 * math.pi)) * 0.22 : 0.0);
          final pulse = 1.0 + bassBoost * 0.055;
          final tiltX = _hoverArt ? -_pointerNorm.dy * 0.16 : 0.0;
          final tiltY = _hoverArt ? _pointerNorm.dx * 0.16 : 0.0;
          final scale = (_hoverArt ? 1.04 : 1.0) * pulse;
          final matrix = Matrix4.identity()
            ..setEntry(3, 2, 0.0014)
            ..rotateX(tiltX)
            ..rotateY(tiltY)
            ..scaleByDouble(scale, scale, 1.0, 1.0);

          if (skin == YoinSkin.warm && widget.isPlaying) {
            matrix.rotateZ(_slowAnim.value * 2 * math.pi);
          }

          return AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            transform: matrix,
            transformAlignment: Alignment.center,
            width: artSize,
            height: artSize,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              boxShadow: skin == YoinSkin.monolith
                  ? null
                  : [
                      BoxShadow(
                        color: spec.accent.withValues(
                          alpha: widget.isPlaying ? 0.48 : 0.18,
                        ),
                        blurRadius: widget.isPlaying ? (42 + bassBoost * 58) : 28,
                        spreadRadius: widget.isPlaying ? (2 + bassBoost * 10) : 0,
                      ),
                      if (skin == YoinSkin.synthwave || skin == YoinSkin.cyber)
                        BoxShadow(
                          color: spec.secondary.withValues(alpha: 0.34),
                          blurRadius: 85,
                          offset: const Offset(10, 10),
                        ),
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.82),
                        blurRadius: 34,
                        offset: const Offset(0, 16),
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
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFF140F0B),
                      border: Border.all(color: YoinTheme.warmBrass, width: 2.5),
                    ),
                  ),
                ),
              IgnorePointer(
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 180),
                  opacity: _hoverArt ? 0.36 : 0.06,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(_pointerNorm.dx * 0.9, _pointerNorm.dy * 0.9),
                        radius: 0.95,
                        colors: [
                          Colors.white.withValues(alpha: 0.80),
                          Colors.white.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLeftInstrument(YoinHardwareSpec spec, double artSize) {
    final skin = spec.skin;

    // 1. WARM: Walnut Turntable + Pivoting Tonearm + Dual Analog VU Gauges
    if (skin == YoinSkin.warm) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: artSize + 84,
            height: artSize + 24,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: artSize + 24,
                  height: artSize + 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF120D09),
                    border: Border.all(
                      color: YoinTheme.warmBrass.withValues(alpha: 0.50),
                      width: 2.2,
                    ),
                  ),
                ),
                _buildArtCore(artSize, 999.0, spec),
                if (_deckMode == YoinDeckMode.cover) Positioned(
                  right: 6,
                  top: 6,
                  child: IgnorePointer(
                    child: AnimatedRotation(
                      turns: widget.isPlaying ? 0.065 : 0.0,
                      duration: const Duration(milliseconds: 650),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: SizedBox(
                        width: 34,
                        height: artSize * 0.72,
                        child: CustomPaint(painter: _TonearmPainter()),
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
              width: artSize + 84,
              height: 62,
              child: AnimatedBuilder(
                animation: _fastAnim,
                builder: (_, _) => CustomPaint(
                  painter: _DualVuMeterPainter(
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

    // 2. SYNTHWAVE: Twin Vertical 18-Segment Neon EQ Towers flanking 3D Art
    if (skin == YoinSkin.synthwave) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          RepaintBoundary(
            child: SizedBox(
              width: 34,
              height: artSize,
              child: AnimatedBuilder(
                animation: _fastAnim,
                builder: (_, _) => CustomPaint(
                  painter: _VerticalNeonTowerPainter(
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
          const SizedBox(width: 22),
          _buildArtCore(artSize, 12.0, spec),
          const SizedBox(width: 22),
          RepaintBoundary(
            child: SizedBox(
              width: 34,
              height: artSize,
              child: AnimatedBuilder(
                animation: _fastAnim,
                builder: (_, _) => CustomPaint(
                  painter: _VerticalNeonTowerPainter(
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

    // 3. PHOSPHOR CRT: Terminal Bezel + Dual-Channel Oscilloscope
    if (skin == YoinSkin.phosphor) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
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
                          fontSize: 9.5,
                          color: YoinTheme.phosphorGreen.withValues(alpha: 0.85),
                        ),
                      ),
                      Text(
                        widget.isPlaying ? 'LOCKED' : 'STANDBY',
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 9.5,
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
          const SizedBox(height: 14),
          RepaintBoundary(
            child: SizedBox(
              width: artSize + 44,
              height: 54,
              child: AnimatedBuilder(
                animation: _fastAnim,
                builder: (_, _) => CustomPaint(
                  painter: _OscilloscopePainter(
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

    // 4. BLOOD MOON: Heavy Tactical Reticles + Seismic Heartbeat Wave
    if (skin == YoinSkin.bloodMoon) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: artSize + 36,
            height: artSize + 36,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _TacticalReticlePainter(color: YoinTheme.bloodCrimson),
                  ),
                ),
                _buildArtCore(artSize, 2.0, spec),
              ],
            ),
          ),
          const SizedBox(height: 16),
          RepaintBoundary(
            child: SizedBox(
              width: artSize + 68,
              height: 48,
              child: AnimatedBuilder(
                animation: _fastAnim,
                builder: (_, _) => CustomPaint(
                  painter: _SeismicHeartbeatPainter(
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
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: YoinTheme.gold24k.withValues(alpha: 0.45),
                width: 1.0,
              ),
            ),
            child: _buildArtCore(artSize, 16.0, spec),
          ),
          const SizedBox(height: 16),
          RepaintBoundary(
            child: SizedBox(
              width: artSize + 74,
              height: 46,
              child: AnimatedBuilder(
                animation: _fastAnim,
                builder: (_, _) => CustomPaint(
                  painter: _LiquidRibbonPainter(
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

    // 6. HI-FI: Brushed Aluminum Rack Faceplate + Corner Screws + 3-Zone Studio LED Analyzer
    if (skin == YoinSkin.hifi) {
      return Container(
        padding: const EdgeInsets.all(18),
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
                const SizedBox(height: 16),
                RepaintBoundary(
                  child: SizedBox(
                    width: artSize + 28,
                    height: 46,
                    child: AnimatedBuilder(
                      animation: _fastAnim,
                      builder: (_, _) => CustomPaint(
                        painter: _HifiLedRackPainter(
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

    // 7. MONOLITH: Brutalist Swiss Wireframe Ledger + Razor Barcode Spectrum
    if (skin == YoinSkin.monolith) {
      final idxStr = (widget.currentIndex >= 0 ? widget.currentIndex + 1 : 1)
          .toString()
          .padLeft(2, '0');
      final totStr = widget.queue.length.toString().padLeft(2, '0');
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.black,
          border: Border.all(color: Colors.white.withValues(alpha: 0.55), width: 1.2),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  color: widget.isPlaying ? YoinTheme.monoRed : Colors.white38,
                ),
                const SizedBox(width: 8),
                Text(
                  'INDEX $idxStr // $totStr',
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2.0,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _buildArtCore(artSize, 0.0, spec),
            const SizedBox(height: 14),
            RepaintBoundary(
              child: SizedBox(
                width: artSize,
                height: 36,
                child: AnimatedBuilder(
                  animation: _fastAnim,
                  builder: (_, _) => CustomPaint(
                    painter: _StudioBarMeterPainter(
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

    // 8. CYBER & LUX: Clean 3D Framed Art + Fluid Ribbon / Neon Spectrum
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildArtCore(artSize + 14, spec.radius, spec),
        const SizedBox(height: 16),
        RepaintBoundary(
          child: SizedBox(
            width: artSize + 72,
            height: 46,
            child: AnimatedBuilder(
              animation: _fastAnim,
              builder: (_, _) => CustomPaint(
                painter: skin == YoinSkin.editorial
                    ? _LiquidRibbonPainter(
                        t: _fastAnim.value,
                        isPlaying: widget.isPlaying,
                        primary: spec.accent,
                        secondary: spec.secondary,
                      )
                    : _StudioBarMeterPainter(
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

  Widget _buildQueueDrawer(YoinHardwareSpec spec) {
    if (widget.queue.isEmpty) {
      return Center(
        child: Text(
          'Queue is empty.',
          style: TextStyle(fontFamily: 'monospace', color: spec.textMuted),
        ),
      );
    }

    final thumbR = spec.skin == YoinSkin.monolith ? 0.0 : 8.0;
    return ListView.builder(
      controller: _queueScroll,
      physics: const BouncingScrollPhysics(),
      itemCount: widget.queue.length,
      itemBuilder: (_, idx) {
        final t = widget.queue[idx];
        final isActive = idx == widget.currentIndex;
        return _QueueTrackRow(
          index: idx,
          track: t,
          isActive: isActive,
          isPlaying: widget.isPlaying && isActive,
          spec: spec,
          thumbRadius: thumbR,
          onTap: () => widget.onSelectQueueIndex(idx),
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
          // 1. Full-bleed Theme + Album-Art Chameleon Backdrop
          if (!isMono && widget.artBytes != null)
            Positioned.fill(
              child: RepaintBoundary(
                child: IgnorePointer(
                  child: Opacity(
                    opacity: spec.skin == YoinSkin.phosphor ? 0.14 : 0.30,
                    child: ImageFiltered(
                      imageFilter: ImageFilter.blur(sigmaX: 95, sigmaY: 95),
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

          Positioned.fill(
            child: RepaintBoundary(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: Listenable.merge([_slowAnim, _fastAnim]),
                  builder: (_, _) => CustomPaint(
                    painter: _ThemeStageBackdropPainter(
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
          // 2. Main 3-Zone Studio Architecture (Top Hardware Bar + Split Stage + Console Deck)
          Column(
            children: [
              // TOP HARDWARE BAR
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                child: Row(
                  children: [
                    YoinMechanicalButton(
                      icon: Icons.keyboard_arrow_down_rounded,
                      spec: spec,
                      size: 36,
                      iconSize: 22,
                      tooltip: 'Collapse Player (Esc)',
                      onTap: widget.onCollapse,
                    ),
                    const SizedBox(width: 14),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          spec.stageLabel,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.6,
                            color: spec.accent,
                          ),
                        ),
                        Text(
                          spec.uppercaseHeaders
                              ? widget.folderLabel.toUpperCase()
                              : widget.folderLabel,
                          style: TextStyle(
                            fontFamily: spec.fontFamily,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: spec.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const Expanded(child: YoinWindowDragArea(height: 36)),
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: _cycleDeckMode,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                          decoration: BoxDecoration(
                            color: _deckMode != YoinDeckMode.cover
                                ? (isMono ? Colors.white : spec.accent.withValues(alpha: 0.22))
                                : (isMono ? Colors.black : Colors.white.withValues(alpha: 0.08)),
                            borderRadius: BorderRadius.circular(spec.controlRadius),
                            border: Border.all(
                              color: _deckMode != YoinDeckMode.cover
                                  ? spec.accent
                                  : spec.accent.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _deckMode.icon,
                                size: 13.5,
                                color: _deckMode != YoinDeckMode.cover && isMono
                                    ? Colors.black
                                    : spec.accent,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'DECK: ${_deckMode.shortLabel}',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1.0,
                                  color: _deckMode != YoinDeckMode.cover && isMono
                                      ? Colors.black
                                      : spec.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (widget.immersiveLyricsBuilder != null) ...[
                      MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          onTap: () => setState(() => _immersiveLyrics = true),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: isMono
                                  ? Colors.black
                                  : Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(spec.controlRadius),
                              border: Border.all(
                                color: spec.accent.withValues(alpha: 0.58),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.open_in_full_rounded,
                                  size: 13.5,
                                  color: spec.accent,
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  'IMMERSIVE',
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 1.1,
                                    color: spec.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    // 1-Click Right Panel Fade / Art-Only Showcase Toggle
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: () => setState(() => _hideRightPanel = !_hideRightPanel),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                          decoration: BoxDecoration(
                            color: _hideRightPanel
                                ? (isMono
                                    ? Colors.white
                                    : spec.accent.withValues(alpha: 0.22))
                                : (isMono
                                    ? Colors.black
                                    : Colors.white.withValues(alpha: 0.08)),
                            borderRadius: BorderRadius.circular(spec.controlRadius),
                            border: Border.all(
                              color: spec.accent.withValues(
                                alpha: _hideRightPanel ? 0.90 : 0.58,
                              ),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _hideRightPanel
                                    ? Icons.view_sidebar_rounded
                                    : Icons.center_focus_strong_rounded,
                                size: 13.5,
                                color: _hideRightPanel && isMono
                                    ? Colors.black
                                    : spec.accent,
                              ),
                              const SizedBox(width: 7),
                              Text(
                                _hideRightPanel ? 'SHOW PANEL' : 'ART ONLY',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1.1,
                                  color: _hideRightPanel && isMono
                                      ? Colors.black
                                      : spec.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    // 1-Click Live Theme Switcher directly inside Full Player
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: widget.onCycleSkin,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                          decoration: BoxDecoration(
                            color: isMono
                                ? Colors.white
                                : spec.accent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(spec.controlRadius),
                            border: Border.all(
                              color: spec.accent.withValues(alpha: 0.70),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.auto_awesome_rounded,
                                size: 14,
                                color: isMono ? Colors.black : spec.accent,
                              ),
                              const SizedBox(width: 7),
                              Text(
                                'THEME: ${widget.visual.skinShortLabel}',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1.1,
                                  color: isMono ? Colors.black : spec.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    YoinMechanicalButton(
                      icon: Icons.tune_rounded,
                      spec: spec,
                      size: 36,
                      iconSize: 18,
                      tooltip: 'Sound Lab & Tools',
                      onTap: widget.onOpenTools,
                    ),
                    const SizedBox(width: 10),
                    Container(
                      width: 1,
                      height: 20,
                      color: spec.borderColor.withValues(alpha: 0.55),
                    ),
                    const SizedBox(width: 6),
                    YoinWindowControlButtons(spec: spec, compact: true),
                  ],
                ),
              ),

              if (isMono)
                Divider(
                  height: 1,
                  thickness: 1,
                  color: Colors.white.withValues(alpha: 0.35),
                ),

              // CENTER SPLIT-SCREEN STUDIO STAGE (Smooth Fade-to-Art-Only Support)
              Expanded(
                child: LayoutBuilder(
                  builder: (_, constraints) {
                    final maxStageW = math.min(constraints.maxWidth, 1320.0);
                    final innerW = (maxStageW - 48.0).clamp(320.0, 1272.0);
                    final fullRightW = (innerW - 36.0) * (6.0 / 11.0);

                    return TweenAnimationBuilder<double>(
                      tween: Tween<double>(end: _hideRightPanel ? 0.0 : 1.0),
                      duration: const Duration(milliseconds: 340),
                      curve: Curves.easeInOutCubic,
                      builder: (_, panelT, _) {
                        final artSize = (constraints.maxHeight *
                                (0.54 + (1.0 - panelT) * 0.12))
                            .clamp(150.0, 355.0);
                        final rightW = fullRightW * panelT;
                        final gapW = 36.0 * panelT;

                        return Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1320),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(24, 8, 24, 14),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  // LEFT: Theme-Specific Physical Instrument (glides to center when right panel fades)
                                  Expanded(
                                    child: Center(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: _buildLeftInstrument(spec, artSize),
                                      ),
                                    ),
                                  ),
                                  if (gapW > 0.5) SizedBox(width: gapW),
                                  // RIGHT: Frosted Glass LYRICS | UP NEXT Drawer (fades out smoothly)
                                  if (panelT > 0.01)
                                    SizedBox(
                                      width: rightW,
                                      height: constraints.maxHeight - 22,
                                      child: ClipRect(
                                        child: IgnorePointer(
                                          ignoring: _hideRightPanel,
                                          child: Opacity(
                                            opacity: panelT.clamp(0.0, 1.0),
                                            child: OverflowBox(
                                              alignment: Alignment.centerLeft,
                                              minWidth: fullRightW,
                                              maxWidth: fullRightW,
                                              child: ClipRRect(
                                                borderRadius: BorderRadius.circular(spec.radius),
                                                child: BackdropFilter(
                                                  filter: ImageFilter.blur(
                                                    sigmaX: isMono ? 0 : 34,
                                                    sigmaY: isMono ? 0 : 34,
                                                  ),
                                                  child: AnimatedContainer(
                                                    duration: const Duration(milliseconds: 300),
                                                    decoration: BoxDecoration(
                                                      gradient: LinearGradient(
                                                        begin: Alignment.topLeft,
                                                        end: Alignment.bottomRight,
                                                        colors: [
                                                          spec.surfaceTop.withValues(alpha: isMono ? 1.0 : 0.62),
                                                          spec.surfaceBottom.withValues(alpha: isMono ? 1.0 : 0.78),
                                                        ],
                                                      ),
                                                      borderRadius: BorderRadius.circular(spec.radius),
                                                      border: Border.all(
                                                        color: spec.borderColor,
                                                        width: spec.borderWidth,
                                                      ),
                                                    ),
                                                    padding: const EdgeInsets.fromLTRB(22, 14, 22, 14),
                                                    child: Column(
                                                      crossAxisAlignment: CrossAxisAlignment.start,
                                                      children: [
                                                        Row(
                                                          children: [
                                                            _StageTabPill(
                                                              label: 'LYRICS',
                                                              icon: Icons.lyrics_rounded,
                                                              active: !_showQueue,
                                                              spec: spec,
                                                              onTap: () => _switchRightTab(false),
                                                            ),
                                                            const SizedBox(width: 8),
                                                            _StageTabPill(
                                                              label: 'UP NEXT (${widget.queue.length})',
                                                              icon: Icons.queue_music_rounded,
                                                              active: _showQueue,
                                                              spec: spec,
                                                              onTap: () => _switchRightTab(true),
                                                            ),
                                                            const Spacer(),
                                                            ListenableBuilder(
                                                              listenable: YoinAudioFft.instance,
                                                              builder: (_, _) => YoinOledBadge(
                                                                label: YoinAudioFft.instance.isLive ? 'WASAPI • FFT' : 'DSP • SYNC',
                                                                accent: spec.accent,
                                                                active: YoinAudioFft.instance.isLive,
                                                                radius: isMono ? 0 : 4,
                                                              ),
                                                            ),
                                                            const SizedBox(width: 6),
                                                            YoinOledBadge(
                                                              label: isLossless ? '$ext • LOSSLESS' : ext,
                                                              accent: spec.accent,
                                                              active: widget.isPlaying,
                                                              radius: isMono ? 0 : 4,
                                                            ),
                                                            const SizedBox(width: 8),
                                                            YoinMechanicalButton(
                                                              icon: Icons.close_rounded,
                                                              spec: spec,
                                                              size: 26,
                                                              iconSize: 14,
                                                              tooltip: 'Fade Out Panel (Art Only)',
                                                              onTap: () => setState(() => _hideRightPanel = true),
                                                            ),
                                                          ],
                                                        ),
                                                        const SizedBox(height: 10),
                                                        Divider(
                                                          height: 1,
                                                          color: spec.borderColor.withValues(alpha: 0.45),
                                                        ),
                                                        if (widget.audioTelemetry != null) ...[
                                                          const SizedBox(height: 8),
                                                          YoinSignalChainHud(
                                                            track: widget.track,
                                                            telemetry: widget.audioTelemetry!,
                                                            spec: spec,
                                                            isPlaying: widget.isPlaying,
                                                            isScanningRg: _scanningRg,
                                                            onCycleReplayGain: widget.onCycleReplayGain,
                                                            onScanReplayGain: widget.onScanReplayGain == null
                                                                ? null
                                                                : () async {
                                                                    if (_scanningRg) return;
                                                                    setState(() => _scanningRg = true);
                                                                    try {
                                                                      await widget.onScanReplayGain!();
                                                                    } finally {
                                                                      if (mounted) {
                                                                        setState(() => _scanningRg = false);
                                                                      }
                                                                    }
                                                                  },
                                                            onOpenAudioSettings: widget.onOpenTools,
                                                          ),
                                                        ],

                                                        const SizedBox(height: 8),
                                                        Expanded(
                                                          child: AnimatedSwitcher(
                                                            duration: const Duration(milliseconds: 220),
                                                            child: _showQueue
                                                                ? KeyedSubtree(
                                                                    key: const ValueKey('queue'),
                                                                    child: _buildQueueDrawer(spec),
                                                                  )
                                                                : KeyedSubtree(
                                                                    key: const ValueKey('lyrics'),
                                                                    child: widget.lyricsWidget,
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
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),

              // BOTTOM INTEGRATED HARDWARE CONSOLE DECK
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1280),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(spec.radius),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(
                          sigmaX: isMono ? 0 : 32,
                          sigmaY: isMono ? 0 : 32,
                        ),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 300),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                spec.surfaceTop.withValues(alpha: isMono ? 1.0 : 0.86),
                                spec.surfaceBottom.withValues(alpha: isMono ? 1.0 : 0.94),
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
                                const Positioned.fill(child: YoinHardwareScrews(inset: 7)),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(22, 12, 22, 12),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    // Waveform Scrubber
                                    YoinWaveformScrubber(
                                      positionListenable: widget.positionListenable,
                                      durationListenable: widget.durationListenable,
                                      accent: spec.accent,
                                      secondary: spec.secondary,
                                      skin: spec.skin,
                                      seed: widget.track.path,
                                      onSeek: widget.onSeek,
                                      height: 28,
                                    ),
                                    const SizedBox(height: 10),
                                    // Track Info (Left) + Transport Deck (Center) + Rotary Volume (Right)
                                    Row(
                                      children: [
                                        Expanded(
                                          flex: 4,
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      spec.uppercaseHeaders
                                                          ? widget.title.toUpperCase()
                                                          : widget.title,
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontFamily: spec.titleFontFamily,
                                                        fontSize: 16,
                                                        fontWeight: FontWeight.w900,
                                                        color: spec.textPrimary,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 2),
                                                    Text(
                                                      spec.uppercaseHeaders
                                                          ? widget.subtitle.toUpperCase()
                                                          : widget.subtitle,
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontFamily: spec.fontFamily,
                                                        fontSize: 12,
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
                                                size: 34,
                                                iconSize: 17,
                                                tooltip: 'Favorite',
                                                onTap: widget.onToggleFavorite,
                                              ),
                                            ],
                                          ),
                                        ),

                                        // CENTER MECHANICAL TRANSPORT CONTROLS
                                        Expanded(
                                          flex: 4,
                                          child: Row(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            children: [
                                              YoinMechanicalButton(
                                                icon: Icons.shuffle_rounded,
                                                active: widget.isShuffle,
                                                spec: spec,
                                                size: 36,
                                                iconSize: 18,
                                                tooltip: 'Shuffle',
                                                onTap: widget.onToggleShuffle,
                                              ),
                                              const SizedBox(width: 12),
                                              YoinMechanicalButton(
                                                icon: Icons.skip_previous_rounded,
                                                spec: spec,
                                                size: 40,
                                                iconSize: 22,
                                                tooltip: 'Previous (Shift+Left)',
                                                onTap: widget.onPrev,
                                              ),
                                              const SizedBox(width: 14),
                                              YoinMechanicalButton(
                                                icon: widget.isPlaying
                                                    ? Icons.pause_rounded
                                                    : Icons.play_arrow_rounded,
                                                primary: true,
                                                spec: spec,
                                                size: 48,
                                                iconSize: 26,
                                                tooltip: 'Play / Pause (Space)',
                                                onTap: widget.onTogglePlay,
                                              ),
                                              const SizedBox(width: 14),
                                              YoinMechanicalButton(
                                                icon: Icons.skip_next_rounded,
                                                spec: spec,
                                                size: 40,
                                                iconSize: 22,
                                                tooltip: 'Next (Shift+Right)',
                                                onTap: widget.onNext,
                                              ),
                                              const SizedBox(width: 12),
                                              YoinMechanicalButton(
                                                icon: widget.repeatMode == PlaylistMode.single
                                                    ? Icons.repeat_one_rounded
                                                    : Icons.repeat_rounded,
                                                active: widget.repeatMode != PlaylistMode.none,
                                                spec: spec,
                                                size: 36,
                                                iconSize: 18,
                                                tooltip: 'Repeat Mode',
                                                onTap: widget.onCycleRepeat,
                                              ),
                                            ],
                                          ),
                                        ),

                                        // RIGHT: ROTARY VOLUME KNOB + QUEUE SHORTCUT
                                        Expanded(
                                          flex: 4,
                                          child: Row(
                                            mainAxisAlignment: MainAxisAlignment.end,
                                            children: [
                                              StreamBuilder<double>(
                                                stream: widget.volumeStream,
                                                initialData: widget.initialVolume,
                                                builder: (_, snap) => YoinRotaryVolumeKnob(
                                                  volume: (snap.data ?? widget.initialVolume)
                                                      .clamp(0.0, 100.0),
                                                  spec: spec,
                                                  onChanged: widget.onVolumeChanged,
                                                  size: 40,
                                                ),
                                              ),
                                              const SizedBox(width: 14),
                                              YoinMechanicalButton(
                                                icon: Icons.queue_music_rounded,
                                                active: !_hideRightPanel && _showQueue,
                                                spec: spec,
                                                size: 36,
                                                iconSize: 18,
                                                tooltip: 'Toggle Queue Drawer',
                                                onTap: () {
                                                  if (_hideRightPanel) {
                                                    setState(() {
                                                      _hideRightPanel = false;
                                                      _showQueue = true;
                                                    });
                                                  } else {
                                                    _switchRightTab(!_showQueue);
                                                  }
                                                },
                                              ),
                                            ],
                                          ),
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
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StageTabPill extends StatelessWidget {
  const _StageTabPill({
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
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: active
                ? (isMono ? Colors.white : spec.accent.withValues(alpha: 0.18))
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
                size: 13.5,
                color: active ? (isMono ? Colors.black : spec.accent) : spec.textMuted,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.1,
                  color: active ? (isMono ? Colors.black : spec.textPrimary) : spec.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QueueTrackRow extends StatefulWidget {
  const _QueueTrackRow({
    required this.index,
    required this.track,
    required this.isActive,
    required this.isPlaying,
    required this.spec,
    required this.thumbRadius,
    required this.onTap,
  });

  final int index;
  final YoinTrack track;
  final bool isActive;
  final bool isPlaying;
  final YoinHardwareSpec spec;
  final double thumbRadius;
  final VoidCallback onTap;

  @override
  State<_QueueTrackRow> createState() => _QueueTrackRowState();
}

class _QueueTrackRowState extends State<_QueueTrackRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.spec;
    final isMono = s.skin == YoinSkin.monolith;
    final ext = widget.track.extension.replaceAll('.', '').toUpperCase();

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: widget.isActive
                ? (isMono ? Colors.white : s.accent.withValues(alpha: 0.16))
                : (_hover ? Colors.white.withValues(alpha: 0.06) : Colors.transparent),
            borderRadius: BorderRadius.circular(s.controlRadius),
            border: Border.all(
              color: widget.isActive
                  ? s.accent.withValues(alpha: 0.55)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 24,
                child: widget.isActive
                    ? Icon(
                        widget.isPlaying ? Icons.graphic_eq_rounded : Icons.pause_rounded,
                        size: 15,
                        color: isMono ? Colors.black : s.accent,
                      )
                    : Text(
                        (widget.index + 1).toString().padLeft(2, '0'),
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: s.textMuted.withValues(alpha: 0.7),
                        ),
                      ),
              ),
              const SizedBox(width: 8),
              TrackThumbnail(
                track: widget.track,
                size: 38,
                radius: widget.thumbRadius,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: s.titleFontFamily,
                        fontSize: 12.5,
                        fontWeight: widget.isActive ? FontWeight.w800 : FontWeight.w600,
                        color: widget.isActive
                            ? (isMono ? Colors.black : s.accent)
                            : s.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.track.artistOverride ?? 'Local Track',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: s.fontFamily,
                        fontSize: 11,
                        color: widget.isActive && isMono ? Colors.black87 : s.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                ext,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: widget.isActive
                      ? (isMono ? Colors.black : s.accent)
                      : s.textMuted.withValues(alpha: 0.6),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// THEME INSTRUMENT PAINTERS (LIVE WASAPI FFT AUDIO-REACTIVE)
// =============================================================================

class _ThemeStageBackdropPainter extends CustomPainter {
  _ThemeStageBackdropPainter({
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
    final bass = fft.isLive ? fft.bass : (isPlaying ? 0.25 : 0.0);
    final treble = fft.isLive ? fft.treble : (isPlaying ? 0.2 : 0.0);
    final angle = slowT * 2 * math.pi;

    if (skin == YoinSkin.synthwave) {
      final sunC = Offset(size.width * 0.25, size.height * 0.44);
      final sunR = (math.min(size.width, size.height) * 0.34) * (1.0 + bass * 0.08);
      canvas.drawCircle(
        sunC,
        sunR,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              const Color(0xFFFFD166).withValues(alpha: 0.34 + bass * 0.16),
              YoinTheme.synthPink.withValues(alpha: 0.26 + treble * 0.12),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: sunC, radius: sunR)),
      );
      final slicePaint = Paint()..color = const Color(0xFF0A0414).withValues(alpha: 0.65);
      for (int i = 0; i < 6; i++) {
        final y = sunC.dy + i * (sunR * 0.14);
        canvas.drawRect(Rect.fromLTWH(sunC.dx - sunR, y, sunR * 2, 3.0 + i * 1.4), slicePaint);
      }
    }

    if (skin == YoinSkin.obsidianGold) {
      final cone = Path()
        ..moveTo(size.width * 0.24, 0)
        ..lineTo(size.width * 0.04, size.height)
        ..lineTo(size.width * 0.44, size.height)
        ..close();
      canvas.drawPath(
        cone,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              YoinTheme.gold24k.withValues(alpha: 0.20 + bass * 0.16),
              Colors.transparent,
            ],
          ).createShader(Offset.zero & size),
      );
    }

    final orb1 = Offset(
      size.width * (0.28 + math.cos(angle) * 0.14),
      size.height * (0.35 + math.sin(angle) * 0.18),
    );
    final orb2 = Offset(
      size.width * (0.72 - math.cos(angle * 0.8) * 0.14),
      size.height * (0.65 - math.sin(angle * 0.8) * 0.18),
    );
    canvas.drawCircle(
      orb1,
      200 + bass * 80,
      Paint()
        ..color = accent.withValues(alpha: isPlaying ? (0.14 + bass * 0.14) : 0.07)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 120),
    );
    canvas.drawCircle(
      orb2,
      220 + treble * 70,
      Paint()
        ..color = secondary.withValues(alpha: isPlaying ? (0.12 + treble * 0.12) : 0.06)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 130),
    );
  }

  @override
  bool shouldRepaint(covariant _ThemeStageBackdropPainter old) => true;
}

class _HifiLedRackPainter extends CustomPainter {
  _HifiLedRackPainter({required this.t, required this.isPlaying});
  final double t;
  final bool isPlaying;

  @override
  void paint(Canvas canvas, Size size) {
    final fft = YoinAudioFft.instance;
    const cols = 28;
    const rows = 7;
    final colW = size.width / cols;
    final cellH = (size.height - (rows - 1) * 2) / rows;
    final barW = (colW - 3).clamp(2.5, 8.0);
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
        final wave = ((math.sin(phase * 2 + c * 0.42) + math.cos(phase * 3 - c * 0.23)) * 0.5).abs();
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
              : (r >= rows - 4 ? const Color(0xFFFFB020) : const Color(0xFF22C55E));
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
  bool shouldRepaint(covariant _HifiLedRackPainter old) => true;
}

class _TonearmPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final base = Offset(size.width * 0.5, 14);
    final tip = Offset(size.width * 0.25, size.height - 12);
    canvas.drawCircle(base, 11, Paint()..color = YoinTheme.warmBrass);
    canvas.drawCircle(base, 5, Paint()..color = const Color(0xFF1A120C));
    canvas.drawLine(
      base,
      tip,
      Paint()
        ..color = const Color(0xFFE0D5C5)
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: tip, width: 12, height: 20),
        const Radius.circular(3),
      ),
      Paint()..color = YoinTheme.warmBrass,
    );
  }

  @override
  bool shouldRepaint(covariant _TonearmPainter old) => false;
}

class _DualVuMeterPainter extends CustomPainter {
  _DualVuMeterPainter({required this.t, required this.isPlaying});
  final double t;
  final bool isPlaying;

  @override
  void paint(Canvas canvas, Size size) {
    final fft = YoinAudioFft.instance;
    final w = (size.width - 14) / 2;
    _drawGauge(canvas, Rect.fromLTWH(0, 0, w, size.height), 0.0, fft.isLive ? fft.vuLeft : null, 'L');
    _drawGauge(canvas, Rect.fromLTWH(w + 14, 0, w, size.height), 1.3, fft.isLive ? fft.vuRight : null, 'R');
  }

  void _drawGauge(Canvas canvas, Rect rect, double offset, double? liveLevel, String ch) {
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

    final pivot = Offset(rect.center.dx, rect.bottom - 6);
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
        ..strokeWidth = 2.4
        ..color = const Color(0xFFFF4D2E).withValues(alpha: 0.75),
    );

    final double level;
    if (liveLevel != null) {
      level = liveLevel.clamp(0.03, 0.98);
    } else {
      final phase = t * 2 * math.pi + offset;
      level = isPlaying
          ? (0.35 + ((math.sin(phase * 2) + math.cos(phase * 3)) * 0.25).abs()).clamp(0.1, 0.92)
          : 0.06;
    }

    final needleAngle = -math.pi * 0.82 + level * (math.pi * 0.64);
    final tip = Offset(
      pivot.dx + math.cos(needleAngle) * (r + 4),
      pivot.dy + math.sin(needleAngle) * (r + 4),
    );
    canvas.drawLine(
      pivot,
      tip,
      Paint()
        ..color = level > 0.76 ? const Color(0xFFFF4D2E) : YoinTheme.warmCream
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(pivot, 3.5, Paint()..color = YoinTheme.warmBrass);

    final tp = TextPainter(
      text: TextSpan(
        text: ch,
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 8.5,
          fontWeight: FontWeight.w800,
          color: YoinTheme.warmBrass.withValues(alpha: 0.72),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(rect.left + 8, rect.top + 6));
  }

  @override
  bool shouldRepaint(covariant _DualVuMeterPainter old) => true;
}

class _VerticalNeonTowerPainter extends CustomPainter {
  _VerticalNeonTowerPainter({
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
    const segs = 18;
    final segH = (size.height - (segs - 1) * 4) / segs;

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
          ? (0.28 + ((math.sin(phase * 2) + math.cos(phase * 3)) * 0.5).abs() * 0.72)
          : 0.08;
      peakE = energy;
    }

    final lit = (energy * segs).round().clamp(isPlaying ? 1 : 0, segs);
    final peakIdx = (peakE * (segs - 1)).round().clamp(0, segs - 1);

    for (var i = 0; i < segs; i++) {
      final y = size.height - ((i + 1) * segH + i * 4);
      final frac = i / (segs - 1);
      final c = Color.lerp(botColor, topColor, frac)!;
      final isLit = i < lit;
      final isPeak = fft.isLive && i == peakIdx && peakE > 0.12;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(2, y, size.width - 4, segH), const Radius.circular(2)),
        Paint()..color = isPeak ? Colors.white : c.withValues(alpha: isLit ? 0.94 : 0.11),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _VerticalNeonTowerPainter old) => true;
}

class _OscilloscopePainter extends CustomPainter {
  _OscilloscopePainter({required this.t, required this.isPlaying, required this.color});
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
          final y = mid - fft.wave[srcIdx] * (size.height * 0.45) * (0.35 + env * 0.65);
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
          ..strokeWidth = ch == 0 ? 2.2 : 1.2
          ..color = color.withValues(alpha: ch == 0 ? 0.95 : 0.42),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _OscilloscopePainter old) => true;
}

class _TacticalReticlePainter extends CustomPainter {
  _TacticalReticlePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color.withValues(alpha: 0.85)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;
    const len = 20.0;
    canvas.drawPath(Path()..moveTo(0, len)..lineTo(0, 0)..lineTo(len, 0), p);
    canvas.drawPath(Path()..moveTo(size.width - len, 0)..lineTo(size.width, 0)..lineTo(size.width, len), p);
    canvas.drawPath(Path()..moveTo(0, size.height - len)..lineTo(0, size.height)..lineTo(len, size.height), p);
    canvas.drawPath(Path()..moveTo(size.width - len, size.height)..lineTo(size.width, size.height)..lineTo(size.width, size.height - len), p);
  }

  @override
  bool shouldRepaint(covariant _TacticalReticlePainter old) => false;
}

class _SeismicHeartbeatPainter extends CustomPainter {
  _SeismicHeartbeatPainter({required this.t, required this.isPlaying, required this.color});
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
        final spike = (sample.abs() > 0.14) ? sample * size.height * 0.48 : sample * size.height * 0.18;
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
            spike = math.sin(((dist - 0.06) / 0.08) * math.pi * 2) * (size.height * 0.16);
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
  bool shouldRepaint(covariant _SeismicHeartbeatPainter old) => true;
}

class _LiquidRibbonPainter extends CustomPainter {
  _LiquidRibbonPainter({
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
        ? [0.25 + fft.bass * 1.45, 0.20 + fft.mid * 1.35, 0.16 + fft.treble * 1.25]
        : [isPlaying ? 1.0 : 0.12, isPlaying ? 0.78 : 0.08, isPlaying ? 0.55 : 0.06];

    for (int layer = 0; layer < 3; layer++) {
      final path = Path();
      for (double x = 0; x <= size.width; x += 3) {
        final norm = x / size.width;
        final env = math.sin(norm * math.pi);
        double waveOffset = 0.0;
        if (fft.isLive) {
          final wi = (norm * (YoinAudioFft.waveCount - 1)).round().clamp(0, YoinAudioFft.waveCount - 1);
          waveOffset = fft.wave[wi] * 10.0 * env;
        }
        final amp = math.sin(phase * 2 + norm * (8 + layer * 2) + layer) *
                (14.0 - layer * 2.5) *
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
          ..strokeWidth = 2.4 - layer * 0.6
          ..color = (layer == 0 ? primary : secondary).withValues(alpha: 0.85 - layer * 0.24),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LiquidRibbonPainter old) => true;
}

class _StudioBarMeterPainter extends CustomPainter {
  _StudioBarMeterPainter({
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
    const bars = 40;
    final midY = size.height * 0.78;
    final step = size.width / bars;
    final phase = t * 2 * math.pi;

    for (var i = 0; i < bars; i++) {
      final x = i * step + step * 0.5;
      final double level;
      final double peak;
      if (fft.isLive) {
        final bIdx = ((i * (YoinAudioFft.bandCount - 6)) / bars).round().clamp(0, YoinAudioFft.bandCount - 1);
        level = fft.bands[bIdx];
        peak = fft.peaks[bIdx];
      } else {
        final centerW = 1.0 - ((i - (bars - 1) / 2).abs() / (bars / 2));
        final wave = ((math.sin(phase * 2 + i * 0.36) + math.cos(phase * 3 - i * 0.2)) * 0.5).abs();
        level = isPlaying ? (wave * (0.35 + centerW * 0.65)) : 0.0;
        peak = level;
      }

      final h = 2.5 + level * (size.height * 0.68);
      final col = Color.lerp(accent, secondary, i / (bars - 1))!;
      canvas.drawLine(
        Offset(x, midY),
        Offset(x, midY - h),
        Paint()
          ..color = col.withValues(alpha: (isPlaying || fft.isLive) ? 0.94 : 0.25)
          ..strokeWidth = skin == YoinSkin.monolith ? 2.0 : 3.0
          ..strokeCap = skin == YoinSkin.monolith ? StrokeCap.square : StrokeCap.round,
      );

      if (fft.isLive && skin == YoinSkin.cyber && peak > 0.12) {
        final py = midY - (2.5 + peak * (size.height * 0.68)) - 3.5;
        canvas.drawRect(
          Rect.fromCenter(center: Offset(x, py), width: 3.4, height: 2.0),
          Paint()..color = Colors.white.withValues(alpha: 0.9),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StudioBarMeterPainter old) => true;
}