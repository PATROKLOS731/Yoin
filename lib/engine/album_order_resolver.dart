import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'folder_scanner.dart';
import 'folder_sort_store.dart';
import 'media_name_cleaner.dart';
import 'yoin_db.dart';
import 'yt_music_client.dart';

typedef IntList = List<int>;
typedef StrMap = Map<String, String>;

class _OfficialTrack {
  const _OfficialTrack({
    required this.title,
    required this.normTitle,
    required this.code,
  });

  final String title;
  final String normTitle;
  final int code;
}

class _OfficialAlbum {
  const _OfficialAlbum({
    required this.albumTitle,
    required this.artistName,
    required this.tracks,
    required this.source,
    this.artworkUrl,
    this.cacheId = 'album',
  });

  final String albumTitle;
  final String artistName;
  final List<_OfficialTrack> tracks;
  final String source;
  final String? artworkUrl;
  final String cacheId;
}

class _SongVoteHit {
  const _SongVoteHit({
    required this.collectionId,
    required this.collectionName,
    required this.artistName,
  });

  final int collectionId;
  final String collectionName;
  final String artistName;
}

class AlbumOrderResolver {
  static Future<SavedAlbumOrder?> resolveForFolder({
    required String folderName,
    required List<YoinTrack> tracks,
    required OverrideMap overrides,
    String? customQuery,
  }) async {
    final audioTracks = tracks.where((t) => !t.isVideo).toList();
    if (audioTracks.isEmpty) return null;

    final localNorms = <String, String>{};
    final artistVotes = <String, int>{};

    for (final t in audioTracks) {
      final parsed = MediaNameCleaner.parse(t.title);
      final rawTitle = overrides[t.path]?.customTitle ??
          (t.artistOverride != null ? t.title : parsed.title);
      localNorms[t.path] = _normalizeTitle(rawTitle);

      final artist =
          overrides[t.path]?.customArtist ?? t.artistOverride ?? parsed.artist;
      if (artist != null && artist.trim().length >= 2) {
        final primary = artist
            .trim()
            .split(RegExp(r'\s*(?:,|&|\bfeat\.?|\bft\.?|\bx\b)\s*', caseSensitive: false))
            .first
            .trim();
        final key = primary.length >= 2 ? primary : artist.trim();
        artistVotes[key] = (artistVotes[key] ?? 0) + 1;
      }
    }

    String? dominantArtist;
    if (artistVotes.isNotEmpty) {
      final sortedArtists = artistVotes.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      dominantArtist = sortedArtists.first.key;
    }

    final cleanedFolder = _cleanFolderForSearch(folderName);
    final normFolder = _normalizeTitle(cleanedFolder);
    final manualQ = customQuery?.trim() ?? '';
    // Reject mixed multi-artist playlists automatically unless user pasted a manual query/URL
    if (manualQ.isEmpty && audioTracks.length >= 5 && artistVotes.length >= 4) {
      final totalVoted = artistVotes.values.fold<int>(0, (a, b) => a + b);
      final topVotes = artistVotes.values.reduce((a, b) => a > b ? a : b);
      if (totalVoted > 0 && (topVotes / totalVoted) < 0.30) {
        return null;
      }
    }

    // Require genuine album coverage (>= 55% of tracks, min 3 for 3+ track folders)
    final isDirectLink =
        manualQ.contains('music.apple.com') || manualQ.contains('spotify.com/album/');
    final minNeeded = isDirectLink
        ? (audioTracks.length <= 2 ? 1 : 2)
        : (audioTracks.length <= 2
            ? audioTracks.length
            : (audioTracks.length * 0.55).ceil().clamp(3, audioTracks.length));

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 9);
    try {
      SavedAlbumOrder? bestMatch;
      _OfficialAlbum? bestAlbumMeta;
      var bestScore = 0.0;

      void consider(_OfficialAlbum? album) {
        if (album == null || album.tracks.isEmpty) return;
        final scored = _matchAlbumToLocal(album, audioTracks, localNorms);
        if (scored != null && scored.score > bestScore) {
          bestScore = scored.score;
          bestMatch = scored.order;
          bestAlbumMeta = album;
        }
      }

      // 0. Direct URL pasted (Apple Music or Spotify album link)? Instant deterministic lookup!
      final directAppleId = _extractAppleAlbumId(manualQ);
      if (directAppleId != null) {
        consider(await _lookupItunesAlbum(client, directAppleId, country: 'IN') ??
            await _lookupItunesAlbum(client, directAppleId, country: 'US'));
      }
      if (bestMatch == null && manualQ.contains('spotify.com/album/')) {
        consider(await _lookupSpotifyAlbum(client, manualQ));
      }

      // 1. Track-Fingerprint Voting FIRST (most accurate when folder has no artist tag, e.g. "maaz")
      if (bestMatch == null || bestMatch!.matchedCount < minNeeded) {
        final rankedSamples = audioTracks
            .where((t) => (localNorms[t.path]?.length ?? 0) >= 4)
            .toList()
          ..sort((a, b) => (localNorms[b.path]?.length ?? 0)
              .compareTo(localNorms[a.path]?.length ?? 0));

        final scoreByCid = <int, double>{};
        final context =
            manualQ.isNotEmpty && !manualQ.contains('http')
                ? manualQ
                : (dominantArtist ?? cleanedFolder);

        for (final sample in rankedSamples.take(3)) {
          final qTitle = localNorms[sample.path]!;
          final queries = <String>[
            if (context.length >= 2 && !qTitle.contains(context.toLowerCase()))
              '$context $qTitle',
            qTitle,
          ];
          for (final q in queries) {
            final hits =
                await _searchItunesSongHits(client, q, country: 'IN');
            for (final h in hits) {
              var pts = 2.0;
              final normCol = _normalizeTitle(h.collectionName);
              if (normFolder.isNotEmpty &&
                  (normCol == normFolder ||
                      normCol.contains(normFolder) ||
                      normFolder.contains(normCol))) {
                pts += 5.0; // Huge boost when collection name matches folder!
              }
              scoreByCid[h.collectionId] =
                  (scoreByCid[h.collectionId] ?? 0.0) + pts;
            }
            if (hits.isNotEmpty) break;
          }
        }

        // Also include direct iTunes album search hits (scored lower than multi-track fingerprint votes)
        final directTerm =
            (manualQ.isNotEmpty && !manualQ.contains('http'))
                ? manualQ
                : (dominantArtist != null &&
                        !cleanedFolder
                            .toLowerCase()
                            .contains(dominantArtist.toLowerCase())
                    ? '$dominantArtist $cleanedFolder'
                    : cleanedFolder);

        if (directTerm.length >= 2) {
          final directIds =
              await _searchItunesAlbumIds(client, directTerm, country: 'IN');
          for (var i = 0; i < directIds.length; i++) {
            final id = directIds[i];
            scoreByCid[id] =
                (scoreByCid[id] ?? 0.0) + (3.0 - i * 0.25).clamp(0.5, 3.0);
          }
        }

        final sortedCids = scoreByCid.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));

