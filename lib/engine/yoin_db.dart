import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'acoustic_analyzer.dart';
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

  Map<String, dynamic> toJson() => {
        'path': path,
        'custom_title': customTitle,
        'custom_artist': customArtist,
      };

  static TrackOverride fromJson(Map<String, dynamic> m) => TrackOverride(
        path: (m['path'] as String?) ?? '',
        customTitle: m['custom_title'] as String?,
        customArtist: m['custom_artist'] as String?,
      );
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
    this.lastPlayed = 0,
  });

  final String path;
  final String title;
  final String folderName;
  final int playCount;
  final int listenSeconds;
  final int lastPlayed;

  Map<String, dynamic> toJson() => {
        'path': path,
        'title': title,
        'folder_name': folderName,
        'play_count': playCount,
        'listen_seconds': listenSeconds,
        'last_played': lastPlayed,
      };

  static TrackStat fromJson(Map<String, dynamic> r) => TrackStat(
        path: (r['path'] as String?) ?? '',
        title: (r['title'] as String?) ?? '',
        folderName: (r['folder_name'] as String?) ?? 'Unknown',
        playCount: (r['play_count'] as num?)?.toInt() ?? 0,
        listenSeconds: (r['listen_seconds'] as num?)?.toInt() ?? 0,
        lastPlayed: (r['last_played'] as num?)?.toInt() ?? 0,
      );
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

/// Real SQLite + FTS5 database running natively across BOTH Windows (sqflite_common_ffi)
/// and Android/iOS (sqflite) — scales cleanly to 200k+ tracks with WAL concurrency.
class YoinDb {
  static Database? _db;
  static bool _ffiInitDone = false;
  static bool _ftsAvailable = true;
  static OverrideMap? _overrideCache;
  static final ValueNotifier<int> overridesVersion = ValueNotifier<int>(0);
  static final ValueNotifier<int> libraryVersion = ValueNotifier<int>(0);
  static final ValueNotifier<int> metadataVersion = ValueNotifier<int>(0);
  static Map<String, TrackMetadata>? _metadataCache;

