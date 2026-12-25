import 'dart:io';
import 'package:path/path.dart' as p;
import 'folder_scanner.dart';

class CueSheetParseResult {
  const CueSheetParseResult({
    required this.tracks,
    required this.consumedAudioPaths,
  });

  final List<YoinTrack> tracks;
  final Set<String> consumedAudioPaths;
}

class _RawCueTrack {
  _RawCueTrack({required this.trackNumber});

  final int trackNumber;
  String? title;
  String? performer;
  int? index01Ms;
  String? sourceFile;
}

/// Standard CUE sheet parser supporting single-file and multi-file album rips
/// (FLAC/WAV/APE/MP3 + .cue) with CDDA 75fps INDEX 01 timestamp conversion.
class CueSheetParser {
  static final RegExp _fileRe = RegExp(
    r'^FILE\s+(?:"([^"]+)"|(\S+))\s+',
    caseSensitive: false,
  );
  static final RegExp _trackRe = RegExp(
    r'^TRACK\s+(\d+)\s+AUDIO',
    caseSensitive: false,
  );
  static final RegExp _titleRe = RegExp(
    r'^TITLE\s+(?:"([^"]*)"|(.+))$',
    caseSensitive: false,
  );
  static final RegExp _performerRe = RegExp(
    r'^PERFORMER\s+(?:"([^"]*)"|(.+))$',
    caseSensitive: false,
  );
  static final RegExp _index01Re = RegExp(
    r'^INDEX\s+01\s+(\d+):(\d+):(\d+)',
    caseSensitive: false,
  );
  static final RegExp _remDiscRe = RegExp(
    r'^REM\s+DISCNUMBER\s+"?(\d+)"?',
    caseSensitive: false,
  );

  static String? _unquote(RegExpMatch m) {
    final v = (m.group(1) ?? m.group(2) ?? '').trim();
    return v.isEmpty ? null : v;
  }

  static int _cddaToMs(int minutes, int seconds, int frames) {
    return ((minutes * 60 + seconds) * 1000) + ((frames * 1000) ~/ 75);
  }

  static String? _resolveReferencedAudio(
    String dirPath,
    String refName,
    List<File> dirFiles,
  ) {
    final direct = File(p.join(dirPath, refName));
    if (direct.existsSync()) return direct.path;

    final lowerRef = p.basename(refName).toLowerCase();
    for (final f in dirFiles) {
      if (p.basename(f.path).toLowerCase() == lowerRef) return f.path;
    }

    // Common case: CUE says "Album.wav" after rip was compressed to "Album.flac"
    final stemLower = p.basenameWithoutExtension(refName).toLowerCase();
    const fallbackExts = {'.flac', '.wav', '.alac', '.m4a', '.mp3', '.opus', '.ogg', '.wv'};
    for (final f in dirFiles) {
      final ext = p.extension(f.path).toLowerCase();
      if (!fallbackExts.contains(ext)) continue;
      if (p.basenameWithoutExtension(f.path).toLowerCase() == stemLower) {
        return f.path;
      }
    }
    return null;
  }

  static CueSheetParseResult parseDirectory({
    required String dirPath,
    required List<File> dirFiles,
    String? folderCoverPath,
    int? fallbackDiscNumber,
  }) {
    final cueFiles = dirFiles
        .where((f) => p.extension(f.path).toLowerCase() == '.cue')
        .toList();
    if (cueFiles.isEmpty) {
      return const CueSheetParseResult(tracks: [], consumedAudioPaths: {});
    }

    final outTracks = <YoinTrack>[];
    final consumed = <String>{};

    for (final cueFile in cueFiles) {
      try {
        final raw = cueFile.readAsStringSync();
        final parsed = _parseSingleCue(
          cueFile: cueFile,
          raw: raw,
          dirPath: dirPath,
          dirFiles: dirFiles,
          folderCoverPath: folderCoverPath,
          fallbackDiscNumber: fallbackDiscNumber,
        );
        if (parsed.tracks.isNotEmpty) {
          outTracks.addAll(parsed.tracks);
          consumed.addAll(parsed.consumedAudioPaths);
        }
      } catch (_) {}
    }

    return CueSheetParseResult(
      tracks: outTracks,
      consumedAudioPaths: consumed,
    );
  }

