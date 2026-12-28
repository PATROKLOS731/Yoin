import '../../widgets/yoin_minimal_mode.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../../core/shaders/fluid_background.dart';
import '../../core/theme/appearance_sheet.dart';
import '../../core/theme/yoin_theme.dart';
import '../../core/theme/yoin_visual_settings.dart';
import '../../engine/acoustic_analyzer.dart';
import '../../engine/folder_scanner.dart';
import '../../engine/media_name_cleaner.dart';
import '../../engine/multi_queue_store.dart';
import '../../engine/native_fft_engine.dart';
import '../../engine/yoin_db.dart';
import '../../engine/yoin_player.dart';
import '../../widgets/marquee_text.dart';
import '../../widgets/track_thumbnail.dart';
import '../../widgets/yoin_desktop_full_player.dart';
import '../../widgets/yoin_desktop_player_stage.dart';
import '../../widgets/yoin_dock_chrome.dart';
import '../../widgets/yoin_immersive_lyrics_stage.dart';
import '../../widgets/yoin_mobile_full_player.dart';
import '../../widgets/yoin_skin_studio.dart';
import '../../widgets/yoin_window_titlebar.dart';
import '../audio/sound_lab_sheet.dart';
import '../discover/download_folder_sheet.dart';
import '../library/tag_cover_editor_sheet.dart';
import '../library/vibe_tag_sheet.dart';
import '../lyrics/kinetic_lyrics_view.dart';
import '../lyrics/lyrics_engine.dart';
import '../lyrics/lyrics_sync_editor.dart';
import '../video/pro_video_player.dart';
import 'audio_ring_visualizer.dart';
import 'canvas_background.dart';
import 'drive_mode_screen.dart';
import 'live_fft_bar_strip.dart';
import 'speed_pitch_sheet.dart';
import 'track_info_sheet.dart';
import 'vinyl_disc_widget.dart';
import 'waveform_seekbar.dart';

class MorphingPlayerOverlay extends ConsumerStatefulWidget {
  const MorphingPlayerOverlay({
    super.key,
    required this.bottomDockClearance,
  });

  final double bottomDockClearance;

  @override
  ConsumerState<MorphingPlayerOverlay> createState() =>
      MorphingPlayerOverlayState();
}

