import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../engine/media_name_cleaner.dart';
import '../../engine/yt_music_client.dart';

typedef StrMap = Map<String, String>;

class LyricWord {
  const LyricWord({required this.start, required this.text});
  final Duration start;
  final String text;
}

class LyricLine {
  const LyricLine({
    required this.start,
    required this.text,
    this.words = const [],
  });

  final Duration start;
  final String text;
  final List<LyricWord> words;
}

class LyricsResult {
  const LyricsResult({
    this.lines = const [],
    this.isSynced = true,
  });

  final List<LyricLine> lines;
  final bool isSynced;

  bool get isEmpty => lines.isEmpty;
  bool get isNotEmpty => lines.isNotEmpty;
}

class LyricSearchCandidate {
  const LyricSearchCandidate({
    required this.trackName,
    required this.artistName,
    required this.source,
    required this.isSynced,
    this.durationSec = 0,
    this.syncedLrc,
    this.plainText,
    this.lines,
  });

  final String trackName;
  final String artistName;
  final String source;
  final bool isSynced;
  final int durationSec;
  final String? syncedLrc;
  final String? plainText;
  final List<LyricLine>? lines;
}

class LyricsEngine {
  static final _lineTagRe = RegExp(r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]');
  static final _offsetTagRe =
      RegExp(r'\[offset:\s*([+-]?\d+)\s*\]', caseSensitive: false);
  static final _wordTagRe = RegExp(r'<(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?>');
  static final _srtTimeRe = RegExp(
    r'(\d{2}):(\d{2}):(\d{2})[,.](\d{3})\s*-->\s*(\d{2}):(\d{2}):(\d{2})[,.](\d{3})',
  );
  static Directory? _cacheDir;
  static bool _migratedLegacyTemp = false;

