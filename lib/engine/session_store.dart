import 'dart:convert';
import 'dart:io';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'folder_scanner.dart';

typedef SessionJson = Map<String, dynamic>;

class SavedSession {
  const SavedSession({
    required this.queue,
    required this.currentIndex,
    required this.positionMs,
    required this.isShuffle,
    required this.repeatMode,
  });

  final List<YoinTrack> queue;
  final int currentIndex;
  final int positionMs;
  final bool isShuffle;
  final PlaylistMode repeatMode;
}

class SessionStore {
  static const _prefKey = 'yoin_last_session_v1';
  static const _maxTracks = 120;

  static Future<void> save({
    required List<YoinTrack> queue,
    required int currentIndex,
    required int positionMs,
    required bool isShuffle,
    required PlaylistMode repeatMode,
  }) async {
    if (queue.isEmpty || currentIndex < 0 || currentIndex >= queue.length) {
      return;
    }

    // Slice around currentIndex if queue is huge so cold restore stays instant
    var start = 0;
    var end = queue.length;
    if (queue.length > _maxTracks) {
      start = (currentIndex - 30).clamp(0, queue.length - _maxTracks);
      end = (start + _maxTracks).clamp(0, queue.length);
    }
    final sliced = queue.sublist(start, end);
    final adjIndex = (currentIndex - start).clamp(0, sliced.length - 1);

    final payload = <String, dynamic>{
      'queue': sliced.map((t) => t.toJson()).toList(),
      'index': adjIndex,
      'posMs': positionMs,
      'shuffle': isShuffle,
      'repeat': repeatMode.name,
    };

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, jsonEncode(payload));
    } catch (_) {}
  }

  static Future<SavedSession?> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefKey);
      if (raw == null || raw.isEmpty) return null;

      final map = jsonDecode(raw) as SessionJson;
      final rawQueue = (map['queue'] as List?) ?? const [];
      final tracks = <YoinTrack>[];
      var savedIdx = (map['index'] as int?) ?? 0;

      for (var i = 0; i < rawQueue.length; i++) {
        final item = rawQueue[i];
        if (item is! SessionJson) continue;
        final t = YoinTrack.fromJson(item);
        // Drop local tracks that were deleted from disk since last session
        if (!t.isStream && !File(t.path).existsSync()) {
          if (i < savedIdx) savedIdx--;
          continue;
        }
        tracks.add(t);
      }

      if (tracks.isEmpty) return null;
      final repName = (map['repeat'] as String?) ?? 'loop';
      final rep = switch (repName) {
        'none' => PlaylistMode.none,
        'single' => PlaylistMode.single,
        _ => PlaylistMode.loop,
      };

      return SavedSession(
        queue: tracks,
        currentIndex: savedIdx.clamp(0, tracks.length - 1),
        positionMs: ((map['posMs'] as int?) ?? 0).clamp(0, 1 << 30),
        isShuffle: (map['shuffle'] as bool?) ?? false,
        repeatMode: rep,
      );
    } catch (_) {
      return null;
    }
  }
}