  static CueSheetParseResult _parseSingleCue({
    required File cueFile,
    required String raw,
    required String dirPath,
    required List<File> dirFiles,
    String? folderCoverPath,
    int? fallbackDiscNumber,
  }) {
    String? albumTitle;
    String? albumPerformer;
    int? discNumber = fallbackDiscNumber;
    String? currentAudioPath;
    _RawCueTrack? current;
    final rawTracks = <_RawCueTrack>[];

    for (final rawLine in raw.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;

      final discM = _remDiscRe.firstMatch(line);
      if (discM != null) {
        discNumber = int.tryParse(discM.group(1) ?? '') ?? discNumber;
        continue;
      }

      final fileM = _fileRe.firstMatch(line);
      if (fileM != null) {
        final ref = _unquote(fileM);
        if (ref != null) {
          currentAudioPath = _resolveReferencedAudio(dirPath, ref, dirFiles);
        }
        continue;
      }

      final trackM = _trackRe.firstMatch(line);
      if (trackM != null) {
        final numVal = int.tryParse(trackM.group(1) ?? '') ?? (rawTracks.length + 1);
        current = _RawCueTrack(trackNumber: numVal)
          ..sourceFile = currentAudioPath;
        rawTracks.add(current);
        continue;
      }

      final titleM = _titleRe.firstMatch(line);
      if (titleM != null) {
        final val = _unquote(titleM);
        if (current == null) {
          albumTitle ??= val;
        } else {
          current.title ??= val;
        }
        continue;
      }

      final perfM = _performerRe.firstMatch(line);
      if (perfM != null) {
        final val = _unquote(perfM);
        if (current == null) {
          albumPerformer ??= val;
        } else {
          current.performer ??= val;
        }
        continue;
      }

      final idxM = _index01Re.firstMatch(line);
      if (idxM != null && current != null) {
        final mm = int.tryParse(idxM.group(1) ?? '') ?? 0;
        final ss = int.tryParse(idxM.group(2) ?? '') ?? 0;
        final ff = int.tryParse(idxM.group(3) ?? '') ?? 0;
        current.index01Ms = _cddaToMs(mm, ss, ff);
        current.sourceFile ??= currentAudioPath;
      }
    }

    final valid = rawTracks
        .where((t) => t.sourceFile != null && t.index01Ms != null)
        .toList();
    if (valid.length < 2) {
      return const CueSheetParseResult(tracks: [], consumedAudioPaths: {});
    }

    final tracks = <YoinTrack>[];
    final consumed = <String>{};

    for (var i = 0; i < valid.length; i++) {
      final t = valid[i];
      final src = t.sourceFile!;
      consumed.add(p.normalize(src).toLowerCase());

      int? endMs;
      if (i + 1 < valid.length && valid[i + 1].sourceFile == src) {
        endMs = valid[i + 1].index01Ms;
      }

      final ext = p.extension(src).replaceFirst('.', '').toUpperCase();
      final stat = File(src).statSync();
      final trackTitle = (t.title != null && t.title!.isNotEmpty)
          ? t.title!
          : '${p.basenameWithoutExtension(cueFile.path)} - Track ${t.trackNumber.toString().padLeft(2, '0')}';

      tracks.add(YoinTrack(
        path: '$src#cue=${t.trackNumber.toString().padLeft(2, '0')}',
        title: trackTitle,
        extension: '$ext·CUE',
        isVideo: false,
        folderPath: dirPath,
        coverPath: folderCoverPath,
        artistOverride: t.performer ?? albumPerformer,
        albumOverride: albumTitle,
        discNumber: discNumber,
        trackNumber: t.trackNumber,
        cueSourcePath: src,
        cueStartMs: t.index01Ms,
        cueEndMs: endMs,
        fileSizeBytes: stat.size,
        modifiedAtMs: stat.modified.millisecondsSinceEpoch,
      ));
    }

    return CueSheetParseResult(tracks: tracks, consumedAudioPaths: consumed);
  }
}
