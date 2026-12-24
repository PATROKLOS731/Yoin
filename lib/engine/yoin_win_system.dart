import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'folder_scanner.dart';
import 'yoin_player.dart';

/// Native Windows integration bridge (SMTC media card, hardware keys,
/// taskbar preview toolbar + progress, system tray, file-open & drag-drop).
class YoinWinSystem {
  YoinWinSystem._();
  static final YoinWinSystem instance = YoinWinSystem._();

  static const _channel = MethodChannel('yoin/system');
  static const _prefCloseToTray = 'yoin_win_close_to_tray_v1';
  static const _audioExts = <String>{
    '.mp3', '.flac', '.wav', '.m4a', '.aac', '.ogg', '.opus', '.wma', '.alac', '.aiff',
  };
  static const _videoExts = <String>{
    '.mp4', '.mkv', '.webm', '.mov',
  };

  final ValueNotifier<bool> closeToTray = ValueNotifier<bool>(true);

  bool _initialized = false;
  bool _prefsLoaded = false;
  YoinPlayerNotifier? _notifier;
  VoidCallback? _posListener;
  DateTime _lastProgressPush = DateTime.fromMillisecondsSinceEpoch(0);
  List<String> _pendingLaunchPaths = const [];
  bool _pendingScheduled = false;

  String? _lastPath;
  String? _lastTitle;
  String? _lastArtist;
  int _lastArtLen = -1;
  bool? _lastIsPlaying;
  bool? _lastHasTrack;

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  void queueInitialLaunchArgs(List<String> args) {
    if (!isSupported || args.isEmpty) return;
    final files = _filterMediaPaths(args);
    if (files.isNotEmpty) {
      _pendingLaunchPaths = files;
    }
  }