  static Future<Database?> _open() async {
    if (_db != null) return _db;
    try {
      String dbPath;
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        if (!_ffiInitDone) {
          sqfliteFfiInit();
          databaseFactory = databaseFactoryFfi;
          _ffiInitDone = true;
        }
        final dir = await getApplicationSupportDirectory();
        dbPath = p.join(dir.path, 'yoin_library_v1.db');
      } else {
        final dbDir = await getDatabasesPath();
        dbPath = p.join(dbDir, 'yoin_library_v1.db');
      }

      _db = await openDatabase(
        dbPath,
        version: 5,
        onConfigure: (db) async {
          try {
            await db.rawQuery('PRAGMA journal_mode=WAL');
            await db.rawQuery('PRAGMA synchronous=NORMAL');
          } catch (_) {}
        },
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
          await _ensureFtsTable(db);
          await _ensureAcousticsTable(db);
          await _migrateLegacyDesktopJson(db);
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
          if (oldVersion < 4) {
            await _ensureFtsTable(db);
          await _ensureAcousticsTable(db);
          }
        },
      );
      return _db;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _migrateLegacyDesktopJson(Database db) async {
    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) return;
    try {
      final dir = await getApplicationSupportDirectory();
      final treeFile = File(p.join(dir.path, 'folder_tree.json'));
      if (treeFile.existsSync()) {
        final raw = await treeFile.readAsString();
        if (raw.isNotEmpty) {
          await db.insert(
            'kv_store',
            {'key': 'folder_tree', 'value': raw},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }
      final favFile = File(p.join(dir.path, 'yoin_db_favorites.json'));
      if (favFile.existsSync()) {
        final map = jsonDecode(await favFile.readAsString()) as Map;
        for (final e in map.entries) {
          if (e.value is Map && e.value['track'] is Map) {
            await db.insert(
              'favorites',
              {
                'path': e.key.toString(),
                'track_json': jsonEncode(e.value['track']),
                'added_at': (e.value['added_at'] as num?)?.toInt() ?? 0,
              },
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
        }
      }
      final statsFile = File(p.join(dir.path, 'yoin_db_stats.json'));
      if (statsFile.existsSync()) {
        final map = jsonDecode(await statsFile.readAsString()) as Map;
        for (final e in map.values) {
          if (e is Map) {
            final st = TrackStat.fromJson(Map<String, dynamic>.from(e));
            if (st.path.isNotEmpty) {
              await db.insert(
                'stats',
                st.toJson(),
                conflictAlgorithm: ConflictAlgorithm.replace,
              );
            }
          }
        }
      }
    } catch (_) {}
  }

  static Future<void> _ensureFtsTable(Database db) async {
    try {
      await db.execute(
        'CREATE VIRTUAL TABLE IF NOT EXISTS tracks_fts USING fts5(path UNINDEXED, title, artist, album, folder, ext)',
      );
      _ftsAvailable = true;
    } catch (_) {
      _ftsAvailable = false;
    }
  }

  static Future<void> indexTracksFts(List<YoinTrack> tracks) async {
    final db = await _open();
    if (db == null || !_ftsAvailable) return;
    try {
      final overrides = await getAllOverrides();
      final metaMap = await getAllTrackMetadata();
      await db.transaction((txn) async {
        await txn.delete('tracks_fts');
        final batch = txn.batch();
        for (final t in tracks) {
          final ov = overrides[t.path];
          final m = metaMap[t.path];
          batch.insert('tracks_fts', {
            'path': t.path,
            'title': ov?.customTitle ?? m?.officialTitle ?? t.title,
            'artist':
                ov?.customArtist ?? m?.officialArtist ?? t.artistOverride ?? '',
            'album': m?.album ?? t.albumOverride ?? '',
            'folder': p.basename(t.folderPath),
            'ext': t.extension,
          });
        }
        await batch.commit(noResult: true);
      });
    } catch (_) {}
  }

  static Future<List<String>> searchTracksFts(
    String query, {
    int limit = 120,
  }) async {
    final db = await _open();
    if (db == null || !_ftsAvailable) return const [];
    final tokens = query
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'["*:\-\(\)]'), ' ')
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return const [];
    final matchExpr = tokens.map((t) => '$t*').join(' ');
    try {
      final rows = await db.rawQuery(
        'SELECT path FROM tracks_fts WHERE tracks_fts MATCH ? LIMIT ?',
        [matchExpr, limit],
      );
      return rows.map((r) => r['path'] as String).toList();
    } catch (_) {
      return const [];
    }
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

  static Future<void> saveOverridesBatch(List<TrackOverride> items) async {
    if (items.isEmpty) return;
    final all = await getAllOverrides();
    for (final ov in items) {
      all[ov.path] = ov;
    }
    final db = await _open();
    if (db != null) {
      await db.transaction((txn) async {
        final batch = txn.batch();
        for (final ov in items) {
          batch.insert(
            'track_overrides',
            {
              'path': ov.path,
              'custom_title': ov.customTitle,
              'custom_artist': ov.customArtist,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      });
    }
    overridesVersion.value++;
  }

  static Future<YoinFolder?> loadCachedLibrary() async {
    try {
      final db = await _open();
      if (db == null) return null;
      final rows = await db.query(
        'kv_store',
        where: 'key = ?',
        whereArgs: ['folder_tree'],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final raw = rows.first['value'] as String?;
      if (raw == null || raw.isEmpty) return null;
      return YoinFolder.fromJson(jsonDecode(raw) as JsonMap);
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveCachedLibrary(YoinFolder root) async {
    try {
      final db = await _open();
      if (db == null) return;
      await db.insert(
        'kv_store',
        {'key': 'folder_tree', 'value': jsonEncode(root.toJson())},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {}
  }

  static Future<List<YoinTrack>> getFavorites() async {
    try {
      final db = await _open();
      if (db == null) return const [];
      final rows = await db.query('favorites', orderBy: 'added_at DESC');
      return rows
          .map((r) => YoinTrack.fromJson(
              jsonDecode(r['track_json'] as String) as JsonMap))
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
      await db
          .delete('favorites', where: 'path = ?', whereArgs: [track.path]);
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
      final nowMs = DateTime.now().millisecondsSinceEpoch;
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
          'last_played': nowMs,
        });
      } else {
        final prevPlays = (existing.first['play_count'] as int?) ?? 0;
        final prevSecs = (existing.first['listen_seconds'] as int?) ?? 0;
        await db.update(
          'stats',
          {
            'play_count': prevPlays + (incrementPlay ? 1 : 0),
            'listen_seconds': prevSecs + addSeconds,
            'last_played': nowMs,
          },
          where: 'path = ?',
          whereArgs: [track.path],
        );
      }
    } catch (_) {}
  }

  static Future<Map<String, TrackStat>> getAllTrackStatsMap() async {
    final map = <String, TrackStat>{};
    try {
      final db = await _open();
      if (db == null) return map;
      final rows = await db.query('stats');
      for (final r in rows) {
        final st = TrackStat(
          path: r['path'] as String,
          title: r['title'] as String,
          folderName: (r['folder_name'] as String?) ?? 'Unknown',
          playCount: (r['play_count'] as int?) ?? 0,
          listenSeconds: (r['listen_seconds'] as int?) ?? 0,
          lastPlayed: (r['last_played'] as int?) ?? 0,
        );
        map[st.path] = st;
      }
    } catch (_) {}
    return map;
  }

  static Future<WrappedSnapshot> getWrappedStats() async {
    try {
      final all = (await getAllTrackStatsMap()).values.toList()
        ..sort((a, b) => b.listenSeconds.compareTo(a.listenSeconds));
      var totalSec = 0;
      var totalPlays = 0;
      final folderTotals = <String, int>{};

      for (final st in all) {
        totalSec += st.listenSeconds;
        totalPlays += st.playCount;
        folderTotals[st.folderName] =
            (folderTotals[st.folderName] ?? 0) + st.listenSeconds;
      }

      final topFolders = folderTotals.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));

      return WrappedSnapshot(
        totalListenSeconds: totalSec,
        totalPlays: totalPlays,
        topTracks: all.take(10).toList(),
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

  static Future<void> saveTrackMetadataBatch(List<TrackMetadata> items) async {
    if (items.isEmpty) return;
    final all = await getAllTrackMetadata();
    for (final meta in items) {
      all[meta.path] = meta;
    }
    try {
      final db = await _open();
      if (db != null) {
        await db.transaction((txn) async {
          final batch = txn.batch();
          for (final meta in items) {
            batch.insert(
              'track_metadata',
              meta.toRow(),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
          await batch.commit(noResult: true);
        });
      }
    } catch (_) {}
    metadataVersion.value++;
  }
  static Map<String, TrackAcoustics>? _acousticsCache;

  static Future<void> _ensureAcousticsTable(Database db) async {
    try {
      await db.execute(
        'CREATE TABLE IF NOT EXISTS track_acoustics (path TEXT PRIMARY KEY, integrated_lufs REAL, true_peak REAL, dr_score INTEGER, bpm REAL, energy REAL, brightness REAL, analyzed_at INTEGER NOT NULL)',
      );
    } catch (_) {}
  }

  static Future<Map<String, TrackAcoustics>> getAllTrackAcoustics() async {
    if (_acousticsCache != null) return _acousticsCache!;
    final map = <String, TrackAcoustics>{};
    try {
      final db = await _open();
      if (db != null) {
        await _ensureAcousticsTable(db);
        final rows = await db.query('track_acoustics');
        for (final r in rows) {
          final a = TrackAcoustics.fromRow(r);
          map[a.path] = a;
        }
      }
    } catch (_) {}
    _acousticsCache = map;
    return map;
  }

  static Future<TrackAcoustics?> getTrackAcoustics(String path) async {
    final all = await getAllTrackAcoustics();
    return all[path];
  }

  static Future<void> saveTrackAcoustics(TrackAcoustics ac) async {
    final all = await getAllTrackAcoustics();
    all[ac.path] = ac;
    try {
      final db = await _open();
      if (db != null) {
        await _ensureAcousticsTable(db);
        await db.insert(
          'track_acoustics',
          ac.toRow(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    } catch (_) {}
  }
}