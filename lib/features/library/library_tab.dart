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

class LibraryTab extends ConsumerStatefulWidget {
  const LibraryTab({super.key});

  @override
  ConsumerState<LibraryTab> createState() => _LibraryTabState();
}

class _LibraryTabState extends ConsumerState<LibraryTab> {
  List<YoinTrack> _favorites = [];
  List<YoinPlaylist> _playlists = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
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
                      color: const Color(0xFF171B2C),
                      elevation: 8,
                      borderRadius: BorderRadius.circular(12),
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
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 185),
        children: [
          // Favorites Hero Card (Skin-Adaptive)
          GestureDetector(
            onTap: () => _openTrackList('Favorites', _favorites, visual, accent, isFavorites: true),
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: visual.isEditorial
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(cardR),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Colors.pinkAccent.withValues(alpha: 0.42),
                          Colors.deepPurple.withValues(alpha: 0.35),
                          const Color(0xFF0C0F1C),
                        ],
                      ),
                      border: Border.all(
                          color: Colors.pinkAccent.withValues(alpha: 0.38)),
                    )
                  : YoinTheme.skinCard(
                      visual,
                      borderColor: visual.isHifi
                          ? accent.withValues(alpha: 0.55)
                          : Colors.white.withValues(alpha: 0.32),
                    ),
              child: Row(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: (visual.isEditorial ? Colors.pinkAccent : accent)
                          .withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(thumbR),
                      border: visual.isMonolith
                          ? Border.all(
                              color: Colors.white.withValues(alpha: 0.3))
                          : null,
                    ),
                    child: Icon(
                      Icons.favorite_rounded,
                      color: visual.isEditorial ? Colors.pinkAccent : accent,
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          visual.isMonolith ? 'FAVORITES' : 'Favorites',
                          style: TextStyle(
                            fontFamily: visual.isMonolith ? 'monospace' : null,
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${_favorites.length} loved tracks',
                          style: TextStyle(
                            fontFamily: isMonoFont ? 'monospace' : null,
                            fontSize: 11.5,
                            color: Colors.white.withValues(alpha: 0.72),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_favorites.isNotEmpty)
                    IconButton(
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        notifier.playTracks(_favorites);
                      },
                      icon: Icon(
                        Icons.play_circle_fill_rounded,
                        color: visual.isHifi ? accent : Colors.white,
                        size: 38,
                      ),
                    ),
                ],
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
              decoration: YoinTheme.skinCard(visual),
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
                    decoration: YoinTheme.skinCard(visual),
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