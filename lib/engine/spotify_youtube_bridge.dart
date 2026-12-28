import 'dart:convert';
import 'dart:io';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'folder_scanner.dart';
import 'media_name_cleaner.dart';
import 'yt_music_client.dart';

typedef StrMap = Map<String, String>;

class ResolvedAudioStream {
  const ResolvedAudioStream({
    required this.url,
    required this.headers,
    required this.expiresAt,
  });

  final String url;
  final Map<String, String> headers;
  final DateTime expiresAt;

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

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
  static final Map<String, ResolvedAudioStream> _resolvedStreamCache = {};

  static const _uaAndroidVr =
      'com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip';
  static const _uaIos =
      'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)';
  static const _uaAndroidMusic =
      'com.google.android.apps.youtube.music/8.44.52 (Linux; U; Android 14; en_US)';
  static const _uaTv = 'Mozilla/5.0 (ChromiumStylePlatform) Cobalt/Version';
  static const _uaSafari =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Safari/605.1.15';

  static String? extractYouTubeVideoId(String input) {
    final s = input.trim();
    final patterns = [
      RegExp(
          r'(?:youtube\.com/watch\?.*?v=|music\.youtube\.com/watch\?.*?v=)([a-zA-Z0-9_-]{11})'),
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

    var tracks = await YtMusicClient.searchSongs(q);
    if (tracks.isEmpty) {
      tracks = await _searchYouTubeHtml(q);
    }
    if (tracks.isEmpty) {
      tracks = await _searchViaExplode(q);
    }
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
      final list =
          await yt.search.search(query).timeout(const Duration(seconds: 8));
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
    _resolvedStreamCache.remove(trackPath);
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
    final res = await resolvePlayableStream(track, forceRefresh: forceRefresh);
    return res?.url;
  }

  /// Resolves a verified, 200/206-probed audio stream + matching client headers.
  static Future<ResolvedAudioStream?> resolvePlayableStream(
    YoinTrack track, {
    bool forceRefresh = false,
  }) async {
    if (!track.isStream) {
      return ResolvedAudioStream(
        url: track.path,
        headers: const {},
        expiresAt: DateTime.now().add(const Duration(days: 1)),
      );
    }

    if (forceRefresh) _resolvedStreamCache.remove(track.path);
    final cached = _resolvedStreamCache[track.path];
    if (cached != null && !cached.isExpired) {
      return cached;
    }

    final videoId = await resolveVideoId(track);
    if (videoId == null || videoId.isEmpty) return null;

    ResolvedAudioStream store(String url, Map<String, String> headers) {
      final entry = ResolvedAudioStream(
        url: url,
        headers: headers,
        expiresAt: DateTime.now().add(const Duration(minutes: 40)),
      );
      if (_resolvedStreamCache.length > 60) {
        _resolvedStreamCache.remove(_resolvedStreamCache.keys.first);
      }
      _resolvedStreamCache[track.path] = entry;
      return entry;
    }

    // 1. Direct InnerTube /youtubei/v1/player (ANDROID_VR -> IOS -> ANDROID_MUSIC)
    final directAttempts = <({
      String endpoint,
      Map<String, dynamic> clientObj,
      String clientNameId,
      String clientVer,
      String ua,
    })>[
      (
        endpoint: 'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
        clientObj: {
          'clientName': 'ANDROID_VR',
          'clientVersion': '1.60.19',
          'deviceMake': 'Oculus',
          'deviceModel': 'Quest 3',
          'osName': 'Android',
          'osVersion': '12L',
          'androidSdkVersion': 32,
          'hl': 'en',
          'gl': 'IN',
        },
        clientNameId: '28',
        clientVer: '1.60.19',
        ua: _uaAndroidVr,
      ),
      (
        endpoint: 'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
        clientObj: {
          'clientName': 'IOS',
          'clientVersion': '20.10.4',
          'deviceMake': 'Apple',
          'deviceModel': 'iPhone16,2',
          'osName': 'iPhone',
          'osVersion': '18.3.2.22D82',
          'hl': 'en',
          'gl': 'IN',
        },
        clientNameId: '5',
        clientVer: '20.10.4',
        ua: _uaIos,
      ),
      (
        endpoint:
            'https://music.youtube.com/youtubei/v1/player?prettyPrint=false',
        clientObj: {
          'clientName': 'ANDROID_MUSIC',
          'clientVersion': '8.44.52',
          'androidSdkVersion': 34,
          'hl': 'en',
          'gl': 'IN',
        },
        clientNameId: '21',
        clientVer: '8.44.52',
        ua: _uaAndroidMusic,
      ),
    ];

    for (final a in directAttempts) {
      final urls = await _fetchInnertubePlayerAudioUrls(
        videoId: videoId,
        endpoint: a.endpoint,
        clientObj: a.clientObj,
        clientNameId: a.clientNameId,
        clientVer: a.clientVer,
        ua: a.ua,
      );
      final headers = {'User-Agent': a.ua};
      for (final u in urls) {
        if (await _probeStreamReachable(u, headers)) {
          return store(u, headers);
        }
      }
    }

    // 2. Fallback: youtube_explode_dart with matching User-Agent per client + 206 probe
    final yt = YoutubeExplode();
    try {
      final explodeAttempts = <({List<YoutubeApiClient>? clients, String ua})>[
        (clients: [YoutubeApiClient.androidVr], ua: _uaAndroidVr),
        (clients: [YoutubeApiClient.ios], ua: _uaIos),
        (clients: [YoutubeApiClient.tv], ua: _uaTv),
        (clients: [YoutubeApiClient.safari], ua: _uaSafari),
        (clients: null, ua: _uaAndroidVr),
      ];

      for (final attempt in explodeAttempts) {
        try {
          final manifest = attempt.clients == null
              ? await yt.videos.streams
                  .getManifest(videoId)
                  .timeout(const Duration(seconds: 9))
              : await yt.videos.streams
                  .getManifest(videoId, ytClients: attempt.clients!)
                  .timeout(const Duration(seconds: 9));

          final candidates = _collectRankedStreamUrls(manifest);
          final headers = {'User-Agent': attempt.ua};
          for (final u in candidates) {
            if (await _probeStreamReachable(u, headers)) {
              return store(u, headers);
            }
          }
        } catch (_) {}
      }
    } finally {
      yt.close();
    }

    // 3. Final desktop fallback: yt-dlp (if installed in PATH)
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      try {
        final proc = await Process.run(
          'yt-dlp',
          [
            '-f',
            'bestaudio[ext=m4a]/bestaudio',
            '--no-playlist',
            '-g',
            'https://www.youtube.com/watch?v=$videoId',
          ],
        ).timeout(const Duration(seconds: 12));
        if (proc.exitCode == 0) {
          final lines = (proc.stdout as String)
              .split(RegExp(r'\r?\n'))
              .map((l) => l.trim())
              .where((l) => l.startsWith('http'))
              .toList();
          if (lines.isNotEmpty) {
            return store(lines.first, const {});
          }
        }
      } catch (_) {}
    }

    return null;
  }

