import 'dart:convert';
import 'dart:io';
import 'folder_scanner.dart';
import 'media_name_cleaner.dart';
import 'yoin_db.dart';

class MetadataEnricher {
  static Future<TrackMetadata?> fetchAndSave(
    YoinTrack track, {
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh) {
      final cached = await YoinDb.getTrackMetadata(track.path);
      if (cached != null && cached.hasDetails) return cached;
    }

    final parsed = MediaNameCleaner.parse(track.title);
    final query = parsed.searchQuery.trim().isNotEmpty
        ? parsed.searchQuery.trim()
        : track.title;

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 7);
    try {
      Map<String, dynamic>? hit =
          await _searchItunes(client, query, country: 'IN');
      hit ??= await _searchItunes(client, query, country: 'US');
      if (hit == null && parsed.title.trim().isNotEmpty && parsed.title != query) {
        hit = await _searchItunes(client, parsed.title.trim(), country: 'IN');
      }
      if (hit == null) return null;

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

  static Future<Map<String, dynamic>?> _searchItunes(
    HttpClient client,
    String term, {
    required String country,
  }) async {
    try {
      final uri = Uri.https('itunes.apple.com', '/search', {
        'term': term,
        'media': 'music',
        'entity': 'song',
        'country': country,
        'limit': '3',
      });
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.userAgentHeader, 'YoinPlayer/1.0');
      final res = await req.close().timeout(const Duration(seconds: 7));
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return null;
      final results = decoded['results'];
      if (results is! List || results.isEmpty) return null;
      final first = results.first;
      return first is Map<String, dynamic> ? first : null;
    } catch (_) {
      return null;
    }
  }
}