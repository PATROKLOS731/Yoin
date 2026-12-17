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

  static ParsedTrackName parse(String rawFilename) {
    var clean = rawFilename
        .replaceAll(RegExp(r'^\d{1,3}[\s._\-]+'), '')
        .replaceAll(RegExp(r'[\(\[\{].*?[\)\]\}]'), ' ')
        .replaceAll(RegExp(r'[_]+'), ' ')
        .replaceAll(_noiseRe, ' ')
        .replaceAll(RegExp(r'\s*\|\s*.*$'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    if (clean.isEmpty) clean = rawFilename.trim();

    String? artist;
    var title = clean;

    final sep = RegExp(r'\s+[-–—]\s+').firstMatch(clean);
    if (sep != null) {
      final left = clean.substring(0, sep.start).trim();
      final right = clean.substring(sep.end).trim();
      if (left.isNotEmpty && right.isNotEmpty) {
        artist = left;
        title = right;
      }
    }

    title = title.replaceAll(RegExp(r'^[-–—\s]+|[-–—\s]+$'), '').trim();
    if (title.isEmpty) title = rawFilename.trim();

    final query = artist != null ? '$artist $title' : title;
    return ParsedTrackName(
      title: title,
      artist: artist,
      searchQuery: query.replaceAll(RegExp(r'\s+'), ' ').trim(),
    );
  }
}