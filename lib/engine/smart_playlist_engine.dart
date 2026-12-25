import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'folder_scanner.dart';
import 'yoin_db.dart';

enum SmartPlaylistSort {
  titleAsc,
  mostPlayed,
  recentlyPlayed,
  recentlyAdded,
  highestBitrateFormat,
}

class SmartPlaylistRule {
  const SmartPlaylistRule({
    this.onlyLossless = false,
    this.onlyFavorites = false,
    this.onlySyncedLyrics = false,
    this.onlyCueTracks = false,
    this.onlyAudio = true,
    this.minPlays,
    this.maxPlays,
    this.artistContains,
    this.albumContains,
    this.genreContains,
    this.folderContains,
    this.extensionEquals,
    this.sort = SmartPlaylistSort.titleAsc,
    this.limit = 150,
  });

  final bool onlyLossless;
  final bool onlyFavorites;
  final bool onlySyncedLyrics;
  final bool onlyCueTracks;
  final bool onlyAudio;
  final int? minPlays;
  final int? maxPlays;
  final String? artistContains;
  final String? albumContains;
  final String? genreContains;
  final String? folderContains;
  final String? extensionEquals;
  final SmartPlaylistSort sort;
  final int limit;

  Map<String, dynamic> toJson() => {
        'onlyLossless': onlyLossless,
        'onlyFavorites': onlyFavorites,
        'onlySyncedLyrics': onlySyncedLyrics,
        'onlyCueTracks': onlyCueTracks,
        'onlyAudio': onlyAudio,
        'minPlays': minPlays,
        'maxPlays': maxPlays,
        'artistContains': artistContains,
        'albumContains': albumContains,
        'genreContains': genreContains,
        'folderContains': folderContains,
        'extensionEquals': extensionEquals,
        'sort': sort.name,
        'limit': limit,
      };

  factory SmartPlaylistRule.fromJson(Map<String, dynamic> m) {
    final sortName = (m['sort'] as String?) ?? SmartPlaylistSort.titleAsc.name;
    final sort = SmartPlaylistSort.values.firstWhere(
      (s) => s.name == sortName,
      orElse: () => SmartPlaylistSort.titleAsc,
    );
    return SmartPlaylistRule(
      onlyLossless: (m['onlyLossless'] as bool?) ?? false,
      onlyFavorites: (m['onlyFavorites'] as bool?) ?? false,
      onlySyncedLyrics: (m['onlySyncedLyrics'] as bool?) ?? false,
      onlyCueTracks: (m['onlyCueTracks'] as bool?) ?? false,
      onlyAudio: (m['onlyAudio'] as bool?) ?? true,
      minPlays: (m['minPlays'] as num?)?.toInt(),
      maxPlays: (m['maxPlays'] as num?)?.toInt(),
      artistContains: m['artistContains'] as String?,
      albumContains: m['albumContains'] as String?,
      genreContains: m['genreContains'] as String?,
      folderContains: m['folderContains'] as String?,
      extensionEquals: m['extensionEquals'] as String?,
      sort: sort,
      limit: ((m['limit'] as num?)?.toInt() ?? 150).clamp(1, 5000),
    );
  }
}

class SmartPlaylist {
  const SmartPlaylist({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.rule,
    this.isBuiltIn = false,
  });

  final String id;
  final String name;
  final String subtitle;
  final SmartPlaylistRule rule;
  final bool isBuiltIn;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'subtitle': subtitle,
        'rule': rule.toJson(),
      };

  factory SmartPlaylist.fromJson(Map<String, dynamic> m) => SmartPlaylist(
        id: (m['id'] as String?) ?? 'sp_custom',
        name: (m['name'] as String?) ?? 'Smart Playlist',
        subtitle: (m['subtitle'] as String?) ?? 'Custom rules',
        rule: SmartPlaylistRule.fromJson(
          Map<String, dynamic>.from((m['rule'] as Map?) ?? const {}),
        ),
      );
}

class SmartPlaylistEngine {
  static const _prefKey = 'yoin_smart_playlists_v1';

  static const List<SmartPlaylist> builtInPlaylists = [
    SmartPlaylist(
      id: 'sp_lossless',
      name: 'Lossless Hi-Fi Vault',
      subtitle: 'FLAC · WAV · ALAC · APE',
      isBuiltIn: true,
      rule: SmartPlaylistRule(
        onlyLossless: true,
        sort: SmartPlaylistSort.highestBitrateFormat,
        limit: 500,
      ),
    ),
    SmartPlaylist(
      id: 'sp_most_played',
      name: 'Heavy Rotation',
      subtitle: 'Most played tracks across your library',
      isBuiltIn: true,
      rule: SmartPlaylistRule(
        minPlays: 1,
        sort: SmartPlaylistSort.mostPlayed,
        limit: 100,
      ),
    ),
    SmartPlaylist(
      id: 'sp_unplayed',
      name: 'Unplayed Gems',
      subtitle: 'Tracks waiting for their first spin',
      isBuiltIn: true,
      rule: SmartPlaylistRule(
        maxPlays: 0,
        sort: SmartPlaylistSort.recentlyAdded,
        limit: 120,
      ),
    ),
    SmartPlaylist(
      id: 'sp_recent_added',
      name: 'Recently Added',
      subtitle: 'Newest files on disk',
      isBuiltIn: true,
      rule: SmartPlaylistRule(
        sort: SmartPlaylistSort.recentlyAdded,
        limit: 80,
      ),
    ),
    SmartPlaylist(
      id: 'sp_synced_lyrics',
      name: 'Lyrics Stage Ready',
      subtitle: 'Tracks with local .lrc / .srt files',
      isBuiltIn: true,
      rule: SmartPlaylistRule(
        onlySyncedLyrics: true,
        sort: SmartPlaylistSort.mostPlayed,
        limit: 200,
      ),
    ),
    SmartPlaylist(
      id: 'sp_cue_albums',
      name: 'CUE Sheet Albums',
      subtitle: 'Virtual tracks split from lossless rips',
      isBuiltIn: true,
      rule: SmartPlaylistRule(
        onlyCueTracks: true,
        sort: SmartPlaylistSort.titleAsc,
        limit: 300,
      ),
    ),
  ];

