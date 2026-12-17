import 'dart:convert';
import 'dart:io';
import 'folder_scanner.dart';

class YtMusicLyricEntry {
  const YtMusicLyricEntry({required this.start, required this.text});
  final Duration start;
  final String text;
}

class YtMusicLyricsResponse {
  const YtMusicLyricsResponse({
    this.lines = const [],
    this.isSynced = false,
  });

  final List<YtMusicLyricEntry> lines;
  final bool isSynced;

  bool get isNotEmpty => lines.isNotEmpty;
}

class YtMusicAlbumResult {
  const YtMusicAlbumResult({
    required this.browseId,
    required this.albumTitle,
    required this.artistName,
    required this.trackTitles,
    this.artworkUrl,
  });

  final String browseId;
  final String albumTitle;
  final String artistName;
  final List<String> trackTitles;
  final String? artworkUrl;
}

class YtMusicClient {
  static const _webRemixClient = <String, dynamic>{
    'clientName': 'WEB_REMIX',
    'clientVersion': '1.20261101.01.00',
    'hl': 'en',
    'gl': 'IN',
  };

  static const _androidMusicClient = <String, dynamic>{
    'clientName': 'ANDROID_MUSIC',
    'clientVersion': '8.44.52',
    'androidSdkVersion': 34,
    'hl': 'en',
    'gl': 'IN',
  };

  // Songs-only filter protobuf param for YouTube Music WEB_REMIX search
  static const _songsFilterParam = 'EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D';

  /// Searches YouTube Music (Songs filter first -> unfiltered YT Music fallback).
  static Future<List<YoinTrack>> searchSongs(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];

