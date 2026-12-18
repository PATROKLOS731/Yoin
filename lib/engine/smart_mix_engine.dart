import 'dart:io';
import 'dart:math';
import 'package:material_ui/material_ui.dart';
import 'folder_scanner.dart';
import 'play_stats_store.dart';
import 'vibe_tag_store.dart';

class SmartMixDeck {
  const SmartMixDeck({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.tint,
    required this.tracks,
  });

  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color tint;
  final List<YoinTrack> tracks;
}

class SmartMixEngine {
  static Future<List<SmartMixDeck>> buildDecks({
    required List<YoinTrack> localLibrary,
    required List<YoinTrack> favorites,
    required VibeTagState tagState,
  }) async {
    final audioLocal = localLibrary.where((t) => !t.isVideo).toList();
    final statsList = await PlayStatsStore.getValidEntries();
    final statsByPath = <String, PlayStatEntry>{
      for (final s in statsList) s.track.path: s,
    };

    // 1. ON REPEAT (Highest play count + listen time, supplemented by Favorites)
    final repeatEntries = List<PlayStatEntry>.from(statsList)
      ..sort((a, b) {
        final sa = a.playCount * 120 + a.totalSeconds;
        final sb = b.playCount * 120 + b.totalSeconds;
        return sb.compareTo(sa);
      });
    final repeatTracks = <YoinTrack>[];
    final seenRepeat = <String>{};
    for (final e in repeatEntries.take(25)) {
      if (seenRepeat.add(e.track.path)) repeatTracks.add(e.track);
    }
    if (repeatTracks.length < 15) {
      for (final f in favorites) {
        if (seenRepeat.add(f.path)) repeatTracks.add(f);
        if (repeatTracks.length >= 25) break;
      }
    }

    // 2. FORGOTTEN GEMS (Local audio tracks unplayed or untouched 7+ days)
    final now = DateTime.now();
    final weekAgoMs =
        now.subtract(const Duration(days: 7)).millisecondsSinceEpoch;
    final dusty = audioLocal.where((t) {
      final st = statsByPath[t.path];
      if (st == null || st.playCount == 0) return true;
      return st.lastPlayedMs < weekAgoMs;
    }).toList();
    final gemsPool = dusty.isNotEmpty ? dusty : List<YoinTrack>.from(audioLocal);
    final daySeed = now.year * 10000 + now.month * 100 + now.day;
    gemsPool.shuffle(Random(daySeed));
    final forgottenGems = gemsPool.take(30).toList();

    // 3. FRESH DROPS (Most recently added/modified local audio files)
    final mtimeMap = <String, int>{};
    for (final t in audioLocal) {
      try {
        mtimeMap[t.path] = File(t.path).lastModifiedSync().millisecondsSinceEpoch;
      } catch (_) {
        mtimeMap[t.path] = 0;
      }
    }
    final fresh = List<YoinTrack>.from(audioLocal)
      ..sort((a, b) => (mtimeMap[b.path] ?? 0).compareTo(mtimeMap[a.path] ?? 0));
    final freshDrops = fresh.take(30).toList();

    // 4. NEEDS #VIBE (Quick untagged queue so you can tag tracks on the go)
    final untagged = <YoinTrack>[];
    final seenUntagged = <String>{};
    for (final t in [...favorites, ...audioLocal]) {
      if (tagState.tagsFor(t.path).isEmpty && seenUntagged.add(t.path)) {
        untagged.add(t);
      }
      if (untagged.length >= 30) break;
    }

    return [
      SmartMixDeck(
        id: 'on_repeat',
        title: 'On Repeat',
        subtitle: repeatTracks.isEmpty
            ? 'Play tracks to build your rotation'
            : '${repeatTracks.length} top played tracks',
        icon: Icons.local_fire_department_rounded,
        tint: const Color(0xFFFF5500),
        tracks: repeatTracks,
      ),
      SmartMixDeck(
        id: 'forgotten_gems',
        title: 'Forgotten Gems',
        subtitle: forgottenGems.isEmpty
            ? 'Scan folders to discover hidden tracks'
            : '${forgottenGems.length} dusty offline picks',
        icon: Icons.diamond_rounded,
        tint: const Color(0xFF22D3EE),
        tracks: forgottenGems,
      ),
      SmartMixDeck(
        id: 'fresh_drops',
        title: 'Fresh Drops',
        subtitle: freshDrops.isEmpty
            ? 'No local audio tracks yet'
            : '${freshDrops.length} newest additions',
        icon: Icons.bolt_rounded,
        tint: const Color(0xFFA855F7),
        tracks: freshDrops,
      ),
      SmartMixDeck(
        id: 'untagged',
        title: 'Untagged Deck',
        subtitle: '${untagged.length} ready for #Vibe tags',
        icon: Icons.sell_rounded,
        tint: const Color(0xFF10B981),
        tracks: untagged,
      ),
    ];
  }
}