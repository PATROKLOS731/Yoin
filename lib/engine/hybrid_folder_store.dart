import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'folder_scanner.dart';

typedef HybridFolderMap = Map<String, List<YoinTrack>>;

class HybridFolderStore {
  static const _prefKey = 'yoin_hybrid_folder_tracks_v1';
  static HybridFolderMap? _cache;

  static Future<HybridFolderMap> _loadAll() async {
    if (_cache != null) return _cache!;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefKey);
    final map = <String, List<YoinTrack>>{};
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          if (entry.value is List) {
            final list = (entry.value as List)
                .whereType<JsonMap>()
                .map(YoinTrack.fromJson)
                .toList();
            if (list.isNotEmpty) map[entry.key] = list;
          }
        }
      } catch (_) {}
    }
    _cache = map;
    return map;
  }

  static Future<List<YoinTrack>> getForFolder(String folderPath) async {
    final all = await _loadAll();
    return List<YoinTrack>.from(all[folderPath] ?? const []);
  }

  static Future<void> pinTrackToFolder(
    String targetFolderPath,
    YoinTrack track,
  ) async {
    final all = await _loadAll();
    final list = List<YoinTrack>.from(all[targetFolderPath] ?? const []);
    if (list.any((t) => t.path == track.path)) return;
    list.add(
      YoinTrack(
        path: track.path,
        title: track.title,
        extension: track.extension,
        isVideo: track.isVideo,
        folderPath: targetFolderPath,
        lrcPath: track.lrcPath,
        coverPath: track.coverPath,
        isStream: track.isStream,
        artistOverride: track.artistOverride,
        remoteArtUrl: track.remoteArtUrl,
        streamQuery: track.streamQuery,
      ),
    );
    all[targetFolderPath] = list;
    await _persist(all);
  }

  static Future<void> removeFromFolder(
    String targetFolderPath,
    String trackPath,
  ) async {
    final all = await _loadAll();
    final list = List<YoinTrack>.from(all[targetFolderPath] ?? const [])
      ..removeWhere((t) => t.path == trackPath);
    if (list.isEmpty) {
      all.remove(targetFolderPath);
    } else {
      all[targetFolderPath] = list;
    }
    await _persist(all);
  }

  static Future<void> _persist(HybridFolderMap all) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(
      all.map((k, v) => MapEntry(k, v.map((t) => t.toJson()).toList())),
    );
    await prefs.setString(_prefKey, encoded);
  }
}