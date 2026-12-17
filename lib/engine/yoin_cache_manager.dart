import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

enum CacheCategory { streams, artwork, lyrics }

class CacheBreakdown {
  const CacheBreakdown({
    this.streamBytes = 0,
    this.streamFiles = 0,
    this.artBytes = 0,
    this.artFiles = 0,
    this.lyricsBytes = 0,
    this.lyricsFiles = 0,
  });

  final int streamBytes;
  final int streamFiles;
  final int artBytes;
  final int artFiles;
  final int lyricsBytes;
  final int lyricsFiles;

  int get totalBytes => streamBytes + artBytes + lyricsBytes;
  int get totalFiles => streamFiles + artFiles + lyricsFiles;

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}

class YoinCacheManager {
  static const _audioExts = {
    '.m4a', '.mp3', '.opus', '.ogg', '.webm', '.aac', '.flac', '.wav', '.mp4',
  };
  static const _imageExts = {
    '.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp',
  };
  static const _lyricExts = {'.lrc', '.txt'};

  static Future<List<Directory>> _cacheRoots() async {
    final dirs = <Directory>[];
    final seen = <String>{};
    void addDir(Directory? d) {
      if (d == null || !d.existsSync()) return;
      final norm = p.normalize(d.path);
      if (seen.add(norm)) dirs.add(d);
    }

    try {
      addDir(await getTemporaryDirectory());
    } catch (_) {}
    try {
      addDir(await getApplicationCacheDirectory());
    } catch (_) {}
    try {
      addDir(await getApplicationSupportDirectory());
    } catch (_) {}
    return dirs;
  }

  static CacheCategory? _classifyFile(File file) {
    final lowerPath = file.path.toLowerCase();
    final name = p.basename(lowerPath);
    final ext = p.extension(lowerPath);

    // Strictly protect databases, backups, and Flutter internals
    if (ext == '.db' ||
        ext == '.sqlite' ||
        ext == '.json' ||
        name.endsWith('.db-wal') ||
        name.endsWith('.db-shm') ||
        name.endsWith('.db-journal') ||
        lowerPath.contains('flutter_assets') ||
        lowerPath.contains('shared_prefs')) {
      return null;
    }

    if (_audioExts.contains(ext) ||
        lowerPath.contains('stream_cache') ||
        lowerPath.contains('yoin_streams')) {
      return CacheCategory.streams;
    }
    if (_imageExts.contains(ext) ||
        lowerPath.contains('album_covers') ||
        lowerPath.contains('thumb') ||
        lowerPath.contains('cover')) {
      return CacheCategory.artwork;
    }
    if (_lyricExts.contains(ext) || lowerPath.contains('lyric')) {
      return CacheCategory.lyrics;
    }
    return null;
  }

  static Future<CacheBreakdown> scan() async {
    var streamBytes = 0;
    var streamFiles = 0;
    var artBytes = 0;
    var artFiles = 0;
    var lyricsBytes = 0;
    var lyricsFiles = 0;

    final roots = await _cacheRoots();
    final visited = <String>{};

    for (final root in roots) {
      try {
        await for (final ent in root.list(recursive: true, followLinks: false)) {
          if (ent is! File) continue;
          final norm = p.normalize(ent.path);
          if (!visited.add(norm)) continue;
          final cat = _classifyFile(ent);
          if (cat == null) continue;
          int len = 0;
          try {
            len = await ent.length();
          } catch (_) {}
          switch (cat) {
            case CacheCategory.streams:
              streamBytes += len;
              streamFiles++;
            case CacheCategory.artwork:
              artBytes += len;
              artFiles++;
            case CacheCategory.lyrics:
              lyricsBytes += len;
              lyricsFiles++;
          }
        }
      } catch (_) {}
    }

    return CacheBreakdown(
      streamBytes: streamBytes,
      streamFiles: streamFiles,
      artBytes: artBytes,
      artFiles: artFiles,
      lyricsBytes: lyricsBytes,
      lyricsFiles: lyricsFiles,
    );
  }

  static Future<int> clearCategory(CacheCategory target) async {
    var deleted = 0;
    final roots = await _cacheRoots();
    final visited = <String>{};

    for (final root in roots) {
      try {
        await for (final ent in root.list(recursive: true, followLinks: false)) {
          if (ent is! File) continue;
          final norm = p.normalize(ent.path);
          if (!visited.add(norm)) continue;
          if (_classifyFile(ent) == target) {
            try {
              await ent.delete();
              deleted++;
            } catch (_) {}
          }
        }
      } catch (_) {}
    }
    return deleted;
  }

  static Future<int> clearAll() async {
    var total = 0;
    for (final cat in CacheCategory.values) {
      total += await clearCategory(cat);
    }
    return total;
  }
}