class MorphingPlayerOverlayState extends ConsumerState<MorphingPlayerOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _expandCtrl;
  late final AnimationController _miniVinylCtrl;
  bool _showLyrics = false;
  double _miniSwipeDx = 0.0;
  bool _miniSwipeArmed = false;
  Offset? _lastStageTapPos;
  int _seekHudDir = 0;
  Timer? _seekHudTimer;

  bool get isExpanded => _expandCtrl.value > 0.15;
  bool get _isDesktopOs =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  @override
  void initState() {
    super.initState();
    _expandCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
    _miniVinylCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 9),
    );
  }

  @override
  void dispose() {
    _expandCtrl.dispose();
    _seekHudTimer?.cancel();
    _miniVinylCtrl.dispose();
    super.dispose();
  }

  void expand() {
    FocusManager.instance.primaryFocus?.unfocus();
    _expandCtrl.animateTo(1.0, curve: Curves.easeOutCubic);
  }
  void collapse() => _expandCtrl.animateTo(0.0, curve: Curves.easeOutCubic);

  void _triggerDoubleTapSeek(int deltaSec, YoinPlayerNotifier notifier) {
    final cur = notifier.positionNotifier.value;
    final dur = notifier.durationNotifier.value;
    var nextMs = cur.inMilliseconds + deltaSec * 1000;
    if (dur.inMilliseconds > 0) {
      nextMs = nextMs.clamp(0, dur.inMilliseconds);
    } else if (nextMs < 0) {
      nextMs = 0;
    }
    HapticFeedback.lightImpact();
    notifier.seek(Duration(milliseconds: nextMs));
    _seekHudTimer?.cancel();
    setState(() => _seekHudDir = deltaSec < 0 ? -1 : 1);
    _seekHudTimer = Timer(const Duration(milliseconds: 620), () {
      if (mounted) setState(() => _seekHudDir = 0);
    });
  }

  Future<void> _saveQueueAsPlaylist(
    BuildContext context,
    List<YoinTrack> queue,
  ) async {
    if (queue.isEmpty) return;
    final ctrl = TextEditingController(text: 'Queue Mix (${queue.length})');
    final savedName = await showDialog<String>(
      context: context,
      builder: (dCtx) => AlertDialog(
        backgroundColor: const Color(0xFF0E1220),
        title: const Text(
          'Save Queue as Playlist',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Playlist name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dCtx, ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (savedName != null && savedName.isNotEmpty) {
      await YoinDb.savePlaylist(savedName, queue);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Saved "$savedName" (${queue.length} tracks) to Library',
            ),
          ),
        );
      }
    }
  }

  Future<void> _saveMultiQueueSlot(
    BuildContext context,
    YoinPlayerState state,
    YoinPlayerNotifier notifier,
  ) async {
    if (state.queue.isEmpty) return;
    final curTitle = state.currentTrack?.title ?? 'Session';
    final ctrl = TextEditingController(
      text: curTitle.length > 24 ? curTitle.substring(0, 24) : curTitle,
    );
    final slotName = await showDialog<String>(
      context: context,
      builder: (dCtx) => AlertDialog(
        backgroundColor: const Color(0xFF0E1220),
        title: const Text(
          'Save to Multi-Queue Slot',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Slot name (saves exact track & position)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dCtx, ctrl.text.trim()),
            child: const Text('Save Slot'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (slotName != null && slotName.isNotEmpty) {
      await MultiQueueStore.saveSlot(
        name: slotName,
        tracks: state.queue,
        currentIndex: state.currentIndex,
        positionMs: notifier.positionNotifier.value.inMilliseconds,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Saved queue slot "$slotName"')),
        );
      }
    }
  }

  Future<void> _launchSonicFlowFromTrack(
    BuildContext context,
    YoinTrack track,
    YoinPlayerNotifier notifier,
  ) async {
    final flow = await AcousticAnalyzer.buildSonicFlowQueue(
      seed: track,
      pool: notifier.localLibrary,
      limit: 40,
    );
    await notifier.playTracks(flow, startIndex: 0);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Sonic Flow active (${flow.length} matched tracks)'),
        ),
      );
    }
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  bool _isLosslessTrack(YoinTrack t) {
    final e = t.extension.toUpperCase();
    return e == 'FLAC' ||
        e == 'WAV' ||
        e == 'ALAC' ||
        e == 'AIFF' ||
        e == 'APE' ||
        e == 'WV' ||
        e == 'DSF' ||
        e == 'DFF';
  }

  Future<void> _openAddToPlaylist(BuildContext context, YoinTrack track) async {
    final playlists = await YoinDb.getPlaylists();
    if (!context.mounted) return;
    final nameCtrl = TextEditingController();

    final sheetVisual = ref.read(yoinVisualSettingsProvider);
    final sheetAccent = YoinTheme.skinAccent(
      sheetVisual,
      ref.read(yoinPlayerProvider).shaderColors,
    );
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: yoinSkinBaseBg(sheetVisual),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(
            sheetVisual.isMonolith ? 0 : (sheetVisual.isCyber ? 6 : 24),
          ),
        ),
      ),
      builder: (ctx) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          22,
          20,
          22,
          MediaQuery.viewInsetsOf(ctx).bottom +
              MediaQuery.paddingOf(ctx).bottom +
              24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Save to Playlist',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      hintText: 'New playlist name...',
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.08),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () async {
                    final n = nameCtrl.text.trim();
                    if (n.isEmpty) return;
                    await YoinDb.savePlaylist(n, [track]);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: const Text('Create'),
                ),
              ],
            ),
            if (playlists.isNotEmpty) ...[
              const SizedBox(height: 12),
              ...playlists.map((pl) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading:
                        Icon(Icons.playlist_add_rounded, color: sheetAccent),
                    title: Text(pl.name),
                    subtitle: Text('${pl.tracks.length} tracks'),
                    onTap: () async {
                      await YoinDb.addTrackToPlaylist(pl.id, track);
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                  )),
            ],
          ],
        ),
      ),
    );
    nameCtrl.dispose();
  }

  void _openSleepTimerSheet(
    BuildContext context,
    Duration? current,
    YoinPlayerNotifier notifier,
  ) {
    const options = [10, 15, 30, 45, 60];
    final sheetVisual = ref.read(yoinVisualSettingsProvider);
    final sheetAccent = YoinTheme.skinAccent(
      sheetVisual,
      ref.read(yoinPlayerProvider).shaderColors,
    );
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: yoinSkinBaseBg(sheetVisual),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(
            sheetVisual.isMonolith ? 0 : (sheetVisual.isCyber ? 6 : 24),
          ),
        ),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          22,
          20,
          22,
          MediaQuery.paddingOf(ctx).bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.bedtime_rounded, color: sheetAccent),
                const SizedBox(width: 10),
                const Text(
                  'Sleep Timer',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const Spacer(),
                if (current != null)
                  TextButton(
                    onPressed: () {
                      notifier.setSleepTimer(null);
                      Navigator.pop(ctx);
                    },
                    child: const Text(
                      'Turn Off',
                      style: TextStyle(color: Colors.redAccent),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: options
                  .map((mins) => FilledButton.tonal(
                        onPressed: () {
                          notifier.setSleepTimer(Duration(minutes: mins));
                          Navigator.pop(ctx);
                        },
                        child: Text('$mins min'),
                      ))
                  .toList(),
            ),
          ],
        ),
      ),
    );
  }

  void _openQueueSheet(BuildContext context, YoinPlayerNotifier notifier) {
    final sheetVisual = ref.read(yoinVisualSettingsProvider);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: yoinSkinBaseBg(sheetVisual),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(
            sheetVisual.isMonolith ? 0 : (sheetVisual.isCyber ? 6 : 24),
          ),
        ),
      ),
      builder: (_) => Consumer(
        builder: (ctx, modalRef, _) {
          final live = modalRef.watch(yoinPlayerProvider);
          final modalVisual = modalRef.watch(yoinVisualSettingsProvider);
          final accent = YoinTheme.skinAccent(modalVisual, live.shaderColors);
          return SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 14, 6),
                  child: Row(
                    children: [
                      Icon(Icons.queue_music_rounded, color: accent),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Up Next',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            'Track ${live.currentIndex + 1} of ${live.queue.length}',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 10.5,
                              color: Colors.white.withValues(alpha: 0.55),
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      if (_isDesktopOs)
                        IconButton(
                          tooltip: 'Pop-Out Mini Deck',
                          onPressed: () {
                            Navigator.pop(ctx);
                            collapse();
                            YoinWindowController.instance.setMiniMode(true);
                          },
                          icon: Icon(
                            Icons.picture_in_picture_alt_rounded,
                            color: accent,
                            size: 20,
                          ),
                        )
                      else
                        IconButton(
                          tooltip: 'Drive Mode',
                          onPressed: () {
                            Navigator.pop(ctx);
                            Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => const DriveModeScreen(),
                              ),
                            );
                          },
                          icon: Icon(
                            Icons.directions_car_filled_rounded,
                            color: accent,
                            size: 21,
                          ),
                        ),
                      if (live.currentTrack != null &&
                          !live.currentTrack!.isStream)
                        IconButton(
                          tooltip: 'Sonic Flow Auto-DJ',
                          onPressed: () {
                            final cur = live.currentTrack!;
                            Navigator.pop(ctx);
                            unawaited(
                              _launchSonicFlowFromTrack(context, cur, notifier),
                            );
                          },
                          icon: Icon(
                            Icons.waves_rounded,
                            color: accent,
                            size: 21,
                          ),
                        ),
                      IconButton(
                        tooltip: 'Save Queue Slot',
                        onPressed: () =>
                            _saveMultiQueueSlot(ctx, live, notifier),
                        icon: Icon(
                          Icons.bookmark_add_outlined,
                          color: accent,
                          size: 21,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Save Queue as Playlist',
                        onPressed: () => _saveQueueAsPlaylist(ctx, live.queue),
                        icon: Icon(
                          Icons.playlist_add_check_rounded,
                          color: accent,
                          size: 22,
                        ),
                      ),
                      if (live.queue.length - live.currentIndex > 1)
                        IconButton(
                          tooltip: 'Clear Upcoming',
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            notifier.clearUpcomingQueue();
                          },
                          icon: const Icon(
                            Icons.clear_all_rounded,
                            color: Colors.white60,
                            size: 21,
                          ),
                        ),
                      Switch(
                        value: live.smartRadioEnabled,
                        activeThumbColor: accent,
                        onChanged: (_) => notifier.toggleSmartRadio(),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Drag handle to reorder · Swipe left to remove',
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.white.withValues(alpha: 0.45),
                      ),
                    ),
                  ),
                ),
                Flexible(
                  child: ReorderableListView.builder(
                    shrinkWrap: true,
                    buildDefaultDragHandles: false,
                    itemCount: live.queue.length,
                    proxyDecorator: (child, _, _) => Material(
                      color: const Color(0xFF171B2C),
                      elevation: 8,
                      borderRadius: BorderRadius.circular(14),
                      child: child,
                    ),
                    onReorderItem: (oldIdx, newIdx) {
                      HapticFeedback.selectionClick();
                      notifier.reorderQueue(oldIdx, newIdx);
                    },
                    itemBuilder: (_, i) {
                      final t = live.queue[i];
                      final active = i == live.currentIndex;
                      final parsed = MediaNameCleaner.parse(t.title, knownArtist: t.artistOverride);
                      return Dismissible(
                        key: ValueKey('q_${t.path}_$i'),
                        direction: DismissDirection.endToStart,
                        background: Container(
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 20),
                          color: Colors.redAccent.withValues(alpha: 0.25),
                          child: const Icon(
                            Icons.delete_outline_rounded,
                            color: Colors.redAccent,
                          ),
                        ),
                        onDismissed: (_) {
                          HapticFeedback.lightImpact();
                          notifier.removeFromQueue(i);
                        },
                        child: ListTile(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            Navigator.pop(ctx);
                            notifier.jumpToQueueIndex(i);
                          },
                          leading: TrackThumbnail(
                            track: t,
                            size: 42,
                            isActive: active,
                          ),
                          title: Text(
                            t.artistOverride != null ? t.title : parsed.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight:
                                  active ? FontWeight.w800 : FontWeight.w500,
                              color: active ? accent : Colors.white,
                            ),
                          ),
                          subtitle: Text(
                            t.artistOverride ?? parsed.artist ?? t.extension,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.white.withValues(alpha: 0.5),
                            ),
                          ),
                          trailing: ReorderableDragStartListener(
                            index: i,
                            child: const Padding(
                              padding: EdgeInsets.all(8),
                              child: Icon(
                                Icons.drag_handle_rounded,
                                color: Colors.white38,
                                size: 20,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(yoinPlayerProvider);
    final visual = ref.watch(yoinVisualSettingsProvider);
    final notifier = ref.read(yoinPlayerProvider.notifier);
    final track = state.currentTrack;

    if (track == null) return const SizedBox.shrink();

    if (state.isPlaying && (visual.isVinyl || visual.isWarm)) {
      if (!_miniVinylCtrl.isAnimating) _miniVinylCtrl.repeat();
    } else if (_miniVinylCtrl.isAnimating) {
      _miniVinylCtrl.stop(canceled: false);
    }

    final screen = MediaQuery.sizeOf(context);
    final colors = state.shaderColors;
    final accent = YoinTheme.skinAccent(visual, colors);

    final parsed = MediaNameCleaner.parse(track.title, knownArtist: track.artistOverride);
    final displayTitle = state.activeOverride?.customTitle ??
        (track.artistOverride != null ? track.title : parsed.title);
    final displaySub = state.activeOverride?.customArtist ??
        track.artistOverride ??
        parsed.artist ??
        YoinTheme.cleanFolderLabel(
          track.folderPath.split(Platform.pathSeparator).last,
        );

    final miniHeight = YoinDockMetrics.miniPlayerHeight;

    return AnimatedBuilder(
      animation: _expandCtrl,
      builder: (context, _) {
        final t = _expandCtrl.value;
        final h = lerpDouble(miniHeight, screen.height, t)!;
        final bottom = lerpDouble(widget.bottomDockClearance, 0.0, t)!;
        final collapsedSide =
            visual.isMonolith ? 0.0 : (YoinDockMetrics.horizontalMargin + 1.0);
        final collapsedRadius = visual.isMonolith
            ? 0.0
            : (YoinDockMetrics.outerRadius(visual) - 1.0).clamp(0.0, 99.0);
        final side = lerpDouble(collapsedSide, 0.0, t)!;
        final radius = lerpDouble(collapsedRadius, 0.0, t)!;

        return Positioned(
          left: side,
          right: side,
          bottom: bottom,
          height: h,
          child: GestureDetector(
            onVerticalDragUpdate: (d) {
              final delta = -d.delta.dy / (screen.height * 0.65);
              _expandCtrl.value = (_expandCtrl.value + delta).clamp(0.0, 1.0);
            },
            onVerticalDragEnd: (d) {
              final v = d.primaryVelocity ?? 0;
              if (v < -450) {
                expand();
              } else if (v > 450) {
                collapse();
              } else if (_expandCtrl.value > 0.35) {
                expand();
              } else {
                collapse();
              }
            },
            child: ClipRRect(
              borderRadius: t < 0.05
                  ? BorderRadius.vertical(top: Radius.circular(radius))
                  : BorderRadius.circular(radius),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (t > 0.02)
                    _buildFullBackdrop(state, visual, colors)
                  else
                    const SizedBox.shrink(),

                  if (t < 0.45)
                    Opacity(
                      opacity: (1.0 - t * 2.4).clamp(0.0, 1.0),
                      child: _buildMiniBar(
                        state: state,
                        visual: visual,
                        notifier: notifier,
                        track: track,
                        title: displayTitle,
                        sub: displaySub,
                        accent: accent,
                        colors: colors,
                        radius: radius,
                      ),
                    ),

                  if (t > 0.15)
                    Opacity(
                      opacity: ((t - 0.15) / 0.85).clamp(0.0, 1.0),
                      child: _buildFullDeck(
                        context: context,
                        state: state,
                        visual: visual,
                        notifier: notifier,
                        track: track,
                        title: displayTitle,
                        sub: displaySub,
                        accent: accent,
                        secondaryAccent:
                            colors.length > 2 ? colors[2] : colors[0],
                        screen: screen,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFullBackdrop(
    YoinPlayerState state,
    YoinVisualSettings visual,
    List<Color> colors,
  ) {
    if (state.canvasMode && state.currentArtBytes != null) {
      return CanvasMotionBackground(
        artBytes: state.currentArtBytes!,
        isPlaying: state.isPlaying,
      );
    }
    return YoinFullPlayerSkinBackdrop(
      visual: visual,
      colors: colors,
      isPlaying: state.isPlaying,
      artBytes: state.currentArtBytes,
      luxFluidLayer: FluidBackground(
        isPlaying: state.isPlaying,
        colorA: colors[0],
        colorB: colors[1],
        colorC: colors[2],
      ),
    );
  }

  Widget _buildMiniBar({
    required YoinPlayerState state,
    required YoinVisualSettings visual,
    required YoinPlayerNotifier notifier,
    required YoinTrack track,
    required String title,
    required String sub,
    required Color accent,
    required List<Color> colors,
    required double radius,
  }) {
    final isMonoFont = visual.isHifi || visual.isMonolith || visual.isCyber;
    final spinVinyl = visual.isVinyl || visual.isWarm;
    final artCorner = spinVinyl
        ? 99.0
        : (visual.isMonolith
            ? 0.0
            : (visual.isCyber ? 3.0 : (visual.isHifi ? 6.0 : 12.0)));
    final isDarkPlayIcon = visual.skin != YoinSkin.bloodMoon &&
        visual.skin != YoinSkin.synthwave;
    final showHiResBadge =
        state.soundLab.bitPerfectMode || _isLosslessTrack(track);

    Widget artThumb = Container(
      width: 46,
      height: 46,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(artCorner),
        border: Border.all(
          color: state.isPlaying
              ? (visual.isCyber
                  ? YoinTheme.cyberMagenta
                  : accent.withValues(alpha: 0.78))
              : (visual.isWarm
                  ? YoinTheme.warmBrass.withValues(alpha: 0.55)
                  : Colors.white.withValues(alpha: 0.22)),
          width: spinVinyl ? 1.8 : (visual.isCyber ? 1.3 : 1.0),
        ),
        boxShadow: (state.isPlaying && !visual.isMonolith)
            ? [
                BoxShadow(
                  color: accent.withValues(alpha: 0.32),
                  blurRadius: 12,
                ),
              ]
            : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 280),
            switchInCurve: Curves.easeOut,
            child: SizedBox.expand(
              key: ValueKey(
                'mini_art_${track.path}_${state.currentArtBytes?.length ?? 0}',
              ),
              child: state.currentArtBytes != null
                  ? Image.memory(
                      state.currentArtBytes!,
                      fit: BoxFit.cover,
                      width: double.infinity,
                      height: double.infinity,
                      gaplessPlayback: true,
                    )
                  : TrackThumbnail(track: track, size: 46, radius: 0),
            ),
          ),
          if (spinVinyl)
            Center(
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.black,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.65),
                    width: 1.2,
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    if (spinVinyl) {
      artThumb = AnimatedBuilder(
        animation: _miniVinylCtrl,
        builder: (_, child) => Transform.rotate(
          angle: _miniVinylCtrl.value * 2 * pi,
          child: child,
        ),
        child: artThumb,
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        expand();
      },
      onHorizontalDragUpdate: (d) {
        final nextDx = (_miniSwipeDx + d.delta.dx).clamp(-64.0, 64.0);
        final crossed = nextDx.abs() >= 42.0;
        if (crossed && !_miniSwipeArmed) {
          HapticFeedback.selectionClick();
          _miniSwipeArmed = true;
        } else if (!crossed && _miniSwipeArmed) {
          _miniSwipeArmed = false;
        }
        setState(() => _miniSwipeDx = nextDx);
      },
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        final dx = _miniSwipeDx;
        setState(() {
          _miniSwipeDx = 0.0;
          _miniSwipeArmed = false;
        });
        if (v < -260 || dx < -42) {
          HapticFeedback.mediumImpact();
          notifier.next();
        } else if (v > 260 || dx > 42) {
          HapticFeedback.mediumImpact();
          notifier.previous();
        }
      },
      onHorizontalDragCancel: () => setState(() {
        _miniSwipeDx = 0.0;
        _miniSwipeArmed = false;
      }),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_miniSwipeDx > 6)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 14),
                child: Opacity(
                  opacity: ((_miniSwipeDx - 6) / 36).clamp(0.0, 1.0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.skip_previous_rounded,
                          size: 18, color: accent),
                      const SizedBox(width: 4),
                      Text(
                        'PREV',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_miniSwipeDx < -6)
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(right: 14),
                child: Opacity(
                  opacity: ((-_miniSwipeDx - 6) / 36).clamp(0.0, 1.0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'NEXT',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          color: accent,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.skip_next_rounded, size: 18, color: accent),
                    ],
                  ),
                ),
              ),
            ),
          Transform.translate(
            offset: Offset(_miniSwipeDx * 0.45, 0),
            child: Opacity(
              opacity: (1.0 - (_miniSwipeDx.abs() / 180)).clamp(0.76, 1.0),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.transparent,
                  borderRadius:
                      BorderRadius.vertical(top: Radius.circular(radius)),
                ),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 4, bottom: 1),
                      child: Container(
                        width: visual.isMonolith ? 36 : 28,
                        height: visual.isMonolith ? 2 : 2.5,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.24),
                          borderRadius:
                              BorderRadius.circular(visual.isMonolith ? 0 : 99),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(10, 0, 6, 2),
                        child: Row(
                          children: [
                            Expanded(
                              child: AnimatedContainer(
                                duration: _miniSwipeDx == 0.0
                                    ? const Duration(milliseconds: 220)
                                    : Duration.zero,
                                curve: Curves.easeOutCubic,
                                transform: Matrix4.translationValues(
                                  _miniSwipeDx * 0.55,
                                  0,
                                  0,
                                ),
                                child: Row(
                                  children: [
                                    artThumb,
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              if (showHiResBadge) ...[
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 4,
                                                    vertical: 1,
                                                  ),
                                                  margin: const EdgeInsets.only(
                                                    right: 5,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: accent.withValues(
                                                      alpha: 0.18,
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                      visual.isMonolith ? 0 : 3,
                                                    ),
                                                    border: Border.all(
                                                      color: accent.withValues(
                                                        alpha: 0.65,
                                                      ),
                                                      width: 0.7,
                                                    ),
                                                  ),
                                                  child: Text(
                                                    state.soundLab
                                                            .bitPerfectMode
                                                        ? 'BP'
                                                        : track.extension,
                                                    style: TextStyle(
                                                      fontFamily: 'monospace',
                                                      fontSize: 7.5,
                                                      fontWeight:
                                                          FontWeight.w900,
                                                      color: accent,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                              Expanded(
                                                child: YoinMarqueeText(
                                                  text: visual.isMonolith
                                                      ? title.toUpperCase()
                                                      : title,
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 13.5,
                                                    letterSpacing:
                                                        visual.isMonolith
                                                            ? 0.5
                                                            : -0.2,
                                                    color: Colors.white,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 1.5),
                                          ValueListenableBuilder<Duration>(
                                            valueListenable:
                                                notifier.positionNotifier,
                                            builder: (_, pos, _) {
                                              String? lyricLine;
                                              if (state.isPlaying &&
                                                  state.lyricsSynced &&
                                                  state.lyrics.isNotEmpty) {
                                                final effMs =
                                                    pos.inMilliseconds +
                                                        state.lyricsOffsetMs;
                                                final idx = LyricsEngine
                                                    .activeIndexFor(
                                                  state.lyrics,
                                                  Duration(
                                                    milliseconds:
                                                        effMs < 0 ? 0 : effMs,
                                                  ),
                                                );
                                                if (idx >= 0 &&
                                                    idx < state.lyrics.length) {
                                                  lyricLine =
                                                      state.lyrics[idx].text;
                                                }
                                              }
                                              final dur = notifier
                                                  .durationNotifier.value;
                                              final rem = dur > pos
                                                  ? dur - pos
                                                  : Duration.zero;
                                              final remStr = dur > Duration.zero
                                                  ? ' · -${_fmt(rem)}'
                                                  : '';

                                              if (state.isResolvingStream) {
                                                return Text(
                                                  'CONNECTING STREAM...',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontFamily: 'monospace',
                                                    fontSize: 10.2,
                                                    fontWeight: FontWeight.w700,
                                                    color: accent,
                                                  ),
                                                );
                                              }

                                              if (lyricLine != null &&
                                                  lyricLine.isNotEmpty &&
                                                  lyricLine != '• • •') {
                                                return Text(
                                                  lyricLine,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontFamily: isMonoFont
                                                        ? 'monospace'
                                                        : null,
                                                    fontSize: 10.8,
                                                    fontWeight: FontWeight.w700,
                                                    color: accent,
                                                  ),
                                                );
                                              }

                                              return Text(
                                                isMonoFont
                                                    ? '${sub.toUpperCase()}$remStr'
                                                    : '$sub$remStr',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontFamily: isMonoFont
                                                      ? 'monospace'
                                                      : null,
                                                  fontSize: 10.5,
                                                  color: Colors.white
                                                      .withValues(alpha: 0.62),
                                                ),
                                              );
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (state.isPlaying) ...[
                              const SizedBox(width: 4),
                              _MiniFftBars(
                                isPlaying: state.isPlaying,
                                accent: accent,
                                seed: track.path,
                              ),
                              const SizedBox(width: 4),
                            ],
                            SizedBox(
                              width: 34,
                              height: 36,
                              child: IconButton(
                                padding: EdgeInsets.zero,
                                visualDensity: VisualDensity.compact,
                                onPressed: () {
                                  HapticFeedback.lightImpact();
                                  notifier.toggleFavoriteCurrent();
                                },
                                icon: Icon(
                                  state.isFavorite
                                      ? Icons.favorite_rounded
                                      : Icons.favorite_border_rounded,
                                  size: 19,
                                  color: state.isFavorite
                                      ? Colors.pinkAccent
                                      : Colors.white54,
                                ),
                              ),
                            ),
                            GestureDetector(
                              onTap: state.isResolvingStream
                                  ? null
                                  : () {
                                      HapticFeedback.mediumImpact();
                                      notifier.togglePlayPause();
                                    },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: switch (visual.skin) {
                                    YoinSkin.hifi => accent,
                                    YoinSkin.cyber => YoinTheme.cyberCyan,
                                    YoinSkin.phosphor =>
                                      YoinTheme.phosphorGreen,
                                    YoinSkin.synthwave => YoinTheme.synthPink,
                                    YoinSkin.obsidianGold => YoinTheme.gold24k,
                                    YoinSkin.bloodMoon =>
                                      YoinTheme.bloodCrimson,
                                    YoinSkin.warm => YoinTheme.warmBrass,
                                    _ => Colors.white,
                                  },
                                  borderRadius: BorderRadius.circular(
                                    visual.isMonolith
                                        ? 0
                                        : (visual.isHifi
                                            ? 7
                                            : (state.isPlaying ? 12 : 19)),
                                  ),
                                ),
                                child: state.isResolvingStream
                                    ? Center(
                                        child: SizedBox(
                                          width: 17,
                                          height: 17,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.2,
                                            color: isDarkPlayIcon
                                                ? Colors.black
                                                : Colors.white,
                                          ),
                                        ),
                                      )
                                    : Icon(
                                        state.isPlaying
                                            ? Icons.pause_rounded
                                            : Icons.play_arrow_rounded,
                                        color: isDarkPlayIcon
                                            ? Colors.black
                                            : Colors.white,
                                        size: 22,
                                      ),
                              ),
                            ),
                            SizedBox(
                              width: 34,
                              height: 36,
                              child: IconButton(
                                padding: EdgeInsets.zero,
                                visualDensity: VisualDensity.compact,
                                onPressed: () {
                                  HapticFeedback.lightImpact();
                                  notifier.next();
                                },
                                icon: const Icon(
                                  Icons.skip_next_rounded,
                                  size: 22,
                                  color: Colors.white70,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    ValueListenableBuilder<Duration>(
                      valueListenable: notifier.positionNotifier,
                      builder: (_, pos, _) {
                        final dur = notifier.durationNotifier.value;
                        final frac = dur.inMilliseconds > 0
                            ? (pos.inMilliseconds / dur.inMilliseconds)
                                .clamp(0.0, 1.0)
                            : 0.0;
                        return LayoutBuilder(
                          builder: (_, box) => GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapDown: (d) {
                              if (dur.inMilliseconds <= 0) return;
                              final f = (d.localPosition.dx / box.maxWidth)
                                  .clamp(0.0, 1.0);
                              HapticFeedback.selectionClick();
                              notifier.seek(
                                Duration(
                                  milliseconds:
                                      (f * dur.inMilliseconds).round(),
                                ),
                              );
                            },
                            child: SizedBox(
                              height: 6,
                              width: box.maxWidth,
                              child: CustomPaint(
                                painter: _MiniProgressPainter(
                                  progress: frac,
                                  accent: accent,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFullDeck({
    required BuildContext context,
    required YoinPlayerState state,
    required YoinVisualSettings visual,
    required YoinPlayerNotifier notifier,
    required YoinTrack track,
    required String title,
    required String sub,
    required Color accent,
    required Color secondaryAccent,
    required Size screen,
  }) {
    final artSize = min(
      screen.width * 0.72,
      screen.height * (screen.height < 720 ? 0.25 : 0.34),
    ).clamp(140.0, 290.0);
    final isMonoFont = visual.isHifi || visual.isMonolith || visual.isCyber;
    final ctrlRadius = YoinTheme.controlRadius(visual);
    final folderLabel = YoinTheme.cleanFolderLabel(
      track.folderPath.split(Platform.pathSeparator).last,
    );

    final isFramed = visual.isWarm || visual.isHifi || visual.isCyber;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          isFramed ? 26 : 20,
          isFramed ? 20 : 8,
          isFramed ? 26 : 20,
          isFramed ? 14 : 6,
        ),
        child: visual.minimalMode
            ? YoinMinimalFullPlayer(
                track: track,
                title: title,
                subtitle: sub,
                artBytes: state.currentArtBytes,
                isPlaying: state.isPlaying,
                queue: state.queue,
                currentIndex: state.currentIndex,
                lyrics: state.lyrics,
                lyricsSynced: state.lyricsSynced,
                positionListenable: notifier.positionNotifier,
                durationListenable: notifier.durationNotifier,
                volumeStream: ref.read(yoinCorePlayerProvider).stream.volume,
                initialVolume: ref.read(yoinCorePlayerProvider).state.volume,
                onVolumeChanged: (v) =>
                    ref.read(yoinCorePlayerProvider).setVolume(v),
                onTogglePlay: notifier.togglePlayPause,
                onNext: notifier.next,
                onPrev: notifier.previous,
                onSeek: notifier.seek,
                onSelectQueueIndex: notifier.jumpToQueueIndex,
                onCollapse: collapse,
                isDesktop: screen.width >= 900,
              )
            : screen.width >= 900
            ? YoinDesktopFullPlayer(
                track: track,
                title: title,
                subtitle: sub,
                folderLabel: folderLabel,
                artBytes: state.currentArtBytes,
                shaderColors: state.shaderColors,
                isPlaying: state.isPlaying,
                isShuffle: state.isShuffle,
                repeatMode: state.repeatMode,
                isFavorite: state.isFavorite,
                accent: accent,
                secondaryAccent: secondaryAccent,
                visual: visual,
                queue: state.queue,
                currentIndex: state.currentIndex,
                positionListenable: notifier.positionNotifier,
                durationListenable: notifier.durationNotifier,
                volumeStream: ref.read(yoinCorePlayerProvider).stream.volume,
                initialVolume: ref.read(yoinCorePlayerProvider).state.volume,
                onVolumeChanged: (v) =>
                    ref.read(yoinCorePlayerProvider).setVolume(v),
                onTogglePlay: notifier.togglePlayPause,
                onNext: notifier.next,
                onPrev: notifier.previous,
                onSeek: notifier.seek,
                onToggleShuffle: notifier.toggleShuffle,
                onCycleRepeat: notifier.cycleRepeat,
                onToggleFavorite: notifier.toggleFavoriteCurrent,
                onSelectQueueIndex: notifier.jumpToQueueIndex,
                onCycleSkin: () => ref
                    .read(yoinVisualSettingsProvider.notifier)
                    .cycleSkin(),
                audioTelemetry: state.audioTelemetry,
                onCycleReplayGain: notifier.cycleReplayGainMode,
                onScanReplayGain: () async { await notifier.scanCurrentTrackReplayGain(); },
                onCollapse: collapse,
                onOpenTools: () => _openPlayerToolsSheet(
                  context: context,
                  state: state,
                  visual: visual,
                  notifier: notifier,
                  track: track,
                  accent: accent,
                ),
                immersiveLyricsBuilder: (onExit) => YoinImmersiveLyricsStage(
                  track: track,
                  title: title,
                  subtitle: sub,
                  artBytes: state.currentArtBytes,
                  shaderColors: state.shaderColors,
                  visual: visual,
                  accent: accent,
                  isPlaying: state.isPlaying,
                  isFavorite: state.isFavorite,
                  isDesktop: true,
                  lines: state.lyrics,
                  isSynced: state.lyricsSynced,
                  isFetching: state.isFetchingLyrics,
                  offsetMs: state.lyricsOffsetMs,
                  positionListenable: notifier.positionNotifier,
                  durationListenable: notifier.durationNotifier,
                  onSeek: notifier.seek,
                  onTogglePlay: notifier.togglePlayPause,
                  onNext: notifier.next,
                  onPrev: notifier.previous,
                  onToggleFavorite: notifier.toggleFavoriteCurrent,
                  onCycleSkin: () => ref
                      .read(yoinVisualSettingsProvider.notifier)
                      .cycleSkin(),
                  onRetryFetch: () =>
                      notifier.fetchLyricsOnline(forceRetry: true),
                  onAdjustOffset: notifier.adjustLyricsOffset,
                  onResetOffset: notifier.resetLyricsOffset,
                  onPickCandidate: notifier.applyPickedLyrics,
                  onClearLyrics: notifier.clearCurrentLyrics,
                  volumeStream: ref.read(yoinCorePlayerProvider).stream.volume,
                  initialVolume: ref.read(yoinCorePlayerProvider).state.volume,
                  onVolumeChanged: (v) =>
                      ref.read(yoinCorePlayerProvider).setVolume(v),
                  onExit: onExit,
                ),
                lyricsWidget: ValueListenableBuilder<Duration>(
                  valueListenable: notifier.positionNotifier,
                  builder: (_, pos, _) => KineticLyricsView(
                    lines: state.lyrics,
                    isSynced: state.lyricsSynced,
                    position: pos,
                    onSeek: notifier.seek,
                    onRetryFetch: () =>
                        notifier.fetchLyricsOnline(forceRetry: true),
                    isFetching: state.isFetchingLyrics,
                    trackTitle: title,
                    artistName: sub,
                    accentColor: accent,
                    artBytes: state.currentArtBytes,
                    offsetMs: state.lyricsOffsetMs,
                    onAdjustOffset: notifier.adjustLyricsOffset,
                    onResetOffset: notifier.resetLyricsOffset,
                    trackDuration: notifier.durationNotifier.value,
                    onPickCandidate: notifier.applyPickedLyrics,
                    onClearLyrics: notifier.clearCurrentLyrics,
                  ),
                ),
              )
            : !state.videoMode
                ? YoinMobileFullPlayer(
                    track: track,
                    title: title,
                    subtitle: sub,
                    folderLabel: folderLabel,
                    artBytes: state.currentArtBytes,
                    shaderColors: state.shaderColors,
                    isPlaying: state.isPlaying,
                    isShuffle: state.isShuffle,
                    repeatMode: state.repeatMode,
                    isFavorite: state.isFavorite,
                    accent: accent,
                    secondaryAccent: secondaryAccent,
                    visual: visual,
                    queue: state.queue,
                    currentIndex: state.currentIndex,
                    positionListenable: notifier.positionNotifier,
                    durationListenable: notifier.durationNotifier,
                    onTogglePlay: notifier.togglePlayPause,
                    onNext: notifier.next,
                    onPrev: notifier.previous,
                    onSeek: notifier.seek,
                    onToggleShuffle: notifier.toggleShuffle,
                    onCycleRepeat: notifier.cycleRepeat,
                    onToggleFavorite: notifier.toggleFavoriteCurrent,
                    onSelectQueueIndex: notifier.jumpToQueueIndex,
                    onCycleSkin: () => ref
                        .read(yoinVisualSettingsProvider.notifier)
                        .cycleSkin(),
                onCollapse: collapse,
                    onOpenTools: () => _openPlayerToolsSheet(
                      context: context,
                      state: state,
                      visual: visual,
                      notifier: notifier,
                      track: track,
                      accent: accent,
                    ),
                    onOpenSyncEditor: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const LyricsSyncEditor(),
                      ),
                    ),
                    immersiveLyricsBuilder: (onExit) =>
                        YoinImmersiveLyricsStage(
                      track: track,
                      title: title,
                      subtitle: sub,
                      artBytes: state.currentArtBytes,
                      shaderColors: state.shaderColors,
                      visual: visual,
                      accent: accent,
                      isPlaying: state.isPlaying,
                      isFavorite: state.isFavorite,
                      isDesktop: false,
                      lines: state.lyrics,
                      isSynced: state.lyricsSynced,
                      isFetching: state.isFetchingLyrics,
                      offsetMs: state.lyricsOffsetMs,
                      positionListenable: notifier.positionNotifier,
                      durationListenable: notifier.durationNotifier,
                      onSeek: notifier.seek,
                      onTogglePlay: notifier.togglePlayPause,
                      onNext: notifier.next,
                      onPrev: notifier.previous,
                      onToggleFavorite: notifier.toggleFavoriteCurrent,
                      onCycleSkin: () => ref
                          .read(yoinVisualSettingsProvider.notifier)
                          .cycleSkin(),
                      onRetryFetch: () =>
                          notifier.fetchLyricsOnline(forceRetry: true),
                      onAdjustOffset: notifier.adjustLyricsOffset,
                      onResetOffset: notifier.resetLyricsOffset,
                      onPickCandidate: notifier.applyPickedLyrics,
                      onClearLyrics: notifier.clearCurrentLyrics,
                      onExit: onExit,
                    ),
                    lyricsWidget: ValueListenableBuilder<Duration>(
                      valueListenable: notifier.positionNotifier,
                      builder: (_, pos, _) => KineticLyricsView(
                        lines: state.lyrics,
                        isSynced: state.lyricsSynced,
                        position: pos,
                        onSeek: notifier.seek,
                        onRetryFetch: () =>
                            notifier.fetchLyricsOnline(forceRetry: true),
                        isFetching: state.isFetchingLyrics,
                        trackTitle: title,
                        artistName: sub,
                        accentColor: accent,
                        artBytes: state.currentArtBytes,
                        offsetMs: state.lyricsOffsetMs,
                        onAdjustOffset: notifier.adjustLyricsOffset,
                        onResetOffset: notifier.resetLyricsOffset,
                        trackDuration: notifier.durationNotifier.value,
                        onPickCandidate: notifier.applyPickedLyrics,
                        onClearLyrics: notifier.clearCurrentLyrics,
                      ),
                    ),
                  )
                : Column(
                    children: [
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        child: _showLyrics
                            ? Row(
                                key: const ValueKey('lyrics_top'),
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(
                                      visual.isMonolith
                                          ? 0
                                          : (visual.isHifi ? 5 : 10),
                                    ),
                                    child: SizedBox(
                                      width: 40,
                                      height: 40,
                                      child: state.currentArtBytes != null
                                          ? Image.memory(
                                              state.currentArtBytes!,
                                              fit: BoxFit.cover,
                                              width: double.infinity,
                                              height: double.infinity,
                                              gaplessPlayback: true,
                                            )
                                          : TrackThumbnail(
                                              track: track,
                                              size: 40,
                                              radius: 0,
                                            ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          visual.isMonolith
                                              ? title.toUpperCase()
                                              : title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: isMonoFont
                                                ? 'monospace'
                                                : null,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w900,
                                            color: Colors.white,
                                          ),
                                        ),
                                        Text(
                                          isMonoFont ? sub.toUpperCase() : sub,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: isMonoFont
                                                ? 'monospace'
                                                : null,
                                            fontSize: 11,
                                            color: Colors.white
                                                .withValues(alpha: 0.62),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Tap-to-Sync Lyrics',
                                    onPressed: () => Navigator.push(
                                      context,
                                      MaterialPageRoute<void>(
                                        builder: (_) =>
                                            const LyricsSyncEditor(),
                                      ),
                                    ),
                                    icon: Icon(
                                      Icons.edit_note_rounded,
                                      color:
                                          Colors.white.withValues(alpha: 0.72),
                                      size: 21,
                                    ),
                                  ),
                                  GestureDetector(
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      setState(() => _showLyrics = false);
                                    },
                                    child: Container(
                                      width: 34,
                                      height: 34,
                                      decoration: BoxDecoration(
                                        color: Colors.white
                                            .withValues(alpha: 0.10),
                                        borderRadius:
                                            BorderRadius.circular(ctrlRadius),
                                        border: Border.all(
                                          color: Colors.white
                                              .withValues(alpha: 0.20),
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.close_rounded,
                                        size: 19,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : Row(
                                key: const ValueKey('minimal_top'),
                                children: [
                                  GestureDetector(
                                    onTap: collapse,
                                    child: Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: Colors.white
                                            .withValues(alpha: 0.08),
                                        borderRadius:
                                            BorderRadius.circular(ctrlRadius),
                                        border: Border.all(
                                          color: Colors.white
                                              .withValues(alpha: 0.16),
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        size: 24,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          isMonoFont
                                              ? 'NOW PLAYING'
                                              : 'Playing from',
                                          style: TextStyle(
                                            fontFamily: isMonoFont
                                                ? 'monospace'
                                                : null,
                                            fontSize: 9.5,
                                            letterSpacing:
                                                isMonoFont ? 1.4 : 0.2,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white
                                                .withValues(alpha: 0.50),
                                          ),
                                        ),
                                        const SizedBox(height: 1),
                                        Text(
                                          isMonoFont
                                              ? folderLabel.toUpperCase()
                                              : folderLabel,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: isMonoFont
                                                ? 'monospace'
                                                : null,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
                                            color: Colors.white
                                                .withValues(alpha: 0.88),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  GestureDetector(
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      _openPlayerToolsSheet(
                                        context: context,
                                        state: state,
                                        visual: visual,
                                        notifier: notifier,
                                        track: track,
                                        accent: accent,
                                      );
                                    },
                                    child: Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: Colors.white
                                            .withValues(alpha: 0.08),
                                        borderRadius:
                                            BorderRadius.circular(ctrlRadius),
                                        border: Border.all(
                                          color: Colors.white
                                              .withValues(alpha: 0.16),
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.more_horiz_rounded,
                                        size: 21,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                      ),
                      if (visual.isMonolith)
                        Divider(
                          height: 14,
                          thickness: 1,
                          color: Colors.white.withValues(alpha: 0.22),
                        ),
                      Expanded(
                        child: screen.width >= 900
                            ? YoinDesktopPlayerStage(
                                track: track,
                                title: title,
                                subtitle: sub,
                                artBytes: state.currentArtBytes,
                                isPlaying: state.isPlaying,
                                accent: accent,
                                secondaryAccent: secondaryAccent,
                                visual: visual,
                                queue: state.queue,
                                currentIndex: state.currentIndex,
                                onSelectQueueIndex: (idx) => notifier
                                    .playTracks(state.queue, startIndex: idx),
                                lyricsWidget: ValueListenableBuilder<Duration>(
                                  valueListenable: notifier.positionNotifier,
                                  builder: (_, pos, _) => KineticLyricsView(
                                    lines: state.lyrics,
                                    isSynced: state.lyricsSynced,
                                    position: pos,
                                    onSeek: notifier.seek,
                                    onRetryFetch: () => notifier
                                        .fetchLyricsOnline(forceRetry: true),
                                    isFetching: state.isFetchingLyrics,
                                    trackTitle: title,
                                    artistName: sub,
                                    accentColor: accent,
                                    artBytes: state.currentArtBytes,
                                    offsetMs: state.lyricsOffsetMs,
                                    onAdjustOffset: notifier.adjustLyricsOffset,
                                    onResetOffset: notifier.resetLyricsOffset,
                                    trackDuration:
                                        notifier.durationNotifier.value,
                                    onPickCandidate: notifier.applyPickedLyrics,
                                    onClearLyrics: notifier.clearCurrentLyrics,
                                  ),
                                ),
                              )
                            : AnimatedSwitcher(
                                duration: const Duration(milliseconds: 240),
                                child: _showLyrics
                                    ? Padding(
                                        key: const ValueKey('lyrics'),
                                        padding: const EdgeInsets.only(top: 6),
                                        child: ValueListenableBuilder<Duration>(
                                          valueListenable:
                                              notifier.positionNotifier,
                                          builder: (_, pos, _) =>
                                              KineticLyricsView(
                                            lines: state.lyrics,
                                            isSynced: state.lyricsSynced,
                                            position: pos,
                                            onSeek: notifier.seek,
                                            onRetryFetch: () => notifier
                                                .fetchLyricsOnline(
                                                    forceRetry: true),
                                            isFetching: state.isFetchingLyrics,
                                            trackTitle: title,
                                            artistName: sub,
                                            accentColor: accent,
                                            artBytes: state.currentArtBytes,
                                            offsetMs: state.lyricsOffsetMs,
                                            onAdjustOffset:
                                                notifier.adjustLyricsOffset,
                                            onResetOffset:
                                                notifier.resetLyricsOffset,
                                            trackDuration: notifier
                                                .durationNotifier.value,
                                            onPickCandidate: notifier.applyPickedLyrics,
                                            onClearLyrics:
                                                notifier.clearCurrentLyrics,
                                          ),
                                        ),
                                      )
                                    : GestureDetector(
                                        key: ValueKey(
                                            'stage_${visual.skin.name}'),
                                        onDoubleTapDown: (d) =>
                                            _lastStageTapPos = d.localPosition,
                                        onDoubleTap: () {
                                          final dx = _lastStageTapPos?.dx ??
                                              (screen.width / 2);
                                          final isLeft =
                                              dx < (screen.width - 36) / 2;
                                          _triggerDoubleTapSeek(
                                            isLeft ? -10 : 10,
                                            notifier,
                                          );
                                        },
                                        onHorizontalDragEnd: (d) {
                                          final v = d.primaryVelocity ?? 0;
                                          if (v < -320) {
                                            HapticFeedback.lightImpact();
                                            notifier.next();
                                          }
                                          if (v > 320) {
                                            HapticFeedback.lightImpact();
                                            notifier.previous();
                                          }
                                        },
                                        child: Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                if (track.isVideo &&
                                                    state.videoMode)
                                                  GestureDetector(
                                                    onTap: () => Navigator.push(
                                                      context,
                                                      MaterialPageRoute<void>(
                                                        builder: (_) =>
                                                            const ProVideoPlayerScreen(),
                                                      ),
                                                    ),
                                                    child: ClipRRect(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                        visual.cardRadius,
                                                      ),
                                                      child: AspectRatio(
                                                        aspectRatio: 16 / 9,
                                                        child: Video(
                                                          controller: notifier
                                                              .videoController,
                                                          controls:
                                                              NoVideoControls,
                                                        ),
                                                      ),
                                                    ),
                                                  )
                                                else if (visual.isEditorial)
                                                  AudioRingVisualizer(
                                                    enabled: visual
                                                        .ringVisualizerEnabled,
                                                    isPlaying: state.isPlaying,
                                                    isCircular: visual.isVinyl,
                                                    accentColor: accent,
                                                    secondaryColor:
                                                        secondaryAccent,
                                                    seed: track.path,
                                                    bassBoost: state
                                                        .soundLab.bassBoost,
                                                    positionNotifier: notifier
                                                        .positionNotifier,
                                                    artRadius: 28,
                                                    child: visual.isVinyl
                                                        ? VinylDiscWidget(
                                                            size: artSize,
                                                            isPlaying:
                                                                state.isPlaying,
                                                            accentColor: accent,
                                                            track: track,
                                                            artBytes: state
                                                                .currentArtBytes,
                                                          )
                                                        : ClipRRect(
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(
                                                                        28),
                                                            child: SizedBox(
                                                              width: artSize,
                                                              height: artSize,
                                                              child: state
                                                                          .currentArtBytes !=
                                                                      null
                                                                  ? Image
                                                                      .memory(
                                                                      state
                                                                          .currentArtBytes!,
                                                                      fit: BoxFit
                                                                          .cover,
                                                                      gaplessPlayback:
                                                                          true,
                                                                    )
                                                                  : TrackThumbnail(
                                                                      track:
                                                                          track,
                                                                      size:
                                                                          artSize,
                                                                      radius:
                                                                          28,
                                                                    ),
                                                            ),
                                                          ),
                                                  )
                                                else
                                                  Column(
                                                    children: [
                                                      Container(
                                                        width: artSize,
                                                        height: artSize,
                                                        clipBehavior:
                                                            Clip.antiAlias,
                                                        decoration:
                                                            BoxDecoration(
                                                          color:
                                                              const Color(
                                                                  0xFF171920),
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(
                                                            visual.isMonolith
                                                                ? 0
                                                                : 10,
                                                          ),
                                                          border: Border.all(
                                                            color: accent
                                                                .withValues(
                                                              alpha: 0.45,
                                                            ),
                                                          ),
                                                        ),
                                                        child: state
                                                                    .currentArtBytes !=
                                                                null
                                                            ? Image.memory(
                                                                state
                                                                    .currentArtBytes!,
                                                                fit: BoxFit
                                                                    .cover,
                                                                gaplessPlayback:
                                                                    true,
                                                              )
                                                            : TrackThumbnail(
                                                                track: track,
                                                                size: artSize,
                                                                radius: 0,
                                                              ),
                                                      ),
                                                      const SizedBox(
                                                          height: 14),
                                                      LiveFftBarStrip(
                                                        isPlaying:
                                                            state.isPlaying,
                                                        accentColor: accent,
                                                        seed: track.path,
                                                        style: FftStripStyle
                                                            .hifiLed,
                                                        height: 38,
                                                      ),
                                                    ],
                                                  ),
                                              ],
                                            ),
                                            IgnorePointer(
                                              child: AnimatedOpacity(
                                                duration: const Duration(
                                                  milliseconds: 180,
                                                ),
                                                opacity:
                                                    _seekHudDir == 0 ? 0.0 : 1.0,
                                                child: Align(
                                                  alignment: _seekHudDir < 0
                                                      ? const Alignment(
                                                          -0.68, -0.1)
                                                      : const Alignment(
                                                          0.68, -0.1),
                                                  child: Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 14,
                                                      vertical: 9,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: Colors.black
                                                          .withValues(
                                                        alpha: 0.78,
                                                      ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                        visual.isMonolith
                                                            ? 0
                                                            : 99,
                                                      ),
                                                      border: Border.all(
                                                        color:
                                                            accent.withValues(
                                                          alpha: 0.85,
                                                        ),
                                                      ),
                                                    ),
                                                    child: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Icon(
                                                          _seekHudDir < 0
                                                              ? Icons
                                                                  .replay_10_rounded
                                                              : Icons
                                                                  .forward_10_rounded,
                                                          color: accent,
                                                          size: 20,
                                                        ),
                                                        const SizedBox(
                                                            width: 4),
                                                        Text(
                                                          _seekHudDir < 0
                                                              ? '-10s'
                                                              : '+10s',
                                                          style: TextStyle(
                                                            fontFamily:
                                                                'monospace',
                                                            fontSize: 12,
                                                            fontWeight:
                                                                FontWeight.w900,
                                                            color: accent,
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
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                YoinMarqueeText(
                                  text: title,
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  sub,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color:
                                        Colors.white.withValues(alpha: 0.62),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (track.isStream)
                            TrackDownloadButton(
                              track: track,
                              accent: accent,
                              iconSize: 21,
                            ),
                          IconButton(
                            onPressed: () {
                              HapticFeedback.lightImpact();
                              notifier.toggleFavoriteCurrent();
                            },
                            icon: Icon(
                              state.isFavorite
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              color: state.isFavorite
                                  ? Colors.pinkAccent
                                  : Colors.white70,
                              size: 24,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ValueListenableBuilder<Duration>(
                        valueListenable: notifier.positionNotifier,
                        builder: (_, pos, _) {
                          final dur = notifier.durationNotifier.value;
                          final maxMs = dur.inMilliseconds.clamp(1, 1 << 31);
                          final progress =
                              (pos.inMilliseconds / maxMs).clamp(0.0, 1.0);
                          return Column(
                            children: [
                              WaveformSeekbar(
                                seed: track.path,
                                progress: progress,
                                isPlaying: state.isPlaying,
                                accentColor: accent,
                                onSeekFraction: (f) => notifier.seek(
                                  Duration(
                                    milliseconds: (f * maxMs).round(),
                                  ),
                                ),
                              ),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(_fmt(pos), style: YoinTheme.tabular()),
                                  Text(_fmt(dur), style: YoinTheme.tabular()),
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          IconButton(
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              notifier.toggleShuffle();
                            },
                            icon: Icon(
                              Icons.shuffle_rounded,
                              color:
                                  state.isShuffle ? accent : Colors.white38,
                            ),
                          ),
                          IconButton(
                            onPressed: () {
                              HapticFeedback.lightImpact();
                              notifier.previous();
                            },
                            iconSize: 38,
                            icon: const Icon(
                              Icons.skip_previous_rounded,
                              color: Colors.white,
                            ),
                          ),
                          GestureDetector(
                            onTap: () {
                              HapticFeedback.mediumImpact();
                              notifier.togglePlayPause();
                            },
                            child: Container(
                              width: 68,
                              height: 68,
                              decoration: BoxDecoration(
                                color: accent,
                                borderRadius: BorderRadius.circular(
                                  visual.isMonolith ? 0 : 99,
                                ),
                              ),
                              child: Icon(
                                state.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                size: 36,
                                color: Colors.black,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () {
                              HapticFeedback.lightImpact();
                              notifier.next();
                            },
                            iconSize: 38,
                            icon: const Icon(
                              Icons.skip_next_rounded,
                              color: Colors.white,
                            ),
                          ),
                          IconButton(
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              notifier.cycleRepeat();
                            },
                            icon: Icon(
                              state.repeatMode == PlaylistMode.single
                                  ? Icons.repeat_one_rounded
                                  : Icons.repeat_rounded,
                              color: state.repeatMode != PlaylistMode.none
                                  ? accent
                                  : Colors.white38,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          IconButton(
                            tooltip: 'SoundLab',
                            onPressed: () => showModalBottomSheet<void>(
                              context: context,
                              isScrollControlled: true,
                              backgroundColor: Colors.transparent,
                              constraints:
                                  const BoxConstraints(maxWidth: 1080),
                              builder: (_) => const SoundLabSheet(),
                            ),
                            icon: Icon(
                              Icons.graphic_eq_rounded,
                              size: 22,
                              color: state.soundLab.isModified
                                  ? accent
                                  : Colors.white60,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Up Next Queue',
                            onPressed: () => _openQueueSheet(context, notifier),
                            icon: const Icon(
                              Icons.queue_music_rounded,
                              size: 22,
                              color: Colors.white60,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
      ),
    );
  }

  // ===========================================================================
  // v2.0.0 TRACK & SIGNAL-PATH COMMAND SHEET (Desktop & Android Adaptive)
  // ===========================================================================
  void _openPlayerToolsSheet({
    required BuildContext context,
    required YoinPlayerState state,
    required YoinVisualSettings visual,
    required YoinPlayerNotifier notifier,
    required YoinTrack track,
    required Color accent,
  }) {
    final isMonoFont = visual.isHifi || visual.isMonolith || visual.isCyber;
    final cardR = visual.isMonolith ? 0.0 : (visual.isHifi ? 8.0 : 14.0);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: yoinSkinBaseBg(visual),
      constraints: const BoxConstraints(maxWidth: 680),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(visual.isMonolith ? 0 : 24),
        ),
        side: BorderSide(
          color: visual.isMonolith
              ? Colors.white.withValues(alpha: 0.35)
              : accent.withValues(alpha: 0.32),
        ),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),

              // Header + Live Signal Path & Acoustics Telemetry Card
              Row(
                children: [
                  Text(
                    isMonoFont ? 'STUDIO COMMAND DECK' : 'Track & Audio Studio',
                    style: TextStyle(
                      fontFamily: isMonoFont ? 'monospace' : null,
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      letterSpacing: isMonoFont ? 1.0 : -0.2,
                      color: Colors.white,
                    ),
                  ),
                  const Spacer(),
                  VibeTagIconButton(track: track, accent: accent),
                  IconButton(
                    tooltip: 'Add to Playlist',
                    onPressed: () {
                      Navigator.pop(ctx);
                      _openAddToPlaylist(context, track);
                    },
                    icon: const Icon(
                      Icons.playlist_add_rounded,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Clickable Signal Path + Offline DR/LUFS/BPM Banner -> opens Sound Lab
              GestureDetector(
                onTap: () {
                  Navigator.pop(ctx);
                  showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    constraints: const BoxConstraints(maxWidth: 1080),
                    builder: (_) => const SoundLabSheet(),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(cardR),
                    border: Border.all(
                      color: accent.withValues(alpha: 0.42),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.graphic_eq_rounded,
                              size: 16, color: accent),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'SIGNAL PATH · ${state.audioTelemetry.compactBadge}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 10.2,
                                fontWeight: FontWeight.w900,
                                color: accent,
                              ),
                            ),
                          ),
                          Text(
                            'SOUND LAB ›',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 9.2,
                              fontWeight: FontWeight.w800,
                              color: Colors.white.withValues(alpha: 0.7),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      FutureBuilder<TrackAcoustics?>(
                        future: YoinDb.getTrackAcoustics(track.path),
                        builder: (_, snap) {
                          final ac = snap.data;
                          final line = ac != null
                              ? '${ac.qualityLabel} · ${ac.integratedLufs.toStringAsFixed(1)} LUFS · ~${ac.bpm.round()} BPM · ${state.audioTelemetry.deviceDescription}'
                              : 'OUT: ${state.audioTelemetry.deviceDescription} · ${state.soundLab.crossfeedMode != 'off' ? 'Crossfeed: ${state.soundLab.crossfeedMode.toUpperCase()}' : 'Tap to tune EQ, AutoEQ, Crossfeed & Bit-Perfect'}';
                          return Text(
                            line,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 9.8,
                              color: Colors.white.withValues(alpha: 0.68),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Action Grid (Clean tactile chips, Drive Mode Android-only)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _StudioActionChip(
                    icon: Icons.equalizer_rounded,
                    label: 'SOUND LAB',
                    active: state.soundLab.isModified ||
                        state.soundLab.bitPerfectMode,
                    accent: accent,
                    radius: cardR,
                    onTap: () {
                      Navigator.pop(ctx);
                      showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        constraints: const BoxConstraints(maxWidth: 1080),
                        builder: (_) => const SoundLabSheet(),
                      );
                    },
                  ),
                  if (!track.isStream)
                    _StudioActionChip(
                      icon: Icons.waves_rounded,
                      label: 'SONIC FLOW',
                      active: false,
                      accent: accent,
                      radius: cardR,
                      onTap: () {
                        Navigator.pop(ctx);
                        unawaited(
                          _launchSonicFlowFromTrack(context, track, notifier),
                        );
                      },
                    ),
                  _StudioActionChip(
                    icon: Icons.queue_music_rounded,
                    label: 'QUEUE (${state.queue.length})',
                    active: false,
                    accent: accent,
                    radius: cardR,
                    onTap: () {
                      Navigator.pop(ctx);
                      _openQueueSheet(context, notifier);
                    },
                  ),
                  _StudioActionChip(
                    icon: Icons.bookmark_add_outlined,
                    label: 'SAVE SLOT',
                    active: false,
                    accent: accent,
                    radius: cardR,
                    onTap: () {
                      Navigator.pop(ctx);
                      unawaited(_saveMultiQueueSlot(context, state, notifier));
                    },
                  ),
                  _StudioActionChip(
                    icon: track.isVideo
                        ? Icons.fullscreen_rounded
                        : Icons.motion_photos_on_rounded,
                    label: track.isVideo ? 'PRO VIDEO' : 'CANVAS',
                    active: !track.isVideo && state.canvasMode,
                    accent: accent,
                    radius: cardR,
                    onTap: () {
                      Navigator.pop(ctx);
                      if (track.isVideo) {
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => const ProVideoPlayerScreen(),
                          ),
                        );
                      } else {
                        notifier.toggleCanvasMode();
                      }
                    },
                  ),
                  _StudioActionChip(
                    icon: Icons.speed_rounded,
                    label: state.soundLab.hasSpeedOrPitch
                        ? '${state.soundLab.speed.toStringAsFixed(2)}×'
                        : 'SPEED',
                    active: state.soundLab.hasSpeedOrPitch,
                    accent: accent,
                    radius: cardR,
                    onTap: () {
                      Navigator.pop(ctx);
                      showModalBottomSheet<void>(
                        context: context,
                        backgroundColor: Colors.transparent,
                        builder: (_) => const SpeedPitchSheet(),
                      );
                    },
                  ),
                  _StudioActionChip(
                    icon: Icons.bedtime_rounded,
                    label: state.sleepRemaining != null
                        ? _fmt(state.sleepRemaining!)
                        : 'SLEEP',
                    active: state.sleepRemaining != null,
                    accent: accent,
                    radius: cardR,
                    onTap: () {
                      Navigator.pop(ctx);
                      _openSleepTimerSheet(
                        context,
                        state.sleepRemaining,
                        notifier,
                      );
                    },
                  ),
                  _StudioActionChip(
                    icon: Icons.edit_rounded,
                    label: 'TAG / ART',
                    active: false,
                    accent: accent,
                    radius: cardR,
                    onTap: () {
                      Navigator.pop(ctx);
                      showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        builder: (_) => TagCoverEditorSheet(
                          track: track,
                          existingOverride: state.activeOverride,
                        ),
                      );
                    },
                  ),
                  _StudioActionChip(
                    icon: Icons.info_outline_rounded,
                    label: 'INFO',
                    active: false,
                    accent: accent,
                    radius: cardR,
                    onTap: () {
                      Navigator.pop(ctx);
                      showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        builder: (_) => TrackInfoSheet(track: track),
                      );
                    },
                  ),
                  _StudioActionChip(
                    icon: Icons.repeat_rounded,
                    label: state.loopPointA == null
                        ? 'A-B LOOP'
                        : (state.loopPointB == null ? 'SET B' : 'LOOP ON'),
                    active: state.loopPointA != null,
                    accent: accent,
                    radius: cardR,
                    onTap: () {
                      Navigator.pop(ctx);
                      notifier.tapAbLoop();
                    },
                  ),
                  _StudioActionChip(
                    icon: Icons.bolt_rounded,
                    label: 'BEST PART',
                    active: state.highlightsMode,
                    accent: accent,
                    radius: cardR,
                    onTap: () async {
                      Navigator.pop(ctx);
                      if (state.loopPointA != null &&
                          state.loopPointB != null) {
                        await notifier.saveCurrentLoopAsHighlight();
                      } else {
                        notifier.toggleHighlightsMode();
                      }
                    },
                  ),
                  _StudioActionChip(
                    icon: Icons.layers_rounded,
                    label: '9 SKINS',
                    active: false,
                    accent: accent,
                    radius: cardR,
                    onTap: () {
                      Navigator.pop(ctx);
                      showModalBottomSheet<void>(
                        context: context,
                        backgroundColor: Colors.transparent,
                        builder: (_) => AppearanceSheet(accentColor: accent),
                      );
                    },
                  ),
                  if (_isDesktopOs)
                    _StudioActionChip(
                      icon: Icons.picture_in_picture_alt_rounded,
                      label: 'MINI DECK',
                      active: false,
                      accent: accent,
                      radius: cardR,
                      onTap: () {
                        Navigator.pop(ctx);
                        collapse();
                        YoinWindowController.instance.setMiniMode(true);
                      },
                    )
                  else
                    _StudioActionChip(
                      icon: Icons.directions_car_rounded,
                      label: 'DRIVE MODE',
                      active: false,
                      accent: accent,
                      radius: cardR,
                      onTap: () {
                        Navigator.pop(ctx);
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => const DriveModeScreen(),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StudioActionChip extends StatelessWidget {
  const _StudioActionChip({
    required this.icon,
    required this.label,
    required this.active,
    required this.accent,
    required this.radius,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final Color accent;
  final double radius;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = active ? accent : Colors.white.withValues(alpha: 0.84);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          decoration: BoxDecoration(
            color: active
                ? accent.withValues(alpha: 0.18)
                : Colors.white.withValues(alpha: 0.055),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(
              color: active
                  ? accent.withValues(alpha: 0.78)
                  : Colors.white.withValues(alpha: 0.14),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: c),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 9.8,
                  fontWeight: FontWeight.w800,
                  color: c,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniProgressPainter extends CustomPainter {
  _MiniProgressPainter({required this.progress, required this.accent});
  final double progress;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height - 2.0;
    final bgPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.12)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(0, y), Offset(size.width, y), bgPaint);

    final fillX = (progress * size.width).clamp(0.0, size.width);
    if (fillX > 0) {
      final fgPaint = Paint()
        ..color = accent
        ..strokeWidth = 2.8
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(0, y), Offset(fillX, y), fgPaint);

      canvas.drawCircle(
        Offset(fillX, y),
        4.2,
        Paint()..color = accent.withValues(alpha: 0.35),
      );
      canvas.drawCircle(
        Offset(fillX, y),
        2.1,
        Paint()..color = Colors.white,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MiniProgressPainter old) =>
      old.progress != progress || old.accent != accent;
}

class _MiniFftState extends ChangeNotifier {
  final List<double> bars = List<double>.filled(8, 0.15);

  void step(bool isPlaying, double t, int seed) {
    final live = NativeFftEngine.instance.isLive.value;
    final raw = NativeFftEngine.instance.bands.value;
    for (var i = 0; i < 8; i++) {
      double target;
      if (!isPlaying) {
        target = 0.12;
      } else if (live) {
        target = (0.14 + raw[i * 6] * 0.95).clamp(0.12, 1.0);
      } else {
        final w = 0.5 + 0.5 * sin(t * 6.5 + i * 0.9 + (seed % 7));
        target = (0.18 + w * 0.82).clamp(0.15, 1.0);
      }
      bars[i] += (target - bars[i]) * 0.38;
    }
    notifyListeners();
  }
}

class _MiniFftBars extends StatefulWidget {
  const _MiniFftBars({
    required this.isPlaying,
    required this.accent,
    required this.seed,
  });

  final bool isPlaying;
  final Color accent;
  final String seed;

  @override
  State<_MiniFftBars> createState() => _MiniFftBarsState();
}

class _MiniFftBarsState extends State<_MiniFftBars>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _state = _MiniFftState();
  int _lastMs = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      final ms = elapsed.inMilliseconds;
      if (ms - _lastMs < 32) return;
      _lastMs = ms;
      final hash = widget.seed.codeUnits.fold<int>(7, (a, b) => a + b);
      _state.step(widget.isPlaying, ms / 1000.0, hash);
    })..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: 26,
        height: 18,
        child: CustomPaint(
          painter: _MiniFftPainter(state: _state, accent: widget.accent),
        ),
      ),
    );
  }
}

class _MiniFftPainter extends CustomPainter {
  _MiniFftPainter({required this.state, required this.accent})
      : super(repaint: state);
  final _MiniFftState state;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    const count = 8;
    final slot = size.width / count;
    final barW = (slot * 0.55).clamp(1.5, 2.6);
    final paint = Paint()..color = accent;

    for (var i = 0; i < count; i++) {
      final h = (state.bars[i] * size.height).clamp(2.5, size.height);
      final x = i * slot + (slot - barW) / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, (size.height - h) / 2, barW, h),
          const Radius.circular(2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MiniFftPainter old) => old.accent != accent;
}
