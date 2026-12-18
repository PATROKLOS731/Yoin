import 'dart:convert';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import 'folder_scanner.dart';

typedef HistoryJsonMap = Map<String, dynamic>;

class PlayHistoryEntry {
  const PlayHistoryEntry({
    required this.track,
    required this.playedAtMs,
  });

  final YoinTrack track;
  final int playedAtMs;

  DateTime get playedAt => DateTime.fromMillisecondsSinceEpoch(playedAtMs);

  HistoryJsonMap toJson() => {
        'track': track.toJson(),
        'at': playedAtMs,
      };

  factory PlayHistoryEntry.fromJson(HistoryJsonMap m) {
    return PlayHistoryEntry(
      track: YoinTrack.fromJson(m['track'] as HistoryJsonMap),
      playedAtMs: (m['at'] as num?)?.toInt() ?? 0,
    );
  }
}

class PlayHistoryStore {
  static const _prefKey = 'yoin_play_history_v1';
  static const _maxItems = 300;
  static List<PlayHistoryEntry>? _cache;

  static Future<List<PlayHistoryEntry>> loadAll() async {
    if (_cache != null) return List<PlayHistoryEntry>.from(_cache!);
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefKey);
    final out = <PlayHistoryEntry>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as List;
        for (final item in decoded) {
          if (item is HistoryJsonMap) {
            final entry = PlayHistoryEntry.fromJson(item);
            if (entry.track.isStream || File(entry.track.path).existsSync()) {
              out.add(entry);
            }
          }
        }
      } catch (_) {}
    }
    _cache = out;
    return List<PlayHistoryEntry>.from(out);
  }

  static Future<void> record(YoinTrack track) async {
    final list = await loadAll();
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    // Avoid duplicate entry if same track re-recorded within 60 seconds
    if (list.isNotEmpty &&
        list.first.track.path == track.path &&
        (nowMs - list.first.playedAtMs).abs() < 60000) {
      return;
    }

    list.insert(0, PlayHistoryEntry(track: track, playedAtMs: nowMs));
    if (list.length > _maxItems) {
      list.removeRange(_maxItems, list.length);
    }
    _cache = list;
    await _persist(list);
  }

  static Future<void> removeEntry(int playedAtMs) async {
    final list = await loadAll();
    list.removeWhere((e) => e.playedAtMs == playedAtMs);
    _cache = list;
    await _persist(list);
  }

  static Future<void> clearAll() async {
    _cache = [];
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefKey);
  }

  static Future<void> _persist(List<PlayHistoryEntry> list) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefKey,
        jsonEncode(list.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }
}