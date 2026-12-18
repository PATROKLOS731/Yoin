import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/yoin_theme.dart';
import '../../core/theme/yoin_visual_settings.dart';
import '../../engine/folder_scanner.dart';
import '../../engine/folder_sort_store.dart';
import '../../engine/library_hub_engine.dart';
import '../../engine/media_name_cleaner.dart';
import '../../engine/play_history_store.dart';
import '../../engine/yoin_player.dart';
import '../../widgets/track_thumbnail.dart';
import 'vibe_tag_sheet.dart';

// =============================================================================
// 1. ARTISTS HUB SCREEN
// =============================================================================
class ArtistsHubScreen extends ConsumerStatefulWidget {
  const ArtistsHubScreen({super.key});

  @override
  ConsumerState<ArtistsHubScreen> createState() => _ArtistsHubScreenState();
}

class _ArtistsHubScreenState extends ConsumerState<ArtistsHubScreen> {
  List<ArtistHub> _artists = const [];
  bool _loading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final local = ref.read(yoinPlayerProvider.notifier).localLibrary;
    final bundle = await LibraryHubEngine.buildHubs(local);
    if (mounted) {
      setState(() {
        _artists = bundle.artists;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final playerState = ref.watch(yoinPlayerProvider);
    final accent = YoinTheme.skinAccent(visual, playerState.shaderColors);
    final isMonoFont = visual.isHifi || visual.isMonolith;
    final ctrlR = YoinTheme.controlRadius(visual);
    final bg = visual.isMonolith
        ? Colors.black
        : (visual.isHifi ? YoinTheme.hifiBg : YoinTheme.obsidian);

    final filtered = _query.isEmpty
        ? _artists
        : _artists
            .where((a) => a.name.toLowerCase().contains(_query.toLowerCase()))
            .toList();

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 16, 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back_rounded,
                        color: Colors.white),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    visual.isMonolith
                        ? 'ARTISTS (${filtered.length})'
                        : 'Artists (${filtered.length})',
                    style: TextStyle(
                      fontFamily: isMonoFont ? 'monospace' : null,
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: TextField(
                onChanged: (v) => setState(() => _query = v.trim()),
                style: TextStyle(
                  fontFamily: isMonoFont ? 'monospace' : null,
                  fontSize: 13.5,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Filter artists...',
                  prefixIcon: Icon(Icons.search_rounded, color: accent, size: 19),
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.07),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(ctrlR),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(
              child: _loading
                  ? Center(child: CircularProgressIndicator(color: accent))
                  : filtered.isEmpty
                      ? const Center(
                          child: Text('No artists found in local library.',
                              style: TextStyle(color: Colors.white54)),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 30),
                          itemCount: filtered.length,
                          itemBuilder: (_, i) {
                            final artist = filtered[i];
                            final avatarR = visual.isMonolith
                                ? 0.0
                                : (visual.isHifi ? 8.0 : 28.0);
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              decoration: YoinTheme.skinCard(visual),
                              child: ListTile(
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                      builder: (_) =>
                                          _ArtistDetailScreen(artist: artist),
                                    ),
                                  );
                                },
                                leading: _HubArtThumb(
                                  coverPath: artist.coverPath,
                                  fallbackTrack: artist.tracks.first,
                                  size: 50,
                                  radius: avatarR,
                                ),
                                title: Text(
                                  visual.isMonolith
                                      ? artist.name.toUpperCase()
                                      : artist.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800),
                                ),
                                subtitle: Text(
                                  '${artist.tracks.length} tracks • ${artist.albums.length} ${artist.albums.length == 1 ? 'album' : 'albums'}',
                                  style: TextStyle(
                                    fontFamily: isMonoFont ? 'monospace' : null,
                                    fontSize: 11,
                                    color: Colors.white54,
                                  ),
                                ),
                                trailing: Icon(
                                  Icons.chevron_right_rounded,
                                  color: accent,
                                ),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArtistDetailScreen extends ConsumerWidget {
  const _ArtistDetailScreen({required this.artist});
  final ArtistHub artist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final playerState = ref.watch(yoinPlayerProvider);
    final notifier = ref.read(yoinPlayerProvider.notifier);
    final accent = YoinTheme.skinAccent(visual, playerState.shaderColors);
    final isMonoFont = visual.isHifi || visual.isMonolith;
    final ctrlR = YoinTheme.controlRadius(visual);
    final bg = visual.isMonolith
        ? Colors.black
        : (visual.isHifi ? YoinTheme.hifiBg : YoinTheme.obsidian);

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.arrow_back_rounded,
                              color: Colors.white),
                        ),
                        Expanded(
                          child: Text(
                            visual.isMonolith
                                ? artist.name.toUpperCase()
                                : artist.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: isMonoFont ? 'monospace' : null,
                              fontSize: 21,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () {
                                HapticFeedback.mediumImpact();
                                notifier.playTracks(artist.tracks);
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: accent,
                                foregroundColor: Colors.black,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(ctrlR),
                                ),
                              ),
                              icon: const Icon(Icons.play_arrow_rounded),
                              label: const Text('Play All',
                                  style:
                                      TextStyle(fontWeight: FontWeight.w900)),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () {
                                HapticFeedback.mediumImpact();
                                final shuf =
                                    List<YoinTrack>.from(artist.tracks)
                                      ..shuffle();
                                notifier.playTracks(shuf);
                              },
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: BorderSide(
                                    color:
                                        Colors.white.withValues(alpha: 0.25)),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(ctrlR),
                                ),
                              ),
                              icon: const Icon(Icons.shuffle_rounded, size: 18),
                              label: const Text('Shuffle',
                                  style:
                                      TextStyle(fontWeight: FontWeight.w800)),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (artist.albums.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          'ALBUMS (${artist.albums.length})',
                          style: TextStyle(
                            fontFamily: isMonoFont ? 'monospace' : null,
                            fontSize: 11,
                            letterSpacing: 1.3,
                            fontWeight: FontWeight.w900,
                            color: accent,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 146,
                        child: ListView.builder(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          itemCount: artist.albums.length,
                          itemBuilder: (_, i) {
                            final al = artist.albums[i];
                            return GestureDetector(
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      _AlbumDetailScreen(album: al),
                                ),
                              ),
                              child: Container(
                                width: 114,
                                margin: const EdgeInsets.only(right: 10),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _HubArtThumb(
                                      coverPath: al.coverPath,
                                      fallbackTrack: al.tracks.first,
                                      size: 104,
                                      radius: visual.isMonolith
                                          ? 0
                                          : (visual.isHifi ? 8 : 16),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      al.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      '${al.tracks.length} tracks',
                                      style: TextStyle(
                                        fontFamily:
                                            isMonoFont ? 'monospace' : null,
                                        fontSize: 10,
                                        color: Colors.white54,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        'ALL TRACKS (${artist.tracks.length})',
                        style: TextStyle(
                          fontFamily: isMonoFont ? 'monospace' : null,
                          fontSize: 11,
                          letterSpacing: 1.3,
                          fontWeight: FontWeight.w900,
                          color: accent,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (_, i) {
                  final t = artist.tracks[i];
                  final parsed = MediaNameCleaner.parse(t.title);
                  final isActive = playerState.currentTrack?.path == t.path;
                  return ListTile(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      notifier.playTracks(artist.tracks, startIndex: i);
                    },
                    leading: TrackThumbnail(
                      track: t,
                      size: 46,
                      radius: visual.isMonolith ? 0 : 8,
                      isActive: isActive,
                    ),
                    title: Text(
                      t.artistOverride != null ? t.title : parsed.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: isActive ? accent : Colors.white,
                      ),
                    ),
                    subtitle: Text(
                      t.extension,
                      style: TextStyle(
                        fontFamily: isMonoFont ? 'monospace' : null,
                        fontSize: 11,
                        color: Colors.white54,
                      ),
                    ),
                    trailing:
                        VibeTagIconButton(track: t, accent: accent, iconSize: 19),
                  );
                },
                childCount: artist.tracks.length,
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 36)),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// 2. ALBUMS HUB SCREEN
// =============================================================================
class AlbumsHubScreen extends ConsumerStatefulWidget {
  const AlbumsHubScreen({super.key});

  @override
  ConsumerState<AlbumsHubScreen> createState() => _AlbumsHubScreenState();
}

class _AlbumsHubScreenState extends ConsumerState<AlbumsHubScreen> {
  List<AlbumHub> _albums = const [];
  bool _loading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final local = ref.read(yoinPlayerProvider.notifier).localLibrary;
    final bundle = await LibraryHubEngine.buildHubs(local);
    if (mounted) {
      setState(() {
        _albums = bundle.albums;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final playerState = ref.watch(yoinPlayerProvider);
    final notifier = ref.read(yoinPlayerProvider.notifier);
    final accent = YoinTheme.skinAccent(visual, playerState.shaderColors);
    final isMonoFont = visual.isHifi || visual.isMonolith;
    final ctrlR = YoinTheme.controlRadius(visual);
    final bg = visual.isMonolith
        ? Colors.black
        : (visual.isHifi ? YoinTheme.hifiBg : YoinTheme.obsidian);

    final filtered = _query.isEmpty
        ? _albums
        : _albums
            .where((a) =>
                a.title.toLowerCase().contains(_query.toLowerCase()) ||
                a.artist.toLowerCase().contains(_query.toLowerCase()))
            .toList();

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 16, 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back_rounded,
                        color: Colors.white),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    visual.isMonolith
                        ? 'ALBUMS (${filtered.length})'
                        : 'Albums (${filtered.length})',
                    style: TextStyle(
                      fontFamily: isMonoFont ? 'monospace' : null,
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: TextField(
                onChanged: (v) => setState(() => _query = v.trim()),
                style: TextStyle(
                  fontFamily: isMonoFont ? 'monospace' : null,
                  fontSize: 13.5,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Filter albums or artists...',
                  prefixIcon: Icon(Icons.search_rounded, color: accent, size: 19),
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.07),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(ctrlR),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(
              child: _loading
                  ? Center(child: CircularProgressIndicator(color: accent))
                  : filtered.isEmpty
                      ? const Center(
                          child: Text('No albums found in local library.',
                              style: TextStyle(color: Colors.white54)),
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 2, 16, 32),
                          itemCount: filtered.length,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                            childAspectRatio: 0.76,
                          ),
                          itemBuilder: (_, i) {
                            final al = filtered[i];
                            final artR = visual.isMonolith
                                ? 0.0
                                : (visual.isHifi ? 8.0 : 18.0);
                            return GestureDetector(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                Navigator.push(
                                  context,
                                  MaterialPageRoute<void>(
                                    builder: (_) =>
                                        _AlbumDetailScreen(album: al),
                                  ),
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: YoinTheme.skinCard(visual),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Stack(
                                        children: [
                                          Positioned.fill(
                                            child: _HubArtThumb(
                                              coverPath: al.coverPath,
                                              fallbackTrack: al.tracks.first,
                                              size: 160,
                                              radius: artR,
                                            ),
                                          ),
                                          Positioned(
                                            right: 6,
                                            bottom: 6,
                                            child: GestureDetector(
                                              onTap: () {
                                                HapticFeedback.mediumImpact();
                                                notifier.playTracks(al.tracks);
                                              },
                                              child: Container(
                                                width: 34,
                                                height: 34,
                                                decoration: BoxDecoration(
                                                  color: accent,
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                          visual.isMonolith
                                                              ? 0
                                                              : 99),
                                                ),
                                                child: const Icon(
                                                  Icons.play_arrow_rounded,
                                                  color: Colors.black,
                                                  size: 21,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      visual.isMonolith
                                          ? al.title.toUpperCase()
                                          : al.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    Text(
                                      '${al.artist} • ${al.tracks.length}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily:
                                            isMonoFont ? 'monospace' : null,
                                        fontSize: 10.5,
                                        color: Colors.white54,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AlbumDetailScreen extends ConsumerWidget {
  const _AlbumDetailScreen({required this.album});
  final AlbumHub album;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final playerState = ref.watch(yoinPlayerProvider);
    final notifier = ref.read(yoinPlayerProvider.notifier);
    final accent = YoinTheme.skinAccent(visual, playerState.shaderColors);
    final isMonoFont = visual.isHifi || visual.isMonolith;
    final ctrlR = YoinTheme.controlRadius(visual);
    final bg = visual.isMonolith
        ? Colors.black
        : (visual.isHifi ? YoinTheme.hifiBg : YoinTheme.obsidian);

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 16, 14),
                child: Column(
                  children: [
                    Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.arrow_back_rounded,
                              color: Colors.white),
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(ctrlR),
                          ),
                          child: Text(
                            album.formatLabel,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                              color: accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        children: [
                          _HubArtThumb(
                            coverPath: album.coverPath,
                            fallbackTrack: album.tracks.first,
                            size: 104,
                            radius: visual.isMonolith
                                ? 0
                                : (visual.isHifi ? 8 : 18),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  visual.isMonolith
                                      ? album.title.toUpperCase()
                                      : album.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: isMonoFont ? 'monospace' : null,
                                    fontSize: 19,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  album.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: accent,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${album.tracks.length} tracks',
                                  style: TextStyle(
                                    fontFamily: isMonoFont ? 'monospace' : null,
                                    fontSize: 11,
                                    color: Colors.white54,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () {
                                HapticFeedback.mediumImpact();
                                notifier.playTracks(album.tracks);
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: accent,
                                foregroundColor: Colors.black,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(ctrlR),
                                ),
                              ),
                              icon: const Icon(Icons.play_arrow_rounded),
                              label: const Text('Play Album',
                                  style:
                                      TextStyle(fontWeight: FontWeight.w900)),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () {
                                HapticFeedback.mediumImpact();
                                final shuf =
                                    List<YoinTrack>.from(album.tracks)
                                      ..shuffle();
                                notifier.playTracks(shuf);
                              },
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: BorderSide(
                                    color:
                                        Colors.white.withValues(alpha: 0.25)),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(ctrlR),
                                ),
                              ),
                              icon: const Icon(Icons.shuffle_rounded, size: 18),
                              label: const Text('Shuffle',
                                  style:
                                      TextStyle(fontWeight: FontWeight.w800)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (_, i) {
                  final t = album.tracks[i];
                  final parsed = MediaNameCleaner.parse(t.title);
                  final isActive = playerState.currentTrack?.path == t.path;
                  final code =
                      FolderSortStore.effectiveTrackCode(t, album.savedOrder);
                  final numStr = code != null
                      ? SavedAlbumOrder.formatTrackCode(code)
                      : (i + 1).toString().padLeft(2, '0');
                  return ListTile(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      notifier.playTracks(album.tracks, startIndex: i);
                    },
                    leading: SizedBox(
                      width: 30,
                      child: Center(
                        child: Text(
                          numStr,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            color: isActive ? accent : Colors.white54,
                          ),
                        ),
                      ),
                    ),
                    title: Text(
                      t.artistOverride != null ? t.title : parsed.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: isActive ? accent : Colors.white,
                      ),
                    ),
                    subtitle: Text(
                      '${album.artist} • ${t.extension}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: isMonoFont ? 'monospace' : null,
                        fontSize: 11,
                        color: Colors.white54,
                      ),
                    ),
                    trailing:
                        VibeTagIconButton(track: t, accent: accent, iconSize: 19),
                  );
                },
                childCount: album.tracks.length,
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 36)),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// 3. TIMESTAMPED PLAY HISTORY SCREEN
// =============================================================================
class PlayHistoryScreen extends ConsumerStatefulWidget {
  const PlayHistoryScreen({super.key});

  @override
  ConsumerState<PlayHistoryScreen> createState() => _PlayHistoryScreenState();
}

class _PlayHistoryScreenState extends ConsumerState<PlayHistoryScreen> {
  List<PlayHistoryEntry> _entries = const [];
  bool _loading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await PlayHistoryStore.loadAll();
    if (mounted) {
      setState(() {
        _entries = list;
        _loading = false;
      });
    }
  }

  String _dayBucket(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(dt.year, dt.month, dt.day);
    final diff = today.difference(target).inDays;
    if (diff == 0) return 'TODAY';
    if (diff == 1) return 'YESTERDAY';
    const months = [
      'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN',
      'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC',
    ];
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
  }

  String _fmtTime(DateTime dt) {
    final h12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final min = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    return '$h12:$min $ampm';
  }

  @override
  Widget build(BuildContext context) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final playerState = ref.watch(yoinPlayerProvider);
    final notifier = ref.read(yoinPlayerProvider.notifier);
    final accent = YoinTheme.skinAccent(visual, playerState.shaderColors);
    final isMonoFont = visual.isHifi || visual.isMonolith;
    final ctrlR = YoinTheme.controlRadius(visual);
    final bg = visual.isMonolith
        ? Colors.black
        : (visual.isHifi ? YoinTheme.hifiBg : YoinTheme.obsidian);

    final filtered = _query.isEmpty
        ? _entries
        : _entries
            .where((e) =>
                e.track.title.toLowerCase().contains(_query.toLowerCase()) ||
                (e.track.artistOverride ?? '')
                    .toLowerCase()
                    .contains(_query.toLowerCase()))
            .toList();

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back_rounded,
                        color: Colors.white),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    visual.isMonolith ? 'PLAY HISTORY' : 'Play History',
                    style: TextStyle(
                      fontFamily: isMonoFont ? 'monospace' : null,
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const Spacer(),
                  if (_entries.isNotEmpty)
                    TextButton(
                      onPressed: () async {
                        HapticFeedback.mediumImpact();
                        await PlayHistoryStore.clearAll();
                        await _load();
                      },
                      child: Text(
                        'Clear',
                        style: TextStyle(
                          fontFamily: isMonoFont ? 'monospace' : null,
                          fontWeight: FontWeight.w800,
                          color: accent,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: TextField(
                onChanged: (v) => setState(() => _query = v.trim()),
                style: TextStyle(
                  fontFamily: isMonoFont ? 'monospace' : null,
                  fontSize: 13.5,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Search listening log...',
                  prefixIcon: Icon(Icons.history_rounded, color: accent, size: 19),
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.07),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(ctrlR),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(
              child: _loading
                  ? Center(child: CircularProgressIndicator(color: accent))
                  : filtered.isEmpty
                      ? const Center(
                          child: Text(
                            'No listening history logged yet.\nPlay any track for 5+ seconds.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white54),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 30),
                          itemCount: filtered.length,
                          itemBuilder: (_, i) {
                            final item = filtered[i];
                            final bucket = _dayBucket(item.playedAt);
                            final showHeader = i == 0 ||
                                _dayBucket(filtered[i - 1].playedAt) != bucket;
                            final parsed =
                                MediaNameCleaner.parse(item.track.title);
                            final isActive = playerState.currentTrack?.path ==
                                item.track.path;

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (showHeader)
                                  Padding(
                                    padding:
                                        const EdgeInsets.fromLTRB(4, 14, 4, 6),
                                    child: Text(
                                      bucket,
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 10.5,
                                        letterSpacing: 1.4,
                                        fontWeight: FontWeight.w900,
                                        color: accent,
                                      ),
                                    ),
                                  ),
                                Dismissible(
                                  key: ValueKey(
                                      'hist_${item.playedAtMs}_${item.track.path}'),
                                  direction: DismissDirection.endToStart,
                                  background: Container(
                                    alignment: Alignment.centerRight,
                                    padding: const EdgeInsets.only(right: 18),
                                    color: Colors.redAccent
                                        .withValues(alpha: 0.25),
                                    child: const Icon(
                                        Icons.delete_outline_rounded,
                                        color: Colors.redAccent),
                                  ),
                                  onDismissed: (_) async {
                                    await PlayHistoryStore.removeEntry(
                                        item.playedAtMs);
                                    setState(() {
                                      _entries.removeWhere(
                                          (e) => e.playedAtMs == item.playedAtMs);
                                    });
                                  },
                                  child: ListTile(
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 4),
                                    onTap: () {
                                      HapticFeedback.lightImpact();
                                      notifier.playTracks(
                                        filtered.map((e) => e.track).toList(),
                                        startIndex: i,
                                      );
                                    },
                                    leading: TrackThumbnail(
                                      track: item.track,
                                      size: 46,
                                      radius: visual.isMonolith ? 0 : 8,
                                      isActive: isActive,
                                    ),
                                    title: Text(
                                      item.track.artistOverride != null
                                          ? item.track.title
                                          : parsed.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color:
                                            isActive ? accent : Colors.white,
                                      ),
                                    ),
                                    subtitle: Text(
                                      item.track.artistOverride ??
                                          parsed.artist ??
                                          item.track.extension,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily:
                                            isMonoFont ? 'monospace' : null,
                                        fontSize: 11,
                                        color: Colors.white54,
                                      ),
                                    ),
                                    trailing: Text(
                                      _fmtTime(item.playedAt),
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white
                                            .withValues(alpha: 0.52),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HubArtThumb extends StatelessWidget {
  const _HubArtThumb({
    required this.coverPath,
    required this.fallbackTrack,
    required this.size,
    required this.radius,
  });

  final String? coverPath;
  final YoinTrack fallbackTrack;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    if (coverPath != null && File(coverPath!).existsSync()) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.file(
          File(coverPath!),
          width: size,
          height: size,
          fit: BoxFit.cover,
          cacheWidth: (size * 2).round(),
        ),
      );
    }
    return TrackThumbnail(
      track: fallbackTrack,
      size: size,
      radius: radius,
    );
  }
}