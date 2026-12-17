import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

typedef OffsetMap = Map<String, int>;
typedef JsonMap = Map<String, dynamic>;

class LyricsOffsetStore {
  static const _prefKey = 'yoin_lyrics_offsets_v1';
  static OffsetMap? _cache;

  static Future<OffsetMap> _loadAll() async {
    if (_cache != null) return _cache!;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefKey);
    final out = <String, int>{};
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as JsonMap;
        for (final e in decoded.entries) {
          if (e.value is num) out[e.key] = (e.value as num).toInt();
        }
      } catch (_) {}
    }
    _cache = out;
    return out;
  }

  static Future<int> getOffsetMs(String trackPath) async {
    final all = await _loadAll();
    return all[trackPath] ?? 0;
  }

  static Future<void> setOffsetMs(String trackPath, int offsetMs) async {
    final all = await _loadAll();
    final clamped = offsetMs.clamp(-10000, 10000);
    if (clamped == 0) {
      all.remove(trackPath);
    } else {
      all[trackPath] = clamped;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, jsonEncode(all));
  }
}