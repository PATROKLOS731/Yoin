import 'dart:io';
import 'package:path/path.dart' as p;
import '../core/theme/yoin_theme.dart';
import 'folder_scanner.dart';
import 'folder_sort_store.dart';
import 'media_name_cleaner.dart';
import 'yoin_db.dart';

typedef TrackBucket = List<YoinTrack>;
typedef AlbumHubList = List<AlbumHub>;
typedef ArtistHubList = List<ArtistHub>;

class AlbumHub {
  const AlbumHub({
    required this.title,
    required this.artist,
    required this.folderPath,
    required this.tracks,
    this.coverPath,
    this.formatLabel = '',
    this.savedOrder,
  });

  final String title;
  final String artist;
  final String folderPath;
  final TrackBucket tracks;
  final String? coverPath;
  final String formatLabel;
  final SavedAlbumOrder? savedOrder;
}

class ArtistHub {
  const ArtistHub({
    required this.name,
    required this.tracks,
    required this.albums,
    this.coverPath,
  });

  final String name;
  final TrackBucket tracks;
  final AlbumHubList albums;
  final String? coverPath;
}

class LibraryHubBundle {
  const LibraryHubBundle({
    required this.artists,
    required this.albums,
  });

  final ArtistHubList artists;
  final AlbumHubList albums;
}

class LibraryHubEngine {
  static final _primarySplitRe = RegExp(
    r'\s*(?:,|&|\bfeat\.?|\bft\.?|\bx\b)\s*',
    caseSensitive: false,
  );

  static String _extractPrimaryArtist(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 'Unknown Artist';
    final parts = trimmed.split(_primarySplitRe);
    final first = parts.first.trim();
    return first.length >= 2 ? first : trimmed;
  }

  static String _resolveArtist(
    YoinTrack t,
    OverrideMap overrides,
    OrderMap orders,
  ) {
    final ov = overrides[t.path]?.customArtist?.trim();
    if (ov != null && ov.isNotEmpty) return _extractPrimaryArtist(ov);
    final explicit = t.artistOverride?.trim();
    if (explicit != null && explicit.isNotEmpty) {
      return _extractPrimaryArtist(explicit);
    }
    final parsed = MediaNameCleaner.parse(t.title).artist?.trim();
    if (parsed != null && parsed.isNotEmpty) {
      return _extractPrimaryArtist(parsed);
    }
    final synced = orders[t.folderPath]?.artistName.trim();
    if (synced != null && synced.isNotEmpty) {
      return _extractPrimaryArtist(synced);
    }
    return 'Unknown Artist';
  }

  static String? _findFolderCover(String folderPath, SavedAlbumOrder? order) {
    final cp = order?.coverPath;
    if (cp != null && File(cp).existsSync()) return cp;
    try {
      final dir = Directory(folderPath);
      if (!dir.existsSync()) return null;
      for (final name in const [
        'cover.jpg',
        'cover.png',
        'folder.jpg',
        'folder.png',
        'album.jpg',
      ]) {
        final f = File(p.join(folderPath, name));
        if (f.existsSync()) return f.path;
      }
    } catch (_) {}
    return null;
  }

  static Future<LibraryHubBundle> buildHubs(List<YoinTrack> localLibrary) async {
    final audio = localLibrary.where((t) => !t.isVideo).toList();
    if (audio.isEmpty) {
      return const LibraryHubBundle(artists: [], albums: []);
    }

    final overrides = await YoinDb.getAllOverrides();
    final orders = await FolderSortStore.getAllSavedOrders();

    // 1. Group into Albums by folderPath (respecting synced official order & cover)
    final byFolder = <String, TrackBucket>{};
    for (final t in audio) {
      byFolder.putIfAbsent(t.folderPath, () => []).add(t);
    }

    final albums = <AlbumHub>[];
    for (final entry in byFolder.entries) {
      final folderPath = entry.key;
      final order = orders[folderPath];
      final sortedTracks = FolderSortStore.sortTracks(
        tracks: entry.value,
        mode: TrackSortMode.albumOrder,
        overrides: overrides,
        savedAlbumOrder: order,
      );

      final title = (order != null && order.albumTitle.trim().isNotEmpty)
          ? order.albumTitle.trim()
          : YoinTheme.cleanFolderLabel(p.basename(folderPath));

      // Dominant artist for this album
      String artist = order?.artistName.trim() ?? '';
      if (artist.isEmpty) {
        final votes = <String, int>{};
        for (final t in sortedTracks) {
          final a = _resolveArtist(t, overrides, orders);
          if (a != 'Unknown Artist') {
            votes[a] = (votes[a] ?? 0) + 1;
          }
        }
        if (votes.isNotEmpty) {
          final top = votes.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));
          artist = top.first.key;
        } else {
          artist = 'Various / Local Folder';
        }
      }

      final hasFlac = sortedTracks.any(
        (t) => t.extension.toUpperCase() == 'FLAC' ||
            t.extension.toUpperCase() == 'WAV',
      );
      final fmt = hasFlac
          ? 'LOSSLESS'
          : sortedTracks.first.extension.toUpperCase();

      albums.add(AlbumHub(
        title: title,
        artist: artist,
        folderPath: folderPath,
        tracks: sortedTracks,
        coverPath: _findFolderCover(folderPath, order),
        formatLabel: fmt,
        savedOrder: order,
      ));
    }

    albums.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));

    // 2. Group into Artists (case-insensitive merge, preserving cleanest display casing)
    final artistTracks = <String, TrackBucket>{};
    final artistDisplay = <String, String>{};
    final artistCovers = <String, String>{};

    for (final t in audio) {
      final name = _resolveArtist(t, overrides, orders);
      final key = name.toLowerCase();
      artistTracks.putIfAbsent(key, () => []).add(t);
      if (!artistDisplay.containsKey(key) ||
          (artistDisplay[key] == artistDisplay[key]!.toLowerCase() &&
              name != name.toLowerCase())) {
        artistDisplay[key] = name;
      }
      if (!artistCovers.containsKey(key)) {
        final cp = orders[t.folderPath]?.coverPath;
        if (cp != null && File(cp).existsSync()) {
          artistCovers[key] = cp;
        }
      }
    }

    final artists = <ArtistHub>[];
    for (final entry in artistTracks.entries) {
      final key = entry.key;
      final display = artistDisplay[key] ?? 'Unknown Artist';
      final tracks = entry.value
        ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      final folderSet = tracks.map((t) => t.folderPath).toSet();
      final relatedAlbums =
          albums.where((al) => folderSet.contains(al.folderPath)).toList();

      artists.add(ArtistHub(
        name: display,
        tracks: tracks,
        albums: relatedAlbums,
        coverPath: artistCovers[key],
      ));
    }

    // Sort by track count descending, keeping "Unknown Artist" at the bottom
    artists.sort((a, b) {
      if (a.name == 'Unknown Artist' && b.name != 'Unknown Artist') return 1;
      if (b.name == 'Unknown Artist' && a.name != 'Unknown Artist') return -1;
      final cmp = b.tracks.length.compareTo(a.tracks.length);
      return cmp != 0
          ? cmp
          : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    return LibraryHubBundle(artists: artists, albums: albums);
  }
}