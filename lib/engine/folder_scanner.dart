import 'dart:io';
import 'dart:isolate';
import 'package:path/path.dart' as p;
import 'cue_sheet_parser.dart';
import 'embedded_tag_reader.dart';
import 'media_name_cleaner.dart';

typedef JsonMap = Map<String, dynamic>;

class YoinTrack {
  const YoinTrack({
    required this.path,
    required this.title,
    required this.extension,
    required this.isVideo,
    required this.folderPath,
    this.lrcPath,
    this.coverPath,
    this.isStream = false,
    this.artistOverride,
    this.remoteArtUrl,
    this.streamQuery,
    this.albumOverride,
    this.discNumber,
    this.trackNumber,
    this.cueSourcePath,
    this.cueStartMs,
    this.cueEndMs,
    this.fileSizeBytes,
    this.modifiedAtMs,
  });

  final String path;
  final String title;
  final String extension;
  final bool isVideo;
  final String folderPath;
  final String? lrcPath;
  final String? coverPath;
  final bool isStream;
  final String? artistOverride;
  final String? remoteArtUrl;
  final String? streamQuery;

  // Sprint 2 — CUE Sheet, Multi-Disc & Library Scale metadata
  final String? albumOverride;
  final int? discNumber;
  final int? trackNumber;
  final String? cueSourcePath;
  final int? cueStartMs;
  final int? cueEndMs;
  final int? fileSizeBytes;
  final int? modifiedAtMs;

  /// Actual local file path to feed libmpv (strips virtual `#cue=XX` suffix).
  String get playbackPath =>
      (cueSourcePath != null && cueSourcePath!.isNotEmpty)
          ? cueSourcePath!
          : path;

  bool get isCueTrack => cueSourcePath != null && cueStartMs != null;

  int? get cueDurationMs =>
      (cueStartMs != null && cueEndMs != null && cueEndMs! > cueStartMs!)
          ? (cueEndMs! - cueStartMs!)
          : null;

  bool get isLossless {
    final e = extension.toUpperCase();
    return e.startsWith('FLAC') ||
        e.startsWith('WAV') ||
        e.startsWith('ALAC') ||
        e.startsWith('APE') ||
        e.startsWith('WV') ||
        e.startsWith('DSF') || e.startsWith('DFF');
  }

  JsonMap toJson() => {
        'path': path,
        'title': title,
        'extension': extension,
        'isVideo': isVideo,
        'folderPath': folderPath,
        'lrcPath': lrcPath,
        'coverPath': coverPath,
        'isStream': isStream,
        'artistOverride': artistOverride,
        'remoteArtUrl': remoteArtUrl,
        'streamQuery': streamQuery,
        if (albumOverride != null) 'albumOverride': albumOverride,
        if (discNumber != null) 'discNumber': discNumber,
        if (trackNumber != null) 'trackNumber': trackNumber,
        if (cueSourcePath != null) 'cueSourcePath': cueSourcePath,
        if (cueStartMs != null) 'cueStartMs': cueStartMs,
        if (cueEndMs != null) 'cueEndMs': cueEndMs,
        if (fileSizeBytes != null) 'fileSizeBytes': fileSizeBytes,
        if (modifiedAtMs != null) 'modifiedAtMs': modifiedAtMs,
      };

  factory YoinTrack.fromJson(JsonMap m) => YoinTrack(
        path: (m['path'] as String?) ?? '',
        title: (m['title'] as String?) ?? 'Unknown',
        extension: (m['extension'] as String?) ?? 'AUDIO',
        isVideo: (m['isVideo'] as bool?) ?? false,
        folderPath: (m['folderPath'] as String?) ?? '',
        lrcPath: m['lrcPath'] as String?,
        coverPath: m['coverPath'] as String?,
        isStream: (m['isStream'] as bool?) ?? false,
        artistOverride: m['artistOverride'] as String?,
        remoteArtUrl: m['remoteArtUrl'] as String?,
        streamQuery: m['streamQuery'] as String?,
        albumOverride: m['albumOverride'] as String?,
        discNumber: (m['discNumber'] as num?)?.toInt(),
        trackNumber: (m['trackNumber'] as num?)?.toInt(),
        cueSourcePath: m['cueSourcePath'] as String?,
        cueStartMs: (m['cueStartMs'] as num?)?.toInt(),
        cueEndMs: (m['cueEndMs'] as num?)?.toInt(),
        fileSizeBytes: (m['fileSizeBytes'] as num?)?.toInt(),
        modifiedAtMs: (m['modifiedAtMs'] as num?)?.toInt(),
      );
}

