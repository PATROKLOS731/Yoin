import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'folder_scanner.dart';
import 'yoin_player.dart';

/// Native Windows integration bridge (SMTC media card, hardware keys,
/// taskbar preview toolbar + progress, and system tray hide-to-tray).
class YoinWinSystem {
  YoinWinSystem._();
  static final YoinWinSystem instance = YoinWinSystem._();

  static const _channel = MethodChannel('yoin/system');

  bool _initialized = false;
  YoinPlayerNotifier? _notifier;
  VoidCallback? _posListener;
  DateTime _lastProgressPush = DateTime.fromMillisecondsSinceEpoch(0);

  String? _lastPath;
  String? _lastTitle;
  String? _lastArtist;
  int _lastArtLen = -1;
  bool? _lastIsPlaying;
  bool? _lastHasTrack;

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  void bindNotifier(YoinPlayerNotifier notifier) {
    if (!isSupported) return;
    if (!_initialized) {
      _initialized = true;
      _channel.setMethodCallHandler(_handleNativeCall);
    }
    if (identical(_notifier, notifier)) return;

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

  Future<void> _handleNativeCall(MethodCall call) async {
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
    try {
      await _channel.invokeMethod<void>('setCloseToTray', <String, Object>{
        'enabled': enabled,
      });
    } catch (_) {}
  }

  Future<void> quit() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('quit');
    } catch (_) {}
  }
}

/// Zero-size lifecycle widget that syncs Yoin playback state into Windows SMTC,
/// taskbar preview toolbar/progress, and system tray tooltip.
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