import 'dart:io';
import 'package:flutter/services.dart';

class YoinAudioFocusBridge {
  static const _channel = MethodChannel('dev.yoin/audio_focus');
  static bool _initialized = false;

  static void init({
    required VoidCallback onNoisyOrLoss,
    required VoidCallback onTransientLoss,
    required VoidCallback onDuck,
    required VoidCallback onGain,
  }) {
    if (!Platform.isAndroid || _initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'event') {
        switch (call.arguments as String?) {
          case 'noisy' || 'loss':
            onNoisyOrLoss();
          case 'loss_transient':
            onTransientLoss();
          case 'duck':
            onDuck();
          case 'gain':
            onGain();
        }
      }
    });
  }

  static Future<bool> requestFocus() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _channel.invokeMethod<bool>('requestFocus') ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> abandonFocus() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('abandonFocus');
    } catch (_) {}
  }
}