class YoinFolder {
  const YoinFolder({
    required this.name,
    required this.path,
    required this.subfolders,
    required this.tracks,
    required this.totalTracks,
    this.coverImagePath,
    this.modifiedAtMs,
  });

  final String name;
  final String path;
  final List<YoinFolder> subfolders;
  final List<YoinTrack> tracks;
  final int totalTracks;
  final String? coverImagePath;
  final int? modifiedAtMs;

  List<YoinTrack> get allTracksRecursive => [
        ...tracks,
        for (final sub in subfolders) ...sub.allTracksRecursive,
      ];

  JsonMap toJson() => {
        'name': name,
        'path': path,
        'totalTracks': totalTracks,
        'coverImagePath': coverImagePath,
        if (modifiedAtMs != null) 'modifiedAtMs': modifiedAtMs,
        'tracks': tracks.map((t) => t.toJson()).toList(),
        'subfolders': subfolders.map((f) => f.toJson()).toList(),
      };

  factory YoinFolder.fromJson(JsonMap m) {
    final rawTracks = (m['tracks'] as List?) ?? const [];
    final rawSubs = (m['subfolders'] as List?) ?? const [];
    return YoinFolder(
      name: (m['name'] as String?) ?? 'Storage',
      path: (m['path'] as String?) ?? '',
      totalTracks: (m['totalTracks'] as int?) ?? 0,
      coverImagePath: m['coverImagePath'] as String?,
      modifiedAtMs: (m['modifiedAtMs'] as num?)?.toInt(),
      tracks: rawTracks
          .whereType<JsonMap>()
          .map(YoinTrack.fromJson)
          .toList(),
      subfolders: rawSubs
          .whereType<JsonMap>()
          .map(YoinFolder.fromJson)
          .toList(),
    );
  }
}

class FolderScanner {
  static const _audioExts = {
    '.mp3', '.flac', '.wav', '.m4a', '.aac', '.ogg', '.opus', '.alac', '.wma',
    '.wv', '.ape', '.dsf', '.dff',
  };
  static const _videoExts = {
    '.mp4', '.mkv', '.webm', '.mov', '.avi', '.m4v', '.3gp',
  };
  static const _coverNames = {
    'cover.jpg', 'cover.png', 'cover.webp',
    'folder.jpg', 'folder.png', 'album.jpg', 'artwork.jpg',
  };
  static const _skipDirs = {
    'Android', 'Alarms', 'Notifications', 'Ringtones', '.thumbnails', 'cache',
    'AppData', 'Application Data', 'ProgramData', 'Windows', r'$Recycle.Bin',
    'System Volume Information', 'Temp', 'tmp', 'node_modules', '.git',
    'Crashpad', 'Code Cache', 'GPUCache', 'DawnCache', 'ShaderCache',
  };
  static final _numericDumpRe = RegExp(r'^\d{10,}$');
  static final _discFolderRe = RegExp(
    r'(?:^|[\s_\-\[\(])(?:cd|disc|disk)\s*0?(\d+)(?:$|[\s_\-\]\)])',
    caseSensitive: false,
  );
  static final _discTrackFileRe = RegExp(r'^\s*(\d)-(\d{1,3})\b');
  static final _leadingTrackRe = RegExp(r'^\s*[\[\(]?0?(\d{1,3})[\]\)]?[\s._\-]+');

  static int? _extractDiscFromPath(String dirPath) {
    final m = _discFolderRe.firstMatch(p.basename(dirPath));
    return m != null ? int.tryParse(m.group(1) ?? '') : null;
  }

