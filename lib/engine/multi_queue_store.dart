import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'folder_scanner.dart';

class SavedQueueSlot {
  const SavedQueueSlot({
    required this.id,
    required this.name,
    required this.tracks,
    required this.currentIndex,
    required this.positionMs,
    required this.updatedAtMs,
  });

  final String id;
  final String name;
  final List<YoinTrack> tracks;
  final int currentIndex;
  final int positionMs;
  final int updatedAtMs;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'tracks': tracks.map((t) => t.toJson()).toList(),
        'currentIndex': currentIndex,
        'positionMs': positionMs,
        'updatedAtMs': updatedAtMs,
      };

  factory SavedQueueSlot.fromJson(Map<String, dynamic> m) {
    final raw = (m['tracks'] as List?) ?? const [];
    return SavedQueueSlot(
      id: (m['id'] as String?) ?? 'q_slot',
      name: (m['name'] as String?) ?? 'Queue',
      tracks: raw
          .whereType<Map>()
          .map((e) => YoinTrack.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      currentIndex: (m['currentIndex'] as num?)?.toInt() ?? 0,
      positionMs: (m['positionMs'] as num?)?.toInt() ?? 0,
      updatedAtMs: (m['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Manages up to 20 independent named playback queues with saved track index & timestamp.
class MultiQueueStore {
  static const _prefKey = 'yoin_multi_queues_v1';
  static const int maxSlots = 20;

  static Future<List<SavedQueueSlot>> loadAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefKey);
      if (raw == null || raw.isEmpty) return const [];
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map>()
          .map((e) => SavedQueueSlot.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<SavedQueueSlot> saveSlot({
    required String name,
    required List<YoinTrack> tracks,
    required int currentIndex,
    required int positionMs,
    String? existingId,
  }) async {
    final list = List<SavedQueueSlot>.from(await loadAll());
    final slot = SavedQueueSlot(
      id: existingId ?? 'q_${DateTime.now().millisecondsSinceEpoch}',
      name: name.trim().isEmpty ? 'Queue ${list.length + 1}' : name.trim(),
      tracks: List<YoinTrack>.from(tracks),
      currentIndex: currentIndex.clamp(0, tracks.isEmpty ? 0 : tracks.length - 1),
      positionMs: positionMs < 0 ? 0 : positionMs,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );

    final idx = list.indexWhere((s) => s.id == slot.id);
    if (idx >= 0) {
      list[idx] = slot;
    } else {
      list.insert(0, slot);
      if (list.length > maxSlots) {
        list.removeRange(maxSlots, list.length);
      }
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefKey,
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
    return slot;
  }

  static Future<void> deleteSlot(String id) async {
    final list = List<SavedQueueSlot>.from(await loadAll())
      ..removeWhere((s) => s.id == id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefKey,
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
  }
}
