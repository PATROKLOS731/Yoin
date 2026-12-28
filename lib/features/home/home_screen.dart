import 'dart:io';
import 'dart:ui';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/theme/yoin_theme.dart';
import '../../core/theme/yoin_visual_settings.dart';
import '../../engine/dap_mode_store.dart';
import '../../engine/folder_scanner.dart';
import '../../engine/folder_sort_store.dart';
import '../../engine/media_name_cleaner.dart';
import '../../engine/yoin_db.dart';
import '../../engine/yoin_player.dart';
import '../../widgets/folder_mosaic_art.dart';
import '../../widgets/track_thumbnail.dart';
import '../audio/sound_lab_sheet.dart';
import '../lyrics/batch_lyrics_scanner_sheet.dart';
import '../../widgets/yoin_dock_chrome.dart';
import '../../widgets/yoin_skin_studio.dart';
import '../../widgets/yoin_ui_kit.dart';
import '../../widgets/yoin_window_titlebar.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({
    super.key,
    required this.folders,
    required this.allTracks,
    required this.savedOrders,
    required this.overrides,
    required this.onOpenFolder,
    required this.onOpenLibrary,
    required this.onOpenWrapped,
    required this.onOpenDiscover,
    required this.onOpenSearch,
    required this.onOpenDriveMode,
    required this.onExpandPlayer,
    this.onAddCustomFolder,
    this.customFolders = const [],
    this.onRemoveCustomFolder,
  });

  final List<YoinFolder> folders;
  final List<YoinTrack> allTracks;
  final OrderMap savedOrders;
  final OverrideMap overrides;
  final ValueChanged<YoinFolder> onOpenFolder;
  final VoidCallback onOpenLibrary;
  final VoidCallback onOpenWrapped;
  final VoidCallback onOpenDiscover;
  final VoidCallback onOpenSearch;
  final VoidCallback onOpenDriveMode;
  final VoidCallback onExpandPlayer;
  final VoidCallback? onAddCustomFolder;
  final List<String> customFolders;
  final ValueChanged<String>? onRemoveCustomFolder;

  bool get _isDesktopOs =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  String _greeting(YoinVisualSettings visual) {
    if (visual.isMonolith) return 'OFFLINE CONSOLE';
    if (visual.isHifi) return 'HI-FI REFERENCE DECK';
    if (visual.skin == YoinSkin.obsidianGold) return 'Atelier Listening Room';
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  List<YoinTrack> _recentLocalTracks() {
    final audio = allTracks.where((t) => !t.isVideo && !t.isStream).toList();
    final modCache = <String, int>{};
    for (final t in audio) {
      try {
        modCache[t.path] =
            File(t.path).lastModifiedSync().millisecondsSinceEpoch;
      } catch (_) {
        modCache[t.path] = 0;
      }
    }
    audio.sort((a, b) => (modCache[b.path] ?? 0).compareTo(modCache[a.path] ?? 0));
    return audio.take(10).toList();
  }

  List<YoinFolder> _topMusicFolders() {
    final list = folders.where((f) => f.totalTracks > 0).toList()
      ..sort((a, b) => b.totalTracks.compareTo(a.totalTracks));
    return list.take(12).toList();
  }

  List<YoinTrack> _flattenFolderTracks(YoinFolder f) {
    final out = <YoinTrack>[...f.tracks];
    for (final sub in f.subfolders) {
      out.addAll(_flattenFolderTracks(sub));
    }
    return out;
  }

  void _openDesktopSoundLab(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 1080),
      builder: (_) => const SoundLabSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final playerState = ref.watch(yoinPlayerProvider);
    final notifier = ref.read(yoinPlayerProvider.notifier);
    final accent = YoinTheme.skinAccent(visual, playerState.shaderColors);
    final isMono = visual.isMonolith;
    final isHifi = visual.isHifi;
    final isMonoFont = isMono || isHifi || visual.isCyber;
    final screenW = MediaQuery.sizeOf(context).width;
    final isWide = screenW >= 880;
    final dapActive = !isWide && DapModeStore.cached.enabled;

    final audioOnly = allTracks.where((t) => !t.isVideo).toList();
    final losslessCount = audioOnly.where((t) { final e = t.extension.toUpperCase(); return e == 'FLAC' || e == 'WAV' || e == 'ALAC' || e == 'AIFF' || e == 'APE' || e == 'WV' || e == 'DSF' || e == 'DFF'; }).length;
    final topFolders = _topMusicFolders();
    final recentTracks = _recentLocalTracks();
    final cur = playerState.currentTrack;

    final bottomPad = isWide
        ? 36.0
        : YoinDockMetrics.listBottomPadding(context, hasTrack: cur != null);

    Widget sectionHeader(String text, {String? action, VoidCallback? onTap}) {
      return Padding(
        padding: EdgeInsets.fromLTRB(isWide ? 24 : 16, 22, isWide ? 24 : 16, 10),
        child: Row(
          children: [
            Container(
              width: 3,
              height: 14,
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(isMono ? 0 : 2),
              ),
            ),
            Text(
              isMonoFont ? text.toUpperCase() : text,
              style: TextStyle(
                fontFamily: isMonoFont ? 'monospace' : null,
                fontSize: isMonoFont ? 11.5 : 15.5,
                letterSpacing: isMonoFont ? 1.4 : -0.3,
                fontWeight: FontWeight.w900,
                color: Colors.white,
              ),
            ),
            const Spacer(),
            if (action != null && onTap != null)
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: onTap,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(isMono ? 0 : 99),
                      border: Border.all(
                        color: accent.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      isMonoFont ? action.toUpperCase() : action,
                      style: TextStyle(
                        fontFamily: isMonoFont ? 'monospace' : null,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: accent,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return CustomScrollView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        // 1. Flagship Editorial Header
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              isWide ? 24 : 16,
              isWide ? 18 : 10,
              isWide ? 24 : 16,
              12,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              _greeting(visual),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: isMonoFont ? 'monospace' : null,
                                fontSize: isWide ? 26 : (isMono ? 20 : 23),
                                fontWeight: FontWeight.w900,
                                letterSpacing: isMono ? 0.9 : -0.6,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          if (dapActive) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.18),
                                borderRadius:
                                    BorderRadius.circular(isMono ? 0 : 6),
                                border: Border.all(color: accent),
                              ),
                              child: Text(
                                'DAP OFFLINE',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 9,
                                  fontWeight: FontWeight.w900,
                                  color: accent,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${audioOnly.length} tracks · ${topFolders.length} folders${losslessCount > 0 ? ' · $losslessCount lossless' : ''}',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white.withValues(alpha: 0.56),
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isWide)
                  YoinCompactIconBtn(
                    icon: Icons.search_rounded,
                    visual: visual,
                    accent: accent,
                    onTap: onOpenSearch,
                  ),
              ],
            ),
          ),
        ),

        // 2. Editorial Ambient Hero Stage Card (Now Playing / Resume)
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: isWide ? 24 : 16),
            child: _EditorialHeroBanner(
              currentTrack: cur,
              audioOnly: audioOnly,
              playerState: playerState,
              notifier: notifier,
              visual: visual,
              accent: accent,
              isWide: isWide,
              isDesktopOs: _isDesktopOs,
              onExpandPlayer: onExpandPlayer,
              onPopMiniDeck: () =>
                  YoinWindowController.instance.setMiniMode(true),
            ),
          ),
        ),

        // 3. Adaptive Quick Action Strip (Desktop: NO Drive Mode -> Sound Lab DSP; Mobile: Drive Mode)
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              isWide ? 24 : 16,
              14,
              isWide ? 24 : 16,
              0,
            ),
            child: LayoutBuilder(
              builder: (ctx, box) {
                final cols = box.maxWidth >= 780 ? 4 : 2;
                return GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: cols,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: cols == 4 ? 2.9 : 2.65,
                  children: [
                    _QuickTile(
                      icon: Icons.shuffle_rounded,
                      label: 'Shuffle All',
                      sub: '${audioOnly.length} local tracks',
                      visual: visual,
                      accent: accent,
                      onTap: () {
                        if (audioOnly.isEmpty) return;
                        HapticFeedback.mediumImpact();
                        final shuffled = List<YoinTrack>.from(audioOnly)
                          ..shuffle();
                        notifier.playTracks(shuffled, startIndex: 0);
                      },
                    ),
                    _QuickTile(
                      icon: Icons.library_music_rounded,
                      label: 'Library Hub',
                      sub: 'Favorites & Playlists',
                      visual: visual,
                      accent: accent,
                      onTap: onOpenLibrary,
                    ),
                    _QuickTile(
                      icon: Icons.auto_graph_rounded,
                      label: 'Wrapped',
                      sub: 'Listening stats',
                      visual: visual,
                      accent: accent,
                      onTap: onOpenWrapped,
                    ),
                    if (_isDesktopOs)
                      _QuickTile(
                        icon: Icons.equalizer_rounded,
                        label: 'Sound Lab',
                        sub: playerState.soundLab.bitPerfectMode
                            ? 'Bit-Perfect ON'
                            : 'EQ · AutoEQ · DAC',
                        visual: visual,
                        accent: accent,
                        onTap: () => _openDesktopSoundLab(context),
                      )
                    else
                      _QuickTile(
                        icon: Icons.directions_car_rounded,
                        label: 'Drive Mode',
                        sub: 'Large tactile deck',
                        visual: visual,
                        accent: accent,
                        onTap: onOpenDriveMode,
                      ),
                  ],
                );
              },
            ),
          ),
        ),

        // 4. Mobile Custom Folders Quick Strip (Desktop uses Left Studio Rail)
        if (!isWide)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: isMono ? 0.0 : 0.045),
                  borderRadius: BorderRadius.circular(isMono ? 0 : 14),
                  border: Border.all(
                    color: accent.withValues(alpha: isMono ? 0.45 : 0.22),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.create_new_folder_rounded,
                            color: accent, size: 17),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isMono ? 'LIBRARY FOLDERS' : 'Library Folders',
                            style: TextStyle(
                              fontFamily: isMonoFont ? 'monospace' : null,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: Colors.black,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: onAddCustomFolder,
                          icon:
                              const Icon(Icons.folder_open_rounded, size: 15),
                          label: const Text(
                            'Add',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (customFolders.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: customFolders.map((fp) {
                          final label = fp
                                  .split(RegExp(r'[\\/]'))
                                  .where((s) => s.isNotEmpty)
                                  .lastOrNull ??
                              fp;
                          return InputChip(
                            label: Text(label,
                                style: const TextStyle(fontSize: 11)),
                            onDeleted: onRemoveCustomFolder == null
                                ? null
                                : () => onRemoveCustomFolder!(fp),
                          );
                        }).toList(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),

        // 5. Folders & Albums Shelf
        if (topFolders.isNotEmpty) ...[
        // Quick Full-Library Lyrics Scanner Strip
        if (audioOnly.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                isWide ? 24 : 16,
                6,
                isWide ? 24 : 16,
                4,
              ),
              child: ListenableBuilder(
                listenable: YoinBatchLyricsController.instance,
                builder: (_, _) {
                  final scan = YoinBatchLyricsController.instance;
                  final busy = scan.isRunning;
                  return MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        showBatchLyricsScannerSheet(
                          context,
                          ref,
                          allTracks: audioOnly,
                          autoStart: !busy,
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        decoration: yoinSkinSurfaceDecoration(
                          visual: visual,
                          accent: accent,
                          selected: busy,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.16),
                                borderRadius:
                                    BorderRadius.circular(isMono ? 0 : 9),
                                border: Border.all(
                                  color: accent.withValues(alpha: 0.42),
                                ),
                              ),
                              child: busy
                                  ? Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: accent,
                                      ),
                                    )
                                  : Icon(
                                      Icons.lyrics_rounded,
                                      size: 18,
                                      color: accent,
                                    ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    busy
                                        ? (isMono
                                            ? 'SCANNING ALL LYRICS (${scan.processed}/${scan.missingTotal})'
                                            : 'Scanning Library Lyrics (${scan.processed}/${scan.missingTotal})')
                                        : (isMono
                                            ? 'SCAN ALL LIBRARY LYRICS'
                                            : 'Scan All Library Lyrics'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily:
                                          isMonoFont ? 'monospace' : null,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    busy
                                        ? '${scan.currentTitle} · ${scan.totalFound} saved'
                                        : 'Fetch & save offline .lrc lyrics for all ${audioOnly.length} tracks at once',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color:
                                          Colors.white.withValues(alpha: 0.56),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: busy
                                    ? accent.withValues(alpha: 0.18)
                                    : accent,
                                borderRadius: BorderRadius.circular(
                                  YoinTheme.controlRadius(visual),
                                ),
                              ),
                              child: Text(
                                busy ? 'VIEW' : 'SCAN ALL',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0.7,
                                  color: busy ? accent : Colors.black,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),

          SliverToBoxAdapter(
            child: sectionHeader(
              'Folders & Albums',
              action: null,
              onTap: null,
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: isWide ? 196 : 178,
              child: ListView.separated(
                padding: EdgeInsets.symmetric(horizontal: isWide ? 24 : 16),
                scrollDirection: Axis.horizontal,
                itemCount: topFolders.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (_, i) {
                  final folder = topFolders[i];
                  final cover = savedOrders[folder.path]?.coverPath;
                  final label = YoinTheme.cleanFolderLabel(folder.name);
                  final artSize = isWide ? 148.0 : 132.0;
                  final r = isMono ? 0.0 : (isHifi ? 8.0 : 18.0);

                  return YoinPressScale(
                    onTap: () => onOpenFolder(folder),
                    child: SizedBox(
                      width: artSize,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Stack(
                            children: [
                              Container(
                                width: artSize,
                                height: artSize,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(r),
                                  border: Border.all(
                                    color: isMono
                                        ? Colors.white
                                        : Colors.white.withValues(alpha: 0.16),
                                    width: isMono ? 1.2 : 1.0,
                                  ),
                                  boxShadow: isMono
                                      ? null
                                      : [
                                          BoxShadow(
                                            color: Colors.black
                                                .withValues(alpha: 0.42),
                                            blurRadius: 16,
                                            offset: const Offset(0, 8),
                                          ),
                                        ],
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: FolderMosaicArt(
                                  folder: folder,
                                  accent: accent,
                                  size: artSize,
                                  overrideCoverPath: cover,
                                ),
                              ),
                              Positioned(
                                right: 8,
                                bottom: 8,
                                child: GestureDetector(
                                  onTap: () {
                                    HapticFeedback.lightImpact();
                                    final tracks =
                                        _flattenFolderTracks(folder);
                                    if (tracks.isNotEmpty) {
                                      notifier.playTracks(tracks,
                                          startIndex: 0);
                                    }
                                  },
                                  child: Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(
                                      color: isMono ? Colors.white : accent,
                                      borderRadius: BorderRadius.circular(
                                        isMono ? 0 : (isHifi ? 6 : 99),
                                      ),
                                      boxShadow: isMono
                                          ? null
                                          : [
                                              BoxShadow(
                                                color: Colors.black
                                                    .withValues(alpha: 0.45),
                                                blurRadius: 10,
                                              ),
                                            ],
                                    ),
                                    child: const Icon(
                                      Icons.play_arrow_rounded,
                                      size: 21,
                                      color: Colors.black,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 7),
                          Text(
                            isMonoFont ? label.toUpperCase() : label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: yoinSkinTitleStyle(
                              visual: visual,
                              accent: accent,
                              fontSize: 12.8,
                              active: false,
                            ),
                          ),
                          Text(
                            '${folder.totalTracks} tracks',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 10,
                              color: Colors.white.withValues(alpha: 0.54),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],

        // 6. Recently Added Tracks (2-column studio grid on wide PC, crisp single-column on Android)
        if (recentTracks.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: sectionHeader(
              'Recently Added',
              action: 'Play All',
              onTap: () => notifier.playTracks(recentTracks, startIndex: 0),
            ),
          ),
          if (isWide)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(24, 0, 24, bottomPad),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 12,
                  mainAxisExtent: 64,
                ),
                delegate: SliverChildBuilderDelegate(
                  (_, i) => _buildRecentTrackRow(
                    recentTracks,
                    i,
                    cur,
                    playerState,
                    notifier,
                    visual,
                    accent,
                    isMono,
                    isHifi,
                    isMonoFont,
                  ),
                  childCount: recentTracks.length,
                ),
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, bottomPad),
              sliver: SliverList.separated(
                itemCount: recentTracks.length,
                separatorBuilder: (_, _) => SizedBox(height: isMono ? 0 : 6),
                itemBuilder: (_, i) => _buildRecentTrackRow(
                  recentTracks,
                  i,
                  cur,
                  playerState,
                  notifier,
                  visual,
                  accent,
                  isMono,
                  isHifi,
                  isMonoFont,
                ),
              ),
            ),
        ] else
          SliverToBoxAdapter(child: SizedBox(height: bottomPad)),
      ],
    );
  }

  Widget _buildRecentTrackRow(
    List<YoinTrack> recentTracks,
    int i,
    YoinTrack? cur,
    YoinPlayerState playerState,
    YoinPlayerNotifier notifier,
    YoinVisualSettings visual,
    Color accent,
    bool isMono,
    bool isHifi,
    bool isMonoFont,
  ) {
    final t = recentTracks[i];
    final active = cur?.path == t.path;
    final parsed = MediaNameCleaner.parse(t.title);
    final title = overrides[t.path]?.customTitle ??
        (t.artistOverride != null ? t.title : parsed.title);
    final artist = overrides[t.path]?.customArtist ??
        t.artistOverride ??
        parsed.artist ??
        t.extension;
    final monoInv = isMono && active;

    return Container(
      decoration: yoinSkinSurfaceDecoration(
        visual: visual,
        accent: accent,
        selected: active,
      ),
      child: ListTile(
        dense: true,
        onTap: () => notifier.playTracks(recentTracks, startIndex: i),
        leading: TrackThumbnail(
          track: t,
          size: 44,
          radius: isMono ? 0 : (isHifi ? 5 : 11),
          isActive: active,
        ),
        title: Text(
          isMono ? title.toUpperCase() : title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: yoinSkinTitleStyle(
            visual: visual,
            accent: accent,
            fontSize: 13.2,
            active: active,
          ),
        ),
        subtitle: Text(
          '$artist · ${t.extension}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 10.2,
            color: monoInv
                ? Colors.black.withValues(alpha: 0.72)
                : Colors.white.withValues(alpha: 0.54),
          ),
        ),
        trailing: active
            ? YoinLiveEqBars(
                isPlaying: playerState.isPlaying,
                color: monoInv ? Colors.black : accent,
                size: 18,
              )
            : Icon(
                Icons.play_arrow_rounded,
                size: 20,
                color: Colors.white.withValues(alpha: 0.45),
              ),
      ),
    );
  }
}

class _EditorialHeroBanner extends StatelessWidget {
  const _EditorialHeroBanner({
    required this.currentTrack,
    required this.audioOnly,
    required this.playerState,
    required this.notifier,
    required this.visual,
    required this.accent,
    required this.isWide,
    required this.isDesktopOs,
    required this.onExpandPlayer,
    required this.onPopMiniDeck,
  });

  final YoinTrack? currentTrack;
  final List<YoinTrack> audioOnly;
  final YoinPlayerState playerState;
  final YoinPlayerNotifier notifier;
  final YoinVisualSettings visual;
  final Color accent;
  final bool isWide;
  final bool isDesktopOs;
  final VoidCallback onExpandPlayer;
  final VoidCallback onPopMiniDeck;

  @override
  Widget build(BuildContext context) {
    final isMono = visual.isMonolith;
    final isHifi = visual.isHifi;
    final r = isMono ? 0.0 : (isHifi ? 12.0 : 22.0);
    final cur = currentTrack;

    if (cur == null) {
      return Container(
        padding: EdgeInsets.all(isWide ? 20 : 16),
        decoration: yoinSkinSurfaceDecoration(
          visual: visual,
          accent: accent,
          selected: false,
        ),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(isMono ? 0 : 14),
                border: Border.all(color: accent.withValues(alpha: 0.5)),
              ),
              child: Icon(Icons.headphones_rounded, size: 28, color: accent),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isMono ? 'READY TO LISTEN' : 'Ready to listen',
                    style: TextStyle(
                      fontFamily: isMono ? 'monospace' : null,
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    '${audioOnly.length} local tracks indexed & ready',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.60),
                    ),
                  ),
                ],
              ),
            ),
            FilledButton.icon(
              onPressed: audioOnly.isEmpty
                  ? null
                  : () => notifier.playTracks(audioOnly, startIndex: 0),
              style: FilledButton.styleFrom(
                backgroundColor: isMono ? Colors.white : accent,
                foregroundColor: Colors.black,
              ),
              icon: const Icon(Icons.play_arrow_rounded, size: 18),
              label: const Text('Play Library',
                  style: TextStyle(fontWeight: FontWeight.w900)),
            ),
          ],
        ),
      );
    }

    final parsed = MediaNameCleaner.parse(cur.title);
    final title = playerState.activeOverride?.customTitle ??
        (cur.artistOverride != null ? cur.title : parsed.title);
    final artist = playerState.activeOverride?.customArtist ??
        cur.artistOverride ??
        parsed.artist ??
        cur.extension;
    final artSize = isWide ? 88.0 : 68.0;

    return GestureDetector(
      onTap: onExpandPlayer,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(r),
          border: Border.all(
            color: isMono
                ? Colors.white
                : accent.withValues(alpha: playerState.isPlaying ? 0.55 : 0.25),
            width: isMono ? 1.4 : 1.0,
          ),
          boxShadow: isMono
              ? null
              : [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.16),
                    blurRadius: 28,
                    offset: const Offset(0, 10),
                  ),
                ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            // Soft blurred ambient artwork background wash
            if (!isMono && playerState.currentArtBytes != null)
              Positioned.fill(
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 38, sigmaY: 38),
                  child: Opacity(
                    opacity: 0.34,
                    child: Image.memory(
                      playerState.currentArtBytes!,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: isMono
                        ? const [Colors.black, Colors.black]
                        : [
                            const Color(0xE80A0C12),
                            const Color(0xCC0D1018),
                          ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.all(isWide ? 18 : 14),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius:
                        BorderRadius.circular(isMono ? 0 : (isHifi ? 8 : 16)),
                    child: SizedBox(
                      width: artSize,
                      height: artSize,
                      child: playerState.currentArtBytes != null
                          ? Image.memory(
                              playerState.currentArtBytes!,
                              fit: BoxFit.cover,
                              gaplessPlayback: true,
                            )
                          : TrackThumbnail(
                              track: cur,
                              size: artSize,
                              radius: 0,
                            ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              playerState.isPlaying
                                  ? 'NOW PLAYING'
                                  : 'JUMP BACK IN',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 9.5,
                                letterSpacing: 1.3,
                                fontWeight: FontWeight.w900,
                                color: accent,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                '· ${playerState.audioTelemetry.compactBadge}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 9.0,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white.withValues(alpha: 0.55),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          isMono ? title.toUpperCase() : title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: isMono ? 'monospace' : null,
                            fontSize: isWide ? 20 : 16,
                            fontWeight: FontWeight.w900,
                            letterSpacing: isMono ? 0.5 : -0.3,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: isWide ? 13 : 11.5,
                            color: Colors.white.withValues(alpha: 0.68),
                          ),
                        ),
                        const SizedBox(height: 10),
                        // Live micro progress bar
                        ValueListenableBuilder<Duration>(
                          valueListenable: notifier.durationNotifier,
                          builder: (_, dur, _) =>
                              ValueListenableBuilder<Duration>(
                            valueListenable: notifier.positionNotifier,
                            builder: (_, pos, _) {
                              final frac = dur.inMilliseconds > 0
                                  ? (pos.inMilliseconds / dur.inMilliseconds)
                                      .clamp(0.0, 1.0)
                                  : 0.0;
                              return ClipRRect(
                                borderRadius:
                                    BorderRadius.circular(isMono ? 0 : 99),
                                child: LinearProgressIndicator(
                                  value: frac,
                                  minHeight: 3,
                                  backgroundColor:
                                      Colors.white.withValues(alpha: 0.14),
                                  color: accent,
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  if (isDesktopOs && isWide) ...[
                    IconButton(
                      tooltip: 'Pop-Out Mini Deck',
                      onPressed: onPopMiniDeck,
                      icon: Icon(
                        Icons.picture_in_picture_alt_rounded,
                        size: 20,
                        color: Colors.white.withValues(alpha: 0.72),
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.mediumImpact();
                      notifier.togglePlayPause();
                    },
                    child: Container(
                      width: isWide ? 50 : 44,
                      height: isWide ? 50 : 44,
                      decoration: BoxDecoration(
                        color: isMono ? Colors.white : accent,
                        borderRadius: BorderRadius.circular(
                          isMono ? 0 : (isHifi ? 8 : 99),
                        ),
                        boxShadow: isMono
                            ? null
                            : [
                                BoxShadow(
                                  color: accent.withValues(alpha: 0.40),
                                  blurRadius: 14,
                                ),
                              ],
                      ),
                      child: Icon(
                        playerState.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: Colors.black,
                        size: isWide ? 28 : 24,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({
    required this.icon,
    required this.label,
    required this.sub,
    required this.visual,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String sub;
  final YoinVisualSettings visual;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isMonoFont = visual.isMonolith || visual.isHifi || visual.isCyber;
    return YoinPressScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: yoinSkinSurfaceDecoration(
          visual: visual,
          accent: accent,
          selected: false,
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(
                  visual.isMonolith ? 0 : (visual.isHifi ? 6 : 10),
                ),
              ),
              child: Icon(icon, size: 18, color: accent),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isMonoFont ? label.toUpperCase() : label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: isMonoFont ? 'monospace' : null,
                      fontSize: 12.2,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 9.8,
                      color: Colors.white.withValues(alpha: 0.54),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
