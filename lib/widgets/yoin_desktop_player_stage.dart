import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';
import 'package:material_ui/material_ui.dart';
import '../core/theme/yoin_theme.dart';
import '../core/theme/yoin_visual_settings.dart';
import '../engine/folder_scanner.dart';
import 'track_thumbnail.dart';
import 'yoin_tactile_chrome.dart';
import 'yoin_theme_fx_overlay.dart';

class YoinDesktopPlayerStage extends StatefulWidget {
  const YoinDesktopPlayerStage({
    super.key,
    required this.track,
    required this.title,
    required this.subtitle,
    required this.artBytes,
    required this.isPlaying,
    required this.accent,
    required this.secondaryAccent,
    required this.visual,
    required this.lyricsWidget,
    this.queue = const [],
    this.currentIndex = -1,
    this.onSelectQueueIndex,
  });

  final YoinTrack track;
  final String title;
  final String subtitle;
  final Uint8List? artBytes;
  final bool isPlaying;
  final Color accent;
  final Color secondaryAccent;
  final YoinVisualSettings visual;
  final Widget lyricsWidget;
  final List<YoinTrack> queue;
  final int currentIndex;
  final ValueChanged<int>? onSelectQueueIndex;

  @override
  State<YoinDesktopPlayerStage> createState() => _YoinDesktopPlayerStageState();
}

