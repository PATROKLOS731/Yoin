import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// Debounced change batch emitted by [YoinFolderWatcher].
class FolderWatchBatch {
  const FolderWatchBatch({
    required this.addedAudioPaths,
    required this.needsFullRescan,
    required this.eventCount,
  });

  /// Newly created/modified local media file paths (when no deletions/moves occurred).
  final List<String> addedAudioPaths;

  /// True when files/folders were deleted, moved, renamed, or a large batch changed.
  final bool needsFullRescan;

  final int eventCount;
}

/// Live OS file-system watcher for offline music directories.
/// Uses `Directory.watch(recursive: true)` on desktop platforms with
/// nested-directory deduplication, write-completion stability checks,
/// and 1.2s debouncing so dropping tracks in Explorer updates Yoin live.
class YoinFolderWatcher {
  YoinFolderWatcher._();
  static final YoinFolderWatcher instance = YoinFolderWatcher._();

  static const Set<String> _mediaExtensions = {
    '.mp3',
    '.flac',
    '.m4a',
    '.aac',
    '.wav',
    '.ogg',
    '.opus',
    '.wma',
    '.alac',
    '.aiff',
    '.aif',
    '.ape',
    '.wv',
    '.dsf',
    '.dff',
    '.mp4',
    '.mkv',
    '.webm',
    '.mov',
    '.lrc',
    '.cue',
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
  };

  static const Set<String> _audioExtensions = {
    '.mp3',
    '.flac',
    '.m4a',
    '.aac',
    '.wav',
    '.ogg',
    '.opus',
    '.wma',
    '.alac',
    '.aiff',
    '.aif',
    '.ape',
    '.wv',
    '.dsf',
    '.dff',
  };

  static const Set<String> _ignoredTempExt = {
    '.tmp',
    '.part',
    '.crdownload',
    '.download',
    '.partial',
  };

  final Map<String, StreamSubscription<FileSystemEvent>> _subs = {};
  final ValueNotifier<int> watchedCount = ValueNotifier<int>(0);
  final ValueNotifier<bool> isEnabled = ValueNotifier<bool>(true);
  final ValueNotifier<bool> isSyncing = ValueNotifier<bool>(false);

  void Function(FolderWatchBatch batch)? _onBatch;
  Set<String> _lastRequestedRoots = <String>{};

  Timer? _debounce;
  final Set<String> _pendingAddedAudio = <String>{};
  bool _pendingFullRescan = false;
  int _pendingEvents = 0;
  int _stabilityRetries = 0;

  bool get isSupported =>
      !kIsWeb &&
      (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  /// Updates the set of watched root directories. Idempotent & fast (no-op if unchanged).
  void syncDirectories(
    Iterable<String> candidatePaths, {
    required void Function(FolderWatchBatch batch) onBatch,
  }) {
    _onBatch = onBatch;
    if (!isSupported) return;

    final normalized = _deduplicateRoots(candidatePaths);
    _lastRequestedRoots = normalized;

    if (!isEnabled.value) {
      _closeAllStreams();
      return;
    }

    // Remove watchers for directories no longer present
    final toRemove = _subs.keys
        .where((existing) => !normalized.contains(existing))
        .toList();
    for (final dirPath in toRemove) {
      unawaited(_subs.remove(dirPath)?.cancel());
    }

    // Attach watchers for new directories
    for (final dirPath in normalized) {
      if (_subs.containsKey(dirPath)) continue;
      try {
        final dir = Directory(dirPath);
        if (!dir.existsSync()) continue;
        final sub = dir.watch(recursive: true).listen(
          _handleEvent,
          onError: (_) {
            // Gracefully drop broken watcher (e.g., unplugged USB drive)
            unawaited(_subs.remove(dirPath)?.cancel());
            watchedCount.value = _subs.length;
          },
          cancelOnError: false,
        );
        _subs[dirPath] = sub;
      } catch (_) {
        // Ignore inaccessible system/network folders
      }
    }

    watchedCount.value = _subs.length;
  }

  void setEnabled(bool enabled) {
    if (isEnabled.value == enabled) return;
    isEnabled.value = enabled;
    if (!enabled) {
      _debounce?.cancel();
      _clearPending();
      _closeAllStreams();
    } else if (_onBatch != null) {
      syncDirectories(_lastRequestedRoots, onBatch: _onBatch!);
    }
  }

  void toggleEnabled() => setEnabled(!isEnabled.value);

  void markSyncComplete() {
    isSyncing.value = false;
  }

  void stopAll() {
    _debounce?.cancel();
    _debounce = null;
    _clearPending();
    _closeAllStreams();
    _onBatch = null;
  }

  void _closeAllStreams() {
    for (final sub in _subs.values) {
      unawaited(sub.cancel());
    }
    _subs.clear();
    watchedCount.value = 0;
  }

  void _clearPending() {
    _pendingAddedAudio.clear();
    _pendingFullRescan = false;
    _pendingEvents = 0;
    _stabilityRetries = 0;
  }

  Set<String> _deduplicateRoots(Iterable<String> rawPaths) {
    final valid = <String>[];
    for (final raw in rawPaths) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) continue;
      try {
        final dir = Directory(trimmed);
        if (!dir.existsSync()) continue;
        final norm = p.normalize(dir.absolute.path);
        valid.add(norm);
      } catch (_) {}
    }

