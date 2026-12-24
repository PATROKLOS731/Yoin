import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'folder_scanner.dart';
import 'media_name_cleaner.dart';
import 'yoin_db.dart';

typedef DynamicMap = Map<String, dynamic>;
typedef StringMap = Map<String, String>;
typedef IntMap = Map<String, int>;
typedef StrList = List<String>;
typedef OrderMap = Map<String, SavedAlbumOrder>;
typedef CustomOrderMap = Map<String, StrList>;

enum TrackSortMode {
  custom,
  filenameAsc,
  albumOrder,
  titleAsc,
  titleDesc,
  artistAsc,
  releaseNewest,
  releaseOldest,
  genreAsc,
  albumAsc,
  newest,
  oldest,
  quality,
}

extension TrackSortModeX on TrackSortMode {
  String get shortLabel => switch (this) {
        TrackSortMode.custom => 'Manual',
        TrackSortMode.filenameAsc => 'Filename',
        TrackSortMode.albumOrder => 'Album Order',
        TrackSortMode.titleAsc => 'A → Z',
        TrackSortMode.titleDesc => 'Z → A',
        TrackSortMode.artistAsc => 'Artist',
        TrackSortMode.releaseNewest => 'Release ↓',
        TrackSortMode.releaseOldest => 'Release ↑',
        TrackSortMode.genreAsc => 'Genre',
        TrackSortMode.albumAsc => 'Album',
        TrackSortMode.newest => 'Newest',
        TrackSortMode.oldest => 'Oldest',
        TrackSortMode.quality => 'Quality',
      };

  String get fullLabel => switch (this) {
        TrackSortMode.custom => 'Manual Order (Drag to Reorder)',
        TrackSortMode.filenameAsc => 'Filename (Explorer Order)',
        TrackSortMode.albumOrder => 'Original Album Order',
        TrackSortMode.titleAsc => 'Title (A → Z)',
        TrackSortMode.titleDesc => 'Title (Z → A)',
        TrackSortMode.artistAsc => 'Artist (A → Z)',
        TrackSortMode.releaseNewest => 'Release Date (Newest First)',
        TrackSortMode.releaseOldest => 'Release Date (Oldest First)',
        TrackSortMode.genreAsc => 'Genre (A → Z)',
        TrackSortMode.albumAsc => 'Album (A → Z)',
        TrackSortMode.newest => 'Newest Added',
        TrackSortMode.oldest => 'Oldest Added',
        TrackSortMode.quality => 'Audio Quality (Lossless First)',
      };
}

class SavedAlbumOrder {
  const SavedAlbumOrder({
    required this.albumTitle,
    required this.artistName,
    required this.trackCodes,
    required this.matchedCount,
    required this.source,
    this.coverPath,
  });

  final String albumTitle;
  final String artistName;
  final IntMap trackCodes;
  final int matchedCount;
  final String source;
  final String? coverPath;

  DynamicMap toJson() => {
        'albumTitle': albumTitle,
        'artistName': artistName,
        'trackCodes': trackCodes,
        'matchedCount': matchedCount,
        'source': source,
        if (coverPath != null) 'coverPath': coverPath,
      };

  factory SavedAlbumOrder.fromJson(DynamicMap m) {
    final raw = (m['trackCodes'] as Map?) ?? const {};
    final codes = <String, int>{};
    for (final e in raw.entries) {
      if (e.key is String && e.value is num) {
        codes[e.key as String] = (e.value as num).toInt();
      }
    }
    return SavedAlbumOrder(
      albumTitle: (m['albumTitle'] as String?) ?? 'Album',
      artistName: (m['artistName'] as String?) ?? '',
      trackCodes: codes,
      matchedCount: (m['matchedCount'] as int?) ?? codes.length,
      source: (m['source'] as String?) ?? 'iTunes',
      coverPath: m['coverPath'] as String?,
    );
  }

  static String formatTrackCode(int code) {
    if (code >= 1000) {
      final disc = code ~/ 1000;
      final num = code % 1000;
      return '$disc.${num.toString().padLeft(2, '0')}';
    }
    return code.toString().padLeft(2, '0');
  }
}

