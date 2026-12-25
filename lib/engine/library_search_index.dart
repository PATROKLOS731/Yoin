import 'package:path/path.dart' as p;
import 'folder_scanner.dart';
import 'yoin_db.dart';

class _IndexedTrackDoc {
  const _IndexedTrackDoc({
    required this.track,
    required this.titleLower,
    required this.artistLower,
    required this.albumLower,
    required this.folderLower,
    required this.extLower,
    required this.blob,
  });

  final YoinTrack track;
  final String titleLower;
  final String artistLower;
  final String albumLower;
  final String folderLower;
  final String extLower;
  final String blob;
}

/// High-speed in-memory inverted-token search engine for 50k–200k+ track libraries.
/// Works identically across Windows & Android with zero UI jank.
class LibrarySearchIndex {
  LibrarySearchIndex._();
  static final LibrarySearchIndex instance = LibrarySearchIndex._();

  static final RegExp _tokenSplitRe = RegExp(r'[^a-z0-9\u00C0-\u024F]+');

  List<_IndexedTrackDoc> _docs = const [];
  final Map<String, List<int>> _prefixPostings = {};
  int _indexedCount = 0;

  int get indexedCount => _indexedCount;

  void rebuild(
    List<YoinTrack> tracks, {
    OverrideMap overrides = const {},
    Map<String, TrackMetadata> metadata = const {},
  }) {
    final docs = <_IndexedTrackDoc>[];
    final postings = <String, Set<int>>{};

    for (var i = 0; i < tracks.length; i++) {
      final t = tracks[i];
      final ov = overrides[t.path];
      final m = metadata[t.path];

      final title = (ov?.customTitle ?? m?.officialTitle ?? t.title).toLowerCase();
      final artist =
          (ov?.customArtist ?? m?.officialArtist ?? t.artistOverride ?? '')
              .toLowerCase();
      final album = (m?.album ?? t.albumOverride ?? '').toLowerCase();
      final folder = p.basename(t.folderPath).toLowerCase();
      final genre = (m?.genre ?? '').toLowerCase();
      final year = m?.releaseYear?.toString() ?? '';
      final ext = t.extension.toLowerCase();
      final blob = '$title $artist $album $folder $genre $year $ext';

      docs.add(_IndexedTrackDoc(
        track: t,
        titleLower: title,
        artistLower: artist,
        albumLower: album,
        folderLower: folder,
        extLower: ext,
        blob: blob,
      ));

      final words = blob.split(_tokenSplitRe);
      for (final w in words) {
        if (w.length < 2) continue;
        final key2 = w.substring(0, 2);
        (postings[key2] ??= <int>{}).add(i);
        if (w.length >= 3) {
          final key3 = w.substring(0, 3);
          (postings[key3] ??= <int>{}).add(i);
        }
      }
    }

    _docs = docs;
    _prefixPostings
      ..clear()
      ..addEntries(
        postings.entries.map((e) => MapEntry(e.key, e.value.toList(growable: false))),
      );
    _indexedCount = docs.length;
  }

  List<YoinTrack> search(
    String rawQuery, {
    int limit = 100,
    bool onlyLossless = false,
    bool onlyVideo = false,
  }) {
    final q = rawQuery.trim().toLowerCase();
    if (q.isEmpty || _docs.isEmpty) return const [];

    final tokens = q
        .split(_tokenSplitRe)
        .where((t) => t.isNotEmpty)
        .toList(growable: false);
    if (tokens.isEmpty) return const [];

    // Narrow candidate set using shortest indexed prefix posting list
    List<int>? candidates;
    for (final tok in tokens) {
      if (tok.length < 2) continue;
      final key = tok.length >= 3 ? tok.substring(0, 3) : tok.substring(0, 2);
      final list = _prefixPostings[key];
      if (list == null || list.isEmpty) return const [];
      if (candidates == null || list.length < candidates.length) {
        candidates = list;
      }
    }

    final scored = <({int score, YoinTrack track})>[];
    final pool = candidates ?? List<int>.generate(_docs.length, (i) => i);

    for (final idx in pool) {
      final d = _docs[idx];
      if (onlyLossless && !d.track.isLossless) continue;
      if (onlyVideo && !d.track.isVideo) continue;

      var allMatched = true;
      var score = 0;

      for (final tok in tokens) {
        if (!d.blob.contains(tok)) {
          allMatched = false;
          break;
        }
        if (d.titleLower == tok) {
          score += 120;
        } else if (d.titleLower.startsWith(tok)) {
          score += 75;
        } else if (d.titleLower.contains(tok)) {
          score += 45;
        }
        if (d.artistLower.startsWith(tok)) {
          score += 55;
        } else if (d.artistLower.contains(tok)) {
          score += 30;
        }
        if (d.albumLower.contains(tok)) score += 22;
        if (d.folderLower.contains(tok)) score += 15;
        if (d.extLower == tok) score += 12;
      }

      if (allMatched) {
        if (d.titleLower.contains(q)) score += 60;
        scored.add((score: score, track: d.track));
      }
    }

    scored.sort((a, b) {
      final c = b.score.compareTo(a.score);
      if (c != 0) return c;
      return a.track.title.toLowerCase().compareTo(b.track.title.toLowerCase());
    });

    return scored.take(limit).map((e) => e.track).toList(growable: false);
  }
}
