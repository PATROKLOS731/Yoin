import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/yoin_theme.dart';
import '../../core/theme/yoin_visual_settings.dart';
import '../../engine/folder_scanner.dart';
import '../../engine/yoin_db.dart';
import '../../engine/yoin_player.dart';
import '../../widgets/track_thumbnail.dart';
import '../../widgets/yoin_dock_chrome.dart';
import '../../widgets/yoin_skin_studio.dart';

class LibraryTab extends ConsumerStatefulWidget {
  const LibraryTab({super.key});

  @override
  ConsumerState<LibraryTab> createState() => _LibraryTabState();
}

class _LibraryTabState extends ConsumerState<LibraryTab> {
  List<YoinTrack> _favorites = [];
  List<YoinPlaylist> _playlists = [];
  bool _loading = true;

  void _onDbLibraryChanged() {
    unawaited(_reload());
  }

  @override
  void initState() {
    super.initState();
    YoinDb.libraryVersion.addListener(_onDbLibraryChanged);
    YoinDb.overridesVersion.addListener(_onDbLibraryChanged);
    _reload();
  }

  @override
  void dispose() {
    YoinDb.libraryVersion.removeListener(_onDbLibraryChanged);
    YoinDb.overridesVersion.removeListener(_onDbLibraryChanged);
    super.dispose();
  }

  Future<void> _reload() async {
    final favs = await YoinDb.getFavorites();
    final pls = await YoinDb.getPlaylists();
    if (!mounted) return;
    setState(() {
      _favorites = favs;
      _playlists = pls;
      _loading = false;
    });
  }