class FolderSortStore {
  static const _modesKey = 'yoin_folder_sort_modes_v1';
  static const _ordersKey = 'yoin_folder_album_orders_v1';
  static const _customKey = 'yoin_folder_custom_orders_v1';

  static StringMap? _modesCache;
  static OrderMap? _ordersCache;
  static CustomOrderMap? _customCache;
  static final IntMap _modifiedCache = {};

  static final _leadingNumRe = RegExp(
    r'^\s*(?:track\s*)?(?:\[|\()?(?:(\d)[.\-_])?(\d{1,3})(?:\]|\))?[\s._\-]+',
    caseSensitive: false,
  );
  static final _naturalChunkRe = RegExp(r'(\d+|\D+)');

  static int _compareNatural(String a, String b) {
    final ma = _naturalChunkRe.allMatches(a).map((m) => m.group(0)!).toList();
    final mb = _naturalChunkRe.allMatches(b).map((m) => m.group(0)!).toList();
    final len = ma.length < mb.length ? ma.length : mb.length;
    for (var i = 0; i < len; i++) {
      final sa = ma[i];
      final sb = mb[i];
      final na = int.tryParse(sa);
      final nb = int.tryParse(sb);
      if (na != null && nb != null) {
        final cmp = na.compareTo(nb);
        if (cmp != 0) return cmp;
        final lenCmp = sa.length.compareTo(sb.length);
        if (lenCmp != 0) return lenCmp;
      } else {
        final cmp = sa.toLowerCase().compareTo(sb.toLowerCase());
        if (cmp != 0) return cmp;
      }
    }
    return ma.length.compareTo(mb.length);
  }

