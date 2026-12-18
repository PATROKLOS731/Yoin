import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'folder_scanner.dart';

typedef FolderEntry = MapEntry<String, int>;
typedef OverrideMap = Map<String, TrackOverride>;

class TrackMetadata {
  const TrackMetadata({
    required this.path,
    this.releaseDate,
    this.releaseYear,
    this.album,
    this.genre,
    this.trackNumber,
    this.officialTitle,
    this.officialArtist,
    this.source,
    this.updatedAt = 0,
  });

  final String path;
  final String? releaseDate;
  final int? releaseYear;
  final String? album;
  final String? genre;
  final int? trackNumber;
  final String? officialTitle;
  final String? officialArtist;
  final String? source;
  final int updatedAt;

  bool get hasDetails =>
      (releaseDate != null && releaseDate!.isNotEmpty) ||
      (album != null && album!.isNotEmpty) ||
      (genre != null && genre!.isNotEmpty);

  Map<String, Object?> toRow() => {
        'path': path,
        'release_date': releaseDate,
        'release_year': releaseYear,
        'album': album,
        'genre': genre,
        'track_number': trackNumber,
        'official_title': officialTitle,
        'official_artist': officialArtist,
        'source': source,
        'updated_at': updatedAt,
      };

  static TrackMetadata fromRow(Map<String, Object?> r) => TrackMetadata(
        path: r['path'] as String,
        releaseDate: r['release_date'] as String?,
        releaseYear: (r['release_year'] as num?)?.toInt(),
        album: r['album'] as String?,
        genre: r['genre'] as String?,
        trackNumber: (r['track_number'] as num?)?.toInt(),
        officialTitle: r['official_title'] as String?,
        officialArtist: r['official_artist'] as String?,
        source: r['source'] as String?,
        updatedAt: (r['updated_at'] as num?)?.toInt() ?? 0,
      );
}

class TrackOverride {
  const TrackOverride({
    required this.path,
    this.customTitle,
    this.customArtist,
  });

  final String path;
  final String? customTitle;
  final String? customArtist;
}

class YoinPlaylist {
  const YoinPlaylist({
    required this.id,
    required this.name,
    required this.tracks,
  });

  final String id;
  final String name;
  final List<YoinTrack> tracks;
}

class TrackStat {
  const TrackStat({
    required this.path,
    required this.title,
    required this.folderName,
    required this.playCount,
    required this.listenSeconds,
  });

  final String path;
  final String title;
  final String folderName;
  final int playCount;
  final int listenSeconds;
}

class WrappedSnapshot {
  const WrappedSnapshot({
    this.totalListenSeconds = 0,
    this.totalPlays = 0,
    this.topTracks = const [],
    this.topFolders = const [],
  });

  final int totalListenSeconds;
  final int totalPlays;
  final List<TrackStat> topTracks;
  final List<FolderEntry> topFolders;

  String get auraTitle {
    if (totalListenSeconds < 600) return 'Fresh Listener';
    if (totalListenSeconds < 3600) return 'Late-Night Wanderer';
    if (totalListenSeconds < 18000) return 'Deep Groove Collector';
    return 'Yoin Resonance Master';
  }
}

class YoinDb {
  static Database? _db;
  static OverrideMap? _overrideCache;
  static final ValueNotifier<int> overridesVersion = ValueNotifier<int>(0);
  static final ValueNotifier<int> libraryVersion = ValueNotifier<int>(0);
  static final ValueNotifier<int> metadataVersion = ValueNotifier<int>(0);
  static Map<String, TrackMetadata>? _metadataCache;

