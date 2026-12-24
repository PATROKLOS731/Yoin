import 'dart:io';
import 'dart:isolate';
import 'package:path/path.dart' as p;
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
  });

  final String name;
  final String path;
  final List<YoinFolder> subfolders;
  final List<YoinTrack> tracks;
  final int totalTracks;
  final String? coverImagePath;

  List<YoinTrack> get allTracksRecursive => [
        ...tracks,
        for (final sub in subfolders) ...sub.allTracksRecursive,
      ];

  JsonMap toJson() => {
        'name': name,
        'path': path,
        'totalTracks': totalTracks,
        'coverImagePath': coverImagePath,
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

  static YoinFolder? _scanDirectory(Directory dir, {bool isRoot = false}) {
    if (!dir.existsSync()) return null;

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

    final tracks = <YoinTrack>[];
    for (final file in files) {
      final ext = p.extension(file.path).toLowerCase();
      final isAudio = _audioExts.contains(ext);
      final isVideo = _videoExts.contains(ext);
      if (!isAudio && !isVideo) continue;
      final baseCheck = p.basenameWithoutExtension(file.path);
      if (Platform.isWindows && _numericDumpRe.hasMatch(baseCheck)) continue;

      final lrcCandidate = p.setExtension(file.path, '.lrc');
      final srtCandidate = p.setExtension(file.path, '.srt');
      final sidecar = File(lrcCandidate).existsSync()
          ? lrcCandidate
          : (File(srtCandidate).existsSync() ? srtCandidate : null);

      final rawBase = p.basenameWithoutExtension(file.path);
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

      tracks.add(YoinTrack(
        path: file.path,
        title: trackTitle,
        extension: ext.replaceFirst('.', '').toUpperCase(),
        isVideo: isVideo,
        folderPath: dir.path,
        lrcPath: sidecar,
        coverPath: coverPath,
        artistOverride: embeddedArtist,
      ));
    }

    tracks.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));

    final subfolders = <YoinFolder>[];
    for (final sub in dirs) {
      final scanned = _scanDirectory(sub);
      if (scanned != null && scanned.totalTracks > 0) {
        subfolders.add(scanned);
      }
    }
    subfolders.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    final total = tracks.length +
        subfolders.fold<int>(0, (sum, f) => sum + f.totalTracks);

    if (!isRoot && total == 0) return null;

    return YoinFolder(
      name: isRoot ? 'Storage' : p.basename(dir.path),
      path: dir.path,
      subfolders: subfolders,
      tracks: tracks,
      totalTracks: total,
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

    return YoinTrack(
      path: file.path,
      title: trackTitle,
      extension: ext.replaceFirst('.', '').toUpperCase(),
      isVideo: isVideo,
      folderPath: dirPath,
      lrcPath: sidecar,
      coverPath: folderCover,
      artistOverride: embeddedArtist,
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
      ]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));

      final total = nextTracks.length +
          node.subfolders.fold<int>(0, (sum, f) => sum + f.totalTracks);

      return YoinFolder(
        name: node.name,
        path: node.path,
        subfolders: node.subfolders,
        tracks: nextTracks,
        totalTracks: total,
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
      coverImagePath: node.coverImagePath ?? updatedChild.coverImagePath,
    );
  }
}