  static Future<List<String>> _fetchInnertubePlayerAudioUrls({
    required String videoId,
    required String endpoint,
    required Map<String, dynamic> clientObj,
    required String clientNameId,
    required String clientVer,
    required String ua,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client.postUrl(Uri.parse(endpoint));
      req.headers.contentType = ContentType.json;
      req.headers.set('User-Agent', ua);
      req.headers.set('X-YouTube-Client-Name', clientNameId);
      req.headers.set('X-YouTube-Client-Version', clientVer);
      req.add(utf8.encode(jsonEncode({
        'context': {'client': clientObj},
        'videoId': videoId,
        'contentCheckOk': true,
        'racyCheckOk': true,
      })));

      final res = await req.close().timeout(const Duration(seconds: 7));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(await res.transform(utf8.decoder).join());
      if (decoded is! Map) return const [];

      final sd = decoded['streamingData'];
      if (sd is! Map) return const [];

      final scored = <({String url, int score})>[];

      void inspectFormats(dynamic list, {required bool isAdaptive}) {
        if (list is! List) return;
        for (final f in list) {
          if (f is! Map) continue;
          final url = f['url'] as String?;
          if (url == null || url.isEmpty) continue;
          final mime = ((f['mimeType'] as String?) ?? '').toLowerCase();
          final bitrate = (f['bitrate'] as num?)?.toInt() ?? 0;

          if (isAdaptive) {
            if (!mime.startsWith('audio/')) continue;
            final mp4Bonus = mime.contains('audio/mp4') ? 500000 : 0;
            scored.add((url: url, score: 1000000 + mp4Bonus + bitrate));
          } else {
            scored.add((url: url, score: 200000 + bitrate));
          }
        }
      }

      inspectFormats(sd['adaptiveFormats'], isAdaptive: true);
      inspectFormats(sd['formats'], isAdaptive: false);

      final hls = sd['hlsManifestUrl'] as String?;
      if (hls != null && hls.isNotEmpty) {
        scored.add((url: hls, score: 50000));
      }

      scored.sort((a, b) => b.score.compareTo(a.score));
      return scored.take(4).map((e) => e.url).toList();
    } catch (_) {
      return const [];
    } finally {
      client.close(force: true);
    }
  }

  static Future<bool> _probeStreamReachable(
    String url,
    Map<String, String> headers,
  ) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final uri = Uri.parse(url);
      final req = await client.getUrl(uri);
      headers.forEach((k, v) => req.headers.set(k, v));
      final isHls = url.contains('.m3u8') || url.contains('manifest/hls');
      if (!isHls) {
        req.headers.set('Range', 'bytes=0-511');
      }
      final res = await req.close().timeout(const Duration(seconds: 4));
      final ok = res.statusCode == 200 || res.statusCode == 206;
      final contentType =
          (res.headers.contentType?.mimeType ?? '').toLowerCase();
      res.listen((_) {}, onError: (_) {}).cancel();
      if (!ok) return false;
      if (!isHls && contentType.startsWith('text/html')) return false;
      return true;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  static List<String> _collectRankedStreamUrls(StreamManifest manifest) {
    final out = <String>[];
    final audioList = manifest.audioOnly.toList()
      ..sort((a, b) =>
          b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond));
    for (final s in audioList.where((s) => s.container.name == 'mp4')) {
      out.add(s.url.toString());
    }
    for (final s in audioList.where((s) => s.container.name != 'mp4')) {
      out.add(s.url.toString());
    }
    for (final s in manifest.muxed) {
      out.add(s.url.toString());
    }
    for (final s in manifest.hls) {
      out.add(s.url.toString());
    }
    return out.take(4).toList();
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
      final parsed = MediaNameCleaner.parse(
        seed.title,
        knownArtist: seed.artistOverride,
      );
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
      final parsed = MediaNameCleaner.parse(
        local.title,
        knownArtist: local.artistOverride,
      );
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
