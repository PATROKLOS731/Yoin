import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class TrackBookmark {
  const TrackBookmark({required this.positionMs, required this.label});

  final int positionMs;
  final String label;

  Duration get position => Duration(milliseconds: positionMs);

  Map<String, dynamic> toJson() => {'ms': positionMs, 'label': label};

  factory TrackBookmark.fromJson(Map<String, dynamic> m) => TrackBookmark(
        positionMs: (m['ms'] as int?) ?? 0,
        label: (m['label'] as String?) ?? 'Pin',
      );
}

typedef PinList = List<TrackBookmark>;
typedef PinStoreMap = Map<String, PinList>;

class BookmarkStore {
  static const _prefKey = 'yoin_track_bookmarks_v1';
  static PinStoreMap? _cache;

  static Future<PinStoreMap> _loadAll() async {
    if (_cache != null) return _cache!;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefKey);
    final map = <String, PinList>{};
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          if (entry.value is List) {
            final list = <TrackBookmark>[];
            for (final item in entry.value as List) {
              if (item is Map<String, dynamic>) {
                list.add(TrackBookmark.fromJson(item));
              }
            }
            list.sort((a, b) => a.positionMs.compareTo(b.positionMs));
            map[entry.key] = list;
          }
        }
      } catch (_) {}
    }
    _cache = map;
    return map;
  }

  static Future<PinList> getForTrack(String trackPath) async {
    final all = await _loadAll();
    return List<TrackBookmark>.from(all[trackPath] ?? const []);
  }

  static Future<PinList> addPin(String trackPath, Duration pos) async {
    final all = await _loadAll();
    final list = List<TrackBookmark>.from(all[trackPath] ?? const []);
    final ms = pos.inMilliseconds;
    // Prevent duplicate pins within 1.5 seconds of an existing pin
    if (list.any((b) => (b.positionMs - ms).abs() < 1500)) {
      return list;
    }
    final m = pos.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = pos.inSeconds.remainder(60).toString().padLeft(2, '0');
    list.add(TrackBookmark(positionMs: ms, label: '$m:$s'));
    list.sort((a, b) => a.positionMs.compareTo(b.positionMs));
    all[trackPath] = list;
    await _persist(all);
    return list;
  }

  static Future<PinList> removePin(String trackPath, int positionMs) async {
    final all = await _loadAll();
    final list = List<TrackBookmark>.from(all[trackPath] ?? const [])
      ..removeWhere((b) => b.positionMs == positionMs);
    all[trackPath] = list;
    await _persist(all);
    return list;
  }

  static Future<void> _persist(PinStoreMap all) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(
      all.map((k, v) => MapEntry(k, v.map((b) => b.toJson()).toList())),
    );
    await prefs.setString(_prefKey, encoded);
  }
}