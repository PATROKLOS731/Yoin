import 'dart:async';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../features/lyrics/lyrics_engine.dart';
import 'folder_scanner.dart';
import 'media_name_cleaner.dart';
import 'spotify_youtube_bridge.dart';
import 'stream_cache.dart';

enum DownloadStatus { queued, resolving, downloading, done, failed }

class DownloadEntry {
  const DownloadEntry({
    required this.trackPath,
    required this.title,
    required this.status,
    this.progress = 0.0,
    this.savedFilePath,
    this.error,
  });

  final String trackPath;
  final String title;
  final DownloadStatus status;
  final double progress;
  final String? savedFilePath;
  final String? error;

  bool get isActive =>
      status == DownloadStatus.queued ||
      status == DownloadStatus.resolving ||
      status == DownloadStatus.downloading;

  DownloadEntry copyWith({
    DownloadStatus? status,
    double? progress,
    String? savedFilePath,
    String? error,
  }) {
    return DownloadEntry(
      trackPath: trackPath,
      title: title,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      savedFilePath: savedFilePath ?? this.savedFilePath,
      error: error ?? this.error,
    );
  }
}

typedef DownloadTaskMap = Map<String, DownloadEntry>;

class YoinDownloaderState {
  const YoinDownloaderState({
    this.tasks = const {},
    this.defaultFolderPath = '',
    this.oneTapDefault = false,
    this.completedCounter = 0,
  });

  final DownloadTaskMap tasks;
  final String defaultFolderPath;
  final bool oneTapDefault;
  final int completedCounter;

  DownloadEntry? entryFor(String trackPath) => tasks[trackPath];

  int get activeCount => tasks.values.where((e) => e.isActive).length;

  YoinDownloaderState copyWith({
    DownloadTaskMap? tasks,
    String? defaultFolderPath,
    bool? oneTapDefault,
    int? completedCounter,
  }) {
    return YoinDownloaderState(
      tasks: tasks ?? this.tasks,
      defaultFolderPath: defaultFolderPath ?? this.defaultFolderPath,
      oneTapDefault: oneTapDefault ?? this.oneTapDefault,
      completedCounter: completedCounter ?? this.completedCounter,
    );
  }
}

class _QueuedJob {
  const _QueuedJob({required this.track, required this.targetDir});
  final YoinTrack track;
  final String targetDir;
}

class YoinDownloaderNotifier extends Notifier<YoinDownloaderState> {
  static const _prefFolderKey = 'yoin_dl_default_folder_v1';
  static const _prefOneTapKey = 'yoin_dl_one_tap_v1';

  final List<_QueuedJob> _pending = [];
  bool _processing = false;

  @override
  YoinDownloaderState build() {
    unawaited(_loadPrefs());
    return const YoinDownloaderState();
  }

  Future<String> _fallbackDefaultDir() async {
    if (Platform.isAndroid) {
      return '/storage/emulated/0/Music/Yoin Downloads';
    }
    final docs = await getApplicationDocumentsDirectory();
    return p.join(docs.path, 'Yoin Downloads');
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final savedDir = prefs.getString(_prefFolderKey);
    final oneTap = prefs.getBool(_prefOneTapKey) ?? false;
    final dir = (savedDir != null && savedDir.isNotEmpty)
        ? savedDir
        : await _fallbackDefaultDir();
    state = state.copyWith(
      defaultFolderPath: dir,
      oneTapDefault: oneTap,
    );
  }

