import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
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
    this.lastCompletedFilePath,
  });

  final DownloadTaskMap tasks;
  final String defaultFolderPath;
  final bool oneTapDefault;
  final int completedCounter;
  final String? lastCompletedFilePath;

  DownloadEntry? entryFor(String trackPath) => tasks[trackPath];

  int get activeCount => tasks.values.where((e) => e.isActive).length;

  YoinDownloaderState copyWith({
    DownloadTaskMap? tasks,
    String? defaultFolderPath,
    bool? oneTapDefault,
    int? completedCounter,
    String? lastCompletedFilePath,
  }) {
    return YoinDownloaderState(
      tasks: tasks ?? this.tasks,
      defaultFolderPath: defaultFolderPath ?? this.defaultFolderPath,
      oneTapDefault: oneTapDefault ?? this.oneTapDefault,
      completedCounter: completedCounter ?? this.completedCounter,
      lastCompletedFilePath:
          lastCompletedFilePath ?? this.lastCompletedFilePath,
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

  Future<bool> _canWriteDir(Directory dir) async {
    try {
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final probe = File(
        p.join(dir.path, '.yoin_probe_${DateTime.now().microsecondsSinceEpoch}'),
      );
      await probe.writeAsBytes(const [0]);
      if (probe.existsSync()) probe.deleteSync();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Directory> _ensureWritableDir(String preferredPath) async {
    final target = Directory(preferredPath);
    if (await _canWriteDir(target)) return target;

    if (Platform.isAndroid) {
      try {
        final status = await Permission.manageExternalStorage.status;
        if (!status.isGranted) {
          await Permission.manageExternalStorage.request();
        }
        if (await _canWriteDir(target)) return target;
      } catch (_) {}

      try {
        final ext = await getExternalStorageDirectory();
        if (ext != null) {
          final fallback = Directory(p.join(ext.path, 'Yoin Downloads'));
          if (await _canWriteDir(fallback)) return fallback;
        }
      } catch (_) {}
    }

    final docs = await getApplicationDocumentsDirectory();
    final safe = Directory(p.join(docs.path, 'Yoin Downloads'));
    if (!safe.existsSync()) safe.createSync(recursive: true);
    return safe;
  }

  StreamInfo? _pickDownloadableStream(StreamManifest manifest) {
    final audioList = manifest.audioOnly.toList()
      ..sort((a, b) =>
          b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond));
    if (audioList.isNotEmpty) {
      final mp4 = audioList
          .where((s) => s.container.name.toLowerCase() == 'mp4')
          .toList();
      if (mp4.isNotEmpty) return mp4.first;
      return audioList.first;
    }
    if (manifest.muxed.isNotEmpty) {
      final mux = manifest.muxed.toList()
        ..sort((a, b) =>
            b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond));
      return mux.first;
    }
    return null;
  }

  Future<String> _downloadViaExplode({
    required String videoId,
    required Directory dir,
    required String baseName,
    required String key,
    required String trackTitle,
  }) async {
    final yt = YoutubeExplode();
    final clientSets = <List<YoutubeApiClient>?>[
      [YoutubeApiClient.androidVr],
      [YoutubeApiClient.ios],
      [YoutubeApiClient.tv],
      [YoutubeApiClient.safari],
      null,
    ];

    Object? lastError;
    try {
      for (final clients in clientSets) {
        IOSink? sink;
        File? partFile;
        try {
          final manifest = clients == null
              ? await yt.videos.streams
                  .getManifest(videoId)
                  .timeout(const Duration(seconds: 12))
              : await yt.videos.streams
                  .getManifest(videoId, ytClients: clients)
                  .timeout(const Duration(seconds: 12));

          final streamInfo = _pickDownloadableStream(manifest);
          if (streamInfo == null) continue;

          final container = streamInfo.container.name.toLowerCase();
          final ext = container == 'webm' ? '.opus' : '.m4a';
          final targetFile = _uniqueFile(dir.path, baseName, ext);
          partFile = File('${targetFile.path}.yoin_part');
          sink = partFile.openWrite();

          _setEntry(
            key,
            DownloadEntry(
              trackPath: key,
              title: trackTitle,
              status: DownloadStatus.downloading,
              progress: 0.08,
            ),
          );

          final total = streamInfo.size.totalBytes;
          var received = 0;
          var lastReported = 0.08;

          final byteStream = yt.videos.streams.get(streamInfo);
          await for (final chunk
              in byteStream.timeout(const Duration(seconds: 25))) {
            sink.add(chunk);
            received += chunk.length;
            if (total > 0) {
              final frac = (received / total).clamp(0.08, 0.98);
              if (frac - lastReported >= 0.04) {
                lastReported = frac;
                _setEntry(
                  key,
                  DownloadEntry(
                    trackPath: key,
                    title: trackTitle,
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

          if (!partFile.existsSync() || partFile.lengthSync() < 8192) {
            throw Exception('Downloaded stream was empty');
          }
          await partFile.rename(targetFile.path);
          return targetFile.path;
        } catch (e) {
          lastError = e;
          debugPrint('[YOIN DL] Client attempt failed ($clients): $e');
          try {
            await sink?.close();
          } catch (_) {}
          try {
            if (partFile != null && partFile.existsSync()) {
              partFile.deleteSync();
            }
          } catch (_) {}
        }
      }
    } finally {
      yt.close();
    }

    throw Exception(lastError?.toString() ?? 'All YouTube audio clients failed');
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
      final dir = await _ensureWritableDir(job.targetDir);
      String finalFilePath;

      // Fast path: if already cached by StreamCache, copy straight to target folder
      final cachedPath = await StreamCache.getCachedPath(key);
      if (cachedPath != null &&
          File(cachedPath).existsSync() &&
          File(cachedPath).lengthSync() >= 8192) {
        final ext = p.extension(cachedPath).isNotEmpty
            ? p.extension(cachedPath)
            : '.m4a';
        final outFile = _uniqueFile(dir.path, baseName, ext);
        await File(cachedPath).copy(outFile.path);
        finalFilePath = outFile.path;
      } else {
        final videoId = await SpotifyYouTubeBridge.resolveVideoId(track);
        if (videoId == null || videoId.isEmpty) {
          throw Exception('Could not match track on YouTube');
        }

        finalFilePath = await _downloadViaExplode(
          videoId: videoId,
          dir: dir,
          baseName: baseName,
          key: key,
          trackTitle: track.title,
        );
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
      state = state.copyWith(
        completedCounter: state.completedCounter + 1,
        lastCompletedFilePath: finalFilePath,
      );
    } catch (e) {
      SpotifyYouTubeBridge.invalidateUrlCache(key);
      debugPrint('[YOIN DL ERROR] $e');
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