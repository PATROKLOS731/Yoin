import 'dart:io';
import 'dart:isolate';
import 'package:path/path.dart' as p;
import 'file_tag_writer.dart';
import 'folder_scanner.dart';
import 'yoin_db.dart';

enum DuplicateKind { exactBinary, similarTitle }

class DuplicateGroup {
  const DuplicateGroup({
    required this.key,
    required this.label,
    required this.kind,
    required this.tracks,
  });

  final String key;
  final String label;
  final DuplicateKind kind;
  final List<YoinTrack> tracks;

  int get reclaimableBytes {
    if (tracks.length < 2) return 0;
    final sizes = tracks.map((t) => t.fileSizeBytes ?? 0).toList()..sort();
    return sizes.take(sizes.length - 1).fold<int>(0, (a, b) => a + b);
  }
}

/// Sprint 2 Library Hygiene Toolkit:
/// 1. Fast Exact + Fuzzy Duplicate Detector (off-main-thread isolate hashing)
/// 2. Standard M3U8 Playlist Import / Export
/// 3. Batch Tag & Metadata Editor
class LibraryMaintenanceEngine {
  /// Scans [tracks] for both byte-identical duplicates and fuzzy title/artist duplicates.
  static Future<List<DuplicateGroup>> findDuplicates(
    List<YoinTrack> tracks,
  ) async {
    final trackJsons = tracks.map((t) => t.toJson()).toList(growable: false);
    final rawGroups = await Isolate.run(() {
      final list = trackJsons.map(YoinTrack.fromJson).toList(growable: false);
      final groups = <Map<String, dynamic>>[];

      // 1. Exact binary duplicates (same non-zero file size + fast 16KB head/tail FNV-1a hash)
      final bySize = <int, List<YoinTrack>>{};
      for (final t in list) {
        if (t.isStream || t.isCueTrack) continue;
        final sz = t.fileSizeBytes ?? _safeFileSize(t.path);
        if (sz <= 0) continue;
        (bySize[sz] ??= <YoinTrack>[]).add(t);
      }

      final exactPaths = <String>{};
      for (final entry in bySize.entries) {
        if (entry.value.length < 2) continue;
        final byHash = <String, List<YoinTrack>>{};
        for (final t in entry.value) {
          final fp = _fastFileFingerprint(t.path, entry.key);
          if (fp == null) continue;
          (byHash[fp] ??= <YoinTrack>[]).add(t);
        }
        for (final hEntry in byHash.entries) {
          if (hEntry.value.length < 2) continue;
          for (final t in hEntry.value) {
            exactPaths.add(t.path);
          }
          groups.add({
            'key': 'bin_${hEntry.key}',
            'label': '${hEntry.value.first.title} (Exact file match)',
            'kind': DuplicateKind.exactBinary.name,
            'tracks': hEntry.value.map((t) => t.toJson()).toList(),
          });
        }
      }

      // 2. Fuzzy title + artist duplicates (e.g. MP3 copy + FLAC copy of same song)
      final byNorm = <String, List<YoinTrack>>{};
      final cleanRe = RegExp(r'[^a-z0-9]+');
      for (final t in list) {
        if (t.isStream || exactPaths.contains(t.path)) continue;
        final normTitle = t.title.toLowerCase().replaceAll(cleanRe, '').trim();
        if (normTitle.length < 3) continue;
        final normArtist =
            (t.artistOverride ?? '').toLowerCase().replaceAll(cleanRe, '').trim();
        final key = '$normArtist::$normTitle';
        (byNorm[key] ??= <YoinTrack>[]).add(t);
      }
      for (final entry in byNorm.entries) {
        if (entry.value.length < 2) continue;
        groups.add({
          'key': 'fuzzy_${entry.key}',
          'label': '${entry.value.first.title} (Same song / format variant)',
          'kind': DuplicateKind.similarTitle.name,
          'tracks': entry.value.map((t) => t.toJson()).toList(),
        });
      }

      return groups;
    });

    return rawGroups.map((g) {
      final kind = g['kind'] == DuplicateKind.exactBinary.name
          ? DuplicateKind.exactBinary
          : DuplicateKind.similarTitle;
      final tList = (g['tracks'] as List)
          .whereType<Map>()
          .map((m) => YoinTrack.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      return DuplicateGroup(
        key: g['key'] as String,
        label: g['label'] as String,
        kind: kind,
        tracks: tList,
      );
    }).toList();
  }

  static int _safeFileSize(String path) {
    try {
      final f = File(path);
      return f.existsSync() ? f.lengthSync() : 0;
    } catch (_) {
      return 0;
    }
  }

  static String? _fastFileFingerprint(String path, int size) {
    RandomAccessFile? raf;
    try {
      raf = File(path).openSync(mode: FileMode.read);
      const chunk = 16384;
      final head = raf.readSync(size < chunk ? size : chunk);
      List<int> tail = const [];
      if (size > chunk) {
        raf.setPositionSync(size - chunk);
        tail = raf.readSync(chunk);
      }
      var hash = 0xcbf29ce484222325;
      for (final b in head) {
        hash = ((hash ^ b) * 0x100000001b3) & 0x7fffffffffffffff;
      }
      for (final b in tail) {
        hash = ((hash ^ b) * 0x100000001b3) & 0x7fffffffffffffff;
      }
      return '${size}_${hash.toRadixString(16)}';
    } catch (_) {
      return null;
    } finally {
      try {
        raf?.closeSync();
      } catch (_) {}
    }
  }

  /// Exports a playlist into standard UTF-8 `#EXTM3U` / `.m3u8` format.
  static String exportToM3u8({
    required String playlistName,
    required List<YoinTrack> tracks,
    String? relativeToDir,
  }) {
    final buf = StringBuffer()
      ..writeln('#EXTM3U')
      ..writeln('#PLAYLIST:$playlistName');
    for (final t in tracks) {
      final artist = t.artistOverride?.trim();
      final display = (artist != null && artist.isNotEmpty)
          ? '$artist - ${t.title}'
          : t.title;
      final durSec = (t.cueDurationMs != null) ? (t.cueDurationMs! ~/ 1000) : -1;
      buf.writeln('#EXTINF:$durSec,$display');
      final rawPath = t.playbackPath;
      final outPath = (relativeToDir != null &&
              relativeToDir.isNotEmpty &&
              !t.isStream &&
              p.isWithin(relativeToDir, rawPath))
          ? p.relative(rawPath, from: relativeToDir)
          : rawPath;
      buf.writeln(outPath);
    }
    return buf.toString();
  }

  /// Imports tracks from an `.m3u` or `.m3u8` string, resolving paths against [baseDir].
  static List<YoinTrack> importFromM3u8({
    required String content,
    String? baseDir,
  }) {
    final tracks = <YoinTrack>[];
    for (final rawLine in content.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final resolved = (baseDir != null && !p.isAbsolute(line))
          ? p.normalize(p.join(baseDir, line))
          : line;
      final built = FolderScanner.buildTrackForFile(resolved);
      if (built != null) tracks.add(built);
    }
    return tracks;
  }

  /// Batch-updates artist/album/genre/year overrides & metadata across multiple tracks.
  static Future<int> applyBatchTags({
    required List<YoinTrack> tracks,
    String? artist,
    String? album,
    String? genre,
    int? releaseYear,
  }) async {
    if (tracks.isEmpty) return 0;
    final cleanArtist = artist?.trim();
    final cleanAlbum = album?.trim();
    final cleanGenre = genre?.trim();
    final now = DateTime.now().millisecondsSinceEpoch;

    final existingOv = await YoinDb.getAllOverrides();
    final existingMeta = await YoinDb.getAllTrackMetadata();

    final ovBatch = <TrackOverride>[];
    final metaBatch = <TrackMetadata>[];

    for (final t in tracks) {
      if (cleanArtist != null && cleanArtist.isNotEmpty) {
        final prevOv = existingOv[t.path];
        ovBatch.add(TrackOverride(
          path: t.path,
          customTitle: prevOv?.customTitle,
          customArtist: cleanArtist,
        ));
      }

      if ((cleanAlbum != null && cleanAlbum.isNotEmpty) ||
          (cleanGenre != null && cleanGenre.isNotEmpty) ||
          releaseYear != null ||
          (cleanArtist != null && cleanArtist.isNotEmpty)) {
        final prev = existingMeta[t.path];
        metaBatch.add(TrackMetadata(
          path: t.path,
          releaseDate: prev?.releaseDate,
          releaseYear: releaseYear ?? prev?.releaseYear,
          album: (cleanAlbum != null && cleanAlbum.isNotEmpty)
              ? cleanAlbum
              : prev?.album,
          genre: (cleanGenre != null && cleanGenre.isNotEmpty)
              ? cleanGenre
              : prev?.genre,
          trackNumber: prev?.trackNumber ?? t.trackNumber,
          officialTitle: prev?.officialTitle,
          officialArtist: (cleanArtist != null && cleanArtist.isNotEmpty)
              ? cleanArtist
              : prev?.officialArtist,
          source: 'batch_editor',
          updatedAt: now,
        ));
      }
    }

    if (ovBatch.isNotEmpty) await YoinDb.saveOverridesBatch(ovBatch);
    if (metaBatch.isNotEmpty) await YoinDb.saveTrackMetadataBatch(metaBatch);
    for (final t in tracks) {
      if (!t.isStream && !t.isCueTrack && FileTagWriter.supportsOnDiskWrite(t.path)) {
        await FileTagWriter.writeTags(
          t.path,
          FileTagWritePayload(
            artist: cleanArtist,
            album: cleanAlbum,
            genre: cleanGenre,
            year: releaseYear,
          ),
        );
      }
    }
    return tracks.length;
  }
}
