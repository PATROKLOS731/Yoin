import 'dart:io';
import 'package:flutter/services.dart';

class YoinWidgetBridge {
  static const _channel = MethodChannel('dev.yoin/widget');
  static bool _initialized = false;
  static String? _lastArtKey;

  static void init({
    required VoidCallback onPlayPause,
    required VoidCallback onNext,
    required VoidCallback onPrevious,
    required VoidCallback onToggleFavorite,
  }) {
    if (!Platform.isAndroid || _initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'control') {
        switch (call.arguments as String?) {
          case 'playPause':
            onPlayPause();
          case 'next':
            onNext();
          case 'previous':
            onPrevious();
          case 'toggleFavorite':
            onToggleFavorite();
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
  }) async {
    if (!Platform.isAndroid) return;
    final artKey = '$trackPath|${artBytes?.length ?? 0}';
    final sendArt = forceArt || artKey != _lastArtKey;
    if (sendArt) _lastArtKey = artKey;

    try {
      await _channel.invokeMethod<void>('updateWidget', {
        'title': title,
        'artist': artist,
        'isPlaying': isPlaying,
        'isFavorite': isFavorite,
        'skin': skin,
        'sendArt': sendArt,
        if (sendArt) 'artBytes': artBytes,
      });
    } catch (_) {}
  }
}