  /// Permanent offline lyrics store inside Application Support (never wiped by OS temp cleaner).
  static Future<Directory> _getCacheDir() async {
    if (_cacheDir != null) return _cacheDir!;
    Directory base;
    try {
      base = await getApplicationSupportDirectory();
    } catch (_) {
      base = await getTemporaryDirectory();
    }
    final dir = Directory(p.join(base.path, 'yoin_lyrics'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    _cacheDir = dir;

    if (!_migratedLegacyTemp) {
      _migratedLegacyTemp = true;
      try {
        final tmp = await getTemporaryDirectory();
        final oldDir = Directory(p.join(tmp.path, 'yoin_lyrics'));
        if (oldDir.existsSync() && oldDir.path != dir.path) {
          for (final entity in oldDir.listSync(followLinks: false)) {
            if (entity is File) {
              final name = p.basename(entity.path);
              if (name.endsWith('.lrc') || name.endsWith('.txt')) {
                final dst = File(p.join(dir.path, name));
                if (!dst.existsSync()) {
                  try {
                    entity.copySync(dst.path);
                  } catch (_) {}
                }
              }
            }
          }
        }
      } catch (_) {}
    }

    return dir;
  }

  static String _hashPath(String path) {
    final hash = path.codeUnits.fold<int>(
      5381,
      (acc, c) => ((acc << 5) + acc + c) & 0x7FFFFFFF,
    );
    return '$hash';
  }

  static Future<bool> hasInternetConnection() async {
    try {
      final res = await InternetAddress.lookup('lrclib.net')
          .timeout(const Duration(seconds: 3));
      return res.isNotEmpty && res.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static bool _isRecentMiss(File missFile) {
    if (!missFile.existsSync()) return false;
    try {
      final age = DateTime.now().difference(missFile.lastModifiedSync());
      return age < const Duration(hours: 24);
    } catch (_) {
      return false;
    }
  }

  static Future<void> clearCachedLyrics(String mediaPath) async {
    if (!mediaPath.startsWith('yoin_stream://')) {
      for (final ext in const ['.lrc', '.srt']) {
        try {
          final f = File(p.setExtension(mediaPath, ext));
          if (f.existsSync()) f.deleteSync();
        } catch (_) {}
      }
    }
    try {
      final dir = await _getCacheDir();
      final hash = _hashPath(mediaPath);
      for (final ext in const ['.lrc', '.txt', '.miss']) {
        final f = File(p.join(dir.path, '$hash$ext'));
        if (f.existsSync()) f.deleteSync();
      }
    } catch (_) {}
  }

  static Future<LyricsResult> loadFromSidecar(String mediaPath) async {
    if (!mediaPath.startsWith('yoin_stream://')) {
      final lrc = File(p.setExtension(mediaPath, '.lrc'));
      if (lrc.existsSync()) {
        try {
          final parsed = parseLrc(await lrc.readAsString());
          if (parsed.isNotEmpty) {
            return LyricsResult(lines: parsed, isSynced: true);
          }
        } catch (_) {}
      }
      final srt = File(p.setExtension(mediaPath, '.srt'));
      if (srt.existsSync()) {
        try {
          final parsed = parseSrt(await srt.readAsString());
          if (parsed.isNotEmpty) {
            return LyricsResult(lines: parsed, isSynced: true);
          }
        } catch (_) {}
      }
    }

    try {
      final dir = await _getCacheDir();
      final hash = _hashPath(mediaPath);
      final cachedLrc = File(p.join(dir.path, '$hash.lrc'));
      if (cachedLrc.existsSync()) {
        final parsed = parseLrc(await cachedLrc.readAsString());
        if (parsed.isNotEmpty) {
          return LyricsResult(lines: parsed, isSynced: true);
        }
      }
      final cachedTxt = File(p.join(dir.path, '$hash.txt'));
      if (cachedTxt.existsSync()) {
        final parsed = parsePlain(await cachedTxt.readAsString());
        if (parsed.isNotEmpty) {
          return LyricsResult(lines: parsed, isSynced: false);
        }
      }
    } catch (_) {}

    return const LyricsResult();
  }

  /// Smart Lyrics Waterfall: YT Music Synced (MPLYt timedLyricsData) <-> LRCLIB Synced -> Plain -> Permanent Offline Cache.
  static Future<LyricsResult> fetchAndCacheBestLyrics({
    required String mediaPath,
    required String rawTitle,
    String? ytVideoId,
    Duration? duration,
    bool forceRetry = false,
  }) async {
    final dir = await _getCacheDir();
    final hash = _hashPath(mediaPath);
    final missFile = File(p.join(dir.path, '$hash.miss'));
    if (!forceRetry && _isRecentMiss(missFile)) {
      return const LyricsResult();
    }

    // Never waste time or write a .miss marker if currently offline
    if (!await hasInternetConnection()) {
      return const LyricsResult();
    }

    final isStream = mediaPath.startsWith('yoin_stream://');
    LyricsResult? plainFallback;

    // 1. If we already have a YT Music videoId, try YT Music native synced lyrics FIRST!
    if (ytVideoId != null && ytVideoId.length == 11) {
      final ytm = await YtMusicClient.fetchLyricsForVideoId(ytVideoId);
      if (ytm.isNotEmpty) {
        final mapped = ytm.lines
            .map((e) => LyricLine(start: e.start, text: e.text))
            .toList();
        if (ytm.isSynced) {
          return saveCustomLrc(
            mediaPath: mediaPath,
            isStream: isStream,
            lines: mapped,
          );
        }
        plainFallback = LyricsResult(lines: mapped, isSynced: false);
      }
    }

    // 2. Try LRCLIB (fast open-source synced LRC)
    final lrcRes = await fetchAndCacheLrclib(
      mediaPath: mediaPath,
      rawTitle: rawTitle,
      duration: duration,
      forceRetry: true,
      writeMissMarker: false,
    );
    if (lrcRes.isNotEmpty && lrcRes.isSynced) {
      return lrcRes;
    }
    if (lrcRes.isNotEmpty && plainFallback == null) {
      plainFallback = lrcRes;
    }

    // 3. Offline file (or non-YT stream): search YT Music for its MPLYt synced lyrics!
    if (ytVideoId == null) {
      final parsed = MediaNameCleaner.parse(rawTitle);
      if (parsed.searchQuery.length >= 2) {
        final ytm = await YtMusicClient.fetchLyricsByQuery(parsed.searchQuery);
        if (ytm.isNotEmpty) {
          final mapped = ytm.lines
              .map((e) => LyricLine(start: e.start, text: e.text))
              .toList();
          if (ytm.isSynced) {
            return saveCustomLrc(
              mediaPath: mediaPath,
              isStream: isStream,
              lines: mapped,
            );
          }
          plainFallback ??= LyricsResult(lines: mapped, isSynced: false);
        }
      }
    }

    // 4. Save plain lyrics permanently offline if that's the best available
    if (plainFallback != null && plainFallback.isNotEmpty) {
      try {
        if (missFile.existsSync()) missFile.deleteSync();
        await File(p.join(dir.path, '$hash.txt'))
            .writeAsString(plainFallback.lines.map((l) => l.text).join('\n'));
      } catch (_) {}
      return plainFallback;
    }

    // Only write a 24h miss marker when we actually had internet and found nothing
    try {
      await missFile.writeAsString('0');
    } catch (_) {}
    return const LyricsResult();
  }

  /// Synthesizes smooth character-weighted word timings for synced LRC lines that
  /// don't already contain explicit `<mm:ss.xx>` karaoke word tags.
  static List<LyricLine> _ensureWordTimings(List<LyricLine> lines) {
    if (lines.isEmpty) return lines;
    final out = <LyricLine>[];
    for (var i = 0; i < lines.length; i++) {
      final cur = lines[i];
      if (cur.words.isNotEmpty || cur.text == '• • •') {
        out.add(cur);
        continue;
      }

      final startMs = cur.start.inMilliseconds;
      final nextStartMs = (i + 1 < lines.length)
          ? lines[i + 1].start.inMilliseconds
          : startMs + 3800;
      final rawGap = (nextStartMs - startMs).clamp(600, 12000);
      // Reserve a slight natural breath pause at the end of each line and cap
      // vocal duration so instrumental breaks don't stretch the final word.
      final vocalSpanMs = (rawGap * 0.88).round().clamp(550, 6200);

      final rawTokens = cur.text
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();
      if (rawTokens.length <= 1) {
        out.add(LyricLine(
          start: cur.start,
          text: cur.text,
          words: [LyricWord(start: cur.start, text: cur.text)],
        ));
        continue;
      }

      final weights = rawTokens
          .map((w) => w.runes.length.clamp(2, 12).toDouble())
          .toList();
      final totalWeight = weights.fold<double>(0.0, (a, b) => a + b);

      var cursor = startMs.toDouble();
      final words = <LyricWord>[];
      for (var w = 0; w < rawTokens.length; w++) {
        final token = w == rawTokens.length - 1 ? rawTokens[w] : '${rawTokens[w]} ';
        words.add(LyricWord(
          start: Duration(milliseconds: cursor.round()),
          text: token,
        ));
        cursor += (weights[w] / totalWeight) * vocalSpanMs;
      }

      out.add(LyricLine(start: cur.start, text: cur.text, words: words));
    }
    return out;
  }

  static List<LyricLine> parseLrc(String raw) {
    final lines = <LyricLine>[];
    var fileOffsetMs = 0;

    for (final rawLine in raw.split(RegExp(r'\r?\n'))) {
      final offMatch = _offsetTagRe.firstMatch(rawLine);
      if (offMatch != null) {
        fileOffsetMs = int.tryParse(offMatch.group(1)!) ?? 0;
        continue;
      }
      final matches = _lineTagRe.allMatches(rawLine).toList();
      if (matches.isEmpty) continue;

      final body = rawLine.substring(matches.last.end).trim();
      final wordMatches = _wordTagRe.allMatches(body).toList();
      final words = <LyricWord>[];
      var plainText = body;

      if (wordMatches.isNotEmpty) {
        for (var i = 0; i < wordMatches.length; i++) {
          final m = wordMatches[i];
          final start = _toDuration(m.group(1)!, m.group(2)!, m.group(3));
          final segEnd = (i + 1 < wordMatches.length)
              ? wordMatches[i + 1].start
              : body.length;
          final seg = body.substring(m.end, segEnd);
          if (seg.trim().isNotEmpty) {
            words.add(LyricWord(start: start, text: seg));
          }
        }
        plainText = body.replaceAll(_wordTagRe, '').trim();
      }

      for (final m in matches) {
        final rawTs = _toDuration(m.group(1)!, m.group(2)!, m.group(3));
        final adjMs = (rawTs.inMilliseconds - fileOffsetMs).clamp(0, 86400000);
        lines.add(LyricLine(
          start: Duration(milliseconds: adjMs),
          text: plainText.isEmpty ? '• • •' : plainText,
          words: words,
        ));
      }
    }

    lines.sort((a, b) => a.start.compareTo(b.start));
    return _ensureWordTimings(lines);
  }

  static List<LyricLine> parseSrt(String raw) {
    final lines = <LyricLine>[];
    final blocks = raw.trim().split(RegExp(r'\r?\n\r?\n'));

    for (final block in blocks) {
      final parts = block.split(RegExp(r'\r?\n'));
      final timeIdx = parts.indexWhere((l) => _srtTimeRe.hasMatch(l));
      if (timeIdx == -1 || timeIdx + 1 >= parts.length) continue;

      final m = _srtTimeRe.firstMatch(parts[timeIdx])!;
      final start = Duration(
        hours: int.parse(m.group(1)!),
        minutes: int.parse(m.group(2)!),
        seconds: int.parse(m.group(3)!),
        milliseconds: int.parse(m.group(4)!),
      );
      final text = parts
          .sublist(timeIdx + 1)
          .join(' ')
          .replaceAll(RegExp(r'<[^>]*>'), '')
          .trim();
      if (text.isNotEmpty) {
        lines.add(LyricLine(start: start, text: text));
      }
    }
    lines.sort((a, b) => a.start.compareTo(b.start));
    return _ensureWordTimings(lines);
  }

  static List<LyricLine> parsePlain(String raw) {
    final out = <LyricLine>[];
    for (final line in raw.split(RegExp(r'\r?\n'))) {
      final trimmed = line.trim();
      if (trimmed.isNotEmpty) {
        out.add(LyricLine(start: Duration.zero, text: trimmed));
      }
    }
    return out;
  }

  static String _normLyricMeta(String raw) => raw
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9\u0900-\u097F\u0600-\u06FF]+'), ' ')
      .trim();

  static double _scoreLrclibCandidate(
    Map<String, dynamic> item, {
    required String wantTitle,
    required String? wantArtist,
    required int targetSec,
  }) {
    final trackName = _normLyricMeta((item['trackName'] as String?) ?? '');
    final artistName = _normLyricMeta((item['artistName'] as String?) ?? '');
    final itemDur = (item['duration'] as num?)?.toInt() ?? 0;

    var score = 0.0;
    if (trackName == wantTitle) {
      score += 50.0;
    } else if (trackName.contains(wantTitle) || wantTitle.contains(trackName)) {
      score += 28.0;
    }

    if (wantArtist != null && wantArtist.isNotEmpty) {
      final primaryArtist = wantArtist.split(RegExp(r'[,&]')).first.trim();
      if (artistName == wantArtist || artistName == primaryArtist) {
        score += 35.0;
      } else if (primaryArtist.length >= 2 &&
          (artistName.contains(primaryArtist) ||
              primaryArtist.contains(artistName))) {
        score += 22.0;
      } else {
        score -= 18.0;
      }
    }

    if (targetSec > 0 && itemDur > 0) {
      final diff = (itemDur - targetSec).abs();
      if (diff <= 1) {
        score += 45.0;
      } else if (diff <= 3) {
        score += 32.0 - diff * 3.0;
      } else if (diff <= 6) {
        score += 12.0 - diff * 2.0;
      } else {
        score -= 100.0 + diff * 4.0;
      }
    }
    return score;
  }

  static Future<LyricsResult> fetchAndCacheLrclib({
    required String mediaPath,
    required String rawTitle,
    Duration? duration,
    bool forceRetry = false,
    bool writeMissMarker = true,
  }) async {
    final dir = await _getCacheDir();
    final hash = _hashPath(mediaPath);
    final missFile = File(p.join(dir.path, '$hash.miss'));

    if (!forceRetry && _isRecentMiss(missFile)) {
      return const LyricsResult();
    }

    final parsed = MediaNameCleaner.parse(rawTitle);
    if (parsed.searchQuery.length < 2) return const LyricsResult();

    final wantTitle = _normLyricMeta(parsed.title);
    final wantArtist =
        parsed.artist != null ? _normLyricMeta(parsed.artist!) : null;
    final targetSec = duration?.inSeconds ?? 0;
    final isAmbiguousSingleWord = wantArtist == null &&
        wantTitle.split(' ').where((w) => w.isNotEmpty).length <= 1;
    if (isAmbiguousSingleWord && targetSec <= 0) {
      return const LyricsResult();
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 7);
    try {
      Map<String, dynamic>? bestSynced;
      var bestSyncedScore = -9999.0;
      Map<String, dynamic>? bestPlain;

      if (parsed.artist != null && targetSec > 10) {
        try {
          final exactUri = Uri.https('lrclib.net', '/api/get', {
            'track_name': parsed.title,
            'artist_name': parsed.artist!,
            'duration': '$targetSec',
          });
          final req = await client.getUrl(exactUri);
          req.headers
              .set('User-Agent', 'Yoin/2.0 (https://github.com/PATROKLOS731/Yoin)');
          final res = await req.close().timeout(const Duration(seconds: 6));
          if (res.statusCode == 200) {
            final decoded =
                jsonDecode(await res.transform(utf8.decoder).join());
            if (decoded is Map<String, dynamic>) {
              final synced = (decoded['syncedLyrics'] as String?)?.trim() ?? '';
              final plain = (decoded['plainLyrics'] as String?)?.trim() ?? '';
              final itemDur = (decoded['duration'] as num?)?.toInt() ?? 0;
              if (synced.isNotEmpty &&
                  (itemDur == 0 || (itemDur - targetSec).abs() <= 5)) {
                bestSynced = decoded;
                bestSyncedScore = 999.0;
              } else if (plain.isNotEmpty) {
                bestPlain = decoded;
              }
            }
          }
        } catch (_) {}
      }

      if (bestSynced == null) {
        final attempts = <StrMap>[
          if (parsed.artist != null)
            {'track_name': parsed.title, 'artist_name': parsed.artist!},
          {'q': parsed.searchQuery},
          if (parsed.title != parsed.searchQuery) {'q': parsed.title},
        ];

        for (final params in attempts) {
          final uri = Uri.https('lrclib.net', '/api/search', params);
          final req = await client.getUrl(uri);
          req.headers
              .set('User-Agent', 'Yoin/2.0 (https://github.com/PATROKLOS731/Yoin)');
          final res = await req.close().timeout(const Duration(seconds: 7));
          if (res.statusCode != 200) continue;

          final body = await res.transform(utf8.decoder).join();
          final decoded = jsonDecode(body);
          if (decoded is! List || decoded.isEmpty) continue;

          for (final item in decoded) {
            if (item is! Map<String, dynamic>) continue;
            final synced = (item['syncedLyrics'] as String?)?.trim() ?? '';
            final plain = (item['plainLyrics'] as String?)?.trim() ?? '';

            if (synced.isNotEmpty) {
              final itemDur = (item['duration'] as num?)?.toInt() ?? 0;
              final maxDiff = isAmbiguousSingleWord ? 2 : 6;
              if (targetSec > 0 &&
                  itemDur > 0 &&
                  (itemDur - targetSec).abs() > maxDiff) {
                if (plain.isNotEmpty && bestPlain == null) bestPlain = item;
                continue;
              }
              final score = _scoreLrclibCandidate(
                item,
                wantTitle: wantTitle,
                wantArtist: wantArtist,
                targetSec: targetSec,
              );
              if (score > bestSyncedScore) {
                bestSyncedScore = score;
                bestSynced = item;
              }
            } else if (plain.isNotEmpty && bestPlain == null) {
              bestPlain = item;
            }
          }
          if (bestSynced != null && bestSyncedScore >= 55.0) break;
        }
      }

      final syncedLrc = (bestSynced?['syncedLyrics'] as String?)?.trim();
      if (syncedLrc != null && syncedLrc.isNotEmpty) {
        if (missFile.existsSync()) {
          try {
            missFile.deleteSync();
          } catch (_) {}
        }
        if (!mediaPath.startsWith('yoin_stream://')) {
          try {
            await File(p.setExtension(mediaPath, '.lrc'))
                .writeAsString(syncedLrc);
          } catch (_) {}
        }
        try {
          await File(p.join(dir.path, '$hash.lrc')).writeAsString(syncedLrc);
        } catch (_) {}
        return LyricsResult(lines: parseLrc(syncedLrc), isSynced: true);
      }

      final plainLyrics = (bestPlain?['plainLyrics'] as String?)?.trim();
      if (plainLyrics != null && plainLyrics.isNotEmpty) {
        if (missFile.existsSync()) {
          try {
            missFile.deleteSync();
          } catch (_) {}
        }
        try {
          await File(p.join(dir.path, '$hash.txt')).writeAsString(plainLyrics);
        } catch (_) {}
        return LyricsResult(lines: parsePlain(plainLyrics), isSynced: false);
      }

      if (writeMissMarker) {
        try {
          await missFile.writeAsString('0');
        } catch (_) {}
      }
      return const LyricsResult();
    } catch (_) {
      return const LyricsResult();
    } finally {
      client.close(force: true);
    }
  }

  static Future<LyricsResult> saveCustomLrc({
    required String mediaPath,
    required bool isStream,
    required List<LyricLine> lines,
  }) async {
    final buf = StringBuffer();
    for (final l in lines) {
      final mins = l.start.inMinutes.toString().padLeft(2, '0');
      final secs = l.start.inSeconds.remainder(60).toString().padLeft(2, '0');
      final cs = (l.start.inMilliseconds.remainder(1000) ~/ 10)
          .toString()
          .padLeft(2, '0');
      buf.writeln('[$mins:$secs.$cs] ${l.text}');
    }
    final raw = buf.toString();

    if (!isStream) {
      try {
        await File(p.setExtension(mediaPath, '.lrc')).writeAsString(raw);
      } catch (_) {}
    }
    try {
      final dir = await _getCacheDir();
      final hash = _hashPath(mediaPath);
      final missFile = File(p.join(dir.path, '$hash.miss'));
      if (missFile.existsSync()) missFile.deleteSync();
      await File(p.join(dir.path, '$hash.lrc')).writeAsString(raw);
    } catch (_) {}

    return LyricsResult(lines: parseLrc(raw), isSynced: true);
  }

  static int activeIndexFor(List<LyricLine> lines, Duration pos) {
    if (lines.isEmpty) return -1;
    var active = -1;
    for (var i = 0; i < lines.length; i++) {
      if (pos >= lines[i].start) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }

  static Duration _toDuration(String mStr, String sStr, String? fracStr) {
    final m = int.tryParse(mStr) ?? 0;
    final s = int.tryParse(sStr) ?? 0;
    var ms = 0;
    if (fracStr != null && fracStr.isNotEmpty) {
      if (fracStr.length == 1) {
        ms = (int.tryParse(fracStr) ?? 0) * 100;
      } else if (fracStr.length == 2) {
        ms = (int.tryParse(fracStr) ?? 0) * 10;
      } else {
        ms = int.tryParse(fracStr.substring(0, 3)) ?? 0;
      }
    }
    return Duration(minutes: m, seconds: s, milliseconds: ms);
  }

  /// Manual multi-source lyrics search (LRCLIB + YouTube Music).
  static Future<List<LyricSearchCandidate>> searchCandidates(
    String rawQuery, {
    Duration? duration,
  }) async {
    final q = rawQuery.trim();
    if (q.length < 2) return const [];
    final targetSec = duration?.inSeconds ?? 0;

    final out = <LyricSearchCandidate>[];
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 7);

    final lrcFuture = () async {
      final list = <LyricSearchCandidate>[];
      try {
        final uri = Uri.https('lrclib.net', '/api/search', {'q': q});
        final req = await client.getUrl(uri);
        req.headers
            .set('User-Agent', 'Yoin/2.0 (https://github.com/PATROKLOS731/Yoin)');
        final res = await req.close().timeout(const Duration(seconds: 7));
        if (res.statusCode == 200) {
          final decoded =
              jsonDecode(await res.transform(utf8.decoder).join());
          if (decoded is List) {
            for (final item in decoded.take(12)) {
              if (item is! Map<String, dynamic>) continue;
              final synced = (item['syncedLyrics'] as String?)?.trim() ?? '';
              final plain = (item['plainLyrics'] as String?)?.trim() ?? '';
              if (synced.isEmpty && plain.isEmpty) continue;
              list.add(LyricSearchCandidate(
                trackName: (item['trackName'] as String?)?.trim() ?? q,
                artistName:
                    (item['artistName'] as String?)?.trim() ?? 'Unknown',
                source: 'LRCLIB',
                isSynced: synced.isNotEmpty,
                durationSec: (item['duration'] as num?)?.toInt() ?? 0,
                syncedLrc: synced.isNotEmpty ? synced : null,
                plainText: plain.isNotEmpty ? plain : null,
              ));
            }
          }
        }
      } catch (_) {}
      return list;
    }();

    final ytmFuture = () async {
      final list = <LyricSearchCandidate>[];
      try {
        final hits = await YtMusicClient.searchSongs(q);
        for (final hit in hits.take(3)) {
          if (!hit.path.startsWith('yoin_stream://yt/')) continue;
          final vid = hit.path.substring('yoin_stream://yt/'.length);
          final ytm = await YtMusicClient.fetchLyricsForVideoId(vid);
          if (ytm.lines.isEmpty) continue;
          final mapped = ytm.lines
              .map((e) => LyricLine(start: e.start, text: e.text))
              .toList();
          list.add(LyricSearchCandidate(
            trackName: hit.title,
            artistName: hit.artistOverride ?? 'YouTube Music',
            source: 'YT Music',
            isSynced: ytm.isSynced,
            lines: mapped,
          ));
        }
      } catch (_) {}
      return list;
    }();

    try {
      final results = await Future.wait([lrcFuture, ytmFuture]);
      out.addAll(results[1]);
      out.addAll(results[0]);
    } finally {
      client.close(force: true);
    }

    out.sort((a, b) {
      if (a.isSynced != b.isSynced) return a.isSynced ? -1 : 1;
      if (targetSec > 0 && a.durationSec > 0 && b.durationSec > 0) {
        return (a.durationSec - targetSec)
            .abs()
            .compareTo((b.durationSec - targetSec).abs());
      }
      return 0;
    });
    return out;
  }

  /// Permanently saves a user-picked lyric candidate for a track.
  static Future<LyricsResult> applyCandidate({
    required String mediaPath,
    required LyricSearchCandidate candidate,
  }) async {
    await clearCachedLyrics(mediaPath);
    final isStream = mediaPath.startsWith('yoin_stream://');
    final dir = await _getCacheDir();
    final hash = _hashPath(mediaPath);

    if (candidate.syncedLrc != null && candidate.syncedLrc!.isNotEmpty) {
      if (!isStream) {
        try {
          await File(p.setExtension(mediaPath, '.lrc'))
              .writeAsString(candidate.syncedLrc!);
        } catch (_) {}
      }
      try {
        await File(p.join(dir.path, '$hash.lrc'))
            .writeAsString(candidate.syncedLrc!);
      } catch (_) {}
      return LyricsResult(
        lines: parseLrc(candidate.syncedLrc!),
        isSynced: true,
      );
    }

    if (candidate.lines != null && candidate.lines!.isNotEmpty) {
      if (candidate.isSynced) {
        return saveCustomLrc(
          mediaPath: mediaPath,
          isStream: isStream,
          lines: candidate.lines!,
        );
      }
      try {
        await File(p.join(dir.path, '$hash.txt'))
            .writeAsString(candidate.lines!.map((l) => l.text).join('\n'));
      } catch (_) {}
      return LyricsResult(lines: candidate.lines!, isSynced: false);
    }

    if (candidate.plainText != null && candidate.plainText!.isNotEmpty) {
      try {
        await File(p.join(dir.path, '$hash.txt'))
            .writeAsString(candidate.plainText!);
      } catch (_) {}
      return LyricsResult(
        lines: parsePlain(candidate.plainText!),
        isSynced: false,
      );
    }

    return const LyricsResult();
  }
}