  Future<void> setDefaultFolder(String path, {bool? oneTap}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefFolderKey, path);
    if (oneTap != null) {
      await prefs.setBool(_prefOneTapKey, oneTap);
    }
    state = state.copyWith(
      defaultFolderPath: path,
      oneTapDefault: oneTap ?? state.oneTapDefault,
    );
  }

  Future<void> enqueue(YoinTrack track, {String? targetFolderPath}) async {
    if (!track.isStream) return;
    final existing = state.tasks[track.path];
    if (existing != null &&
        (existing.isActive || existing.status == DownloadStatus.done)) {
      return;
    }

    var dir = targetFolderPath ?? state.defaultFolderPath;
    if (dir.isEmpty) dir = await _fallbackDefaultDir();

    _setEntry(
      track.path,
      DownloadEntry(
        trackPath: track.path,
        title: track.title,
        status: DownloadStatus.queued,
      ),
    );
    _pending.add(_QueuedJob(track: track, targetDir: dir));
    unawaited(_drainQueue());
  }

  Future<int> enqueueBatch(
    List<YoinTrack> tracks, {
    required String targetFolderPath,
  }) async {
    var added = 0;
    for (final t in tracks) {
      if (!t.isStream) continue;
      final existing = state.tasks[t.path];
      if (existing != null &&
          (existing.isActive || existing.status == DownloadStatus.done)) {
        continue;
      }
      _setEntry(
        t.path,
        DownloadEntry(
          trackPath: t.path,
          title: t.title,
          status: DownloadStatus.queued,
        ),
      );
      _pending.add(_QueuedJob(track: t, targetDir: targetFolderPath));
      added++;
    }
    if (added > 0) unawaited(_drainQueue());
    return added;
  }

  void _setEntry(String trackPath, DownloadEntry entry) {
    final updated = DownloadTaskMap.from(state.tasks);
    updated[trackPath] = entry;
    state = state.copyWith(tasks: updated);
  }

  Future<void> _drainQueue() async {
    if (_processing) return;
    _processing = true;
    try {
      while (_pending.isNotEmpty) {
        final job = _pending.removeAt(0);
        await _executeDownload(job);
      }
    } finally {
      _processing = false;
    }
  }

  String _sanitizeFilename(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return 'Yoin Track';
    return cleaned.length > 96 ? cleaned.substring(0, 96).trim() : cleaned;
  }

  String _buildBaseName(YoinTrack track) {
    final parsed = MediaNameCleaner.parse(track.title);
    final title = track.artistOverride != null ? track.title : parsed.title;
    final artist = track.artistOverride ?? parsed.artist;
    if (artist != null &&
        artist.trim().isNotEmpty &&
        !title.toLowerCase().contains(artist.toLowerCase())) {
      return _sanitizeFilename('$artist - $title');
    }
    return _sanitizeFilename(title);
  }

  Future<void> _executeDownload(_QueuedJob job) async {
    final track = job.track;
    final key = track.path;
    final baseName = _buildBaseName(track);

    _setEntry(
      key,
      DownloadEntry(
        trackPath: key,
        title: track.title,
        status: DownloadStatus.resolving,
        progress: 0.05,
      ),
    );

    try {
      final dir = Directory(job.targetDir);
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }

      String? finalFilePath;

      // Fast path: if already cached by StreamCache, copy straight to target folder!
      final cachedPath = await StreamCache.getCachedPath(key);
      if (cachedPath != null && File(cachedPath).existsSync()) {
        final ext = p.extension(cachedPath).isNotEmpty
            ? p.extension(cachedPath)
            : '.m4a';
        final outFile = _uniqueFile(dir.path, baseName, ext);
        await File(cachedPath).copy(outFile.path);
        finalFilePath = outFile.path;
      } else {
        // Resolve live YouTube Music audio stream URL
        final streamUrl =
            await SpotifyYouTubeBridge.resolveAudioStreamUrl(track);
        if (streamUrl == null || streamUrl.isEmpty) {
          throw Exception('Could not resolve audio stream');
        }

        _setEntry(
          key,
          DownloadEntry(
            trackPath: key,
            title: track.title,
            status: DownloadStatus.downloading,
            progress: 0.1,
          ),
        );

        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 12);
        IOSink? sink;
        File? partFile;

        try {
          final req = await client.getUrl(Uri.parse(streamUrl));
          req.headers.set(
            'User-Agent',
            'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/131.0.0.0 Mobile Safari/537.36',
          );
          final res = await req.close().timeout(const Duration(seconds: 20));
          if (res.statusCode < 200 || res.statusCode >= 300) {
            throw Exception('HTTP ${res.statusCode}');
          }

          final mime = res.headers.contentType?.mimeType.toLowerCase() ?? '';
          final ext = mime.contains('webm') || mime.contains('opus')
              ? '.opus'
              : '.m4a';
          final targetFile = _uniqueFile(dir.path, baseName, ext);
          partFile = File('${targetFile.path}.yoin_part');
          sink = partFile.openWrite();

          final total = res.contentLength;
          var received = 0;
          var lastReported = 0.0;

          await for (final chunk in res) {
            sink.add(chunk);
            received += chunk.length;
            if (total > 0) {
              final frac = (received / total).clamp(0.05, 0.98);
              if (frac - lastReported >= 0.04) {
                lastReported = frac;
                _setEntry(
                  key,
                  DownloadEntry(
                    trackPath: key,
                    title: track.title,
                    status: DownloadStatus.downloading,
                    progress: frac,
                  ),
                );
              }
            }
          }

          await sink.flush();
          await sink.close();
          sink = null;

          if (partFile.lengthSync() < 8192) {
            throw Exception('Downloaded file too small');
          }
          await partFile.rename(targetFile.path);
          finalFilePath = targetFile.path;
        } catch (_) {
          try {
            await sink?.close();
          } catch (_) {}
          try {
            if (partFile != null && partFile.existsSync()) {
              partFile.deleteSync();
            }
          } catch (_) {}
          rethrow;
        } finally {
          client.close(force: true);
        }
      }

      // Fetch & cache synced .lrc sidecar for the new offline file (best-effort)
      final ytId = key.startsWith('yoin_stream://yt/')
          ? key.substring('yoin_stream://yt/'.length)
          : null;
      unawaited(
        LyricsEngine.fetchAndCacheBestLyrics(
          mediaPath: finalFilePath,
          rawTitle: baseName,
          ytVideoId: ytId,
          forceRetry: false,
        ),
      );

      _setEntry(
        key,
        DownloadEntry(
          trackPath: key,
          title: track.title,
          status: DownloadStatus.done,
          progress: 1.0,
          savedFilePath: finalFilePath,
        ),
      );
      state = state.copyWith(completedCounter: state.completedCounter + 1);
    } catch (e) {
      _setEntry(
        key,
        DownloadEntry(
          trackPath: key,
          title: track.title,
          status: DownloadStatus.failed,
          progress: 0.0,
          error: e.toString(),
        ),
      );
    }
  }

  File _uniqueFile(String dirPath, String baseName, String ext) {
    var candidate = File(p.join(dirPath, '$baseName$ext'));
    var n = 2;
    while (candidate.existsSync()) {
      candidate = File(p.join(dirPath, '$baseName ($n)$ext'));
      n++;
    }
    return candidate;
  }
}

final yoinDownloaderProvider =
    NotifierProvider<YoinDownloaderNotifier, YoinDownloaderState>(
  YoinDownloaderNotifier.new,
);