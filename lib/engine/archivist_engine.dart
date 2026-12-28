import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'file_tag_writer.dart';
import 'folder_scanner.dart';
import 'media_name_cleaner.dart';
import 'yoin_db.dart';

enum TranscodeFormat { opus192, mp3320, m4a256, flac16 }

class BatchConvertSummary {
  const BatchConvertSummary({
    required this.converted,
    required this.failed,
    required this.outputDir,
  });

  final int converted;
  final int failed;
  final String outputDir;
}

class MusicBrainzMatch {
  const MusicBrainzMatch({
    required this.title,
    required this.artist,
    this.album,
    this.year,
    this.trackNumber,
  });

  final String title;
  final String artist;
  final String? album;
  final int? year;
  final int? trackNumber;
}

/// Desktop Power-Archivist Engine:
/// 1. FFmpeg Batch Audio Converter (FLAC/WAV/DSF -> Opus / MP3 320 / M4A / FLAC)
/// 2. Windows Optical Audio CD Ripper
/// 3. MusicBrainz Online Recording Tag Auto-Matcher (writes to disk & YoinDb)
class ArchivistEngine {
  static Future<bool> isFfmpegAvailable() async {
    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      return false;
    }
    try {
      final res = await Process.run('ffmpeg', ['-version'])
          .timeout(const Duration(seconds: 4));
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  static Future<BatchConvertSummary> convertTracks({
    required List<YoinTrack> tracks,
    required TranscodeFormat format,
    required String outputDir,
    void Function(int done, int total, String currentTitle)? onProgress,
  }) async {
    final outDir = Directory(outputDir);
    if (!outDir.existsSync()) await outDir.create(recursive: true);

    var converted = 0;
    var failed = 0;

    final ext = switch (format) {
      TranscodeFormat.opus192 => '.opus',
      TranscodeFormat.mp3320 => '.mp3',
      TranscodeFormat.m4a256 => '.m4a',
      TranscodeFormat.flac16 => '.flac',
    };

    final codecArgs = switch (format) {
      TranscodeFormat.opus192 => ['-c:a', 'libopus', '-b:a', '192k'],
      TranscodeFormat.mp3320 => ['-c:a', 'libmp3lame', '-b:a', '320k'],
      TranscodeFormat.m4a256 => ['-c:a', 'aac', '-b:a', '256k'],
      TranscodeFormat.flac16 => ['-c:a', 'flac', '-sample_fmt', 's16'],
    };

    for (var i = 0; i < tracks.length; i++) {
      final t = tracks[i];
      onProgress?.call(i, tracks.length, t.title);
      if (t.isStream || t.isVideo) {
        failed++;
        continue;
      }
      final src = t.playbackPath;
      if (!File(src).existsSync()) {
        failed++;
        continue;
      }
      final safeBase = p
          .basenameWithoutExtension(t.title.isNotEmpty ? t.title : src)
          .replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
      final dst = p.join(outDir.path, '$safeBase$ext');

      try {
        final args = <String>[
          '-y',
          '-nostats',
          '-hide_banner',
          '-i',
          src,
          '-vn',
          '-map_metadata',
          '0',
          ...codecArgs,
          dst,
        ];
        final res = await Process.run('ffmpeg', args)
            .timeout(const Duration(seconds: 90));
        if (res.exitCode == 0 && File(dst).existsSync()) {
          converted++;
        } else {
          failed++;
        }
      } catch (_) {
        failed++;
      }
    }

    onProgress?.call(tracks.length, tracks.length, 'Complete');
    return BatchConvertSummary(
      converted: converted,
      failed: failed,
      outputDir: outDir.path,
    );
  }

  /// Detects Windows optical drives (CD/DVD) with inserted audio discs.
  static Future<List<String>> detectWindowsCdDrives() async {
    if (!Platform.isWindows) return const [];
    try {
      final res = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        "Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=5' | Select-Object -ExpandProperty DeviceID",
      ]).timeout(const Duration(seconds: 6));
      if (res.exitCode != 0) return const [];
      return res.stdout
          .toString()
          .split(RegExp(r'\r?\n'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Rips an Audio CD on Windows via FFmpeg `libcdio` into lossless FLAC or 320k MP3.
  static Future<String> ripWindowsAudioCd({
    required String driveLetter,
    required String outputDir,
    bool flac = true,
  }) async {
    if (!Platform.isWindows) return 'CD ripping is supported on Windows desktop.';
    if (!await isFfmpegAvailable()) {
      return 'FFmpeg is required in PATH to rip Audio CDs.';
    }
    final cleanDrive = driveLetter.trim().replaceAll('\\', '');
    final dir = Directory(outputDir);
    if (!dir.existsSync()) await dir.create(recursive: true);

    final ext = flac ? 'flac' : 'mp3';
    final outFile = p.join(
      dir.path,
      'CD_Rip_${DateTime.now().millisecondsSinceEpoch}.$ext',
    );
    try {
      final res = await Process.run('ffmpeg', [
        '-y',
        '-f',
        'libcdio',
        '-i',
        cleanDrive,
        if (flac) ...['-c:a', 'flac'] else ...['-c:a', 'libmp3lame', '-b:a', '320k'],
        outFile,
      ]).timeout(const Duration(minutes: 10));

      if (res.exitCode == 0 && File(outFile).existsSync()) {
        return 'Ripped Audio CD to $outFile';
      }
      return 'CD rip failed (ensure FFmpeg was built with libcdio and an Audio CD is in $cleanDrive).';
    } catch (e) {
      return 'CD rip error: $e';
    }
  }

  /// Queries MusicBrainz public API to auto-match clean official track metadata.
  static Future<MusicBrainzMatch?> lookupMusicBrainz(YoinTrack track) async {
    final parsed = MediaNameCleaner.parse(track.title);
    final rawTitle =
        (track.artistOverride != null ? track.title : parsed.title).trim();
    final rawArtist = (track.artistOverride ?? parsed.artist ?? '').trim();
    if (rawTitle.isEmpty) return null;

    final query = rawArtist.isNotEmpty
        ? 'recording:"$rawTitle" AND artist:"$rawArtist"'
        : 'recording:"$rawTitle"';
    final uri = Uri.https('musicbrainz.org', '/ws/2/recording', {
      'query': query,
      'fmt': 'json',
      'limit': '1',
    });

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(uri);
      req.headers.set(
        HttpHeaders.userAgentHeader,
        'YoinMusicPlayer/2.0.0 (https://github.com/PATROKLOS731/Yoin)',
      );
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      final body = await utf8.decoder.bind(res).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map) return null;
      final recs = decoded['recordings'];
      if (recs is! List || recs.isEmpty || recs.first is! Map) return null;

      final rec = Map<String, dynamic>.from(recs.first as Map);
      final title = (rec['title'] as String?)?.trim() ?? rawTitle;
      String artist = rawArtist;
      final credits = rec['artist-credit'];
      if (credits is List && credits.isNotEmpty && credits.first is Map) {
        artist = ((credits.first as Map)['name'] as String?)?.trim() ?? artist;
      }

      String? album;
      int? year;
      final releases = rec['releases'];
      if (releases is List && releases.isNotEmpty && releases.first is Map) {
        final rel = Map<String, dynamic>.from(releases.first as Map);
        album = (rel['title'] as String?)?.trim();
        final dateStr = (rel['date'] as String?)?.trim() ?? '';
        if (dateStr.length >= 4) {
          year = int.tryParse(dateStr.substring(0, 4));
        }
      }

      return MusicBrainzMatch(
        title: title,
        artist: artist.isEmpty ? 'Unknown Artist' : artist,
        album: album,
        year: year,
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Auto-tags a list of tracks using MusicBrainz (respecting 1.1s rate limit)
  /// and writes results to both YoinDb and FLAC/MP3 files on disk.
  static Future<int> autoTagWithMusicBrainz(
    List<YoinTrack> tracks, {
    void Function(int done, int total, String currentTitle)? onProgress,
  }) async {
    var matched = 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < tracks.length; i++) {
      final t = tracks[i];
      onProgress?.call(i, tracks.length, t.title);
      final hit = await lookupMusicBrainz(t);
      if (hit != null) {
        await YoinDb.saveOverride(TrackOverride(
          path: t.path,
          customTitle: hit.title,
          customArtist: hit.artist,
        ));
        await YoinDb.saveTrackMetadata(TrackMetadata(
          path: t.path,
          album: hit.album,
          releaseYear: hit.year,
          officialTitle: hit.title,
          officialArtist: hit.artist,
          source: 'musicbrainz',
          updatedAt: now,
        ));
        if (!t.isStream &&
            !t.isCueTrack &&
            FileTagWriter.supportsOnDiskWrite(t.path)) {
          await FileTagWriter.writeTags(
            t.path,
            FileTagWritePayload(
              title: hit.title,
              artist: hit.artist,
              album: hit.album,
              year: hit.year,
            ),
          );
        }
        matched++;
      }
      if (i + 1 < tracks.length) {
        await Future<void>.delayed(const Duration(milliseconds: 1100));
      }
    }
    onProgress?.call(tracks.length, tracks.length, 'Complete');
    return matched;
  }
}