  static Future<StringMap> _loadModes() async {
    if (_modesCache != null) return _modesCache!;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_modesKey);
    final out = <String, String>{};
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as DynamicMap;
        for (final e in decoded.entries) {
          if (e.value is String) out[e.key] = e.value as String;
        }
      } catch (_) {}
    }
    _modesCache = out;
    return out;
  }

  static Future<OrderMap> _loadOrders() async {
    if (_ordersCache != null) return _ordersCache!;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_ordersKey);
    final out = <String, SavedAlbumOrder>{};
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as DynamicMap;
        for (final e in decoded.entries) {
          if (e.value is DynamicMap) {
            out[e.key] = SavedAlbumOrder.fromJson(e.value as DynamicMap);
          }
        }
      } catch (_) {}
    }
    _ordersCache = out;
    return out;
  }

  static Future<CustomOrderMap> _loadCustomOrders() async {
    if (_customCache != null) return _customCache!;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_customKey);
    final out = <String, StrList>{};
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as DynamicMap;
        for (final e in decoded.entries) {
          if (e.value is List) {
            out[e.key] = (e.value as List).whereType<String>().toList();
          }
        }
      } catch (_) {}
    }
    _customCache = out;
    return out;
  }

  static Future<OrderMap> getAllSavedOrders() async {
    final orders = await _loadOrders();
    return OrderMap.from(orders);
  }

  static Future<TrackSortMode> getSortMode(String folderPath) async {
    final modes = await _loadModes();
    final name = modes[folderPath];
    if (name != null) {
      for (final m in TrackSortMode.values) {
        if (m.name == name) return m;
      }
    }
    final saved = await getSavedAlbumOrder(folderPath);
    if (saved != null) return TrackSortMode.albumOrder;
    return TrackSortMode.titleAsc;
  }

  static Future<void> setSortMode(
    String folderPath,
    TrackSortMode mode,
  ) async {
    final modes = await _loadModes();
    modes[folderPath] = mode.name;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_modesKey, jsonEncode(modes));
  }

  static Future<StrList> getCustomOrder(String folderPath) async {
    final all = await _loadCustomOrders();
    return StrList.from(all[folderPath] ?? const []);
  }

  static Future<void> saveCustomOrder(
    String folderPath,
    StrList orderedPaths,
  ) async {
    final all = await _loadCustomOrders();
    all[folderPath] = StrList.from(orderedPaths);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_customKey, jsonEncode(all));
    await setSortMode(folderPath, TrackSortMode.custom);
  }

  static Future<SavedAlbumOrder?> getSavedAlbumOrder(String folderPath) async {
    final orders = await _loadOrders();
    return orders[folderPath];
  }

  static Future<void> saveAlbumOrder(
    String folderPath,
    SavedAlbumOrder order,
  ) async {
    final orders = await _loadOrders();
    orders[folderPath] = order;
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(orders.map((k, v) => MapEntry(k, v.toJson())));
    await prefs.setString(_ordersKey, encoded);
    await setSortMode(folderPath, TrackSortMode.albumOrder);
  }

  static Future<void> clearAlbumOrder(String folderPath) async {
    final orders = await _loadOrders();
    orders.remove(folderPath);
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(orders.map((k, v) => MapEntry(k, v.toJson())));
    await prefs.setString(_ordersKey, encoded);
    await setSortMode(folderPath, TrackSortMode.titleAsc);
  }

  static int? extractFilenameTrackCode(String rawTitle) {
    final m = _leadingNumRe.firstMatch(rawTitle);
    if (m == null) return null;
    final disc = m.group(1) != null ? int.tryParse(m.group(1)!) : null;
    final num = int.tryParse(m.group(2)!);
    if (num == null || num <= 0 || num > 300) return null;
    if (disc != null && disc >= 2 && disc <= 9) {
      return disc * 1000 + num;
    }
    return num;
  }

  static int? effectiveTrackCode(YoinTrack track, SavedAlbumOrder? saved) {
    final fromSaved = saved?.trackCodes[track.path];
    if (fromSaved != null) return fromSaved;
    if (!track.isStream && track.path.isNotEmpty) {
      final fromFile =
          extractFilenameTrackCode(p.basenameWithoutExtension(track.path));
      if (fromFile != null) return fromFile;
    }
    return extractFilenameTrackCode(track.title);
  }

  static int _modifiedMs(YoinTrack t) {
    if (t.isStream) return 0;
    final cached = _modifiedCache[t.path];
    if (cached != null) return cached;
    try {
      final ms = File(t.path).lastModifiedSync().millisecondsSinceEpoch;
      _modifiedCache[t.path] = ms;
      return ms;
    } catch (_) {
      return 0;
    }
  }

  static int _qualityRank(YoinTrack t) {
    if (t.isVideo) return 60;
    if (t.isStream) return 50;
    return switch (t.extension.toUpperCase()) {
      'FLAC' || 'WAV' || 'ALAC' => 10,
      'OPUS' || 'OGG' => 20,
      'M4A' || 'AAC' => 30,
      'MP3' => 40,
      _ => 45,
    };
  }

  static List<YoinTrack> sortTracks({
    required List<YoinTrack> tracks,
    required TrackSortMode mode,
    required OverrideMap overrides,
    SavedAlbumOrder? savedAlbumOrder,
    StrList customOrder = const [],
    Map<String, TrackMetadata> metadata = const {},
  }) {
    if (tracks.length <= 1) return tracks;
    final list = List<YoinTrack>.from(tracks);

    String cleanTitle(YoinTrack t) {
      final ov = overrides[t.path]?.customTitle;
      if (ov != null && ov.isNotEmpty) return ov.toLowerCase();
      return (t.artistOverride != null
              ? t.title
              : MediaNameCleaner.parse(t.title).title)
          .toLowerCase();
    }

    String fileNameKey(YoinTrack t) {
      if (!t.isStream && t.path.isNotEmpty) {
        return p.basename(t.path);
      }
      return t.title;
    }

    String cleanArtist(YoinTrack t) {
      final ov = overrides[t.path]?.customArtist;
      if (ov != null && ov.isNotEmpty) return ov.toLowerCase();
      final metaArtist = metadata[t.path]?.officialArtist;
      if (metaArtist != null && metaArtist.isNotEmpty) {
        return metaArtist.toLowerCase();
      }
      return (t.artistOverride ?? MediaNameCleaner.parse(t.title).artist ?? 'zzz')
          .toLowerCase();
    }

    String releaseKey(YoinTrack t) => metadata[t.path]?.releaseDate ?? '';
    String genreKey(YoinTrack t) =>
        (metadata[t.path]?.genre ?? 'zzz').toLowerCase();
    String albumKey(YoinTrack t) =>
        (metadata[t.path]?.album ?? 'zzz').toLowerCase();

    switch (mode) {
      case TrackSortMode.custom:
        if (customOrder.isEmpty) {
          list.sort((a, b) => cleanTitle(a).compareTo(cleanTitle(b)));
        } else {
          final rank = <String, int>{};
          for (var i = 0; i < customOrder.length; i++) {
            rank[customOrder[i]] = i;
          }
          list.sort((a, b) {
            final ra = rank[a.path] ?? 999999;
            final rb = rank[b.path] ?? 999999;
            final cmp = ra.compareTo(rb);
            return cmp != 0 ? cmp : cleanTitle(a).compareTo(cleanTitle(b));
          });
        }
      case TrackSortMode.filenameAsc:
        list.sort((a, b) => _compareNatural(fileNameKey(a), fileNameKey(b)));
      case TrackSortMode.albumOrder:
        list.sort((a, b) {
          final ca = effectiveTrackCode(a, savedAlbumOrder);
          final cb = effectiveTrackCode(b, savedAlbumOrder);
          if (ca != null && cb != null) {
            final cmp = ca.compareTo(cb);
            if (cmp != 0) return cmp;
          } else if (ca != null) {
            return -1;
          } else if (cb != null) {
            return 1;
          }
          return _compareNatural(fileNameKey(a), fileNameKey(b));
        });
      case TrackSortMode.titleAsc:
        list.sort((a, b) => cleanTitle(a).compareTo(cleanTitle(b)));
      case TrackSortMode.titleDesc:
        list.sort((a, b) => cleanTitle(b).compareTo(cleanTitle(a)));
      case TrackSortMode.artistAsc:
        list.sort((a, b) {
          final cmp = cleanArtist(a).compareTo(cleanArtist(b));
          return cmp != 0 ? cmp : cleanTitle(a).compareTo(cleanTitle(b));
        });
      case TrackSortMode.releaseNewest:
        list.sort((a, b) {
          final ra = releaseKey(a);
          final rb = releaseKey(b);
          if (ra.isEmpty && rb.isEmpty) {
            return cleanTitle(a).compareTo(cleanTitle(b));
          }
          if (ra.isEmpty) return 1;
          if (rb.isEmpty) return -1;
          final cmp = rb.compareTo(ra);
          return cmp != 0 ? cmp : cleanTitle(a).compareTo(cleanTitle(b));
        });
      case TrackSortMode.releaseOldest:
        list.sort((a, b) {
          final ra = releaseKey(a);
          final rb = releaseKey(b);
          if (ra.isEmpty && rb.isEmpty) {
            return cleanTitle(a).compareTo(cleanTitle(b));
          }
          if (ra.isEmpty) return 1;
          if (rb.isEmpty) return -1;
          final cmp = ra.compareTo(rb);
          return cmp != 0 ? cmp : cleanTitle(a).compareTo(cleanTitle(b));
        });
      case TrackSortMode.genreAsc:
        list.sort((a, b) {
          final cmp = genreKey(a).compareTo(genreKey(b));
          return cmp != 0 ? cmp : cleanTitle(a).compareTo(cleanTitle(b));
        });
      case TrackSortMode.albumAsc:
        list.sort((a, b) {
          final cmp = albumKey(a).compareTo(albumKey(b));
          return cmp != 0 ? cmp : cleanTitle(a).compareTo(cleanTitle(b));
        });
      case TrackSortMode.newest:
        list.sort((a, b) => _modifiedMs(b).compareTo(_modifiedMs(a)));
      case TrackSortMode.oldest:
        list.sort((a, b) => _modifiedMs(a).compareTo(_modifiedMs(b)));
      case TrackSortMode.quality:
        list.sort((a, b) {
          final cmp = _qualityRank(a).compareTo(_qualityRank(b));
          return cmp != 0 ? cmp : cleanTitle(a).compareTo(cleanTitle(b));
        });
    }
    return list;
  }
}