  Future<void> _ensurePrefsLoaded() async {
    if (_prefsLoaded || !isSupported) return;
    _prefsLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getBool(_prefCloseToTray) ?? true;
      closeToTray.value = saved;
      await _pushCloseToTrayNative(saved);
    } catch (_) {}
  }

  Future<void> _pushCloseToTrayNative(bool enabled) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('setCloseToTray', <String, Object>{
        'enabled': enabled,
      });
    } catch (_) {}
  }

  void bindNotifier(YoinPlayerNotifier notifier) {
    if (!isSupported) return;
    if (!_initialized) {
      _initialized = true;
      _channel.setMethodCallHandler(_handleNativeCall);
    }
    unawaited(_ensurePrefsLoaded());

    if (!identical(_notifier, notifier)) {
      if (_notifier != null && _posListener != null) {
        _notifier!.positionNotifier.removeListener(_posListener!);
      }

      _notifier = notifier;
      _posListener = () {
        final now = DateTime.now();
        if (now.difference(_lastProgressPush).inMilliseconds < 900) return;
        _lastProgressPush = now;
        final pos = notifier.positionNotifier.value;
        final dur = notifier.durationNotifier.value;
        _channel.invokeMethod<void>('updateProgress', <String, Object>{
          'positionMs': pos.inMilliseconds,
          'durationMs': dur.inMilliseconds,
        }).catchError((_) {});
      };
      notifier.positionNotifier.addListener(_posListener!);
    }

    if (_pendingLaunchPaths.isNotEmpty && !_pendingScheduled) {
      _pendingScheduled = true;
      final queued = List<String>.from(_pendingLaunchPaths);
      _pendingLaunchPaths = const [];
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(
          Future<void>.delayed(const Duration(milliseconds: 550), () {
            _pendingScheduled = false;
            return _openLocalPaths(queued);
          }),
        );
      });
    }
  }

  Future<void> _handleNativeCall(MethodCall call) async {
    if (call.method == 'openFiles') {
      final raw = call.arguments;
      if (raw is List) {
        final paths = raw.whereType<String>().toList();
        await _openLocalPaths(paths);
      }
      return;
    }

    if (call.method != 'mediaCommand') return;
    final cmd = call.arguments as String?;
    final n = _notifier;
    if (cmd == null || n == null) return;

    switch (cmd) {
      case 'play':
        await n.play();
      case 'pause':
        await n.pause(userInitiated: true);
      case 'togglePlayPause':
        await n.togglePlayPause();
      case 'next':
        await n.next();
      case 'previous':
        await n.previous();
      case 'stop':
        await n.pause(userInitiated: true);
    }
  }

  List<String> _filterMediaPaths(List<String> rawPaths) {
    final out = <String>[];
    for (final raw in rawPaths) {
      final cleaned = raw.trim().replaceAll('"', '');
      if (cleaned.isEmpty || cleaned.startsWith('-')) continue;
      try {
        final type = FileSystemEntity.typeSync(cleaned);
        if (type == FileSystemEntityType.directory) {
          final folderFiles = <String>[];
          for (final ent in Directory(cleaned).listSync(followLinks: false)) {
            if (ent is! File) continue;
            final e = p.extension(ent.path).toLowerCase();
            if (_audioExts.contains(e) || _videoExts.contains(e)) {
              folderFiles.add(ent.absolute.path);
            }
          }
          folderFiles.sort(
            (a, b) => p.basename(a).toLowerCase().compareTo(
                  p.basename(b).toLowerCase(),
                ),
          );
          out.addAll(folderFiles);
          continue;
        }
        if (type == FileSystemEntityType.file) {
          final ext = p.extension(cleaned).toLowerCase();
          if (_audioExts.contains(ext) || _videoExts.contains(ext)) {
            out.add(File(cleaned).absolute.path);
          }
        }
      } catch (_) {}
    }
    return out;
  }

  YoinTrack _trackFromFile(String filePath) {
    final ext = p.extension(filePath).toLowerCase();
    final isVideo = _videoExts.contains(ext);
    final lrcCandidate = p.setExtension(filePath, '.lrc');
    String? lrcPath;
    try {
      if (File(lrcCandidate).existsSync()) {
        lrcPath = lrcCandidate;
      }
    } catch (_) {}

    return YoinTrack(
      path: filePath,
      title: p.basenameWithoutExtension(filePath),
      extension: ext.replaceFirst('.', '').toUpperCase(),
      isVideo: isVideo,
      folderPath: p.dirname(filePath),
      lrcPath: lrcPath,
    );
  }

  Future<void> _openLocalPaths(List<String> rawPaths) async {
    final n = _notifier;
    final files = _filterMediaPaths(rawPaths);
    if (files.isEmpty) return;
    if (n == null) {
      _pendingLaunchPaths = files;
      return;
    }

    if (files.length == 1) {
      final targetPath = files.first;
      final folder = p.dirname(targetPath);
      final targetExt = p.extension(targetPath).toLowerCase();
      final isVideo = _videoExts.contains(targetExt);

      final siblings = <String>[];
      try {
        final dir = Directory(folder);
        for (final ent in dir.listSync(followLinks: false)) {
          if (ent is! File) continue;
          final e = p.extension(ent.path).toLowerCase();
          if (isVideo ? _videoExts.contains(e) : _audioExts.contains(e)) {
            siblings.add(ent.absolute.path);
          }
        }
        siblings.sort(
          (a, b) => p.basename(a).toLowerCase().compareTo(
                p.basename(b).toLowerCase(),
              ),
        );
      } catch (_) {}

      final lowerTarget = targetPath.toLowerCase();
      final idx = siblings.indexWhere((s) => s.toLowerCase() == lowerTarget);
      if (siblings.isNotEmpty && idx >= 0) {
        final tracks = siblings.map(_trackFromFile).toList();
        await n.playTracks(tracks, startIndex: idx);
        return;
      }
    }

    final tracks = files.map(_trackFromFile).toList();
    await n.playTracks(tracks, startIndex: 0);
  }

  void syncState({
    required YoinTrack? track,
    required Uint8List? artBytes,
    required bool isPlaying,
  }) {
    if (!isSupported) return;
    final hasTrack = track != null;

    if (hasTrack) {
      final title = track.title;
      final artist = track.artistOverride ?? 'Local Library';
      final segments = track.path
          .split(RegExp(r'[\\/]'))
          .where((s) => s.isNotEmpty)
          .toList();
      final album = segments.length >= 2 ? segments[segments.length - 2] : 'Yoin';
      final artLen = artBytes?.length ?? 0;

      final metaChanged = track.path != _lastPath ||
          title != _lastTitle ||
          artist != _lastArtist;
      final artChanged = metaChanged || artLen != _lastArtLen;

      if (metaChanged || artChanged) {
        _lastPath = track.path;
        _lastTitle = title;
        _lastArtist = artist;
        _lastArtLen = artLen;
        _channel.invokeMethod<void>('updateMetadata', <String, Object?>{
          'title': title,
          'artist': artist,
          'album': album,
          'updateArt': artChanged,
          'art': artChanged ? artBytes : null,
        }).catchError((_) {});
      }
    } else if (_lastPath != null) {
      _lastPath = null;
      _lastTitle = null;
      _lastArtist = null;
      _lastArtLen = -1;
      _channel.invokeMethod<void>('updateMetadata', <String, Object?>{
        'title': 'Yoin',
        'artist': '',
        'album': '',
        'updateArt': true,
        'art': null,
      }).catchError((_) {});
    }

    if (isPlaying != _lastIsPlaying || hasTrack != _lastHasTrack) {
      _lastIsPlaying = isPlaying;
      _lastHasTrack = hasTrack;
      _channel.invokeMethod<void>('updatePlayback', <String, Object>{
        'isPlaying': isPlaying,
        'hasTrack': hasTrack,
      }).catchError((_) {});
    }
  }

  Future<void> setCloseToTray(bool enabled) async {
    if (!isSupported) return;
    closeToTray.value = enabled;
    await _pushCloseToTrayNative(enabled);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefCloseToTray, enabled);
    } catch (_) {}
  }

  Future<bool> openExternalUrl(String url) async {
    if (!isSupported || url.isEmpty) return false;
    try {
      await _channel.invokeMethod<void>('openUrl', <String, Object>{
        'url': url,
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> quit() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('quit');
    } catch (_) {}
  }
}

class YoinWinSystemBridge extends StatefulWidget {
  const YoinWinSystemBridge({
    super.key,
    required this.track,
    required this.artBytes,
    required this.isPlaying,
    required this.notifier,
  });

  final YoinTrack? track;
  final Uint8List? artBytes;
  final bool isPlaying;
  final YoinPlayerNotifier notifier;

  @override
  State<YoinWinSystemBridge> createState() => _YoinWinSystemBridgeState();
}

class _YoinWinSystemBridgeState extends State<YoinWinSystemBridge> {
  @override
  void initState() {
    super.initState();
    _push();
  }

  @override
  void didUpdateWidget(covariant YoinWinSystemBridge oldWidget) {
    super.didUpdateWidget(oldWidget);
    _push();
  }

  void _push() {
    final sys = YoinWinSystem.instance;
    sys.bindNotifier(widget.notifier);
    sys.syncState(
      track: widget.track,
      artBytes: widget.artBytes,
      isPlaying: widget.isPlaying,
    );
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}