  static Future<Database?> _open() async {
    if (!(Platform.isAndroid || Platform.isIOS)) return null;
    if (_db != null) return _db;
    final dbDir = await getDatabasesPath();
    final dbPath = p.join(dbDir, 'yoin_library_v1.db');
    _db = await openDatabase(
      dbPath,
      version: 3,
      onCreate: (db, _) async {
        await db.execute(
          'CREATE TABLE kv_store (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE favorites (path TEXT PRIMARY KEY, track_json TEXT NOT NULL, added_at INTEGER NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE playlists (id TEXT PRIMARY KEY, name TEXT NOT NULL, tracks_json TEXT NOT NULL, created_at INTEGER NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE stats (path TEXT PRIMARY KEY, title TEXT NOT NULL, folder_name TEXT NOT NULL, play_count INTEGER NOT NULL, listen_seconds INTEGER NOT NULL, last_played INTEGER NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE track_overrides (path TEXT PRIMARY KEY, custom_title TEXT, custom_artist TEXT)',
        );
        await db.execute(
          'CREATE TABLE track_metadata (path TEXT PRIMARY KEY, release_date TEXT, release_year INTEGER, album TEXT, genre TEXT, track_number INTEGER, official_title TEXT, official_artist TEXT, source TEXT, updated_at INTEGER NOT NULL)',
        );
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            'CREATE TABLE IF NOT EXISTS track_overrides (path TEXT PRIMARY KEY, custom_title TEXT, custom_artist TEXT)',
          );
        }
        if (oldVersion < 3) {
          await db.execute(
            'CREATE TABLE IF NOT EXISTS track_metadata (path TEXT PRIMARY KEY, release_date TEXT, release_year INTEGER, album TEXT, genre TEXT, track_number INTEGER, official_title TEXT, official_artist TEXT, source TEXT, updated_at INTEGER NOT NULL)',
          );
        }
      },
    );
    return _db;
  }

  static Future<File> _fallbackFile(String name) async {
    final dir = await getApplicationSupportDirectory();
    return File(p.join(dir.path, '$name.json'));
  }

  static Future<OverrideMap> getAllOverrides() async {
    if (_overrideCache != null) return _overrideCache!;
    final map = <String, TrackOverride>{};
    try {
      final db = await _open();
      if (db != null) {
        final rows = await db.query('track_overrides');
        for (final r in rows) {
          final path = r['path'] as String;
          map[path] = TrackOverride(
            path: path,
            customTitle: r['custom_title'] as String?,
            customArtist: r['custom_artist'] as String?,
          );
        }
      }
    } catch (_) {}
    _overrideCache = map;
    return map;
  }

  static Future<TrackOverride?> getOverride(String path) async {
    final all = await getAllOverrides();
    return all[path];
  }

  static Future<void> saveOverride(TrackOverride ov) async {
    final all = await getAllOverrides();
    all[ov.path] = ov;
    final db = await _open();
    if (db != null) {
      await db.insert(
        'track_overrides',
        {
          'path': ov.path,
          'custom_title': ov.customTitle,
          'custom_artist': ov.customArtist,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    overridesVersion.value++;
  }

  static Future<YoinFolder?> loadCachedLibrary() async {
    try {
      final db = await _open();
      String? raw;
      if (db != null) {
        final rows = await db.query(
          'kv_store',
          where: 'key = ?',
          whereArgs: ['folder_tree'],
          limit: 1,
        );
        if (rows.isNotEmpty) raw = rows.first['value'] as String?;
      } else {
        final f = await _fallbackFile('folder_tree');
        if (f.existsSync()) raw = await f.readAsString();
      }
      if (raw == null || raw.isEmpty) return null;
      return YoinFolder.fromJson(jsonDecode(raw) as JsonMap);
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveCachedLibrary(YoinFolder root) async {
    try {
      final encoded = jsonEncode(root.toJson());
      final db = await _open();
      if (db != null) {
        await db.insert(
          'kv_store',
          {'key': 'folder_tree', 'value': encoded},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      } else {
        final f = await _fallbackFile('folder_tree');
        await f.writeAsString(encoded);
      }
    } catch (_) {}
  }

  static Future<List<YoinTrack>> getFavorites() async {
    try {
      final db = await _open();
      if (db == null) return const [];
      final rows = await db.query('favorites', orderBy: 'added_at DESC');
      return rows
          .map((r) =>
              YoinTrack.fromJson(jsonDecode(r['track_json'] as String) as JsonMap))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<bool> isFavorite(String path) async {
    final db = await _open();
    if (db == null) return false;
    final rows = await db.query(
      'favorites',
      columns: ['path'],
      where: 'path = ?',
      whereArgs: [path],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  static Future<bool> toggleFavorite(YoinTrack track) async {
    final db = await _open();
    if (db == null) return false;
    final exists = await isFavorite(track.path);
    if (exists) {
      await db.delete('favorites', where: 'path = ?', whereArgs: [track.path]);
      libraryVersion.value++;
      return false;
    }
    await db.insert(
      'favorites',
      {
        'path': track.path,
        'track_json': jsonEncode(track.toJson()),
        'added_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    libraryVersion.value++;
    return true;
  }

  static Future<List<YoinPlaylist>> getPlaylists() async {
    try {
      final db = await _open();
      if (db == null) return const [];
      final rows = await db.query('playlists', orderBy: 'created_at DESC');
      return rows.map((r) {
        final list = (jsonDecode(r['tracks_json'] as String) as List)
            .whereType<JsonMap>()
            .map(YoinTrack.fromJson)
            .toList();
        return YoinPlaylist(
          id: r['id'] as String,
          name: r['name'] as String,
          tracks: list,
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<YoinPlaylist> savePlaylist(
    String name,
    List<YoinTrack> tracks, {
    String? existingId,
  }) async {
    final id = existingId ?? 'pl_${DateTime.now().millisecondsSinceEpoch}';
    final db = await _open();
    if (db != null) {
      await db.insert(
        'playlists',
        {
          'id': id,
          'name': name,
          'tracks_json': jsonEncode(tracks.map((t) => t.toJson()).toList()),
          'created_at': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    libraryVersion.value++;
    }
    return YoinPlaylist(id: id, name: name, tracks: tracks);
  }

  static Future<void> addTrackToPlaylist(
    String playlistId,
    YoinTrack track,
  ) async {
    final all = await getPlaylists();
    final idx = all.indexWhere((pl) => pl.id == playlistId);
    if (idx == -1) return;
    final target = all[idx];
    if (target.tracks.any((t) => t.path == track.path)) return;
    await savePlaylist(
      target.name,
      [...target.tracks, track],
      existingId: target.id,
    );
  }

  static Future<void> deletePlaylist(String playlistId) async {
    final db = await _open();
    if (db != null) {
      await db.delete('playlists', where: 'id = ?', whereArgs: [playlistId]);
    libraryVersion.value++;
    }
  }

  static Future<void> recordListen({
    required YoinTrack track,
    required int addSeconds,
    bool incrementPlay = false,
  }) async {
    if (addSeconds <= 0 && !incrementPlay) return;
    try {
      final db = await _open();
      if (db == null) return;
      final folderName = track.isStream
          ? 'Online Stream'
          : p.basename(track.folderPath);
      final existing = await db.query(
        'stats',
        where: 'path = ?',
        whereArgs: [track.path],
        limit: 1,
      );
      if (existing.isEmpty) {
        await db.insert('stats', {
          'path': track.path,
          'title': track.title,
          'folder_name': folderName,
          'play_count': incrementPlay ? 1 : 0,
          'listen_seconds': addSeconds,
          'last_played': DateTime.now().millisecondsSinceEpoch,
        });
      } else {
        final prevPlays = (existing.first['play_count'] as int?) ?? 0;
        final prevSecs = (existing.first['listen_seconds'] as int?) ?? 0;
        await db.update(
          'stats',
          {
            'play_count': prevPlays + (incrementPlay ? 1 : 0),
            'listen_seconds': prevSecs + addSeconds,
            'last_played': DateTime.now().millisecondsSinceEpoch,
          },
          where: 'path = ?',
          whereArgs: [track.path],
        );
      }
    } catch (_) {}
  }

  static Future<WrappedSnapshot> getWrappedStats() async {
    try {
      final db = await _open();
      if (db == null) return const WrappedSnapshot();
      final rows = await db.query('stats', orderBy: 'listen_seconds DESC');
      var totalSec = 0;
      var totalPlays = 0;
      final folderTotals = <String, int>{};
      final tracks = <TrackStat>[];

      for (final r in rows) {
        final sec = (r['listen_seconds'] as int?) ?? 0;
        final plays = (r['play_count'] as int?) ?? 0;
        final folder = (r['folder_name'] as String?) ?? 'Unknown';
        totalSec += sec;
        totalPlays += plays;
        folderTotals[folder] = (folderTotals[folder] ?? 0) + sec;
        tracks.add(TrackStat(
          path: r['path'] as String,
          title: r['title'] as String,
          folderName: folder,
          playCount: plays,
          listenSeconds: sec,
        ));
      }

      final topFolders = folderTotals.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));

      return WrappedSnapshot(
        totalListenSeconds: totalSec,
        totalPlays: totalPlays,
        topTracks: tracks.take(10).toList(),
        topFolders: topFolders.take(6).toList(),
      );
    } catch (_) {
      return const WrappedSnapshot();
    }
  }

  static Future<List<String>> getRecentTrackPaths({int limit = 12}) async {
    try {
      final db = await _open();
      if (db == null) return const [];
      final rows = await db.query(
        'stats',
        columns: ['path'],
        orderBy: 'last_played DESC',
        limit: limit,
      );
      return rows.map((r) => r['path'] as String).toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<Map<String, TrackMetadata>> getAllTrackMetadata() async {
    if (_metadataCache != null) return _metadataCache!;
    final map = <String, TrackMetadata>{};
    try {
      final db = await _open();
      if (db != null) {
        final rows = await db.query('track_metadata');
        for (final r in rows) {
          final m = TrackMetadata.fromRow(r);
          map[m.path] = m;
        }
      }
    } catch (_) {}
    _metadataCache = map;
    return map;
  }

  static Future<TrackMetadata?> getTrackMetadata(String path) async {
    final all = await getAllTrackMetadata();
    return all[path];
  }

  static Future<void> saveTrackMetadata(TrackMetadata meta) async {
    final all = await getAllTrackMetadata();
    all[meta.path] = meta;
    try {
      final db = await _open();
      if (db != null) {
        await db.insert(
          'track_metadata',
          meta.toRow(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    } catch (_) {}
    metadataVersion.value++;
  }
}