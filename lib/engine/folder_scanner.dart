import 'dart:io';
import 'dart:isolate';
import 'package:path/path.dart' as p;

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
  };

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
        if (!_skipDirs.contains(name)) dirs.add(entity);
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

      final lrcCandidate = p.setExtension(file.path, '.lrc');
      final srtCandidate = p.setExtension(file.path, '.srt');
      final sidecar = File(lrcCandidate).existsSync()
          ? lrcCandidate
          : (File(srtCandidate).existsSync() ? srtCandidate : null);

      tracks.add(YoinTrack(
        path: file.path,
        title: p.basenameWithoutExtension(file.path),
        extension: ext.replaceFirst('.', '').toUpperCase(),
        isVideo: isVideo,
        folderPath: dir.path,
        lrcPath: sidecar,
        coverPath: coverPath,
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
}