    var tracks = await _postSearch(q, params: _songsFilterParam);
    if (tracks.isEmpty) {
      tracks = await _postSearch(q);
    }
    return tracks;
  }

  static Future<List<YoinTrack>> _postSearch(
    String query, {
    String? params,
  }) async {
    final body = <String, dynamic>{
      'context': {'client': _webRemixClient},
      'query': query,
      'params': ?params,
    };

    final json = await _postInnertube(
      'https://music.youtube.com/youtubei/v1/search?prettyPrint=false',
      body,
      useAndroidMusicHeaders: false,
    );
    if (json == null) return const [];

    final out = <YoinTrack>[];
    final seenIds = <String>{};
    _collectMusicItems(json, out, seenIds);
    return out;
  }

  /// Fetches real YouTube Music Radio ("Up Next") tracks for a given videoId.
  static Future<List<YoinTrack>> getRadioTracks(String videoId) async {
    final body = <String, dynamic>{
      'context': {'client': _webRemixClient},
      'videoId': videoId,
      'playlistId': 'RDAMVM$videoId',
      'isAudioOnly': true,
    };

    final json = await _postInnertube(
      'https://music.youtube.com/youtubei/v1/next?prettyPrint=false',
      body,
      useAndroidMusicHeaders: false,
    );
    if (json == null) return const [];

    final out = <YoinTrack>[];
    final seenIds = <String>{videoId};
    _collectPlaylistPanelItems(json, out, seenIds);
    return out;
  }

  /// Fetches synced (timedLyricsData) or plain lyrics directly from YouTube Music for a videoId.
  static Future<YtMusicLyricsResponse> fetchLyricsForVideoId(
    String videoId,
  ) async {
    // Step 1: Request the /next panel to discover the track's MPLYt lyrics browseId
    final nextJson = await _postInnertube(
      'https://music.youtube.com/youtubei/v1/next?prettyPrint=false',
      {
        'context': {'client': _webRemixClient},
        'videoId': videoId,
        'isAudioOnly': true,
      },
      useAndroidMusicHeaders: false,
    );
    if (nextJson == null) return const YtMusicLyricsResponse();

    final lyricsBrowseId = _findLyricsBrowseId(nextJson);
    if (lyricsBrowseId == null) return const YtMusicLyricsResponse();

    // Step 2: Query /browse as ANDROID_MUSIC to unlock line-synced timedLyricsData
    final androidBrowse = await _postInnertube(
      'https://music.youtube.com/youtubei/v1/browse?prettyPrint=false',
      {
        'context': {'client': _androidMusicClient},
        'browseId': lyricsBrowseId,
      },
      useAndroidMusicHeaders: true,
    );

    if (androidBrowse != null) {
      final timed = _extractTimedLyrics(androidBrowse);
      if (timed.isNotEmpty) {
        return YtMusicLyricsResponse(lines: timed, isSynced: true);
      }
      final plainFromAndroid = _extractPlainLyrics(androidBrowse);
      if (plainFromAndroid.isNotEmpty) {
        return YtMusicLyricsResponse(lines: plainFromAndroid, isSynced: false);
      }
    }

    // Step 3: Fallback to WEB_REMIX /browse for plain lyrics
    final webBrowse = await _postInnertube(
      'https://music.youtube.com/youtubei/v1/browse?prettyPrint=false',
      {
        'context': {'client': _webRemixClient},
        'browseId': lyricsBrowseId,
      },
      useAndroidMusicHeaders: false,
    );
    if (webBrowse != null) {
      final plain = _extractPlainLyrics(webBrowse);
      if (plain.isNotEmpty) {
        return YtMusicLyricsResponse(lines: plain, isSynced: false);
      }
    }

    return const YtMusicLyricsResponse();
  }

  /// Resolves top YT Music song for an offline query and fetches its YT Music lyrics.
  static Future<YtMusicLyricsResponse> fetchLyricsByQuery(String query) async {
    final hits = await searchSongs(query);
    if (hits.isEmpty) return const YtMusicLyricsResponse();
    final firstPath = hits.first.path;
    if (!firstPath.startsWith('yoin_stream://yt/')) {
      return const YtMusicLyricsResponse();
    }
    final videoId = firstPath.substring('yoin_stream://yt/'.length);
    return fetchLyricsForVideoId(videoId);
  }

  static Future<dynamic> _postInnertube(
    String url,
    JsonMap payload, {
    required bool useAndroidMusicHeaders,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.postUrl(Uri.parse(url));
      req.headers.contentType = ContentType.json;
      req.headers.set('Accept-Language', 'en-US,en;q=0.9');
      if (useAndroidMusicHeaders) {
        req.headers.set(
          'User-Agent',
          'com.google.android.apps.youtube.music/8.44.52 (Linux; U; Android 14; en_US)',
        );
        req.headers.set('X-YouTube-Client-Name', '21');
        req.headers.set('X-YouTube-Client-Version', '8.44.52');
      } else {
        req.headers.set(
          'User-Agent',
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
        );
        req.headers.set('Origin', 'https://music.youtube.com');
        req.headers.set('Referer', 'https://music.youtube.com/');
        req.headers.set('X-YouTube-Client-Name', '67');
        req.headers.set('X-YouTube-Client-Version', '1.20261101.01.00');
      }

      req.add(utf8.encode(jsonEncode(payload)));
      final res = await req.close().timeout(const Duration(seconds: 9));
      if (res.statusCode != 200) return null;

      final raw = await res.transform(utf8.decoder).join();
      return jsonDecode(raw);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static void _collectMusicItems(
    dynamic node,
    List<YoinTrack> out,
    Set<String> seenIds,
  ) {
    if (out.length >= 25) return;
    if (node is Map) {
      final renderer = node['musicResponsiveListItemRenderer'];
      if (renderer is Map) {
        final track = _parseResponsiveItem(renderer);
        if (track != null && seenIds.add(track.path)) {
          out.add(track);
        }
      }
      final card = node['musicCardShelfRenderer'];
      if (card is Map) {
        final top = _parseTopCard(card);
        if (top != null && seenIds.add(top.path)) {
          out.insert(0, top);
        }
      }
      for (final val in node.values) {
        if (val is Map || val is List) {
          _collectMusicItems(val, out, seenIds);
        }
      }
    } else if (node is List) {
      for (final item in node) {
        if (item is Map || item is List) {
          _collectMusicItems(item, out, seenIds);
        }
      }
    }
  }

  static YoinTrack? _parseTopCard(Map card) {
    final videoId = _findFirstVideoId(card['onTap']) ??
        _findFirstVideoId(card['title']) ??
        _findFirstVideoId(card['buttons']);
    if (videoId == null || videoId.length != 11) return null;

    final title = _readRunsText(card['title']);
    if (title.isEmpty) return null;

    final subtitleParts = _extractCleanParts(card['subtitle']);
    final duration = _pickDuration(subtitleParts);
    final artist = _pickArtist(subtitleParts);
    final art = _upgradeArtUrl(_findBestThumbnailUrl(card['thumbnail']), videoId);

    return YoinTrack(
      path: 'yoin_stream://yt/$videoId',
      title: title,
      extension: duration != null ? 'YTM • $duration' : 'YT MUSIC',
      isVideo: false,
      folderPath: 'YT Music',
      isStream: true,
      artistOverride: artist ?? 'YouTube Music',
      remoteArtUrl: art,
      streamQuery: '${artist ?? ''} $title'.trim(),
    );
  }

  static YoinTrack? _parseResponsiveItem(Map item) {
    final playlistData = item['playlistItemData'];
    var videoId =
        (playlistData is Map) ? playlistData['videoId'] as String? : null;
    videoId ??= _findFirstVideoId(item['overlay']);
    videoId ??= _findFirstVideoId(item['flexColumns']);
    if (videoId == null || videoId.length != 11) return null;

    final flex = item['flexColumns'];
    if (flex is! List || flex.isEmpty) return null;

    final firstCol = flex.first;
    final title = (firstCol is Map)
        ? _readRunsText(
            (firstCol['musicResponsiveListItemFlexColumnRenderer'] as Map?)?['text'],
          )
        : '';
    if (title.isEmpty) return null;

    final metaParts = <String>[];
    for (var i = 1; i < flex.length; i++) {
      final col = flex[i];
      if (col is Map) {
        final colRenderer = col['musicResponsiveListItemFlexColumnRenderer'];
        if (colRenderer is Map) {
          metaParts.addAll(_extractCleanParts(colRenderer['text']));
        }
      }
    }

    final duration = _pickDuration(metaParts);
    final artist = _pickArtist(metaParts);
    final art = _upgradeArtUrl(_findBestThumbnailUrl(item['thumbnail']), videoId);

    return YoinTrack(
      path: 'yoin_stream://yt/$videoId',
      title: title,
      extension: duration != null ? 'YTM • $duration' : 'YT MUSIC',
      isVideo: false,
      folderPath: 'YT Music',
      isStream: true,
      artistOverride: artist ?? 'YouTube Music',
      remoteArtUrl: art,
      streamQuery: '${artist ?? ''} $title'.trim(),
    );
  }

  static void _collectPlaylistPanelItems(
    dynamic node,
    List<YoinTrack> out,
    Set<String> seenIds,
  ) {
    if (out.length >= 15) return;
    if (node is Map) {
      final vr = node['playlistPanelVideoRenderer'];
      if (vr is Map) {
        final videoId = vr['videoId'] as String?;
        if (videoId != null && videoId.length == 11 && seenIds.add(videoId)) {
          final title = _readRunsText(vr['title']);
          final parts = _extractCleanParts(vr['longBylineText']);
          final artist = _pickArtist(parts) ?? _readRunsText(vr['shortBylineText']);
          final duration = _readRunsText(vr['lengthText']);
          final art = _upgradeArtUrl(_findBestThumbnailUrl(vr['thumbnail']), videoId);
          if (title.isNotEmpty) {
            out.add(YoinTrack(
              path: 'yoin_stream://yt/$videoId',
              title: title,
              extension: duration.isNotEmpty ? 'YTM • $duration' : 'YT MUSIC',
              isVideo: false,
              folderPath: 'YT Music Radio',
              isStream: true,
              artistOverride: artist.isNotEmpty ? artist : 'YouTube Music',
              remoteArtUrl: art,
              streamQuery: '$artist $title'.trim(),
            ));
          }
        }
      }
      for (final val in node.values) {
        if (val is Map || val is List) {
          _collectPlaylistPanelItems(val, out, seenIds);
        }
      }
    } else if (node is List) {
      for (final item in node) {
        if (item is Map || item is List) {
          _collectPlaylistPanelItems(item, out, seenIds);
        }
      }
    }
  }

  static String? _findLyricsBrowseId(dynamic node) {
    if (node is Map) {
      final bid = node['browseId'];
      if (bid is String && bid.startsWith('MPLYt')) return bid;
      for (final val in node.values) {
        if (val is Map || val is List) {
          final found = _findLyricsBrowseId(val);
          if (found != null) return found;
        }
      }
    } else if (node is List) {
      for (final item in node) {
        if (item is Map || item is List) {
          final found = _findLyricsBrowseId(item);
          if (found != null) return found;
        }
      }
    }
    return null;
  }

  static List<YtMusicLyricEntry> _extractTimedLyrics(dynamic node) {
    final out = <YtMusicLyricEntry>[];
    void walk(dynamic cur) {
      if (out.isNotEmpty) return;
      if (cur is Map) {
        final timed = cur['timedLyricsData'];
        if (timed is List && timed.isNotEmpty) {
          for (final item in timed) {
            if (item is! Map) continue;
            final line = (item['lyricLine'] as String?)?.trim() ?? '';
            final cue = item['cueRange'];
            if (line.isEmpty || cue is! Map) continue;
            final rawMs = cue['startTimeMilliseconds'];
            final startMs = rawMs is int
                ? rawMs
                : int.tryParse(rawMs?.toString() ?? '');
            if (startMs != null) {
              out.add(YtMusicLyricEntry(
                start: Duration(milliseconds: startMs),
                text: line,
              ));
            }
          }
          return;
        }
        for (final val in cur.values) {
          if (val is Map || val is List) walk(val);
        }
      } else if (cur is List) {
        for (final item in cur) {
          if (item is Map || item is List) walk(item);
        }
      }
    }

    walk(node);
    out.sort((a, b) => a.start.compareTo(b.start));
    return out;
  }

  static List<YtMusicLyricEntry> _extractPlainLyrics(dynamic node) {
    String? foundText;
    void walk(dynamic cur) {
      if (foundText != null) return;
      if (cur is Map) {
        final shelf = cur['musicDescriptionShelfRenderer'];
        if (shelf is Map) {
          final text = _readRunsText(shelf['description']);
          if (text.length > 20) {
            foundText = text;
            return;
          }
        }
        for (final val in cur.values) {
          if (val is Map || val is List) walk(val);
        }
      } else if (cur is List) {
        for (final item in cur) {
          if (item is Map || item is List) walk(item);
        }
      }
    }

    walk(node);
    if (foundText == null) return const [];
    final out = <YtMusicLyricEntry>[];
    for (final rawLine in foundText!.split(RegExp(r'\r?\n'))) {
      final t = rawLine.trim();
      if (t.isNotEmpty) {
        out.add(YtMusicLyricEntry(start: Duration.zero, text: t));
      }
    }
    return out;
  }

  static String? _findFirstVideoId(dynamic node) {
    if (node is Map) {
      final vid = node['videoId'];
      if (vid is String && vid.length == 11) return vid;
      for (final val in node.values) {
        if (val is Map || val is List) {
          final found = _findFirstVideoId(val);
          if (found != null) return found;
        }
      }
    } else if (node is List) {
      for (final item in node) {
        if (item is Map || item is List) {
          final found = _findFirstVideoId(item);
          if (found != null) return found;
        }
      }
    }
    return null;
  }

  static String? _findBestThumbnailUrl(dynamic node) {
    String? best;
    void walk(dynamic cur) {
      if (cur is Map) {
        final thumbs = cur['thumbnails'];
        if (thumbs is List && thumbs.isNotEmpty) {
          final last = thumbs.last;
          if (last is Map && last['url'] is String) {
            best = last['url'] as String;
          }
        }
        for (final val in cur.values) {
          if (val is Map || val is List) walk(val);
        }
      } else if (cur is List) {
        for (final item in cur) {
          if (item is Map || item is List) walk(item);
        }
      }
    }

    walk(node);
    return best;
  }

  static String _upgradeArtUrl(String? rawUrl, String videoId) {
    if (rawUrl == null || rawUrl.isEmpty) {
      return 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';
    }
    if (rawUrl.contains('googleusercontent.com') ||
        rawUrl.contains('ggpht.com')) {
      return rawUrl.replaceAll(
        RegExp(r'=w\d+-h\d+[^\s]*'),
        '=w544-h544-l90-rj',
      );
    }
    return rawUrl;
  }

  static String _readRunsText(dynamic field) {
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

  static List<String> _extractCleanParts(dynamic field) {
    final parts = <String>[];
    if (field is Map && field['runs'] is List) {
      for (final r in field['runs'] as List) {
        if (r is Map && r['text'] is String) {
          final t = (r['text'] as String).trim();
          if (t.isNotEmpty && t != '•' && t != '&' && t != ',') {
            parts.add(t);
          }
        }
      }
    }
    return parts;
  }

  static String? _pickDuration(List<String> parts) {
    final durRe = RegExp(r'^\d{1,2}:\d{2}(?::\d{2})?$');
    for (final p in parts.reversed) {
      if (durRe.hasMatch(p)) return p;
    }
    return null;
  }

  static String? _pickArtist(List<String> parts) {
    final durRe = RegExp(r'^\d{1,2}:\d{2}(?::\d{2})?$');
    const skip = {'song', 'video', 'single', 'ep', 'album', 'podcast', 'episode'};
    for (final p in parts) {
      final low = p.toLowerCase();
      if (skip.contains(low)) continue;
      if (durRe.hasMatch(p)) continue;
      if (low.contains('plays') || low.contains('views')) continue;
      return p;
    }
    return null;
  }

  // Albums-only filter protobuf param for YouTube Music WEB_REMIX search
  static const _albumsFilterParam = 'EgWKAQIYAWoKEAkQBRAKEAMQBA%3D%3D';

  /// Searches YouTube Music Albums and returns up to [limit] full official tracklists.
  static Future<List<YtMusicAlbumResult>> searchAlbumsWithTracklists(
    String query, {
    int limit = 3,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const [];

    final json = await _postInnertube(
      'https://music.youtube.com/youtubei/v1/search?prettyPrint=false',
      {
        'context': {'client': _webRemixClient},
        'query': q,
        'params': _albumsFilterParam,
      },
      useAndroidMusicHeaders: false,
    );
    if (json == null) return const [];

    final browseIds = <String>[];
    final seen = <String>{};
    _collectAlbumBrowseIds(json, browseIds, seen);

    final out = <YtMusicAlbumResult>[];
    for (final bid in browseIds.take(limit)) {
      final album = await fetchAlbumByBrowseId(bid);
      if (album != null && album.trackTitles.isNotEmpty) {
        out.add(album);
      }
    }
    return out;
  }

  static Future<YtMusicAlbumResult?> fetchAlbumByBrowseId(
    String browseId,
  ) async {
    final json = await _postInnertube(
      'https://music.youtube.com/youtubei/v1/browse?prettyPrint=false',
      {
        'context': {'client': _webRemixClient},
        'browseId': browseId,
      },
      useAndroidMusicHeaders: false,
    );
    if (json == null) return null;

    var albumTitle = 'Album';
    var artistName = '';
    String? artUrl;
    final titles = <String>[];

    void walkHeader(dynamic node) {
      if (node is Map) {
        final hdr = node['musicResponsiveHeaderRenderer'] ??
            node['musicDetailHeaderRenderer'];
        if (hdr is Map) {
          final t = _readRunsText(hdr['title']);
          if (t.isNotEmpty) albumTitle = t;
          final strap = _readRunsText(hdr['straplineTextOne']);
          if (strap.isNotEmpty) {
            artistName = strap;
          } else {
            final subParts = _extractCleanParts(hdr['subtitle']);
            artistName = _pickArtist(subParts) ?? artistName;
          }
          final rawThumb = _findBestThumbnailUrl(hdr['thumbnail']);
          if (rawThumb != null && rawThumb.isNotEmpty) {
            artUrl = _upgradeArtUrl(rawThumb, browseId);
          }
        }
        final item = node['musicResponsiveListItemRenderer'];
        if (item is Map) {
          final flex = item['flexColumns'];
          if (flex is List && flex.isNotEmpty && flex.first is Map) {
            final col = (flex.first
                as Map)['musicResponsiveListItemFlexColumnRenderer'];
            if (col is Map) {
              final trackTitle = _readRunsText(col['text']);
              if (trackTitle.isNotEmpty) titles.add(trackTitle);
            }
          }
        }
        for (final v in node.values) {
          if (v is Map || v is List) walkHeader(v);
        }
      } else if (node is List) {
        for (final v in node) {
          if (v is Map || v is List) walkHeader(v);
        }
      }
    }

    walkHeader(json);
    if (titles.isEmpty) return null;
    return YtMusicAlbumResult(
      browseId: browseId,
      albumTitle: albumTitle,
      artistName: artistName,
      trackTitles: titles,
      artworkUrl: artUrl,
    );
  }

  static void _collectAlbumBrowseIds(
    dynamic node,
    List<String> out,
    Set<String> seen,
  ) {
    if (out.length >= 6) return;
    if (node is Map) {
      final bid = node['browseId'];
      if (bid is String && bid.startsWith('MPREb_') && seen.add(bid)) {
        out.add(bid);
      }
      for (final v in node.values) {
        if (v is Map || v is List) _collectAlbumBrowseIds(v, out, seen);
      }
    } else if (node is List) {
      for (final v in node) {
        if (v is Map || v is List) _collectAlbumBrowseIds(v, out, seen);
      }
    }
  }
}