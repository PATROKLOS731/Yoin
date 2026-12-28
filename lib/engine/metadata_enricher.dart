import 'dart:convert';
import 'dart:io';
import 'folder_scanner.dart';
import 'media_name_cleaner.dart';
import 'yoin_db.dart';

class MetadataEnricher {
  static final _normRe = RegExp(r'[^a-z0-9\u0900-\u097F\u0600-\u06FF]+');
  static final _spacesRe = RegExp(r'\s+');

  static Set<String> _tokens(String raw) {
    final cleaned = raw
        .toLowerCase()
        .replaceAll(_normRe, ' ')
        .replaceAll(_spacesRe, ' ')
        .trim();
    if (cleaned.isEmpty) return const {};
    return cleaned.split(' ').where((w) => w.isNotEmpty).toSet();
  }

  static double _tokenF1(Set<String> a, Set<String> b) {
    if (a.isEmpty || b.isEmpty) return 0.0;
    final inter = a.intersection(b).length;
    if (inter == 0) return 0.0;
    final prec = inter / b.length;
    final rec = inter / a.length;
    return (2 * prec * rec) / (prec + rec);
  }

  /// Validates that an online metadata hit genuinely corresponds to [track]
  /// so unrelated iTunes search results never overwrite the real title/artist.
  static bool isValidMatch({
    required YoinTrack track,
    required String? candidateTitle,
    required String? candidateArtist,
  }) {
    final candTitle = (candidateTitle ?? '').trim();
    if (candTitle.isEmpty) return false;

    final parsed = MediaNameCleaner.parse(
      track.title,
      knownArtist: track.artistOverride,
    );
    final wantTitleTokens = _tokens(parsed.title);
    final candTitleTokens = _tokens(candTitle);
    if (wantTitleTokens.isEmpty || candTitleTokens.isEmpty) return false;

    final titleF1 = _tokenF1(wantTitleTokens, candTitleTokens);
    final wantInCand = wantTitleTokens.intersection(candTitleTokens).length /
        wantTitleTokens.length;

    final wantArtist = (track.artistOverride ?? parsed.artist ?? '').trim();
    final wantArtistTokens = _tokens(wantArtist);
    final candArtistTokens = _tokens(candidateArtist ?? '');
    final artistOverlap =
        wantArtistTokens.isNotEmpty && candArtistTokens.isNotEmpty
            ? wantArtistTokens.intersection(candArtistTokens).length /
                wantArtistTokens.length
            : -1.0;

    if (artistOverlap >= 0.5) {
      return titleF1 >= 0.50 || wantInCand >= 0.70;
    }

    if (artistOverlap == 0.0) {
      return titleF1 >= 0.85;
    }

    return titleF1 >= 0.65 && wantInCand >= 0.65;
  }

  static bool isCachedMetadataValid(YoinTrack track, TrackMetadata cached) {
    if (cached.source == 'Local File') return true;
    if (cached.officialTitle == null || cached.officialTitle!.trim().isEmpty) {
      return true;
    }
    return isValidMatch(
      track: track,
      candidateTitle: cached.officialTitle,
      candidateArtist: cached.officialArtist,
    );
  }

  static Future<TrackMetadata?> fetchAndSave(
    YoinTrack track, {
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh) {
      final cached = await YoinDb.getTrackMetadata(track.path);
      if (cached != null && cached.hasDetails) {
        if (isCachedMetadataValid(track, cached)) {
          return cached;
        }
      }
    }

    final parsed = MediaNameCleaner.parse(
      track.title,
      knownArtist: track.artistOverride,
    );
    final query = parsed.searchQuery.trim().isNotEmpty
        ? parsed.searchQuery.trim()
        : track.title;

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 7);
    try {
      Map<String, dynamic>? hit =
          await _searchItunesBest(client, query, track: track, country: 'IN');
      hit ??=
          await _searchItunesBest(client, query, track: track, country: 'US');
      if (hit == null &&
          parsed.title.trim().isNotEmpty &&
          parsed.title.trim() != query) {
        hit = await _searchItunesBest(
          client,
          parsed.title.trim(),
          track: track,
          country: 'IN',
        );
      }

      if (hit == null) {
        final existing = await YoinDb.getTrackMetadata(track.path);
        if (existing != null && !isCachedMetadataValid(track, existing)) {
          final cleanLocal = TrackMetadata(
            path: track.path,
            officialTitle: null,
            officialArtist: null,
            album: null,
            genre: null,
            releaseDate: null,
            releaseYear: null,
            trackNumber: null,
            source: 'Local File',
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          );
          await YoinDb.saveTrackMetadata(cleanLocal);
          return cleanLocal;
        }
        return null;
      }

      final rawDate = (hit['releaseDate'] as String?) ?? '';
      String? releaseDate;
      int? releaseYear;
      if (rawDate.length >= 10) {
        releaseDate = rawDate.substring(0, 10);
        releaseYear = int.tryParse(rawDate.substring(0, 4));
      } else if (rawDate.length >= 4) {
        releaseDate = rawDate.substring(0, 4);
        releaseYear = int.tryParse(releaseDate);
      }

      final meta = TrackMetadata(
        path: track.path,
        releaseDate: releaseDate,
        releaseYear: releaseYear,
        album: (hit['collectionName'] as String?)?.trim(),
        genre: (hit['primaryGenreName'] as String?)?.trim(),
        trackNumber: (hit['trackNumber'] as num?)?.toInt(),
        officialTitle: (hit['trackName'] as String?)?.trim(),
        officialArtist: (hit['artistName'] as String?)?.trim(),
        source: 'iTunes',
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      );

      await YoinDb.saveTrackMetadata(meta);
      return meta;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<Map<String, dynamic>?> _searchItunesBest(
    HttpClient client,
    String term, {
    required YoinTrack track,
    required String country,
  }) async {
    try {
      final uri = Uri.https('itunes.apple.com', '/search', {
        'term': term,
        'media': 'music',
        'entity': 'song',
        'country': country,
        'limit': '8',
      });
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.userAgentHeader, 'YoinPlayer/2.0');
      final res = await req.close().timeout(const Duration(seconds: 7));
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return null;
      final results = decoded['results'];
      if (results is! List || results.isEmpty) return null;

      final parsed = MediaNameCleaner.parse(
        track.title,
        knownArtist: track.artistOverride,
      );
      final wantTitleTokens = _tokens(parsed.title);
      final wantArtistTokens =
          _tokens((track.artistOverride ?? parsed.artist ?? '').trim());

      Map<String, dynamic>? best;
      double bestScore = -1.0;

      for (final item in results) {
        if (item is! Map<String, dynamic>) continue;
        final cTitle = (item['trackName'] as String?)?.trim();
        final cArtist = (item['artistName'] as String?)?.trim();
        if (!isValidMatch(
          track: track,
          candidateTitle: cTitle,
          candidateArtist: cArtist,
        )) {
          continue;
        }
        final tScore = _tokenF1(wantTitleTokens, _tokens(cTitle ?? ''));
        final aScore = wantArtistTokens.isNotEmpty
            ? _tokenF1(wantArtistTokens, _tokens(cArtist ?? ''))
            : 0.0;
        final total = tScore * 0.72 + aScore * 0.28;
        if (total > bestScore) {
          bestScore = total;
          best = item;
        }
      }
      return best;
    } catch (_) {
      return null;
    }
  }
}
