import 'dart:convert';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import 'folder_scanner.dart';

typedef StatJsonMap = Map<String, dynamic>;
typedef PlayStatMap = Map<String, PlayStatEntry>;

class PlayStatEntry {
  const PlayStatEntry({
    required this.track,
    required this.playCount,
    required this.totalSeconds,
    required this.lastPlayedMs,
  });

  final YoinTrack track;
  final int playCount;
  final int totalSeconds;
  final int lastPlayedMs;

  StatJsonMap toJson() => {
        'track': track.toJson(),
        'plays': playCount,
        'secs': totalSeconds,
        'lastMs': lastPlayedMs,
      };

  factory PlayStatEntry.fromJson(StatJsonMap m) {
    return PlayStatEntry(
      track: YoinTrack.fromJson(m['track'] as StatJsonMap),
      playCount: (m['plays'] as num?)?.toInt() ?? 0,
      totalSeconds: (m['secs'] as num?)?.toInt() ?? 0,
      lastPlayedMs: (m['lastMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class PlayStatsStore {
  static const _prefKey = 'yoin_play_stats_v1';
  static const _maxEntries = 500;
  static PlayStatMap? _cache;

  static Future<PlayStatMap> loadAll() async {
    if (_cache != null) return _cache!;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefKey);
    final out = <String, PlayStatEntry>{};
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as StatJsonMap;
        for (final e in decoded.entries) {
          if (e.value is StatJsonMap) {
            out[e.key] = PlayStatEntry.fromJson(e.value as StatJsonMap);
          }
        }
      } catch (_) {}
    }
    _cache = out;
    return out;
  }

  static Future<void> record({
    required YoinTrack track,
    int addSeconds = 0,
    bool incrementPlay = false,
  }) async {
    final all = await loadAll();
    final prev = all[track.path];
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    all[track.path] = PlayStatEntry(
      track: track,
      playCount: (prev?.playCount ?? 0) + (incrementPlay ? 1 : 0),
      totalSeconds: (prev?.totalSeconds ?? 0) + addSeconds,
      lastPlayedMs: nowMs,
    );

    if (all.length > _maxEntries) {
      final sorted = all.entries.toList()
        ..sort((a, b) => b.value.lastPlayedMs.compareTo(a.value.lastPlayedMs));
      final trimmed = <String, PlayStatEntry>{};
      for (final e in sorted.take(_maxEntries)) {
        trimmed[e.key] = e.value;
      }
      _cache = trimmed;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(
        _cache!.map((k, v) => MapEntry(k, v.toJson())),
      );
      await prefs.setString(_prefKey, encoded);
    } catch (_) {}
  }

  static Future<List<PlayStatEntry>> getValidEntries() async {
    final all = await loadAll();
    return all.values.where((e) {
      if (e.track.isStream) return true;
      return File(e.track.path).existsSync();
    }).toList();
  }
}