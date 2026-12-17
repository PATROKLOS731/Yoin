import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class HighlightRange {
  const HighlightRange({required this.startMs, required this.endMs});

  final int startMs;
  final int endMs;

  Duration get start => Duration(milliseconds: startMs);
  Duration get end => Duration(milliseconds: endMs);
  bool get isValid => endMs > startMs + 1000;

  Map<String, dynamic> toJson() => {'a': startMs, 'b': endMs};

  factory HighlightRange.fromJson(Map<String, dynamic> m) => HighlightRange(
        startMs: (m['a'] as int?) ?? 0,
        endMs: (m['b'] as int?) ?? 0,
      );
}

typedef HighlightMap = Map<String, HighlightRange>;

class AbLoopStore {
  static const _prefKey = 'yoin_highlights_v1';
  static HighlightMap? _cache;

  static Future<HighlightMap> _loadAll() async {
    if (_cache != null) return _cache!;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefKey);
    final map = <String, HighlightRange>{};
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          if (entry.value is Map<String, dynamic>) {
            final hr = HighlightRange.fromJson(entry.value);
            if (hr.isValid) map[entry.key] = hr;
          }
        }
      } catch (_) {}
    }
    _cache = map;
    return map;
  }

  static Future<HighlightRange?> getForTrack(String trackPath) async {
    final all = await _loadAll();
    return all[trackPath];
  }

  static Future<void> saveForTrack(
    String trackPath,
    HighlightRange range,
  ) async {
    final all = await _loadAll();
    all[trackPath] = range;
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(all.map((k, v) => MapEntry(k, v.toJson())));
    await prefs.setString(_prefKey, encoded);
  }

  static Future<void> clearForTrack(String trackPath) async {
    final all = await _loadAll();
    all.remove(trackPath);
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(all.map((k, v) => MapEntry(k, v.toJson())));
    await prefs.setString(_prefKey, encoded);
  }
}