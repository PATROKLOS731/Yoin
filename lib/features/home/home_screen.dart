import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/yoin_theme.dart';
import '../../core/theme/yoin_visual_settings.dart';
import '../../engine/folder_scanner.dart';
import '../../engine/folder_sort_store.dart';
import '../../engine/media_name_cleaner.dart';
import '../../engine/yoin_db.dart';
import '../../engine/yoin_player.dart';
import '../../widgets/folder_mosaic_art.dart';
import '../../widgets/track_thumbnail.dart';
import '../../widgets/yoin_dock_chrome.dart';
import '../../widgets/yoin_skin_studio.dart';
import '../../widgets/yoin_ui_kit.dart';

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

  String _greeting(YoinVisualSettings visual) {
    if (visual.isMonolith) return 'OFFLINE CONSOLE';
    if (visual.isHifi) return 'LOCAL FIELD DECK';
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
        modCache[t.path] = File(t.path).lastModifiedSync().millisecondsSinceEpoch;
      } catch (_) {
        modCache[t.path] = 0;
      }
    }
    audio.sort((a, b) => (modCache[b.path] ?? 0).compareTo(modCache[a.path] ?? 0));
    return audio.take(8).toList();
  }

  List<YoinFolder> _topMusicFolders() {
    final list = folders.where((f) => f.totalTracks > 0).toList()
      ..sort((a, b) => b.totalTracks.compareTo(a.totalTracks));
    return list.take(10).toList();
  }

  List<YoinTrack> _flattenFolderTracks(YoinFolder f) {
    final out = <YoinTrack>[...f.tracks];
    for (final sub in f.subfolders) {
      out.addAll(_flattenFolderTracks(sub));
    }
    return out;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final playerState = ref.watch(yoinPlayerProvider);
    final notifier = ref.read(yoinPlayerProvider.notifier);
    final accent = YoinTheme.skinAccent(visual, playerState.shaderColors);
    final isMono = visual.isMonolith;
    final isHifi = visual.isHifi;
    final isMonoFont = isMono || isHifi;

    final audioOnly = allTracks.where((t) => !t.isVideo).toList();
    final topFolders = _topMusicFolders();
    final recentTracks = _recentLocalTracks();
    final cur = playerState.currentTrack;

    final bottomPad = YoinDockMetrics.listBottomPadding(
      context,
      hasTrack: cur != null,
    );

    Widget sectionTitle(String text, {String? action, VoidCallback? onTap}) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 10),
        child: Row(
          children: [
            Text(
              isMonoFont ? text.toUpperCase() : text,
              style: TextStyle(
                fontFamily: isMonoFont ? 'monospace' : null,
                fontSize: isMonoFont ? 11.5 : 15,
                letterSpacing: isMonoFont ? 1.4 : -0.3,
                fontWeight: FontWeight.w900,
                color: isMonoFont ? accent : Colors.white,
              ),
            ),
            const Spacer(),
            if (action != null && onTap != null)
              GestureDetector(
                onTap: onTap,
                child: Text(
                  isMonoFont ? action.toUpperCase() : action,
                  style: TextStyle(
                    fontFamily: isMonoFont ? 'monospace' : null,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: accent,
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
        // Unified Header + Search
        SliverToBoxAdapter(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _greeting(visual),
                            style: TextStyle(
                              fontFamily: isMonoFont ? 'monospace' : null,
                              fontSize: isMono ? 20 : 23,
                              fontWeight: FontWeight.w900,
                              letterSpacing: isMono ? 0.9 : -0.5,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isMono
                                ? '[ ${audioOnly.length} TRK · ${topFolders.length} DIR ]'
                                : '${audioOnly.length} offline tracks · ${topFolders.length} ${topFolders.length == 1 ? 'folder' : 'folders'}',
                            style: TextStyle(
                              fontFamily: isMonoFont ? 'monospace' : null,
                              fontSize: 10.5,
                              color: Colors.white.withValues(alpha: 0.56),
                            ),
                          ),
                        ],
                      ),
                    ),
                    YoinCompactIconBtn(
                      icon: Icons.search_rounded,
                      visual: visual,
                      accent: accent,
                      onTap: onOpenSearch,
                    ),
                  ],
                ),
              ),
              if (isMono) ...[
                Divider(
                  height: 1,
                  thickness: 1,
                  color: Colors.white.withValues(alpha: 0.24),
                ),
                const SizedBox(height: 12),
              ],
            ],
          ),
        ),

        // Custom Folders Manager (Mobile / Compact only — Desktop uses Sidebar)
        if (MediaQuery.sizeOf(context).width < 900)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isMono
                    ? const Color(0xFF111318)
                    : Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(isMono ? 0 : 16),
                border: Border.all(
                  color: accent.withValues(alpha: isMono ? 0.45 : 0.25),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.create_new_folder_rounded, color: accent, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isMono ? 'CUSTOM LIBRARY FOLDERS' : 'Custom Library Folders',
                          style: TextStyle(
                            fontFamily: isMonoFont ? 'monospace' : null,
                            fontSize: 12.5,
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
                        icon: const Icon(Icons.folder_open_rounded, size: 16),
                        label: const Text(
                          'Add Folder',
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                  if (customFolders.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: customFolders.map((fp) {
                        final label = fp.split(RegExp(r'[\\/]')).where((s) => s.isNotEmpty).lastOrNull ?? fp;
                        return InputChip(
                          label: Text(label, style: const TextStyle(fontSize: 11.5)),
                          onDeleted: onRemoveCustomFolder == null ? null : () => onRemoveCustomFolder!(fp),
                        );
                      }).toList(),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        // 1. Hero "Jump Back In" / Resume Card
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: YoinHardwareDeckFrame(
              visual: visual,
              accent: accent,
              inset: 6,
              child: GestureDetector(
                onTap: () {
                  if (cur != null) {
                    onExpandPlayer();
                  } else if (audioOnly.isNotEmpty) {
                    notifier.playTracks(audioOnly, startIndex: 0);
                  }
                },
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: yoinSkinSurfaceDecoration(
                    visual: visual,
                    accent: accent,
                    selected: cur != null && playerState.isPlaying,
                  ),
                  child: cur != null
                      ? _buildResumeHero(
                          cur,
                          playerState,
                          notifier,
                          visual,
                          accent,
                        )
                      : _buildFreshStartHero(
                          audioOnly,
                          notifier,
                          visual,
                          accent,
                        ),
                ),
              ),
            ),
          ),
        ),

        // 2. 2x2 Offline Quick Actions Grid
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 820;
                return GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: isWide ? 4 : 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: isWide ? 2.85 : 2.65,
              children: [
                _QuickTile(
                  icon: Icons.shuffle_rounded,
                  label: 'Shuffle All',
                  sub: '${audioOnly.length} songs',
                  visual: visual,
                  accent: accent,
                  onTap: () {
                    if (audioOnly.isEmpty) return;
                    HapticFeedback.mediumImpact();
                    final shuffled = List<YoinTrack>.from(audioOnly)..shuffle();
                    notifier.playTracks(shuffled, startIndex: 0);
                  },
                ),
                _QuickTile(
                  icon: Icons.library_music_rounded,
                  label: 'Library Hub',
                  sub: 'Favs & Artists',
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
                _QuickTile(
                  icon: Icons.directions_car_rounded,
                  label: 'Drive Mode',
                  sub: 'Big controls',
                  visual: visual,
                  accent: accent,
                  onTap: onOpenDriveMode,
                ),
              ],
                );
              },            ),
          ),
        ),

        // 3. Top Folders & Albums Horizontal Shelf
        if (topFolders.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: sectionTitle(
              'Your Folders & Albums',
              action: 'Discover',
              onTap: onOpenDiscover,
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 176,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                itemCount: topFolders.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, i) {
                  final folder = topFolders[i];
                  final cover = savedOrders[folder.path]?.coverPath;
                  final label = YoinTheme.cleanFolderLabel(folder.name);
                  final r = isMono ? 0.0 : (isHifi ? 8.0 : 20.0);

                  return YoinPressScale(
                    onTap: () => onOpenFolder(folder),
                    child: SizedBox(
                      width: 132,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Stack(
                            children: [
                              Container(
                                width: 132,
                                height: 132,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(r),
                                  border: Border.all(
                                    color: isMono
                                        ? Colors.white
                                        : Colors.white.withValues(alpha: 0.18),
                                    width: isMono ? 1.2 : 1.0,
                                  ),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: FolderMosaicArt(
                                  folder: folder,
                                  accent: accent,
                                  size: 132,
                                  overrideCoverPath: cover,
                                ),
                              ),
                              Positioned(
                                right: 7,
                                bottom: 7,
                                child: GestureDetector(
                                  onTap: () {
                                    HapticFeedback.lightImpact();
                                    final tracks = _flattenFolderTracks(folder);
                                    if (tracks.isNotEmpty) {
                                      notifier.playTracks(tracks, startIndex: 0);
                                    }
                                  },
                                  child: Container(
                                    width: 32,
                                    height: 32,
                                    decoration: BoxDecoration(
                                      color: isMono ? Colors.white : accent,
                                      borderRadius: BorderRadius.circular(
                                        isMono ? 0 : (isHifi ? 6 : 99),
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.play_arrow_rounded,
                                      size: 20,
                                      color: Colors.black,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            isMonoFont ? label.toUpperCase() : label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: yoinSkinTitleStyle(
                              visual: visual,
                              accent: accent,
                              fontSize: 12.5,
                              active: false,
                            ),
                          ),
                          Text(
                            '${folder.totalTracks} tracks',
                            style: TextStyle(
                              fontFamily: isMonoFont ? 'monospace' : null,
                              fontSize: 10.5,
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

        // 4. Recently Added Offline Tracks
        if (recentTracks.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: sectionTitle(
              'Recently Added',
              action: 'Play All',
              onTap: () => notifier.playTracks(recentTracks, startIndex: 0),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, bottomPad),
            sliver: SliverList.separated(
              itemCount: recentTracks.length,
              separatorBuilder: (_, _) => SizedBox(height: isMono ? 0 : 6),
              itemBuilder: (_, i) {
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
                      radius: isMono ? 0 : (isHifi ? 5 : 12),
                      isActive: active,
                    ),
                    title: Text(
                      isMono ? title.toUpperCase() : title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: yoinSkinTitleStyle(
                        visual: visual,
                        accent: accent,
                        fontSize: 13.5,
                        active: active,
                      ),
                    ),
                    subtitle: Text(
                      artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: isMonoFont ? 'monospace' : null,
                        fontSize: 11,
                        color: monoInv
                            ? Colors.black.withValues(alpha: 0.72)
                            : Colors.white.withValues(alpha: 0.56),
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
              },
            ),
          ),
        ] else
          SliverToBoxAdapter(child: SizedBox(height: bottomPad)),
      ],
    );
  }

  Widget _buildResumeHero(
    YoinTrack cur,
    YoinPlayerState playerState,
    YoinPlayerNotifier notifier,
    YoinVisualSettings visual,
    Color accent,
  ) {
    final isMono = visual.isMonolith;
    final isHifi = visual.isHifi;
    final isMonoFont = isMono || isHifi;
    final monoInv = isMono && playerState.isPlaying;
    final parsed = MediaNameCleaner.parse(cur.title);
    final title = playerState.activeOverride?.customTitle ??
        (cur.artistOverride != null ? cur.title : parsed.title);
    final artist = playerState.activeOverride?.customArtist ??
        cur.artistOverride ??
        parsed.artist ??
        cur.extension;

    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(isMono ? 0 : (isHifi ? 6 : 16)),
          child: SizedBox(
            width: 62,
            height: 62,
            child: playerState.currentArtBytes != null
                ? Image.memory(
                    playerState.currentArtBytes!,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                  )
                : TrackThumbnail(track: cur, size: 62, radius: 0),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                playerState.isPlaying
                    ? (isMonoFont ? 'NOW PLAYING' : 'Now Playing')
                    : (isMonoFont ? 'JUMP BACK IN' : 'Jump Back In'),
                style: TextStyle(
                  fontFamily: isMonoFont ? 'monospace' : null,
                  fontSize: 9.5,
                  letterSpacing: isMonoFont ? 1.2 : 0.2,
                  fontWeight: FontWeight.w900,
                  color: monoInv ? Colors.black : accent,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                isMono ? title.toUpperCase() : title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: isMonoFont ? 'monospace' : null,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w900,
                  color: monoInv ? Colors.black : Colors.white,
                ),
              ),
              Text(
                artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: isMonoFont ? 'monospace' : null,
                  fontSize: 11.5,
                  color: monoInv
                      ? Colors.black.withValues(alpha: 0.72)
                      : Colors.white.withValues(alpha: 0.62),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        GestureDetector(
          onTap: () {
            HapticFeedback.mediumImpact();
            notifier.togglePlayPause();
          },
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: monoInv ? Colors.black : (isMono ? Colors.white : accent),
              borderRadius: BorderRadius.circular(
                isMono ? 0 : (isHifi ? 8 : 99),
              ),
            ),
            child: Icon(
              playerState.isPlaying
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded,
              color: monoInv ? Colors.white : Colors.black,
              size: 25,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFreshStartHero(
    List<YoinTrack> audioOnly,
    YoinPlayerNotifier notifier,
    YoinVisualSettings visual,
    Color accent,
  ) {
    final isMono = visual.isMonolith;
    final isMonoFont = isMono || visual.isHifi;
    return Row(
      children: [
        Icon(Icons.headphones_rounded, size: 34, color: accent),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isMonoFont ? 'READY TO PLAY' : 'Ready to listen',
                style: TextStyle(
                  fontFamily: isMonoFont ? 'monospace' : null,
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                ),
              ),
              Text(
                '${audioOnly.length} local tracks stored on device',
                style: TextStyle(
                  fontSize: 11.5,
                  color: Colors.white.withValues(alpha: 0.62),
                ),
              ),
            ],
          ),
        ),
        FilledButton(
          onPressed: audioOnly.isEmpty
              ? null
              : () => notifier.playTracks(audioOnly, startIndex: 0),
          style: FilledButton.styleFrom(
            backgroundColor: isMono ? Colors.white : accent,
            foregroundColor: Colors.black,
          ),
          child: const Text('Play'),
        ),
      ],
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
    final isMonoFont = visual.isMonolith || visual.isHifi;
    return YoinPressScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: yoinSkinSurfaceDecoration(
          visual: visual,
          accent: accent,
          selected: false,
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: accent),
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
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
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