  static ({int? disc, int? track}) _extractDiscTrackFromName(String baseName) {
    final dt = _discTrackFileRe.firstMatch(baseName);
    if (dt != null) {
      return (
        disc: int.tryParse(dt.group(1) ?? ''),
        track: int.tryParse(dt.group(2) ?? ''),
      );
    }
    final lt = _leadingTrackRe.firstMatch(baseName);
    if (lt != null) {
      return (disc: null, track: int.tryParse(lt.group(1) ?? ''));
    }
    return (disc: null, track: null);
  }

  static int _compareTracks(YoinTrack a, YoinTrack b) {
    final dA = a.discNumber ?? 0;
    final dB = b.discNumber ?? 0;
    if (dA != dB) return dA.compareTo(dB);
    final tA = a.trackNumber;
    final tB = b.trackNumber;
    if (tA != null && tB != null && tA != tB) return tA.compareTo(tB);
    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  }

  static Future<YoinFolder> scanRoot(String rootPath) {
    return Isolate.run(() =>
        _scanDirectory(Directory(rootPath), isRoot: true) ??
        YoinFolder(
          name: 'Storage',
          path: rootPath,
          subfolders: const [],
          tracks: const [],
          totalTracks: 0,
        ));
  }

  /// Fast incremental rescan for large 50k+ track libraries:
  /// Reuses cached folder track lists whenever a directory's mtime & file count match.
  static Future<YoinFolder> scanRootIncremental(
    String rootPath,
    YoinFolder? previousRoot,
  ) {
    if (previousRoot == null) return scanRoot(rootPath);
    final prevJson = previousRoot.toJson();
    return Isolate.run(() {
      final cache = <String, YoinFolder>{};
      void indexFolder(YoinFolder f) {
        cache[p.normalize(f.path).toLowerCase()] = f;
        for (final sub in f.subfolders) {
          indexFolder(sub);
        }
      }

      indexFolder(YoinFolder.fromJson(prevJson));
      return _scanDirectory(
            Directory(rootPath),
            isRoot: true,
            prevCache: cache,
          ) ??
          YoinFolder(
            name: 'Storage',
            path: rootPath,
            subfolders: const [],
            tracks: const [],
            totalTracks: 0,
          );
    });
  }

  static YoinFolder? _scanDirectory(
    Directory dir, {
    bool isRoot = false,
    Map<String, YoinFolder>? prevCache,
  }) {
    if (!dir.existsSync()) return null;

    final dirStat = dir.statSync();
    final dirModMs = dirStat.modified.millisecondsSinceEpoch;

    List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } catch (_) {
      return null;
    }

    String? coverPath;
    final files = <File>[];
    final dirs = <Directory>[];

    for (final entity in entries) {
      final name = p.basename(entity.path);
      if (name.startsWith('.')) continue;

      if (entity is Directory) {
        final lowerName = name.toLowerCase();
        final isSkipped = _skipDirs.contains(name) ||
            _skipDirs.any((s) => s.toLowerCase() == lowerName) ||
            (Platform.isWindows && lowerName == 'appdata');
        if (!isSkipped) dirs.add(entity);
      } else if (entity is File) {
        if (_coverNames.contains(name.toLowerCase())) {
          coverPath ??= entity.path;
        } else {
          files.add(entity);
        }
      }
    }

    // Reuse cached tracks if directory mtime matches and no file was added/removed
    final cachedDir = prevCache?[p.normalize(dir.path).toLowerCase()];
    List<YoinTrack> tracks;
    final hasCueFiles =
        files.any((f) => p.extension(f.path).toLowerCase() == '.cue');
    final mediaFileCount = files.where((f) {
      final e = p.extension(f.path).toLowerCase();
      return _audioExts.contains(e) || _videoExts.contains(e);
    }).length;

