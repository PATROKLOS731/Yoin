import 'dart:convert';
import 'dart:io';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'folder_scanner.dart';
import 'media_name_cleaner.dart';
import 'yt_music_client.dart';

typedef StrMap = Map<String, String>;

class ImportedPlaylistResult {
  const ImportedPlaylistResult({
    required this.name,
    required this.tracks,
    required this.localMatches,
  });

  final String name;
  final List<YoinTrack> tracks;
  final int localMatches;
}

class SpotifyYouTubeBridge {
  static final StrMap _resolvedUrlCache = {};

  static String? extractYouTubeVideoId(String input) {
    final s = input.trim();
    final patterns = [
      RegExp(r'(?:youtube\.com/watch\?.*?v=|music\.youtube\.com/watch\?.*?v=)([a-zA-Z0-9_-]{11})'),
      RegExp(r'youtu\.be/([a-zA-Z0-9_-]{11})'),
      RegExp(r'youtube\.com/shorts/([a-zA-Z0-9_-]{11})'),
      RegExp(r'youtube\.com/embed/([a-zA-Z0-9_-]{11})'),
    ];
    for (final re in patterns) {
      final m = re.firstMatch(s);
      if (m != null) return m.group(1);
    }
    return null;
  }

  /// Primary: YouTube Music (Songs-only + Square Covers) -> YT HTML -> Explode -> iTunes.
  static Future<List<YoinTrack>> searchCatalog(
    String query,
    List<YoinTrack> localLibrary, {
    bool preferPureYouTube = false,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const [];

    final directId = extractYouTubeVideoId(q);
    if (directId != null) {
      final track = await _fetchSingleYouTubeTrack(directId);
      if (track != null) return [track];
    }

    // 1. Primary: YouTube Music Innertube (official songs + square covers)
    var tracks = await YtMusicClient.searchSongs(q);

    // 2. Fallback: YouTube Web HTML ytInitialData
    if (tracks.isEmpty) {
      tracks = await _searchYouTubeHtml(q);
    }

    // 3. Fallback: youtube_explode_dart
    if (tracks.isEmpty) {
      tracks = await _searchViaExplode(q);
    }

    // 4. Fallback: iTunes Music Catalog
    if (tracks.isEmpty) {
      tracks = await _searchItunesFallback(q);
    }

    if (preferPureYouTube || localLibrary.isEmpty) {
      return tracks;
    }

    final out = <YoinTrack>[];
    final seenPaths = <String>{};
    for (final t in tracks) {
      final local = _matchLocal(t.title, t.artistOverride ?? '', localLibrary);
      final picked = local ?? t;
      if (seenPaths.add(picked.path)) {
        out.add(picked);
      }
    }
    return out;
  }

  static Future<List<YoinTrack>> _searchYouTubeHtml(String query) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 9);
    try {
      final uri = Uri.https('www.youtube.com', '/results', {
        'search_query': query,
      });
      final req = await client.getUrl(uri);
      req.headers.set(
        'User-Agent',
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36',
      );
      req.headers.set('Accept-Language', 'en-US,en;q=0.9');
      req.headers.set(
        'Cookie',
        'CONSENT=YES+cb.20210328-17-p0.en+FX+417; SOCS=CAI',
      );

      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return const [];

      final html = await res.transform(utf8.decoder).join();
      final jsonStr = _extractAssignedJson(html, 'var ytInitialData =') ??
          _extractAssignedJson(html, 'window["ytInitialData"] =') ??
          _extractAssignedJson(html, 'ytInitialData =');

      if (jsonStr == null) return const [];
      final decoded = jsonDecode(jsonStr);
      final results = <YoinTrack>[];
      final seenIds = <String>{};
      _collectVideoRenderers(decoded, results, seenIds);
      return results;
    } catch (_) {
      return const [];
    } finally {
      client.close(force: true);
    }
  }

  static String? _extractAssignedJson(String src, String marker) {
    final idx = src.indexOf(marker);
    if (idx == -1) return null;
    final start = src.indexOf('{', idx + marker.length);
    if (start == -1) return null;

    var depth = 0;
    var inString = false;
    var escaped = false;

    for (var i = start; i < src.length; i++) {
      final code = src.codeUnitAt(i);
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (code == 0x5C) {
          escaped = true;
        } else if (code == 0x22) {
          inString = false;
        }
      } else {
        if (code == 0x22) {
          inString = true;
        } else if (code == 0x7B) {
          depth++;
        } else if (code == 0x7D) {
          depth--;
          if (depth == 0) {
            return src.substring(start, i + 1);
          }
        }
      }
    }
    return null;
  }

  static Future<YoinTrack?> _fetchSingleYouTubeTrack(String videoId) async {
    final yt = YoutubeExplode();
    try {
      final v = await yt.videos.get(videoId).timeout(const Duration(seconds: 8));
      return YoinTrack(
        path: 'yoin_stream://yt/$videoId',
        title: v.title,
        extension: 'YTM • ${_fmtDur(v.duration)}',
        isVideo: false,
        folderPath: 'YT Music',
        isStream: true,
        artistOverride: v.author,
        remoteArtUrl: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
        streamQuery: '${v.author} ${v.title}',
      );
    } catch (_) {
      return YoinTrack(
        path: 'yoin_stream://yt/$videoId',
        title: 'YT Music Track ($videoId)',
        extension: 'YT MUSIC',
        isVideo: false,
        folderPath: 'YT Music',
        isStream: true,
        artistOverride: 'YouTube Music',
        remoteArtUrl: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
        streamQuery: videoId,
      );
    } finally {
      yt.close();
    }
  }

  static void _collectVideoRenderers(
    dynamic node,
    List<YoinTrack> out,
    Set<String> seenIds,
  ) {
    if (out.length >= 25) return;
    if (node is Map) {
      final vr = node['videoRenderer'];
      if (vr is Map) {
        final videoId = vr['videoId'] as String?;
        final lengthText = _readText(vr['lengthText']);
        if (videoId != null &&
            videoId.length == 11 &&
            lengthText.isNotEmpty &&
            seenIds.add(videoId)) {
          final title = _readText(vr['title']);
          var author = _readText(vr['ownerText']);
          if (author.isEmpty) author = _readText(vr['longBylineText']);
          if (author.isEmpty) author = 'YouTube';

          if (title.isNotEmpty) {
            out.add(YoinTrack(
              path: 'yoin_stream://yt/$videoId',
              title: title,
              extension: 'YT • $lengthText',
              isVideo: false,
              folderPath: 'YouTube',
              isStream: true,
              artistOverride: author,
              remoteArtUrl: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
              streamQuery: '$author $title',
            ));
          }
        }
      }
      for (final val in node.values) {
        if (val is Map || val is List) {
          _collectVideoRenderers(val, out, seenIds);
        }
      }
    } else if (node is List) {
      for (final item in node) {
        if (item is Map || item is List) {
          _collectVideoRenderers(item, out, seenIds);
        }
      }
    }
  }

  static String _readText(dynamic field) {
    if (field is Map) {
      final simple = field['simpleText'];
      if (simple is String && simple.isNotEmpty) return simple.trim();
      final runs = field['runs'];
      if (runs is List && runs.isNotEmpty) {
        final buf = StringBuffer();
        for (final r in runs) {
          if (r is Map && r['text'] is String) {
            buf.write(r['text']);
          }
        }
        return buf.toString().trim();
      }
    }
    return '';
  }

  static Future<List<YoinTrack>> _searchViaExplode(String query) async {
    final yt = YoutubeExplode();
    try {
      final list = await yt.search
          .search(query)
          .timeout(const Duration(seconds: 8));
      final out = <YoinTrack>[];
      for (final v in list) {
        if (v.isLive) continue;
        final id = v.id.value;
        out.add(YoinTrack(
          path: 'yoin_stream://yt/$id',
          title: v.title,
          extension: 'YT • ${_fmtDur(v.duration)}',
          isVideo: false,
          folderPath: 'YouTube',
          isStream: true,
          artistOverride: v.author,
          remoteArtUrl: 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
          streamQuery: '${v.author} ${v.title}',
        ));
        if (out.length >= 20) break;
      }
      return out;
    } catch (_) {
      return const [];
    } finally {
      yt.close();
    }
  }

  static Future<List<YoinTrack>> _searchItunesFallback(String query) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 7);
    try {
      final uri = Uri.https('itunes.apple.com', '/search', {
        'term': query,
        'media': 'music',
        'entity': 'song',
        'limit': '20',
      });
      final req = await client.getUrl(uri);
      final res = await req.close().timeout(const Duration(seconds: 7));
      if (res.statusCode != 200) return const [];

      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      final results = (decoded is Map) ? decoded['results'] : null;
      if (results is! List) return const [];

      final out = <YoinTrack>[];
      for (final item in results) {
        if (item is! Map) continue;
        final title = (item['trackName'] as String?)?.trim() ?? '';
        final artist = (item['artistName'] as String?)?.trim() ?? '';
        final art = (item['artworkUrl100'] as String?)
            ?.replaceAll('100x100bb', '600x600bb');
        final id = item['trackId']?.toString() ?? '${title}_$artist';
        if (title.isEmpty) continue;
        out.add(YoinTrack(
          path: 'yoin_stream://itunes/$id',
          title: title,
          extension: 'YTM',
          isVideo: false,
          folderPath: 'Discover',
          isStream: true,
          artistOverride: artist.isNotEmpty ? artist : null,
          remoteArtUrl: art,
          streamQuery: '$artist - $title'.trim(),
        ));
      }
      return out;
    } catch (_) {
      return const [];
    } finally {
      client.close(force: true);
    }
  }

  static Future<ImportedPlaylistResult?> importSpotifyUrl(
    String rawUrl,
    List<YoinTrack> localLibrary,
  ) async {
    final match = RegExp(
      r'spotify\.com/(?:intl-[a-z]+/)?(playlist|album|track)/([a-zA-Z0-9]+)',
    ).firstMatch(rawUrl.trim());
    if (match == null) return null;

    final type = match.group(1)!;
    final id = match.group(2)!;
    final embedUri = Uri.parse('https://open.spotify.com/embed/$type/$id');

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 9);
    try {
      final req = await client.getUrl(embedUri);
      req.headers.set(
        'User-Agent',
        'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/126.0 Mobile Safari/537.36',
      );
      final res = await req.close().timeout(const Duration(seconds: 9));
      if (res.statusCode != 200) return null;

      final html = await res.transform(utf8.decoder).join();
      final nextDataMatch = RegExp(
        r'<script id="__NEXT_DATA__" type="application/json">(.*?)</script>',
        dotAll: true,
      ).firstMatch(html);
      if (nextDataMatch == null) return null;

      final root = jsonDecode(nextDataMatch.group(1)!) as JsonMap;
      final props = root['props'] as JsonMap?;
      final pageProps = props?['pageProps'] as JsonMap?;
      final state = pageProps?['state'] as JsonMap?;
      final data = state?['data'] as JsonMap?;
      final entity = data?['entity'] as JsonMap?;
      if (entity == null) return null;

      final entityName = (entity['name'] as String?) ??
          (entity['title'] as String?) ??
          'Spotify Import';

      String? entityCover;
      final coverArt = entity['coverArt'] as JsonMap?;
      final sources = coverArt?['sources'] as List?;
      if (sources != null && sources.isNotEmpty && sources.first is Map) {
        entityCover = (sources.first as Map)['url'] as String?;
      }
      final visual = entity['visualIdentity'] as JsonMap?;
      final images = visual?['image'] as List?;
      if (entityCover == null &&
          images != null &&
          images.isNotEmpty &&
          images.first is Map) {
        entityCover = (images.first as Map)['url'] as String?;
      }

      final tracks = <YoinTrack>[];
      var localMatches = 0;

      if (type == 'track') {
        final title = (entity['name'] as String?) ?? entityName;
        final artists = (entity['artists'] as List?)
                ?.whereType()
                .map((a) => a['name']?.toString() ?? '')
                .where((s) => s.isNotEmpty)
                .join(', ') ??
            '';
        final matched = _matchLocal(title, artists, localLibrary);
        if (matched != null) {
          localMatches++;
          tracks.add(matched);
        } else {
          tracks.add(YoinTrack(
            path: 'yoin_stream://spotify/$id',
            title: title,
            extension: 'SPOTIFY→YTM',
            isVideo: false,
            folderPath: entityName,
            isStream: true,
            artistOverride: artists.isNotEmpty ? artists : null,
            remoteArtUrl: entityCover,
            streamQuery: '$artists - $title'.trim(),
          ));
        }
      } else {
        final trackList = (entity['trackList'] as List?) ?? const [];
        for (var i = 0; i < trackList.length; i++) {
          final item = trackList[i];
          if (item is! Map) continue;
          final title = (item['title'] as String?)?.trim() ?? '';
          final subtitle = (item['subtitle'] as String?)?.trim() ?? '';
          final uid = (item['uid'] as String?) ?? '${id}_$i';
          if (title.isEmpty) continue;

          final matched = _matchLocal(title, subtitle, localLibrary);
          if (matched != null) {
            localMatches++;
            tracks.add(matched);
          } else {
            tracks.add(YoinTrack(
              path: 'yoin_stream://spotify/$uid',
              title: title,
              extension: 'SPOTIFY→YTM',
              isVideo: false,
              folderPath: entityName,
              isStream: true,
              artistOverride: subtitle.isNotEmpty ? subtitle : null,
              remoteArtUrl: entityCover,
              streamQuery: '$subtitle - $title'.trim(),
            ));
          }
        }
      }

      if (tracks.isEmpty) return null;
      return ImportedPlaylistResult(
        name: entityName,
        tracks: tracks,
        localMatches: localMatches,
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static void invalidateUrlCache(String trackPath) {
    _resolvedUrlCache.remove(trackPath);
  }

  static Future<String?> resolveVideoId(YoinTrack track) async {
    if (track.path.startsWith('yoin_stream://yt/')) {
      final id = track.path.substring('yoin_stream://yt/'.length).trim();
      if (id.isNotEmpty) return id;
    }
    final query = track.streamQuery ??
        '${track.artistOverride ?? ''} ${track.title}'.trim();
    if (query.isEmpty) return null;
    var hits = await YtMusicClient.searchSongs(query);
    if (hits.isEmpty) hits = await _searchYouTubeHtml(query);
    if (hits.isEmpty) hits = await _searchViaExplode(query);
    for (final h in hits) {
      if (h.path.startsWith('yoin_stream://yt/')) {
        final id = h.path.substring('yoin_stream://yt/'.length).trim();
        if (id.isNotEmpty) return id;
      }
    }
    return null;
  }

  static Future<String?> resolveAudioStreamUrl(
    YoinTrack track, {
    bool forceRefresh = false,
  }) async {
    if (!track.isStream) return track.path;
    if (forceRefresh) _resolvedUrlCache.remove(track.path);
    final cached = _resolvedUrlCache[track.path];
    if (cached != null) return cached;

    final videoId = await resolveVideoId(track);
    if (videoId == null || videoId.isEmpty) return null;

    final yt = YoutubeExplode();
    try {
      final clientAttempts = [
        [YoutubeApiClient.androidVr, YoutubeApiClient.ios],
        [YoutubeApiClient.tv, YoutubeApiClient.safari],
        null,
      ];

      for (final clients in clientAttempts) {
        try {
          final manifest = clients == null
              ? await yt.videos.streams
                  .getManifest(videoId)
                  .timeout(const Duration(seconds: 9))
              : await yt.videos.streams
                  .getManifest(videoId, ytClients: clients)
                  .timeout(const Duration(seconds: 9));

          final url = _pickBestStreamUrl(manifest);
          if (url != null && url.isNotEmpty) {
            if (_resolvedUrlCache.length > 60) {
              _resolvedUrlCache.remove(_resolvedUrlCache.keys.first);
            }
            _resolvedUrlCache[track.path] = url;
            return url;
          }
        } catch (_) {}
      }
      return null;
    } finally {
      yt.close();
    }
  }

  static String? _pickBestStreamUrl(StreamManifest manifest) {
    final audioList = manifest.audioOnly.toList()
      ..sort((a, b) =>
          b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond));
    if (audioList.isNotEmpty) {
      final mp4 = audioList.where((s) => s.container.name == 'mp4').toList();
      if (mp4.isNotEmpty) return mp4.first.url.toString();
      return audioList.first.url.toString();
    }
    if (manifest.muxed.isNotEmpty) return manifest.muxed.first.url.toString();
    if (manifest.hls.isNotEmpty) return manifest.hls.first.url.toString();
    return null;
  }

  /// Uses official YouTube Music Radio (RDAMVM) when possible, else YT Music song search!
  static Future<List<YoinTrack>> fetchSmartRadioTracks({
    required YoinTrack seed,
    required List<YoinTrack> localLibrary,
    required Set<String> excludePaths,
  }) async {
    List<YoinTrack> found = const [];

    if (seed.path.startsWith('yoin_stream://yt/')) {
      final vid = seed.path.substring('yoin_stream://yt/'.length);
      found = await YtMusicClient.getRadioTracks(vid);
    }

    if (found.isEmpty) {
      final parsed = MediaNameCleaner.parse(seed.title);
      final seedQuery = (seed.artistOverride?.isNotEmpty == true)
          ? seed.artistOverride!
          : (parsed.artist ?? parsed.title);
      if (seedQuery.trim().isNotEmpty) {
        found = await searchCatalog(seedQuery, localLibrary);
      }
    }

    final fresh = <YoinTrack>[];
    for (final t in found) {
      if (excludePaths.contains(t.path)) continue;
      if (t.title.toLowerCase() == seed.title.toLowerCase()) continue;
      fresh.add(t);
      if (fresh.length >= 8) break;
    }
    return fresh;
  }

  static String _fmtDur(Duration? d) {
    if (d == null || d == Duration.zero) return 'YTM';
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  static YoinTrack? _matchLocal(
    String title,
    String artist,
    List<YoinTrack> localLibrary,
  ) {
    final normTitle = _norm(title);
    if (normTitle.length < 3) return null;
    final normArtist = _norm(artist.split(',').first);

    for (final local in localLibrary) {
      if (local.isVideo) continue;
      final parsed = MediaNameCleaner.parse(local.title);
      final localTitle = _norm(parsed.title);
      final fullLocal = _norm(local.title);

      final titleHit = localTitle == normTitle ||
          fullLocal.contains(normTitle) ||
          (localTitle.length >= 4 && normTitle.contains(localTitle));
      if (!titleHit) continue;

      if (normArtist.isEmpty ||
          fullLocal.contains(normArtist) ||
          localTitle == normTitle) {
        return local;
      }
    }
    return null;
  }

  static String _norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();
}