    // Sort shortest paths first so parent directories prune nested child directories
    valid.sort((a, b) => a.length.compareTo(b.length));

    final result = <String>{};
    final lowerRoots = <String>[];
    final sep = Platform.pathSeparator;

    for (final path in valid) {
      final key = Platform.isWindows ? path.toLowerCase() : path;
      final alreadyCovered = lowerRoots.any(
        (parent) => key == parent || key.startsWith('$parent$sep'),
      );
      if (!alreadyCovered) {
        result.add(path);
        lowerRoots.add(key);
      }
    }
    return result;
  }

  bool _isIgnoredPath(String filePath) {
    final lower = filePath.toLowerCase();
    if (lower.contains(r'\$recycle.bin') ||
        lower.contains('system volume information') ||
        lower.contains('${Platform.pathSeparator}.git${Platform.pathSeparator}')) {
      return true;
    }
    final ext = p.extension(lower);
    if (_ignoredTempExt.contains(ext)) return true;
    return false;
  }

  void _handleEvent(FileSystemEvent event) {
    if (!isEnabled.value) return;
    final path = event.path;
    if (_isIgnoredPath(path)) return;

    final ext = p.extension(path).toLowerCase();
    final isKnownMedia = _mediaExtensions.contains(ext);
    final isKnownAudio = _audioExtensions.contains(ext);

    // For directory create/delete/move events (no extension), trigger a full rescan
    if (!isKnownMedia) {
      if (event is FileSystemDeleteEvent ||
          event is FileSystemMoveEvent ||
          event.isDirectory) {
        _pendingFullRescan = true;
        _pendingEvents++;
        _scheduleFlush();
      }
      return;
    }

    _pendingEvents++;
    if (event is FileSystemDeleteEvent || event is FileSystemMoveEvent) {
      _pendingFullRescan = true;
    } else if (isKnownAudio) {
      _pendingAddedAudio.add(path);
    } else {
      // Sidecar .lrc, .cue, or cover image updated -> rescan metadata/covers
      _pendingFullRescan = true;
    }

    if (_pendingAddedAudio.length > 6) {
      _pendingFullRescan = true;
    }

    _scheduleFlush();
  }

  void _scheduleFlush({int delayMs = 1200}) {
    _debounce?.cancel();
    _debounce = Timer(Duration(milliseconds: delayMs), _flushPending);
  }

  void _flushPending() {
    if (_pendingEvents == 0 || _onBatch == null || !isEnabled.value) {
      _clearPending();
      return;
    }

    // Verify newly dropped audio files finished copying (non-zero & readable)
    if (_pendingAddedAudio.isNotEmpty && _stabilityRetries < 3) {
      var anyUnstable = false;
      for (final filePath in _pendingAddedAudio) {
        final f = File(filePath);
        if (!f.existsSync()) continue;
        try {
          if (f.lengthSync() <= 0) {
            anyUnstable = true;
            break;
          }
          final raf = f.openSync(mode: FileMode.read);
          raf.closeSync();
        } catch (_) {
          anyUnstable = true;
          break;
        }
      }
      if (anyUnstable) {
        _stabilityRetries++;
        _scheduleFlush(delayMs: 1100);
        return;
      }
    }

    final existingAudio = _pendingAddedAudio
        .where((fp) => File(fp).existsSync())
        .toList(growable: false);

    final batch = FolderWatchBatch(
      addedAudioPaths: existingAudio,
      needsFullRescan: _pendingFullRescan || existingAudio.isEmpty,
      eventCount: _pendingEvents,
    );

    _clearPending();
    isSyncing.value = true;
    _onBatch?.call(batch);
  }
}