        // Only lookup TOP 4 candidates so Apple API never rate-limits!
        for (final entry in sortedCids.take(4)) {
          var album = await _lookupItunesAlbum(client, entry.key, country: 'IN');
          album ??= await _lookupItunesAlbum(client, entry.key, country: 'US');
          consider(album);
          if (bestMatch != null &&
              bestMatch!.matchedCount >= (audioTracks.length * 0.75).ceil()) {
            break;
          }
        }
      }

      // 2. YouTube Music Official Album Fallback (MPREb_ — immune to Apple rate-limits & has ALL DHH/Marathi/Indie!)
      if (bestMatch == null || bestMatch!.matchedCount < minNeeded) {
        final longestTrack = audioTracks
            .map((t) => localNorms[t.path] ?? '')
            .where((s) => s.length >= 4)
            .toList()
          ..sort((a, b) => b.length.compareTo(a.length));

        final ytmQueries = <String>[
          if (manualQ.isNotEmpty && !manualQ.contains('http')) manualQ,
          if (cleanedFolder.isNotEmpty && longestTrack.isNotEmpty)
            '$cleanedFolder ${longestTrack.first}',
          if (cleanedFolder.length >= 2) cleanedFolder,
        ];

        for (final q in ytmQueries.toSet()) {
          final albums = await YtMusicClient.searchAlbumsWithTracklists(
            q,
            limit: 3,
          );
          for (final a in albums) {
            final official = _OfficialAlbum(
              albumTitle: a.albumTitle,
              artistName: a.artistName,
              source: 'YT Music',
              artworkUrl: a.artworkUrl,
              cacheId: a.browseId,
              tracks: [
                for (var i = 0; i < a.trackTitles.length; i++)
                  _OfficialTrack(
                    title: a.trackTitles[i],
                    normTitle: _normalizeTitle(a.trackTitles[i]),
                    code: i + 1,
                  ),
              ],
            );
            consider(official);
          }
          if (bestMatch != null &&
              bestMatch!.matchedCount >= (audioTracks.length * 0.7).ceil()) {
            break;
          }
        }
      }

      // 3. MusicBrainz fallback
      final mbTerm =
          (manualQ.isNotEmpty && !manualQ.contains('http')) ? manualQ : cleanedFolder;
      if ((bestMatch == null || bestMatch!.matchedCount < minNeeded) &&
          mbTerm.length >= 2) {
        consider(await _lookupMusicBrainzAlbum(client, mbTerm, dominantArtist));
      }

      if (bestMatch == null || bestMatch!.matchedCount < minNeeded) {
        return null;
      }

      // 4. Download official hi-res album cover offline
      String? localCoverPath;
      if (bestAlbumMeta?.artworkUrl != null) {
        localCoverPath = await _downloadAlbumCover(
          client,
          bestAlbumMeta!.artworkUrl!,
          bestAlbumMeta!.cacheId,
        );
      }

      return SavedAlbumOrder(
        albumTitle: bestMatch!.albumTitle,
        artistName: bestMatch!.artistName,
        trackCodes: bestMatch!.trackCodes,
        matchedCount: bestMatch!.matchedCount,
        source: bestMatch!.source,
        coverPath: localCoverPath,
      );
    } finally {
      client.close(force: true);
    }
  }

  static int? _extractAppleAlbumId(String input) {
    final m = RegExp(r'music\.apple\.com/[^/]+/album/[^/]+/(\d+)')
        .firstMatch(input);
    if (m != null) return int.tryParse(m.group(1)!);
    return null;
  }

  static Future<_OfficialAlbum?> _lookupSpotifyAlbum(
    HttpClient client,
    String rawUrl,
  ) async {
    final m = RegExp(r'spotify\.com/(?:intl-[a-z]+/)?album/([a-zA-Z0-9]+)')
        .firstMatch(rawUrl);
    if (m == null) return null;
    final id = m.group(1)!;
    try {
      final req = await client
          .getUrl(Uri.parse('https://open.spotify.com/embed/album/$id'));
      req.headers.set('User-Agent', 'Mozilla/5.0');
      final res = await req.close().timeout(const Duration(seconds: 9));
      if (res.statusCode != 200) return null;
      final html = await res.transform(utf8.decoder).join();
      final next = RegExp(
        r'<script id="__NEXT_DATA__" type="application/json">(.*?)</script>',
        dotAll: true,
      ).firstMatch(html);
      if (next == null) return null;
      final root = jsonDecode(next.group(1)!) as Map<String, dynamic>;
      final entity = (((root['props'] as Map?)?['pageProps'] as Map?)?['state']
              as Map?)?['data']?['entity'] as Map?;
      if (entity == null) return null;

      final albumTitle =
          (entity['name'] as String?) ?? (entity['title'] as String?) ?? 'Album';
      var artistName = '';
      final trackList = (entity['trackList'] as List?) ?? const [];
      final tracks = <_OfficialTrack>[];
      for (var i = 0; i < trackList.length; i++) {
        final item = trackList[i];
        if (item is! Map) continue;
        final t = (item['title'] as String?)?.trim() ?? '';
        if (artistName.isEmpty && item['subtitle'] is String) {
          artistName = (item['subtitle'] as String).trim();
        }
        if (t.isNotEmpty) {
          tracks.add(_OfficialTrack(
            title: t,
            normTitle: _normalizeTitle(t),
            code: i + 1,
          ));
        }
      }
      String? cover;
      final visual = entity['visualIdentity'] as Map?;
      final images = visual?['image'] as List?;
      if (images != null && images.isNotEmpty && images.first is Map) {
        cover = (images.first as Map)['url'] as String?;
      }
      if (tracks.isEmpty) return null;
      return _OfficialAlbum(
        albumTitle: albumTitle,
        artistName: artistName,
        tracks: tracks,
        source: 'Spotify',
        artworkUrl: cover,
        cacheId: 'sp_$id',
      );
    } catch (_) {
      return null;
    }
  }

  static Future<String?> _downloadAlbumCover(
    HttpClient client,
    String url,
    String cacheId,
  ) async {
    try {
      final support = await getApplicationSupportDirectory();
      final dir = Directory(p.join(support.path, 'yoin_album_covers'));
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final safeId = cacheId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final file = File(p.join(dir.path, 'album_$safeId.jpg'));
      if (file.existsSync() && file.lengthSync() > 2000) {
        return file.path;
      }

      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close().timeout(const Duration(seconds: 9));
      if (res.statusCode != 200) return null;
      final builder = BytesBuilder(copy: false);
      await for (final chunk in res) {
        builder.add(chunk);
      }
      final bytes = builder.takeBytes();
      if (bytes.length < 1000) return null;
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  static Future<IntList> _searchItunesAlbumIds(
    HttpClient client,
    String query, {
    required String country,
  }) async {
    try {
      final uri = Uri.https('itunes.apple.com', '/search', {
        'term': query,
        'country': country,
        'media': 'music',
        'entity': 'album',
        'limit': '8',
      });
      final req = await client.getUrl(uri);
      final res = await req.close().timeout(const Duration(seconds: 7));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(await res.transform(utf8.decoder).join());
      final list = (decoded is Map) ? decoded['results'] : null;
      if (list is! List) return const [];
      return list
          .whereType()
          .map((m) => (m['collectionId'] as num?)?.toInt())
          .whereType<int>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<List<_SongVoteHit>> _searchItunesSongHits(
    HttpClient client,
    String query, {
    required String country,
  }) async {
    try {
      final uri = Uri.https('itunes.apple.com', '/search', {
        'term': query,
        'country': country,
        'media': 'music',
        'entity': 'song',
        'limit': '8',
      });
      final req = await client.getUrl(uri);
      final res = await req.close().timeout(const Duration(seconds: 7));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(await res.transform(utf8.decoder).join());
      final list = (decoded is Map) ? decoded['results'] : null;
      if (list is! List) return const [];
      final out = <_SongVoteHit>[];
      final seen = <int>{};
      for (final item in list) {
        if (item is! Map) continue;
        final cid = (item['collectionId'] as num?)?.toInt();
        if (cid == null || cid <= 0 || !seen.add(cid)) continue;
        out.add(_SongVoteHit(
          collectionId: cid,
          collectionName: (item['collectionName'] as String?) ?? '',
          artistName: (item['artistName'] as String?) ?? '',
        ));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  static Future<_OfficialAlbum?> _lookupItunesAlbum(
    HttpClient client,
    int collectionId, {
    required String country,
  }) async {
    try {
      final uri = Uri.https('itunes.apple.com', '/lookup', {
        'id': '$collectionId',
        'country': country,
        'entity': 'song',
        'limit': '200',
      });
      final req = await client.getUrl(uri);
      final res = await req.close().timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(await res.transform(utf8.decoder).join());
      final list = (decoded is Map) ? decoded['results'] : null;
      if (list is! List || list.isEmpty) return null;

      String albumTitle = 'Album';
      String artistName = '';
      String? artUrl;
      final tracks = <_OfficialTrack>[];

      for (final item in list) {
        if (item is! Map) continue;
        final wrapper = item['wrapperType'] as String?;
        if (wrapper == 'collection') {
          albumTitle = (item['collectionName'] as String?) ?? albumTitle;
          artistName = (item['artistName'] as String?) ?? artistName;
          final rawArt = (item['artworkUrl100'] as String?) ??
              (item['artworkUrl60'] as String?);
          if (rawArt != null && rawArt.isNotEmpty) {
            artUrl = rawArt
                .replaceAll('100x100bb', '600x600bb')
                .replaceAll('60x60bb', '600x600bb');
          }
        } else if (wrapper == 'track') {
          final tName = (item['trackName'] as String?)?.trim() ?? '';
          final tNum = (item['trackNumber'] as num?)?.toInt() ?? 0;
          final dNum = (item['discNumber'] as num?)?.toInt() ?? 1;
          if (artUrl == null) {
            final rawArt = item['artworkUrl100'] as String?;
            if (rawArt != null && rawArt.isNotEmpty) {
              artUrl = rawArt.replaceAll('100x100bb', '600x600bb');
            }
          }
          if (tName.isEmpty || tNum <= 0) continue;
          final code = dNum <= 1 ? tNum : dNum * 1000 + tNum;
          tracks.add(_OfficialTrack(
            title: tName,
            normTitle: _normalizeTitle(tName),
            code: code,
          ));
        }
      }

      if (tracks.isEmpty) return null;
      return _OfficialAlbum(
        albumTitle: albumTitle,
        artistName: artistName,
        tracks: tracks,
        source: 'iTunes ($country)',
        artworkUrl: artUrl,
        cacheId: '$collectionId',
      );
    } catch (_) {
      return null;
    }
  }

  static Future<_OfficialAlbum?> _lookupMusicBrainzAlbum(
    HttpClient client,
    String albumName,
    String? artist,
  ) async {
    try {
      final q = artist != null
          ? 'release:"$albumName" AND artist:"$artist"'
          : 'release:"$albumName"';
      final searchUri = Uri.https('musicbrainz.org', '/ws/2/release/', {
        'query': q,
        'fmt': 'json',
        'limit': '2',
      });
      final sReq = await client.getUrl(searchUri);
      sReq.headers.set('User-Agent', 'YoinPlayer/1.0 (https://github.com/yoin)');
      final sRes = await sReq.close().timeout(const Duration(seconds: 8));
      if (sRes.statusCode != 200) return null;

      final sJson = jsonDecode(await sRes.transform(utf8.decoder).join());
      final releases = (sJson is Map) ? sJson['releases'] : null;
      if (releases is! List || releases.isEmpty || releases.first is! Map) {
        return null;
      }

      final first = releases.first as Map;
      final mbid = first['id'] as String?;
      if (mbid == null || mbid.isEmpty) return null;

      final relUri = Uri.https('musicbrainz.org', '/ws/2/release/$mbid', {
        'inc': 'recordings+artist-credits',
        'fmt': 'json',
      });
      final rReq = await client.getUrl(relUri);
      rReq.headers.set('User-Agent', 'YoinPlayer/1.0 (https://github.com/yoin)');
      final rRes = await rReq.close().timeout(const Duration(seconds: 8));
      if (rRes.statusCode != 200) return null;

      final rJson = jsonDecode(await rRes.transform(utf8.decoder).join());
      if (rJson is! Map) return null;

      final albumTitle = (rJson['title'] as String?) ?? albumName;
      var artistName = artist ?? '';
      final credits = rJson['artist-credit'];
      if (credits is List && credits.isNotEmpty && credits.first is Map) {
        artistName = ((credits.first as Map)['name'] as String?) ?? artistName;
      }

      final tracks = <_OfficialTrack>[];
      final media = rJson['media'];
      if (media is List) {
        for (var d = 0; d < media.length; d++) {
          final disc = media[d];
          if (disc is! Map) continue;
          final discNo = (disc['position'] as num?)?.toInt() ?? (d + 1);
          final list = disc['tracks'];
          if (list is! List) continue;
          for (var i = 0; i < list.length; i++) {
            final item = list[i];
            if (item is! Map) continue;
            final title = (item['title'] as String?)?.trim() ?? '';
            final pos = (item['position'] as num?)?.toInt() ?? (i + 1);
            if (title.isEmpty) continue;
            final code = discNo <= 1 ? pos : discNo * 1000 + pos;
            tracks.add(_OfficialTrack(
              title: title,
              normTitle: _normalizeTitle(title),
              code: code,
            ));
          }
        }
      }

      if (tracks.isEmpty) return null;
      return _OfficialAlbum(
        albumTitle: albumTitle,
        artistName: artistName,
        tracks: tracks,
        source: 'MusicBrainz',
        artworkUrl: 'https://coverartarchive.org/release/$mbid/front-500',
        cacheId: 'mb_$mbid',
      );
    } catch (_) {
      return null;
    }
  }

  static ({SavedAlbumOrder order, double score})? _matchAlbumToLocal(
    _OfficialAlbum album,
    List<YoinTrack> localTracks,
    StrMap localNorms,
  ) {
    final pairs = <({String path, int offIdx, int code, double sim})>[];

    for (final local in localTracks) {
      final ln = localNorms[local.path] ?? '';
      if (ln.isEmpty) continue;
      for (var i = 0; i < album.tracks.length; i++) {
        final off = album.tracks[i];
        final sim = _similarity(ln, off.normTitle);
        if (sim >= 0.68) {
          pairs.add((path: local.path, offIdx: i, code: off.code, sim: sim));
        }
      }
    }

    if (pairs.isEmpty) return null;
    pairs.sort((a, b) => b.sim.compareTo(a.sim));

    final usedLocal = <String>{};
    final usedOfficial = <int>{};
    final assigned = <String, int>{};
    var totalSim = 0.0;

    for (final p in pairs) {
      if (usedLocal.contains(p.path) || usedOfficial.contains(p.offIdx)) {
        continue;
      }
      usedLocal.add(p.path);
      usedOfficial.add(p.offIdx);
      assigned[p.path] = p.code;
      totalSim += p.sim;
    }

    if (assigned.isEmpty) return null;
    return (
      order: SavedAlbumOrder(
        albumTitle: album.albumTitle,
        artistName: album.artistName,
        trackCodes: assigned,
        matchedCount: assigned.length,
        source: album.source,
      ),
      score: assigned.length * 2.5 + totalSim,
    );
  }

  static String _cleanFolderForSearch(String raw) {
    return raw
        .replaceAll(RegExp(r'[_]+'), ' ')
        .replaceAll(
            RegExp(r'^\s*(?:album|ep|lp|ost)\s*[-–:]\s*', caseSensitive: false),
            '')
        .replaceAll(RegExp(r'\[[^\]]*\]|\([^\)]*\)'), ' ')
        .replaceAll(
          RegExp(
              r'\b(flac|mp3|m4a|320kbps|24bit|16bit|web|deluxe|explicit|rip)\b',
              caseSensitive: false),
          ' ',
        )
        .replaceAll(RegExp(r'[^a-zA-Z0-9\u0900-\u097F\u0600-\u06FF\s]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _normalizeTitle(String raw) {
    return raw
        .toLowerCase()
        .replaceAll(RegExp(r'^\s*(?:\[|\()?\d{1,3}(?:\]|\))?[\s._\-]+'), '')
        .replaceAll(
            RegExp(
                r'[\(\[].*?(?:feat|ft|with|prod|remaster|bonus|explicit|clean|version|radio edit|official|audio|video).*?[\)\]]'),
            ' ')
        .replaceAll(RegExp(r'\b(feat|ft)\.?\s+.*$'), '')
        .replaceAll(RegExp(r"['’`]+"), '')
        .replaceAll(RegExp(r'[^a-z0-9\u0900-\u097F\u0600-\u06FF]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static double _similarity(String a, String b) {
    if (a.isEmpty || b.isEmpty) return 0.0;
    if (a == b) return 1.0;

    if (a.length >= 4 && b.length >= 4) {
      if (a.contains(b) || b.contains(a)) {
        final ratio = (a.length < b.length ? a.length : b.length) /
            (a.length > b.length ? a.length : b.length);
        return (0.72 + ratio * 0.25).clamp(0.0, 0.97);
      }
    }

    final ta = a.split(' ').where((w) => w.isNotEmpty).toSet();
    final tb = b.split(' ').where((w) => w.isNotEmpty).toSet();
    if (ta.isEmpty || tb.isEmpty) return 0.0;
    final inter = ta.intersection(tb).length;
    final union = ta.union(tb).length;
    final jaccard = union > 0 ? inter / union : 0.0;

    final dice = _diceBigrams(a, b);
    return jaccard > dice ? jaccard : dice;
  }

  static double _diceBigrams(String a, String b) {
    final s1 = a.replaceAll(' ', '');
    final s2 = b.replaceAll(' ', '');
    if (s1.length < 2 || s2.length < 2) return 0.0;
    final b1 = <String>{};
    final b2 = <String>{};
    for (var i = 0; i < s1.length - 1; i++) {
      b1.add(s1.substring(i, i + 2));
    }
    for (var i = 0; i < s2.length - 1; i++) {
      b2.add(s2.substring(i, i + 2));
    }
    final hits = b1.intersection(b2).length;
    return (2.0 * hits) / (b1.length + b2.length);
  }
}