    if (cachedDir != null &&
        cachedDir.modifiedAtMs == dirModMs &&
        !hasCueFiles &&
        cachedDir.tracks.length == mediaFileCount) {
      tracks = cachedDir.tracks;
    } else {
      final folderDisc = _extractDiscFromPath(dir.path);

      // 1. Parse any .cue sheets first (splits monolithic FLAC/WAV rips into tracks)
      final cueResult = CueSheetParser.parseDirectory(
        dirPath: dir.path,
        dirFiles: files,
        folderCoverPath: coverPath,
        fallbackDiscNumber: folderDisc,
      );

      tracks = <YoinTrack>[...cueResult.tracks];
      for (final file in files) {
        final ext = p.extension(file.path).toLowerCase();
        final isAudio = _audioExts.contains(ext);
        final isVideo = _videoExts.contains(ext);
        if (!isAudio && !isVideo) continue;

        final normLower = p.normalize(file.path).toLowerCase();
        if (cueResult.consumedAudioPaths.contains(normLower)) continue;

        final baseCheck = p.basenameWithoutExtension(file.path);
        if (Platform.isWindows && _numericDumpRe.hasMatch(baseCheck)) continue;

        final lrcCandidate = p.setExtension(file.path, '.lrc');
        final srtCandidate = p.setExtension(file.path, '.srt');
        final sidecar = File(lrcCandidate).existsSync()
            ? lrcCandidate
            : (File(srtCandidate).existsSync() ? srtCandidate : null);

        final rawBase = p.basenameWithoutExtension(file.path);
        final parsedNums = _extractDiscTrackFromName(rawBase);
        var trackTitle = rawBase;
        String? embeddedArtist;
        if (isAudio) {
          final tags = EmbeddedTagReader.readSync(file.path);
          embeddedArtist = tags.bestArtist;
          if (embeddedArtist != null) {
            final clean = (tags.title != null && tags.title!.isNotEmpty)
                ? MediaNameCleaner.parse(tags.title!).title
                : MediaNameCleaner.parse(rawBase).title;
            if (clean.isNotEmpty) trackTitle = clean;
          }
        }

        final fStat = file.statSync();
        tracks.add(YoinTrack(
          path: file.path,
          title: trackTitle,
          extension: ext.replaceFirst('.', '').toUpperCase(),
          isVideo: isVideo,
          folderPath: dir.path,
          lrcPath: sidecar,
          coverPath: coverPath,
          artistOverride: embeddedArtist,
          discNumber: parsedNums.disc ?? folderDisc,
          trackNumber: parsedNums.track,
          fileSizeBytes: fStat.size,
          modifiedAtMs: fStat.modified.millisecondsSinceEpoch,
        ));
      }

      tracks.sort(_compareTracks);
    }

    final subfolders = <YoinFolder>[];
    for (final sub in dirs) {
      final scanned = _scanDirectory(sub, prevCache: prevCache);
      if (scanned != null && scanned.totalTracks > 0) {
        subfolders.add(scanned);
      }
    }
    subfolders
        .sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    final total = tracks.length +
        subfolders.fold<int>(0, (sum, f) => sum + f.totalTracks);

    if (!isRoot && total == 0) return null;

