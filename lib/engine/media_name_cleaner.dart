class ParsedTrackName {
  const ParsedTrackName({
    required this.title,
    this.artist,
    required this.searchQuery,
  });

  final String title;
  final String? artist;
  final String searchQuery;
}

class MediaNameCleaner {
  static final _noiseRe = RegExp(
    r'\b(official\s*(music\s*)?(video|audio|lyric(s|al)?)|full\s*(video\s*)?song|lyric(s|al)?\s*video|music\s*video|video\s*song|audio\s*only|hq|hd|4k|uhd|320\s*kbps|128\s*kbps|256\s*kbps|mp3|flac|m4a|wav|vevo|pagalworld|djpunjab|mr-jatt|songs\.pk|slowed\s*(\+|&|and)?\s*reverb)\b',
    caseSensitive: false,
  );

  // Only strip genuine leading track numbers:
  //   - Explicit separator WITH space:  "01 - Song", "3. Song", "02) Song"
  //   - Underscore separator:           "07_Song"
  //   - Zero-padded number:             "01 Song", "01-Song", "01.Song"
  // Preserves real titles/artists: "7 Rings", "21 Guns", "50 Cent - In Da Club",
  // "1-800-273-8255", "3-6 Mafia - Stay Fly", "2.0 - Intro".
  static final _leadingTrackNumberRe = RegExp(
    r'^(?:\d{1,3}\s*[-.)]+\s+|\d{1,3}_+\s*|0\d{1,2}(?:\s+|[-.)]+\s*))',
  );

  static final _bracketsRe = RegExp(r'[\(\[\{].*?[\)\]\}]');
  static final _underscoresRe = RegExp(r'[_]+');
  static final _pipeTailRe = RegExp(r'\s*\|\s*.*$');
  static final _spacesRe = RegExp(r'\s+');
  static final _artistSepRe = RegExp(r'\s+[-\u2013\u2014]\s+');
  static final _edgeDashRe = RegExp(r'^[-\u2013\u2014\s]+|[-\u2013\u2014\s]+$');
  static final _normRe = RegExp(r'[^a-z0-9\u0900-\u097F\u0600-\u06FF]+');

  static final _cache = <String, ParsedTrackName>{};
  static const _cacheLimit = 4000;

  static String _norm(String s) =>
      s.toLowerCase().replaceAll(_normRe, ' ').replaceAll(_spacesRe, ' ').trim();

  static bool _matchesKnownArtist(String candidate, String knownArtist) {
    final c = _norm(candidate);
    final k = _norm(knownArtist);
    if (c.isEmpty || k.isEmpty) return false;
    if (c == k || k.contains(c) || c.contains(k)) return true;
    final cWords = c.split(' ').where((w) => w.length >= 2).toSet();
    final kWords = k.split(' ').where((w) => w.length >= 2).toSet();
    if (cWords.isEmpty || kWords.isEmpty) return false;
    final overlap = cWords.intersection(kWords).length;
    return overlap >= cWords.length || (overlap / cWords.length) >= 0.7;
  }

  static ParsedTrackName parse(String rawFilename, {String? knownArtist}) {
    final cleanKnown = knownArtist?.trim();
    final cacheKey = (cleanKnown != null && cleanKnown.isNotEmpty)
        ? '$rawFilename||$cleanKnown'
        : rawFilename;
    final hit = _cache[cacheKey];
    if (hit != null) return hit;
    final result = _parse(rawFilename, knownArtist: cleanKnown);
    if (_cache.length >= _cacheLimit) _cache.clear();
    _cache[cacheKey] = result;
    return result;
  }

  static ParsedTrackName _parse(String rawFilename, {String? knownArtist}) {
    var clean = rawFilename
        .replaceAll(_leadingTrackNumberRe, '')
        .replaceAll(_bracketsRe, ' ')
        .replaceAll(_underscoresRe, ' ')
        .replaceAll(_noiseRe, ' ')
        .replaceAll(_pipeTailRe, '')
        .replaceAll(_spacesRe, ' ')
        .trim();

    if (clean.isEmpty) clean = rawFilename.trim();

    final hasKnownArtist = knownArtist != null && knownArtist.isNotEmpty;
    String? artist = hasKnownArtist ? knownArtist : null;
    var title = clean;

    final sep = _artistSepRe.firstMatch(clean);
    if (sep != null) {
      final left = clean.substring(0, sep.start).trim();
      final right = clean.substring(sep.end).trim();
      if (left.isNotEmpty && right.isNotEmpty) {
        if (hasKnownArtist) {
          // Only strip the left/right segment if it duplicates the known artist tag.
          // Otherwise preserve the full hyphenated title (e.g. "Shiv Ki Chetavani - Ravan Ko").
          if (_matchesKnownArtist(left, knownArtist)) {
            title = right;
          } else if (_matchesKnownArtist(right, knownArtist)) {
            title = left;
          } else {
            title = clean;
          }
        } else {
          artist = left;
          title = right;
        }
      }
    }

    title = title.replaceAll(_edgeDashRe, '').trim();
    if (title.isEmpty) title = rawFilename.trim();

    final query = artist != null ? '$artist $title' : title;
    return ParsedTrackName(
      title: title,
      artist: artist,
      searchQuery: query.replaceAll(_spacesRe, ' ').trim(),
    );
  }
}
