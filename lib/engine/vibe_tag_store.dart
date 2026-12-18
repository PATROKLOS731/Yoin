import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'folder_scanner.dart';

typedef StrList = List<String>;
typedef TagTrackMap = Map<String, StrList>;
typedef TrackSnapshotMap = Map<String, YoinTrack>;
typedef VibeJsonMap = Map<String, dynamic>;

class VibeTagState {
  const VibeTagState({
    this.trackTags = const {},
    this.snapshots = const {},
    this.customTags = const [],
  });

  static const presetTags = <String>[
    '#Hype',
    '#LateNight',
    '#Ghazal',
    '#DHH',
    '#Ride',
    '#Chill',
    '#Focus',
    '#Gym',
  ];

  final TagTrackMap trackTags;
  final TrackSnapshotMap snapshots;
  final StrList customTags;

  StrList tagsFor(String trackPath) => trackTags[trackPath] ?? const [];

  bool hasTag(String trackPath, String tag) =>
      tagsFor(trackPath).contains(tag);

  int get taggedTrackCount =>
      trackTags.values.where((list) => list.isNotEmpty).length;

  int countForTag(String tag) {
    var count = 0;
    for (final list in trackTags.values) {
      if (list.contains(tag)) count++;
    }
    return count;
  }

  StrList get allAvailableTags {
    final set = <String>{...presetTags, ...customTags};
    for (final list in trackTags.values) {
      set.addAll(list);
    }
    final ordered = set.toList()
      ..sort((a, b) {
        final ca = countForTag(a);
        final cb = countForTag(b);
        if (ca != cb) return cb.compareTo(ca);
        return a.toLowerCase().compareTo(b.toLowerCase());
      });
    return ordered;
  }

  List<YoinTrack> filterTracks({
    required Set<String> selectedTags,
    required bool matchAll,
    required List<YoinTrack> localLibrary,
  }) {
    if (selectedTags.isEmpty) return const [];
    final localByPath = <String, YoinTrack>{
      for (final t in localLibrary) t.path: t,
    };

    final matched = <YoinTrack>[];
    for (final entry in trackTags.entries) {
      final tags = entry.value;
      if (tags.isEmpty) continue;
      final ok = matchAll
          ? selectedTags.every(tags.contains)
          : selectedTags.any(tags.contains);
      if (!ok) continue;

      final localHit = localByPath[entry.key];
      if (localHit != null) {
        matched.add(localHit);
      } else {
        final snap = snapshots[entry.key];
        if (snap != null && (snap.isStream || File(snap.path).existsSync())) {
          matched.add(snap);
        }
      }
    }
    matched.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return matched;
  }

  VibeTagState copyWith({
    TagTrackMap? trackTags,
    TrackSnapshotMap? snapshots,
    StrList? customTags,
  }) {
    return VibeTagState(
      trackTags: trackTags ?? this.trackTags,
      snapshots: snapshots ?? this.snapshots,
      customTags: customTags ?? this.customTags,
    );
  }
}

class VibeTagNotifier extends Notifier<VibeTagState> {
  static const _prefKey = 'yoin_vibe_tags_v1';

  @override
  VibeTagState build() {
    unawaited(_load());
    return const VibeTagState();
  }

  static String normalizeTag(String raw) {
    var s = raw.trim().replaceAll(RegExp(r'\s+'), '');
    s = s.replaceAll(RegExp(r'[^a-zA-Z0-9_\u0900-\u097F\u0600-\u06FF#]+'), '');
    if (s.isEmpty) return '';
    while (s.startsWith('#')) {
      s = s.substring(1);
    }
    if (s.isEmpty) return '';
    final capped = s.length > 22 ? s.substring(0, 22) : s;
    return '#$capped';
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefKey);
      if (raw == null || raw.isEmpty) return;

      final decoded = jsonDecode(raw) as VibeJsonMap;
      final rawTags = (decoded['tags'] as VibeJsonMap?) ?? const {};
      final rawSnaps = (decoded['snaps'] as VibeJsonMap?) ?? const {};
      final rawCustom = (decoded['custom'] as List?) ?? const [];

      final parsedTags = <String, StrList>{};
      for (final e in rawTags.entries) {
        if (e.value is List) {
          final list = (e.value as List).whereType<String>().toList();
          if (list.isNotEmpty) parsedTags[e.key] = list;
        }
      }

      final parsedSnaps = <String, YoinTrack>{};
      for (final e in rawSnaps.entries) {
        if (e.value is VibeJsonMap) {
          try {
            parsedSnaps[e.key] = YoinTrack.fromJson(e.value as VibeJsonMap);
          } catch (_) {}
        }
      }

      state = VibeTagState(
        trackTags: parsedTags,
        snapshots: parsedSnaps,
        customTags: rawCustom.whereType<String>().toList(),
      );
    } catch (_) {}
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = <String, dynamic>{
        'tags': state.trackTags,
        'snaps': state.snapshots.map((k, v) => MapEntry(k, v.toJson())),
        'custom': state.customTags,
      };
      await prefs.setString(_prefKey, jsonEncode(payload));
    } catch (_) {}
  }

  Future<void> toggleTag(YoinTrack track, String rawTag) async {
    final tag = normalizeTag(rawTag);
    if (tag.isEmpty) return;

    final nextTags = TagTrackMap.from(state.trackTags);
    final nextSnaps = TrackSnapshotMap.from(state.snapshots);
    final cur = StrList.from(nextTags[track.path] ?? const []);

    if (cur.contains(tag)) {
      cur.remove(tag);
    } else {
      cur.add(tag);
    }

    if (cur.isEmpty) {
      nextTags.remove(track.path);
      nextSnaps.remove(track.path);
    } else {
      nextTags[track.path] = cur;
      nextSnaps[track.path] = track;
    }

    final nextCustom = StrList.from(state.customTags);
    if (!VibeTagState.presetTags.contains(tag) && !nextCustom.contains(tag)) {
      nextCustom.add(tag);
    }

    state = state.copyWith(
      trackTags: nextTags,
      snapshots: nextSnaps,
      customTags: nextCustom,
    );
    await _persist();
  }

  Future<String?> createCustomTag(String rawTag, {YoinTrack? attachTo}) async {
    final tag = normalizeTag(rawTag);
    if (tag.isEmpty) return null;

    if (!VibeTagState.presetTags.contains(tag) &&
        !state.customTags.contains(tag)) {
      state = state.copyWith(customTags: [...state.customTags, tag]);
    }
    if (attachTo != null && !state.hasTag(attachTo.path, tag)) {
      await toggleTag(attachTo, tag);
    } else {
      await _persist();
    }
    return tag;
  }

  Future<void> deleteTagEverywhere(String tag) async {
    final nextTags = <String, StrList>{};
    final nextSnaps = TrackSnapshotMap.from(state.snapshots);

    for (final e in state.trackTags.entries) {
      final filtered = e.value.where((t) => t != tag).toList();
      if (filtered.isNotEmpty) {
        nextTags[e.key] = filtered;
      } else {
        nextSnaps.remove(e.key);
      }
    }

    final nextCustom = state.customTags.where((t) => t != tag).toList();
    state = state.copyWith(
      trackTags: nextTags,
      snapshots: nextSnaps,
      customTags: nextCustom,
    );
    await _persist();
  }
}

final vibeTagProvider = NotifierProvider<VibeTagNotifier, VibeTagState>(
  VibeTagNotifier.new,
);