class _YoinDesktopPlayerStageState extends State<YoinDesktopPlayerStage>
    with TickerProviderStateMixin {
  late final AnimationController _fastAnim;
  late final AnimationController _slowAnim;
  final ScrollController _queueScroll = ScrollController();
  Offset _pointerNorm = Offset.zero;
  bool _hoverArt = false;
  bool _showQueue = false;

  @override
  void initState() {
    super.initState();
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
  void dispose() {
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

  String _stageTag(YoinSkin skin) => switch (skin) {
        YoinSkin.synthwave => 'OUTRUN // SYNTH',
        YoinSkin.phosphor => 'CRT_SYS // 60HZ',
        YoinSkin.bloodMoon => 'ECLIPSE // NOIR',
        YoinSkin.obsidianGold => 'ATELIER // 24K',
        YoinSkin.cyber => '// CYBERDECK',
        YoinSkin.monolith => 'MONOLITH // RAW',
        YoinSkin.warm => 'ANALOG // VINYL',
        YoinSkin.hifi => 'HI-FI // RACK',
        YoinSkin.editorial => 'STUDIO STAGE',
      };

  Color _themeSecondary(YoinSkin skin) => switch (skin) {
        YoinSkin.synthwave => YoinTheme.synthCyan,
        YoinSkin.phosphor => const Color(0xFF00C853),
        YoinSkin.bloodMoon => const Color(0xFF8A0318),
        YoinSkin.obsidianGold => const Color(0xFFFFF3C4),
        YoinSkin.cyber => YoinTheme.cyberMagenta,
        YoinSkin.warm => const Color(0xFFFF8F00),
        YoinSkin.monolith => Colors.white54,
        _ => widget.secondaryAccent,
      };

  Widget _buildArtCore(double artSize, double radius, YoinSkin skin, Color secColor) {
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
        animation: Listenable.merge([_fastAnim, _slowAnim]),
        builder: (_, child) {
          final pulse = widget.isPlaying
              ? 1.0 + math.sin(_fastAnim.value * 2 * math.pi) * 0.012
              : 1.0;
          final tiltX = _hoverArt ? -_pointerNorm.dy * 0.16 : 0.0;
          final tiltY = _hoverArt ? _pointerNorm.dx * 0.16 : 0.0;
          final scale = (_hoverArt ? 1.045 : 1.0) * pulse;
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
              boxShadow: [
                BoxShadow(
                  color: widget.accent.withValues(
                    alpha: widget.isPlaying ? 0.48 : 0.18,
                  ),
                  blurRadius: widget.isPlaying ? 68 : 28,
                  spreadRadius: widget.isPlaying ? 4 : 0,
                ),
                if (skin == YoinSkin.synthwave || skin == YoinSkin.cyber)
                  BoxShadow(
                    color: secColor.withValues(alpha: 0.34),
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
                    ? Colors.white.withValues(alpha: 0.22)
                    : widget.accent.withValues(alpha: 0.72),
                width: skin == YoinSkin.monolith ? 1.8 : 1.4,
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
                    width: 28,
                    height: 28,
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
                          Colors.white.withValues(alpha: 0.8),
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

  Widget _buildTelemetryRow(YoinSkin skin) {
    final ext = widget.track.extension.replaceAll('.', '').toUpperCase();
    final isLossless = ext == 'FLAC' || ext == 'WAV' || ext == 'ALAC';
    final total = widget.queue.length;
    final pos = widget.currentIndex >= 0 ? widget.currentIndex + 1 : 0;

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        alignment: WrapAlignment.center,
        children: [
          YoinOledBadge(
            label: isLossless ? '$ext • LOSSLESS' : ext,
            accent: widget.accent,
            active: widget.isPlaying,
          ),
          if (total > 0)
            YoinOledBadge(
              label: 'TRK ${pos.toString().padLeft(2, '0')} / ${total.toString().padLeft(2, '0')}',
              accent: widget.accent,
              active: false,
            ),
          YoinOledBadge(
            label: _stageTag(skin),
            accent: widget.accent,
            active: false,
          ),
        ],
      ),
    );
  }

  Widget _buildLeftStage(YoinSkin skin, double artSize, Color secColor) {
    Widget coreStage;

    if (skin == YoinSkin.warm) {
      coreStage = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: artSize + 76,
            height: artSize + 24,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: artSize + 22,
                  height: artSize + 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF120D09),
                    border: Border.all(
                      color: YoinTheme.warmBrass.withValues(alpha: 0.45),
                      width: 2,
                    ),
                  ),
                ),
                _buildArtCore(artSize, 999.0, skin, secColor),
                Positioned(
                  right: 4,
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
          const SizedBox(height: 12),
          RepaintBoundary(
            child: SizedBox(
              width: artSize + 76,
              height: 58,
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
    } else if (skin == YoinSkin.synthwave) {
      coreStage = Row(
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
          const SizedBox(width: 20),
          _buildArtCore(artSize, 12.0, skin, secColor),
          const SizedBox(width: 20),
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
    } else if (skin == YoinSkin.phosphor) {
      coreStage = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF020B05),
              border: Border.all(
                color: YoinTheme.phosphorGreen.withValues(alpha: 0.55),
                width: 1.4,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildArtCore(artSize, 2.0, skin, secColor),
                const SizedBox(height: 8),
                SizedBox(
                  width: artSize,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '48.0KHZ // 24-BIT',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 9.5,
                          color: YoinTheme.phosphorGreen.withValues(alpha: 0.8),
                        ),
                      ),
                      Text(
                        widget.isPlaying ? 'SIG: LOCKED' : 'SIG: IDLE',
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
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
              width: artSize + 44,
              height: 50,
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
    } else if (skin == YoinSkin.bloodMoon) {
      coreStage = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: artSize + 32,
            height: artSize + 32,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _TacticalReticlePainter(color: YoinTheme.bloodCrimson),
                  ),
                ),
                _buildArtCore(artSize, 2.0, skin, secColor),
              ],
            ),
          ),
          const SizedBox(height: 14),
          RepaintBoundary(
            child: SizedBox(
              width: artSize + 64,
              height: 46,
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
    } else if (skin == YoinSkin.obsidianGold) {
      coreStage = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: YoinTheme.gold24k.withValues(alpha: 0.38),
                width: 1.0,
              ),
            ),
            child: _buildArtCore(artSize, 16.0, skin, secColor),
          ),
          const SizedBox(height: 14),
          RepaintBoundary(
            child: SizedBox(
              width: artSize + 70,
              height: 44,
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
    } else {
      final r = switch (skin) {
        YoinSkin.monolith => 0.0,
        YoinSkin.cyber => 6.0,
        YoinSkin.hifi => 10.0,
        _ => 24.0,
      };
      coreStage = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildArtCore(artSize + 14, r, skin, secColor),
          const SizedBox(height: 14),
          RepaintBoundary(
            child: SizedBox(
              width: artSize + 72,
              height: 44,
              child: AnimatedBuilder(
                animation: _fastAnim,
                builder: (_, _) => CustomPaint(
                  painter: _StudioBarMeterPainter(
                    skin: skin,
                    t: _fastAnim.value,
                    isPlaying: widget.isPlaying,
                    accent: widget.accent,
                    secondary: secColor,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        coreStage,
        _buildTelemetryRow(skin),
      ],
    );
  }

  Widget _buildQueueDrawer(YoinSkin skin) {
    if (widget.queue.isEmpty) {
      return Center(
        child: Text(
          'Queue is empty.',
          style: TextStyle(
            fontFamily: 'monospace',
            color: Colors.white.withValues(alpha: 0.48),
          ),
        ),
      );
    }

    final thumbR = skin == YoinSkin.monolith ? 0.0 : 8.0;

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
          accent: widget.accent,
          thumbRadius: thumbR,
          onTap: () => widget.onSelectQueueIndex?.call(idx),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final skin = widget.visual.skin;
    final panelR = switch (skin) {
      YoinSkin.monolith || YoinSkin.phosphor || YoinSkin.bloodMoon => 2.0,
      YoinSkin.cyber => 6.0,
      YoinSkin.synthwave => 14.0,
      YoinSkin.obsidianGold => 20.0,
      _ => 18.0,
    };
    final secColor = _themeSecondary(skin);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxStageH = (constraints.maxHeight - 28.0).clamp(180.0, 900.0);
        final artSize = (maxStageH * 0.52).clamp(145.0, 275.0);

        return ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (widget.artBytes != null && !widget.visual.isMonolith)
                Positioned.fill(
                  child: RepaintBoundary(
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: skin == YoinSkin.phosphor ? 0.14 : 0.28,
                        child: ImageFiltered(
                          imageFilter: ImageFilter.blur(sigmaX: 90, sigmaY: 90),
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
                          skin: skin,
                          slowT: _slowAnim.value,
                          fastT: _fastAnim.value,
                          isPlaying: widget.isPlaying,
                          accent: widget.accent,
                          secondary: secColor,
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

              const Positioned.fill(child: YoinGrainOverlay(opacity: 0.025)),

              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1320),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(36, 10, 36, 14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          flex: 5,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: _buildLeftStage(skin, artSize, secColor),
                          ),
                        ),
                        const SizedBox(width: 40),
                        Expanded(
                          flex: 6,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(panelR),
                            child: BackdropFilter(
                              filter: ImageFilter.blur(sigmaX: 34, sigmaY: 34),
                              child: Container(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: switch (skin) {
                                      YoinSkin.phosphor => [
                                          const Color(0xFF041A0C).withValues(alpha: 0.74),
                                          const Color(0xFF010803).withValues(alpha: 0.86),
                                        ],
                                      YoinSkin.synthwave => [
                                          const Color(0xFF210A38).withValues(alpha: 0.62),
                                          const Color(0xFF090414).withValues(alpha: 0.74),
                                        ],
                                      YoinSkin.bloodMoon => [
                                          const Color(0xFF1F0409).withValues(alpha: 0.70),
                                          const Color(0xFF060102).withValues(alpha: 0.84),
                                        ],
                                      YoinSkin.obsidianGold => [
                                          const Color(0xFF1A140A).withValues(alpha: 0.68),
                                          const Color(0xFF070503).withValues(alpha: 0.82),
                                        ],
                                      _ => [
                                          Colors.white.withValues(alpha: 0.07),
                                          Colors.black.withValues(alpha: 0.44),
                                        ],
                                    },
                                  ),
                                  borderRadius: BorderRadius.circular(panelR),
                                  border: Border.all(
                                    color: skin == YoinSkin.editorial
                                        ? Colors.white.withValues(alpha: 0.14)
                                        : widget.accent.withValues(alpha: 0.42),
                                    width: skin == YoinSkin.monolith ? 1.5 : 1.1,
                                  ),
                                ),
                                padding: const EdgeInsets.fromLTRB(22, 14, 22, 14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    // Segmented LYRICS | UP NEXT Drawer Switcher
                                    Row(
                                      children: [
                                        _StageTabPill(
                                          label: 'LYRICS',
                                          icon: Icons.lyrics_rounded,
                                          active: !_showQueue,
                                          accent: widget.accent,
                                          isMono: skin == YoinSkin.monolith,
                                          onTap: () => _switchRightTab(false),
                                        ),
                                        const SizedBox(width: 8),
                                        _StageTabPill(
                                          label: 'UP NEXT (${widget.queue.length})',
                                          icon: Icons.queue_music_rounded,
                                          active: _showQueue,
                                          accent: widget.accent,
                                          isMono: skin == YoinSkin.monolith,
                                          onTap: () => _switchRightTab(true),
                                        ),
                                        const Spacer(),
                                        Text(
                                          widget.isPlaying ? '● LIVE' : '○ PAUSED',
                                          style: TextStyle(
                                            fontFamily: 'monospace',
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 1.2,
                                            color: widget.isPlaying
                                                ? widget.accent
                                                : Colors.white.withValues(alpha: 0.40),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Divider(
                                      height: 1,
                                      color: widget.accent.withValues(alpha: 0.18),
                                    ),
                                    const SizedBox(height: 8),
                                    Expanded(
                                      child: AnimatedSwitcher(
                                        duration: const Duration(milliseconds: 220),
                                        child: _showQueue
                                            ? KeyedSubtree(
                                                key: const ValueKey('queue_drawer'),
                                                child: _buildQueueDrawer(skin),
                                              )
                                            : KeyedSubtree(
                                                key: const ValueKey('lyrics_drawer'),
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
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _StageTabPill extends StatelessWidget {
  const _StageTabPill({
    required this.label,
    required this.icon,
    required this.active,
    required this.accent,
    required this.isMono,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool active;
  final Color accent;
  final bool isMono;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: active
                ? accent.withValues(alpha: 0.18)
                : Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(isMono ? 0 : 8),
            border: Border.all(
              color: active
                  ? accent.withValues(alpha: 0.65)
                  : Colors.white.withValues(alpha: 0.10),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13.5, color: active ? accent : Colors.white54),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.1,
                  color: active ? Colors.white : Colors.white60,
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
    required this.accent,
    required this.thumbRadius,
    required this.onTap,
  });

  final int index;
  final YoinTrack track;
  final bool isActive;
  final bool isPlaying;
  final Color accent;
  final double thumbRadius;
  final VoidCallback onTap;

  @override
  State<_QueueTrackRow> createState() => _QueueTrackRowState();
}

class _QueueTrackRowState extends State<_QueueTrackRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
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
                ? widget.accent.withValues(alpha: 0.16)
                : (_hover ? Colors.white.withValues(alpha: 0.06) : Colors.transparent),
            borderRadius: BorderRadius.circular(widget.thumbRadius == 0 ? 0 : 10),
            border: Border.all(
              color: widget.isActive
                  ? widget.accent.withValues(alpha: 0.52)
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
                        color: widget.accent,
                      )
                    : Text(
                        (widget.index + 1).toString().padLeft(2, '0'),
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colors.white.withValues(alpha: 0.38),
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
                        fontSize: 12.5,
                        fontWeight: widget.isActive ? FontWeight.w800 : FontWeight.w600,
                        color: widget.isActive ? widget.accent : Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.track.artistOverride ?? 'Local Track',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.white.withValues(alpha: 0.52),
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
                      ? widget.accent.withValues(alpha: 0.85)
                      : Colors.white.withValues(alpha: 0.32),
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
// CUSTOM THEME PAINTERS
// =============================================================================

class _ThemeStageBackdropPainter extends CustomPainter {
  _ThemeStageBackdropPainter({
    required this.skin,
    required this.slowT,
    required this.fastT,
    required this.isPlaying,
    required this.accent,
    required this.secondary,
  });

  final YoinSkin skin;
  final double slowT;
  final double fastT;
  final bool isPlaying;
  final Color accent;
  final Color secondary;

  @override
  void paint(Canvas canvas, Size size) {
    final angle = slowT * 2 * math.pi;

    if (skin == YoinSkin.synthwave) {
      final sunC = Offset(size.width * 0.25, size.height * 0.46);
      final sunR = math.min(size.width, size.height) * 0.34;
      final sunPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFFFFD166).withValues(alpha: 0.36),
            YoinTheme.synthPink.withValues(alpha: 0.28),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: sunC, radius: sunR));
      canvas.drawCircle(sunC, sunR, sunPaint);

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
              YoinTheme.gold24k.withValues(alpha: 0.22),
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
      200,
      Paint()
        ..color = accent.withValues(alpha: isPlaying ? 0.16 : 0.07)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 120),
    );
    canvas.drawCircle(
      orb2,
      220,
      Paint()
        ..color = secondary.withValues(alpha: isPlaying ? 0.14 : 0.06)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 130),
    );
  }

  @override
  bool shouldRepaint(covariant _ThemeStageBackdropPainter old) => true;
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
    final w = (size.width - 14) / 2;
    _drawGauge(canvas, Rect.fromLTWH(0, 0, w, size.height), 0.0);
    _drawGauge(canvas, Rect.fromLTWH(w + 14, 0, w, size.height), 1.3);
  }

  void _drawGauge(Canvas canvas, Rect rect, double offset) {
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
      math.pi * 0.64,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = YoinTheme.warmBrass.withValues(alpha: 0.45),
    );

    final phase = t * 2 * math.pi + offset;
    final level = isPlaying
        ? (0.35 + ((math.sin(phase * 2) + math.cos(phase * 3)) * 0.25).abs()).clamp(0.1, 0.92)
        : 0.08;
    final needleAngle = -math.pi * 0.82 + level * (math.pi * 0.64);
    final tip = Offset(
      pivot.dx + math.cos(needleAngle) * (r + 4),
      pivot.dy + math.sin(needleAngle) * (r + 4),
    );
    canvas.drawLine(
      pivot,
      tip,
      Paint()
        ..color = level > 0.78 ? const Color(0xFFFF4D2E) : YoinTheme.warmCream
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(pivot, 3.5, Paint()..color = YoinTheme.warmBrass);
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
    const segs = 18;
    final segH = (size.height - (segs - 1) * 4) / segs;
    final phase = t * 2 * math.pi + phaseOffset;
    final lit = isPlaying
        ? (5 + ((math.sin(phase * 2) + math.cos(phase * 3)) * 0.5).abs() * (segs - 5)).round()
        : 2;

    for (var i = 0; i < segs; i++) {
      final y = size.height - ((i + 1) * segH + i * 4);
      final frac = i / (segs - 1);
      final c = Color.lerp(botColor, topColor, frac)!;
      final isLit = i < lit;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(2, y, size.width - 4, segH), const Radius.circular(2)),
        Paint()..color = c.withValues(alpha: isLit ? 0.92 : 0.12),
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
      for (double x = 0; x <= size.width; x += 2.5) {
        final norm = x / size.width;
        final env = math.sin(norm * math.pi);
        final amp = isPlaying
            ? (math.sin(phase * (3 + ch) + norm * (14 + ch * 5)) *
                    math.cos(phase * 2 - norm * 6)) *
                (size.height * 0.42) *
                env
            : 1.0;
        final y = mid + amp;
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
          ..strokeWidth = ch == 0 ? 2.2 : 1.2
          ..color = color.withValues(alpha: ch == 0 ? 0.95 : 0.45),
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
    final mid = size.height * 0.5;
    final path = Path();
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
    final mid = size.height * 0.5;
    final phase = t * 2 * math.pi;
    for (int layer = 0; layer < 3; layer++) {
      final path = Path();
      for (double x = 0; x <= size.width; x += 3) {
        final norm = x / size.width;
        final env = math.sin(norm * math.pi);
        final amp = isPlaying
            ? math.sin(phase * 2 + norm * (8 + layer * 2) + layer) * (14.0 - layer * 3) * env
            : 1.5;
        final y = mid + amp;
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
          ..color = (layer == 0 ? primary : secondary).withValues(alpha: 0.85 - layer * 0.25),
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
    const bars = 40;
    final midY = size.height * 0.72;
    final step = size.width / bars;
    final phase = t * 2 * math.pi;

    for (var i = 0; i < bars; i++) {
      final x = i * step + step * 0.5;
      final centerW = 1.0 - ((i - (bars - 1) / 2).abs() / (bars / 2));
      final wave = ((math.sin(phase * 2 + i * 0.36) + math.cos(phase * 3 - i * 0.2)) * 0.5).abs();
      final h = isPlaying ? (3.0 + wave * 26.0 * (0.35 + centerW * 0.65)) : 2.5;
      final col = Color.lerp(accent, secondary, i / (bars - 1))!;
      canvas.drawLine(
        Offset(x, midY),
        Offset(x, midY - h),
        Paint()
          ..color = col.withValues(alpha: isPlaying ? 0.92 : 0.25)
          ..strokeWidth = skin == YoinSkin.monolith ? 2.0 : 3.0
          ..strokeCap = skin == YoinSkin.monolith ? StrokeCap.square : StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StudioBarMeterPainter old) => true;
}