    return YoinFolder(
      name: isRoot ? 'Storage' : p.basename(dir.path),
      path: dir.path,
      subfolders: subfolders,
      tracks: tracks,
      totalTracks: total,
      modifiedAtMs: dirModMs,
      coverImagePath: coverPath ??
          subfolders
              .map((f) => f.coverImagePath)
              .firstWhere((c) => c != null, orElse: () => null),
    );
  }

  /// Builds a single YoinTrack (with embedded tags & sidecar lyrics) for a newly added file.
  static YoinTrack? buildTrackForFile(String filePath) {
    final file = File(filePath);
    if (!file.existsSync()) return null;
    final ext = p.extension(file.path).toLowerCase();
    final isAudio = _audioExts.contains(ext);
    final isVideo = _videoExts.contains(ext);
    if (!isAudio && !isVideo) return null;

    final dirPath = p.dirname(file.path);
    String? folderCover;
    try {
      for (final name in _coverNames) {
        final cand = File(p.join(dirPath, name));
        if (cand.existsSync()) {
          folderCover = cand.path;
          break;
        }
      }
    } catch (_) {}

    final lrcCandidate = p.setExtension(file.path, '.lrc');
    final srtCandidate = p.setExtension(file.path, '.srt');
    final sidecar = File(lrcCandidate).existsSync()
        ? lrcCandidate
        : (File(srtCandidate).existsSync() ? srtCandidate : null);

    final rawBase = p.basenameWithoutExtension(file.path);
    final parsedNums = _extractDiscTrackFromName(rawBase);
    var trackTitle = rawBase;
    String? embeddedArtist;
    if (isAudio) {
      final tags = EmbeddedTagReader.readSync(file.path);
      embeddedArtist = tags.bestArtist;
      if (embeddedArtist != null) {
        final clean = (tags.title != null && tags.title!.isNotEmpty)
            ? MediaNameCleaner.parse(tags.title!).title
            : MediaNameCleaner.parse(rawBase).title;
        if (clean.isNotEmpty) trackTitle = clean;
      }
    }

    final fStat = file.statSync();
    return YoinTrack(
      path: file.path,
      title: trackTitle,
      extension: ext.replaceFirst('.', '').toUpperCase(),
      isVideo: isVideo,
      folderPath: dirPath,
      lrcPath: sidecar,
      coverPath: folderCover,
      artistOverride: embeddedArtist,
      discNumber: parsedNums.disc ?? _extractDiscFromPath(dirPath),
      trackNumber: parsedNums.track,
      fileSizeBytes: fStat.size,
      modifiedAtMs: fStat.modified.millisecondsSinceEpoch,
    );
  }

  /// Splices a newly downloaded or added audio file directly into the cached YoinFolder tree
  /// without re-scanning storage. Returns null if the file is outside [root.path].
  static YoinFolder? insertTrackIntoTree(YoinFolder root, String filePath) {
    final track = buildTrackForFile(filePath);
    if (track == null) return null;

    final normRoot = p.normalize(root.path);
    final normDir = p.normalize(track.folderPath);

    if (normDir != normRoot && !p.isWithin(normRoot, normDir)) {
      return null;
    }

    final rel = normDir == normRoot ? '' : p.relative(normDir, from: normRoot);
    final segments = rel.isEmpty
        ? const <String>[]
        : p.split(rel).where((s) => s.isNotEmpty && s != '.').toList();

    return _insertAlongPath(root, segments, 0, track);
  }

  static YoinFolder _insertAlongPath(
    YoinFolder node,
    List<String> segments,
    int depth,
    YoinTrack track,
  ) {
    if (depth >= segments.length) {
      final nextTracks = [
        for (final t in node.tracks)
          if (t.path != track.path) t,
        track,
      ]..sort(_compareTracks);

      final total = nextTracks.length +
          node.subfolders.fold<int>(0, (sum, f) => sum + f.totalTracks);

      return YoinFolder(
        name: node.name,
        path: node.path,
        subfolders: node.subfolders,
        tracks: nextTracks,
        totalTracks: total,
        modifiedAtMs: DateTime.now().millisecondsSinceEpoch,
        coverImagePath: node.coverImagePath ?? track.coverPath,
      );
    }

    final seg = segments[depth];
    final nextPath = p.join(node.path, seg);
    final nextSubs = List<YoinFolder>.from(node.subfolders);
    final existingIdx = nextSubs.indexWhere(
      (f) => p.normalize(f.path) == p.normalize(nextPath),
    );

    final child = existingIdx >= 0
        ? nextSubs[existingIdx]
        : YoinFolder(
            name: seg,
            path: nextPath,
            subfolders: const [],
            tracks: const [],
            totalTracks: 0,
          );

    final updatedChild = _insertAlongPath(child, segments, depth + 1, track);
    if (existingIdx >= 0) {
      nextSubs[existingIdx] = updatedChild;
    } else {
      nextSubs.add(updatedChild);
      nextSubs.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
    }

    final total = node.tracks.length +
        nextSubs.fold<int>(0, (sum, f) => sum + f.totalTracks);

    return YoinFolder(
      name: node.name,
      path: node.path,
      subfolders: nextSubs,
      tracks: node.tracks,
      totalTracks: total,
      modifiedAtMs: node.modifiedAtMs,
      coverImagePath: node.coverImagePath ?? updatedChild.coverImagePath,
    );
  }
}