  static Future<List<SmartPlaylist>> loadAll() async {
    final custom = await loadCustom();
    return [...builtInPlaylists, ...custom];
  }

  static Future<List<SmartPlaylist>> loadCustom() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefKey);
      if (raw == null || raw.isEmpty) return const [];
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map>()
          .map((e) => SmartPlaylist.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<void> saveCustom(SmartPlaylist playlist) async {
    final list = List<SmartPlaylist>.from(await loadCustom());
    final idx = list.indexWhere((p) => p.id == playlist.id);
    if (idx >= 0) {
      list[idx] = playlist;
    } else {
      list.add(playlist);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefKey,
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
  }

  static Future<void> deleteCustom(String id) async {
    final list = List<SmartPlaylist>.from(await loadCustom())
      ..removeWhere((p) => p.id == id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefKey,
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
  }

  static Future<List<YoinTrack>> evaluate({
    required SmartPlaylist playlist,
    required List<YoinTrack> library,
  }) async {
    final rule = playlist.rule;
    final stats = await YoinDb.getAllTrackStatsMap();
    final overrides = await YoinDb.getAllOverrides();
    final metadata = await YoinDb.getAllTrackMetadata();
    final favPaths = rule.onlyFavorites
        ? (await YoinDb.getFavorites()).map((t) => t.path).toSet()
        : const <String>{};

    final artistFilter = rule.artistContains?.trim().toLowerCase();
    final albumFilter = rule.albumContains?.trim().toLowerCase();
    final genreFilter = rule.genreContains?.trim().toLowerCase();
    final folderFilter = rule.folderContains?.trim().toLowerCase();
    final extFilter = rule.extensionEquals?.trim().toUpperCase();

    final matched = <YoinTrack>[];
    for (final t in library) {
      if (rule.onlyAudio && t.isVideo) continue;
      if (rule.onlyLossless && !t.isLossless) continue;
      if (rule.onlySyncedLyrics && (t.lrcPath == null || t.lrcPath!.isEmpty)) {
        continue;
      }
      if (rule.onlyCueTracks && !t.isCueTrack) continue;
      if (rule.onlyFavorites && !favPaths.contains(t.path)) continue;

      final plays = stats[t.path]?.playCount ?? 0;
      if (rule.minPlays != null && plays < rule.minPlays!) continue;
      if (rule.maxPlays != null && plays > rule.maxPlays!) continue;

      if (extFilter != null && extFilter.isNotEmpty) {
        if (!t.extension.toUpperCase().startsWith(extFilter)) continue;
      }

      final ov = overrides[t.path];
      final m = metadata[t.path];

      if (artistFilter != null && artistFilter.isNotEmpty) {
        final a = (ov?.customArtist ?? m?.officialArtist ?? t.artistOverride ?? '')
            .toLowerCase();
        if (!a.contains(artistFilter)) continue;
      }
      if (albumFilter != null && albumFilter.isNotEmpty) {
        final alb = (m?.album ?? t.albumOverride ?? '').toLowerCase();
        if (!alb.contains(albumFilter)) continue;
      }
      if (genreFilter != null && genreFilter.isNotEmpty) {
        final g = (m?.genre ?? '').toLowerCase();
        if (!g.contains(genreFilter)) continue;
      }
      if (folderFilter != null && folderFilter.isNotEmpty) {
        if (!t.folderPath.toLowerCase().contains(folderFilter)) continue;
      }

      matched.add(t);
    }

    int formatRank(YoinTrack t) {
      final e = t.extension.toUpperCase();
      if (e.startsWith('FLAC')) return 5;
      if (e.startsWith('WAV') || e.startsWith('ALAC')) return 4;
      if (e.startsWith('OPUS') || e.startsWith('M4A')) return 3;
      if (e.startsWith('MP3')) return 2;
      return 1;
    }

    switch (rule.sort) {
      case SmartPlaylistSort.mostPlayed:
        matched.sort((a, b) => (stats[b.path]?.playCount ?? 0)
            .compareTo(stats[a.path]?.playCount ?? 0));
      case SmartPlaylistSort.recentlyPlayed:
        matched.sort((a, b) => (stats[b.path]?.lastPlayed ?? 0)
            .compareTo(stats[a.path]?.lastPlayed ?? 0));
      case SmartPlaylistSort.recentlyAdded:
        matched.sort((a, b) =>
            (b.modifiedAtMs ?? 0).compareTo(a.modifiedAtMs ?? 0));
      case SmartPlaylistSort.highestBitrateFormat:
        matched.sort((a, b) {
          final r = formatRank(b).compareTo(formatRank(a));
          if (r != 0) return r;
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        });
      case SmartPlaylistSort.titleAsc:
        matched.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
    }

    return matched.take(rule.limit).toList(growable: false);
  }
}
