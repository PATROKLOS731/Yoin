import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';

class YoinWidgetQueueEntry {
  const YoinWidgetQueueEntry({
    required this.index,
    required this.title,
    required this.artist,
    required this.ext,
    required this.isCurrent,
  });

  final int index;
  final String title;
  final String artist;
  final String ext;
  final bool isCurrent;

  Map<String, dynamic> toJson() => {
        'index': index,
        'title': title,
        'artist': artist,
        'ext': ext,
        'isCurrent': isCurrent,
      };
}

class YoinWidgetBridge {
  static const _channel = MethodChannel('dev.yoin/widget');
  static bool _initialized = false;
  static String? _lastArtKey;
  static String? _lastQueueSignature;

  static void init({
    required VoidCallback onPlayPause,
    required VoidCallback onNext,
    required VoidCallback onPrevious,
    required VoidCallback onToggleFavorite,
    VoidCallback? onToggleShuffle,
    VoidCallback? onCycleRepeat,
    void Function(int index)? onJumpToQueueIndex,
  }) {
    if (!Platform.isAndroid || _initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'control') {
        final cmd = call.arguments as String?;
        if (cmd == null) return;
        if (cmd.startsWith('jumpQueue:')) {
          final idx = int.tryParse(cmd.substring(10));
          if (idx != null) onJumpToQueueIndex?.call(idx);
          return;
        }
        switch (cmd) {
          case 'playPause':
            onPlayPause();
          case 'next':
            onNext();
          case 'previous':
            onPrevious();
          case 'toggleFavorite':
            onToggleFavorite();
          case 'toggleShuffle':
            onToggleShuffle?.call();
          case 'cycleRepeat':
            onCycleRepeat?.call();
        }
      }
    });
  }

  static Future<void> sync({
    required String trackPath,
    required String title,
    required String artist,
    required bool isPlaying,
    required bool isFavorite,
    required String skin,
    Uint8List? artBytes,
    bool forceArt = false,
    bool isShuffle = false,
    String repeatMode = 'loop',
    String telemetry = '',
    int positionMs = 0,
    int durationMs = 0,
    String queueHeader = 'UP NEXT · QUEUE',
    List<YoinWidgetQueueEntry> queueItems = const [],
    bool forceQueue = false,
  }) async {
    if (!Platform.isAndroid) return;
    final artKey = '$trackPath|${artBytes?.length ?? 0}';
    final sendArt = forceArt || artKey != _lastArtKey;
    if (sendArt) _lastArtKey = artKey;

    final progressPermille = durationMs > 0
        ? ((positionMs / durationMs) * 1000.0).round().clamp(0, 1000)
        : 0;

    final qJson = jsonEncode(queueItems.map((e) => e.toJson()).toList());
    final queueSig = '$skin|$queueHeader|$qJson';
    final queueChanged = forceQueue || queueSig != _lastQueueSignature;
    if (queueChanged) _lastQueueSignature = queueSig;

    try {
      await _channel.invokeMethod<void>('updateWidget', {
        'title': title,
        'artist': artist,
        'isPlaying': isPlaying,
        'isFavorite': isFavorite,
        'isShuffle': isShuffle,
        'repeatMode': repeatMode,
        'telemetry': telemetry,
        'progressPermille': progressPermille,
        'queueHeader': queueHeader,
        'queueJson': qJson,
        'queueChanged': queueChanged,
        'skin': skin,
        'sendArt': sendArt,
        if (sendArt) 'artBytes': artBytes,
      });
    } catch (_) {}
  }
}
