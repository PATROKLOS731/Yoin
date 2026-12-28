import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../core/theme/yoin_theme.dart';
import '../core/theme/yoin_visual_settings.dart';
import '../engine/folder_scanner.dart';
import 'folder_mosaic_art.dart';
import 'yoin_skin_studio.dart';

/// 3D Perspective Cover Flow browser for offline folders & albums.
/// Supports mouse wheel, drag with momentum, click-to-center, glossy floor
/// reflections, and a fast index scrubber rail.
class YoinCoverFlowBrowser extends StatefulWidget {
  const YoinCoverFlowBrowser({
    super.key,
    required this.folders,
    required this.visual,
    required this.accent,
    required this.onOpenFolder,
    required this.onPlayFolder,
    required this.onShuffleFolder,
    this.coverPathResolver,
  });

  final List<YoinFolder> folders;
  final YoinVisualSettings visual;
  final Color accent;
  final ValueChanged<YoinFolder> onOpenFolder;
  final ValueChanged<YoinFolder> onPlayFolder;
  final ValueChanged<YoinFolder> onShuffleFolder;
  final String? Function(YoinFolder folder)? coverPathResolver;

  @override
  State<YoinCoverFlowBrowser> createState() => _YoinCoverFlowBrowserState();
}

class _YoinCoverFlowBrowserState extends State<YoinCoverFlowBrowser>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animCtrl;
  Animation<double>? _snapAnim;
  double _page = 0.0;
  int _lastWheelMs = 0;

  int get _maxIdx => math.max(0, widget.folders.length - 1);
  int get _activeIdx => _page.round().clamp(0, _maxIdx);

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    )..addListener(() {
        final anim = _snapAnim;
        if (anim != null && mounted) {
          setState(() => _page = anim.value);
        }
      });
  }

  @override
  void didUpdateWidget(covariant YoinCoverFlowBrowser oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_page > _maxIdx) {
      _page = _maxIdx.toDouble();
    }
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    super.dispose();
  }

  void _animateToIndex(int target, {int durationMs = 340}) {
    final clamped = target.clamp(0, _maxIdx).toDouble();
    if ((_page - clamped).abs() < 0.002) {
      setState(() => _page = clamped);
      return;
    }
    _animCtrl.stop();
    _animCtrl.duration = Duration(milliseconds: durationMs);
    _snapAnim = Tween<double>(begin: _page, end: clamped).animate(
      CurvedAnimation(parent: _animCtrl, curve: Curves.easeOutCubic),
    );
    _animCtrl.forward(from: 0.0);
  }

  void _handlePointerSignal(PointerSignalEvent ev) {
    if (ev is! PointerScrollEvent || widget.folders.length <= 1) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastWheelMs < 85) return;
    final delta = ev.scrollDelta.dy.abs() >= ev.scrollDelta.dx.abs()
        ? ev.scrollDelta.dy
        : ev.scrollDelta.dx;
    if (delta.abs() < 4) return;
    _lastWheelMs = now;
    HapticFeedback.selectionClick();
    _animateToIndex(_activeIdx + (delta > 0 ? 1 : -1), durationMs: 260);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.folders.isEmpty) return const SizedBox.shrink();

    final visual = widget.visual;
    final accent = widget.accent;
    final isMonoFont = visual.isHifi || visual.isMonolith || visual.isCyber || visual.isPhosphor;
    final activeFolder = widget.folders[_activeIdx];
    final activeTracks = activeFolder.allTracksRecursive;
    final losslessCount = activeTracks.where((t) => t.isLossless).length;
    final cleanTitle = YoinTheme.cleanFolderLabel(activeFolder.name);

    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final isCompact = w < 680;
        final cardSize = isCompact
            ? (w * 0.50).clamp(164.0, 224.0)
            : (w * 0.24).clamp(206.0, 274.0);
        final stageHeight = cardSize * 1.48;
        final sideSpacing = cardSize * (isCompact ? 0.50 : 0.56);
        final radius = visual.isMonolith
            ? 0.0
            : (visual.isCyber || visual.isPhosphor ? 4.0 : 12.0);

        final centerIdx = _page.round().clamp(0, _maxIdx);
        final minVisible = math.max(0, centerIdx - 4);
        final maxVisible = math.min(_maxIdx, centerIdx + 4);
        final visibleIndices = <int>[
          for (var i = minVisible; i <= maxVisible; i++) i,
        ]..sort((a, b) => (b - _page).abs().compareTo((a - _page).abs()));

        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 3D Perspective Cover Flow Stage
              Listener(
                onPointerSignal: _handlePointerSignal,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (_) => _animCtrl.stop(),
                  onHorizontalDragUpdate: (details) {
                    if (widget.folders.length <= 1) return;
                    final stepPx = cardSize * 0.72;
                    var next = _page - details.delta.dx / stepPx;
                    // Gentle rubber-band overscroll at both ends
                    if (next < 0) {
                      next = next * 0.35;
                    } else if (next > _maxIdx) {
                      next = _maxIdx + (next - _maxIdx) * 0.35;
                    }
                    setState(() => _page = next);
                  },
                  onHorizontalDragEnd: (details) {
                    final vx = details.primaryVelocity ?? 0.0;
                    final momentum = (-vx / 850.0).clamp(-2.0, 2.0);
                    final target = (_page + momentum).round().clamp(0, _maxIdx);
                    if (target != _activeIdx) HapticFeedback.selectionClick();
                    _animateToIndex(target);
                  },
                  child: SizedBox(
                    width: double.infinity,
                    height: stageHeight,
                    child: Stack(
                      alignment: Alignment.center,
                      clipBehavior: Clip.none,
                      children: [
                        // Subtle floor horizon line + ambient spotlight under centered cover
                        Positioned(
                          bottom: stageHeight * 0.14,
                          child: IgnorePointer(
                            child: Container(
                              width: cardSize * 2.2,
                              height: cardSize * 0.42,
                              decoration: BoxDecoration(
                                gradient: RadialGradient(
                                  colors: [
                                    accent.withValues(
                                        alpha: visual.isMonolith ? 0.10 : 0.24),
                                    Colors.transparent,
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 24,
                          right: 24,
                          bottom: stageHeight * 0.28,
                          child: IgnorePointer(
                            child: Container(
                              height: 1,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    Colors.transparent,
                                    accent.withValues(alpha: 0.28),
                                    Colors.transparent,
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),

                        // Depth-sorted 3D sleeves (outermost first, centered cover on top)
                        for (final idx in visibleIndices)
                          _buildSleeveCard(
                            index: idx,
                            folder: widget.folders[idx],
                            cardSize: cardSize,
                            sideSpacing: sideSpacing,
                            radius: radius,
                            accent: accent,
                            visual: visual,
                          ),

                        // Desktop Left / Right quick step buttons
                        if (!isCompact && widget.folders.length > 1) ...[
                          Positioned(
                            left: 8,
                            top: cardSize * 0.44,
                            child: _CoverFlowArrowBtn(
                              icon: Icons.chevron_left_rounded,
                              enabled: _activeIdx > 0,
                              visual: visual,
                              accent: accent,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                _animateToIndex(_activeIdx - 1, durationMs: 260);
                              },
                            ),
                          ),
                          Positioned(
                            right: 8,
                            top: cardSize * 0.44,
                            child: _CoverFlowArrowBtn(
                              icon: Icons.chevron_right_rounded,
                              enabled: _activeIdx < _maxIdx,
                              visual: visual,
                              accent: accent,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                _animateToIndex(_activeIdx + 1, durationMs: 260);
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 6),

              // Active Folder Readout + Quick Actions
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  children: [
                    Text(
                      visual.isMonolith ? cleanTitle.toUpperCase() : cleanTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: isMonoFont ? 'monospace' : null,
                        fontSize: isCompact ? 17 : 20,
                        fontWeight: FontWeight.w900,
                        letterSpacing: visual.isMonolith ? 1.1 : 0.2,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${activeTracks.length} TRACK${activeTracks.length == 1 ? '' : 'S'}'
                      '${losslessCount > 0 ? '  •  $losslessCount LOSSLESS' : ''}'
                      '  •  ${(_activeIdx + 1).toString().padLeft(2, '0')} / ${widget.folders.length.toString().padLeft(2, '0')}',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.1,
                        color: accent.withValues(alpha: 0.88),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: activeTracks.isEmpty
                              ? null
                              : () {
                                  HapticFeedback.mediumImpact();
                                  widget.onPlayFolder(activeFolder);
                                },
                          style: FilledButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                YoinTheme.controlRadius(visual),
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: const Text(
                            'PLAY ALL',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.9,
                            ),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: activeTracks.isEmpty
                              ? null
                              : () {
                                  HapticFeedback.lightImpact();
                                  widget.onShuffleFolder(activeFolder);
                                },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: BorderSide(
                              color: Colors.white.withValues(alpha: 0.24),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                YoinTheme.controlRadius(visual),
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.shuffle_rounded, size: 16),
                          label: const Text(
                            'SHUFFLE',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            widget.onOpenFolder(activeFolder);
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: accent,
                            side: BorderSide(
                              color: accent.withValues(alpha: 0.52),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                YoinTheme.controlRadius(visual),
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.folder_open_rounded, size: 16),
                          label: const Text(
                            'OPEN',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                      ],
                    ),

                    // Fast Cover Flow Scrubber Rail
                    if (widget.folders.length > 1) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        width: isCompact ? w * 0.78 : 340,
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 2.5,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 5.5,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 12,
                            ),
                            activeTrackColor: accent,
                            inactiveTrackColor:
                                Colors.white.withValues(alpha: 0.14),
                            thumbColor: Colors.white,
                          ),
                          child: Slider(
                            value: _page.clamp(0.0, _maxIdx.toDouble()),
                            min: 0.0,
                            max: _maxIdx.toDouble(),
                            onChanged: (v) {
                              _animCtrl.stop();
                              setState(() => _page = v);
                            },
                            onChangeEnd: (v) => _animateToIndex(v.round()),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSleeveCard({
    required int index,
    required YoinFolder folder,
    required double cardSize,
    required double sideSpacing,
    required double radius,
    required Color accent,
    required YoinVisualSettings visual,
  }) {
    final diff = index - _page;
    final absDiff = diff.abs();
    final clampedSide = diff.clamp(-1.0, 1.0);

    // Classic Cover Flow positioning: centered card stands out, side sleeves fan tightly
    final extraStack = absDiff > 1.0 ? (absDiff - 1.0) * (sideSpacing * 0.56) : 0.0;
    final tx = clampedSide * sideSpacing + (diff >= 0 ? extraStack : -extraStack);
    final scale = (1.0 - (absDiff * 0.14).clamp(0.0, 0.30));
    final rotY = -clampedSide * 0.88; // ~50 deg tilt toward center
    final opacity = (1.0 - (absDiff * 0.18)).clamp(0.28, 1.0);
    final isCenter = absDiff < 0.35;

    final matrix = Matrix4.identity()
      ..setEntry(3, 2, 0.00145)
      ..translateByDouble(tx, (absDiff * 6.0).clamp(0.0, 14.0), 0.0, 1.0)
      ..rotateY(rotY)
      ..scaleByDouble(scale, scale, 1.0, 1.0);

    final overrideCover = widget.coverPathResolver?.call(folder);
    final coverArt = FolderMosaicArt(
      folder: folder,
      accent: accent,
      size: cardSize,
      overrideCoverPath: overrideCover,
    );

    final reflectionH = cardSize * 0.36;

    return Transform(
      alignment: Alignment.center,
      transform: matrix,
      child: Opacity(
        opacity: opacity,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () {
              if (isCenter) {
                HapticFeedback.lightImpact();
                widget.onOpenFolder(folder);
              } else {
                HapticFeedback.selectionClick();
                _animateToIndex(index);
              }
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Primary 3D Album Sleeve
                Container(
                  width: cardSize,
                  height: cardSize,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(radius),
                    border: Border.all(
                      color: isCenter
                          ? accent.withValues(alpha: 0.85)
                          : Colors.white.withValues(alpha: 0.16),
                      width: isCenter ? 1.6 : 0.9,
                    ),
                    boxShadow: [
                      if (isCenter && !visual.isMonolith)
                        BoxShadow(
                          color: accent.withValues(alpha: 0.30),
                          blurRadius: 34,
                          spreadRadius: 2,
                        ),
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isCenter ? 0.72 : 0.55),
                        blurRadius: isCenter ? 26 : 16,
                        offset: const Offset(0, 14),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      coverArt,
                      // Subtle vinyl sleeve top-edge specular sheen
                      IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Colors.white.withValues(alpha: isCenter ? 0.14 : 0.06),
                                Colors.transparent,
                                Colors.black.withValues(alpha: isCenter ? 0.12 : 0.32),
                              ],
                              stops: const [0.0, 0.42, 1.0],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 2),

                // Glossy Floor Reflection (flipped vertically + faded out)
                IgnorePointer(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(radius),
                    child: SizedBox(
                      width: cardSize,
                      height: reflectionH,
                      child: ShaderMask(
                        shaderCallback: (bounds) => const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0x4DFFFFFF),
                            Color(0x14FFFFFF),
                            Color(0x00FFFFFF),
                          ],
                          stops: [0.0, 0.48, 1.0],
                        ).createShader(bounds),
                        blendMode: BlendMode.dstIn,
                        child: Transform(
                          alignment: Alignment.center,
                          transform: Matrix4.diagonal3Values(1.0, -1.0, 1.0),
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: SizedBox(
                              width: cardSize,
                              height: cardSize,
                              child: coverArt,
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
      ),
    );
  }
}

class _CoverFlowArrowBtn extends StatelessWidget {
  const _CoverFlowArrowBtn({
    required this.icon,
    required this.enabled,
    required this.visual,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final bool enabled;
  final YoinVisualSettings visual;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !enabled,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: enabled ? 1.0 : 0.25,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              width: 36,
              height: 36,
              decoration: yoinSkinSurfaceDecoration(
                visual: visual,
                accent: accent,
                selected: false,
              ),
              child: Icon(icon, size: 22, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}