  void _openTrackList(
    String title,
    List<YoinTrack> initialTracks,
    YoinVisualSettings visual,
    Color accent, {
    YoinPlaylist? playlist,
    bool isFavorites = false,
  }) {
    final tracks = List<YoinTrack>.from(initialTracks);
    final notifier = ref.read(yoinPlayerProvider.notifier);
    final isMonoFont = visual.isHifi || visual.isMonolith;
    final sheetR = visual.isMonolith ? 0.0 : 24.0;
    final thumbR = visual.isMonolith ? 0.0 : (visual.isHifi ? 6.0 : 12.0);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: visual.isMonolith
          ? Colors.black
          : (visual.isHifi ? YoinTheme.hifiBg : const Color(0xFF0C0F1A)),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(sheetR)),
        side: visual.isMonolith
            ? BorderSide(color: Colors.white.withValues(alpha: 0.25))
            : BorderSide.none,
      ),
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.78,
        maxChildSize: 0.94,
        minChildSize: 0.45,
        expand: false,
        builder: (_, scrollCtrl) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 14, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      visual.isMonolith ? title.toUpperCase() : title,
                      style: TextStyle(
                        fontFamily: visual.isMonolith ? 'monospace' : null,
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  if (tracks.isNotEmpty)
                    FilledButton.icon(
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        Navigator.pop(context);
                        notifier.playTracks(tracks);
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                              YoinTheme.controlRadius(visual)),
                        ),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 18),
                      label: const Text('Play All'),
                    ),
                ],
              ),
            ),
            Expanded(
              child: StatefulBuilder(
                builder: (_, setModalState) {
                  if (tracks.isEmpty) {
                    return const Center(child: Text('No tracks yet.'));
                  }
                  return ReorderableListView.builder(
                    scrollController: scrollCtrl,
                    buildDefaultDragHandles: false,
                    itemCount: tracks.length,
                    proxyDecorator: (child, _, _) => Material(
                      color: visual.isMonolith ? Colors.black : (visual.isHifi ? const Color(0xFF232732) : const Color(0xFF171B2C)),
                      elevation: visual.isMonolith ? 0 : 8,
                      borderRadius: BorderRadius.circular(visual.isMonolith ? 0 : 12),
                      child: child,
                    ),
                    onReorderItem: (oldIdx, newIdx) async {
                      if (playlist == null) return;
                      final target = newIdx.clamp(0, tracks.length - 1);
                      HapticFeedback.selectionClick();
                      setModalState(() {
                        final moved = tracks.removeAt(oldIdx);
                        tracks.insert(target, moved);
                      });
                      await YoinDb.savePlaylist(
                        playlist.name,
                        tracks,
                        existingId: playlist.id,
                      );
                      unawaited(_reload());
                    },
                    itemBuilder: (_, i) {
                      final t = tracks[i];
                      return Dismissible(
                        key: ValueKey('pl_${t.path}_$i'),
                        direction: DismissDirection.endToStart,
                        background: Container(
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 20),
                          color: Colors.redAccent.withValues(alpha: 0.25),
                          child: const Icon(Icons.delete_outline_rounded,
                              color: Colors.redAccent),
                        ),
                        onDismissed: (_) async {
                          HapticFeedback.lightImpact();
                          setModalState(() => tracks.removeAt(i));
                          if (playlist != null) {
                            await YoinDb.savePlaylist(
                              playlist.name,
                              tracks,
                              existingId: playlist.id,
                            );
                          } else if (isFavorites) {
                            await YoinDb.toggleFavorite(t);
                          }
                          unawaited(_reload());
                        },
                        child: ListTile(
                          onTap: () {
                            HapticFeedback.lightImpact();
                            Navigator.pop(context);
                            notifier.playTracks(tracks, startIndex: i);
                          },
                          leading: TrackThumbnail(
                              track: t, size: 46, radius: thumbR),
                          title: Text(
                            visual.isMonolith ? t.title.toUpperCase() : t.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            t.artistOverride ?? t.extension,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: isMonoFont ? 'monospace' : null,
                              fontSize: 11.5,
                            ),
                          ),
                          trailing: playlist != null
                              ? ReorderableDragStartListener(
                                  index: i,
                                  child: const Padding(
                                    padding: EdgeInsets.all(8),
                                    child: Icon(Icons.drag_handle_rounded,
                                        color: Colors.white38, size: 20),
                                  ),
                                )
                              : null,
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final playerState = ref.watch(yoinPlayerProvider);
    final visual = ref.watch(yoinVisualSettingsProvider);
    final notifier = ref.read(yoinPlayerProvider.notifier);
    final accent = YoinTheme.skinAccent(visual, playerState.shaderColors);
    final isMonoFont = visual.isHifi || visual.isMonolith;
    final cardR = visual.cardRadius;
    final thumbR = visual.isMonolith ? 0.0 : (visual.isHifi ? 6.0 : 14.0);

    if (_loading) return Center(child: CircularProgressIndicator(color: accent));

    return RefreshIndicator(
      color: accent,
      onRefresh: _reload,
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, YoinDockMetrics.listBottomPadding(context, hasTrack: playerState.currentTrack != null)),
        children: [
          // Favorites Hero Card (3-Skin Flagship Architecture)
          GestureDetector(
            onTap: () => _openTrackList('Favorites', _favorites, visual, accent,
                isFavorites: true),
            child: YoinHardwareDeckFrame(
              visual: visual,
              accent: accent,
              inset: 6,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: visual.isEditorial
                    ? BoxDecoration(
                        borderRadius: BorderRadius.circular(cardR),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Colors.pinkAccent.withValues(alpha: 0.38),
                            accent.withValues(alpha: 0.22),
                            Colors.white.withValues(alpha: 0.05),
                          ],
                        ),
                        border: Border.all(
                          color: Colors.pinkAccent.withValues(alpha: 0.45),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.pinkAccent.withValues(alpha: 0.20),
                            blurRadius: 22,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      )
                    : yoinSkinSurfaceDecoration(
                        visual: visual,
                        accent: accent,
                        selected: false,
                      ),
                child: Row(
                  children: [
                    Stack(
                      children: [
                        Container(
                          width: 54,
                          height: 54,
                          decoration: BoxDecoration(
                            color: visual.isMonolith
                                ? Colors.white
                                : (visual.isEditorial
                                        ? Colors.pinkAccent
                                        : accent)
                                    .withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(thumbR),
                            border: visual.isHifi
                                ? Border.all(
                                    color: accent.withValues(alpha: 0.55))
                                : null,
                          ),
                          child: Icon(
                            Icons.favorite_rounded,
                            color: visual.isMonolith
                                ? Colors.black
                                : (visual.isEditorial
                                    ? Colors.pinkAccent
                                    : accent),
                            size: 26,
                          ),
                        ),
                        if (visual.isMonolith)
                          Positioned(
                            top: 4,
                            right: 4,
                            child: Container(
                              width: 6,
                              height: 6,
                              color: YoinTheme.monoRed,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isMonoFont ? 'FAVORITES' : 'Favorites',
                            style: yoinSkinTitleStyle(
                              visual: visual,
                              accent: accent,
                              fontSize: 18,
                              active: false,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            visual.isMonolith
                                ? '[ ${_favorites.length} LOVED TRK ]'
                                : '${_favorites.length} loved tracks',
                            style: TextStyle(
                              fontFamily: isMonoFont ? 'monospace' : null,
                              fontSize: 11,
                              color: Colors.white.withValues(alpha: 0.68),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_favorites.isNotEmpty)
                      GestureDetector(
                        onTap: () {
                          HapticFeedback.lightImpact();
                          notifier.playTracks(_favorites);
                        },
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: visual.isMonolith ? Colors.white : accent,
                            borderRadius: BorderRadius.circular(
                              visual.isMonolith ? 0 : (visual.isHifi ? 7 : 99),
                            ),
                          ),
                          child: const Icon(
                            Icons.play_arrow_rounded,
                            color: Colors.black,
                            size: 24,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),

          const SizedBox(height: 20),
          Row(
            children: [
              Text(
                'YOUR PLAYLISTS (${_playlists.length})',
                style: TextStyle(
                  fontFamily: isMonoFont ? 'monospace' : null,
                  fontSize: 11,
                  letterSpacing: 1.4,
                  fontWeight: FontWeight.w800,
                  color: Colors.white.withValues(alpha: 0.55),
                ),
              ),
              const Spacer(),
              IconButton(
                onPressed: _reload,
                icon: const Icon(Icons.refresh_rounded, size: 19),
              ),
            ],
          ),
          const SizedBox(height: 6),

          if (_playlists.isEmpty)
            Container(
              padding: const EdgeInsets.all(22),
              decoration: yoinSkinSurfaceDecoration(visual: visual, accent: accent, selected: false),
              child: Text(
                'No custom playlists yet. Tap the Playlist icon in the player or bookmark a Spotify import from Discover!',
                style: TextStyle(
                    fontSize: 13, color: Colors.white.withValues(alpha: 0.62)),
              ),
            )
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _playlists.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.92,
              ),
              itemBuilder: (_, i) {
                final pl = _playlists[i];
                return GestureDetector(
                  onTap: () =>
                      _openTrackList(pl.name, pl.tracks, visual, accent, playlist: pl),
                  onLongPress: () async {
                    await YoinDb.deletePlaylist(pl.id);
                    _reload();
                  },
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: yoinSkinSurfaceDecoration(visual: visual, accent: accent, selected: false),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (pl.tracks.isNotEmpty)
                                TrackThumbnail(
                                  track: pl.tracks.first,
                                  size: 140,
                                  radius: thumbR,
                                )
                              else
                                Container(
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.07),
                                    borderRadius: BorderRadius.circular(thumbR),
                                  ),
                                  child: Icon(Icons.queue_music_rounded,
                                      size: 40, color: accent),
                                ),
                              if (pl.tracks.isNotEmpty)
                                Positioned(
                                  right: 6,
                                  bottom: 6,
                                  child: GestureDetector(
                                    onTap: () {
                                      HapticFeedback.lightImpact();
                                      notifier.playTracks(pl.tracks);
                                    },
                                    child: Container(
                                      width: 34,
                                      height: 34,
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(
                                            visual.isMonolith ? 0 : 99),
                                        color: visual.isHifi
                                            ? accent
                                            : Colors.white,
                                      ),
                                      child: const Icon(
                                          Icons.play_arrow_rounded,
                                          color: Colors.black,
                                          size: 20),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          visual.isMonolith ? pl.name.toUpperCase() : pl.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 13.5),
                        ),
                        Text(
                          '${pl.tracks.length} tracks',
                          style: TextStyle(
                            fontFamily: isMonoFont ? 'monospace' : null,
                            fontSize: 11,
                            color: Colors.white.withValues(alpha: 0.55),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}