import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef ShakeJsonMap = Map<String, dynamic>;

enum ShakeSensitivity { low, medium, high }

extension ShakeSensitivityX on ShakeSensitivity {
  String get shortLabel => switch (this) {
        ShakeSensitivity.low => 'LOW',
        ShakeSensitivity.medium => 'MED',
        ShakeSensitivity.high => 'HIGH',
      };

  String get fullLabel => switch (this) {
        ShakeSensitivity.low => 'Low (Bumpy Ride Safe)',
        ShakeSensitivity.medium => 'Medium (Balanced)',
        ShakeSensitivity.high => 'High (Light Flick)',
      };

  ShakeSensitivity get next => switch (this) {
        ShakeSensitivity.low => ShakeSensitivity.medium,
        ShakeSensitivity.medium => ShakeSensitivity.high,
        ShakeSensitivity.high => ShakeSensitivity.low,
      };
}

class ShakeConfig {
  const ShakeConfig({
    this.driveShakeEnabled = true,
    this.globalShakeEnabled = false,
    this.sensitivity = ShakeSensitivity.medium,
  });

  final bool driveShakeEnabled;
  final bool globalShakeEnabled;
  final ShakeSensitivity sensitivity;

  ShakeConfig copyWith({
    bool? driveShakeEnabled,
    bool? globalShakeEnabled,
    ShakeSensitivity? sensitivity,
  }) {
    return ShakeConfig(
      driveShakeEnabled: driveShakeEnabled ?? this.driveShakeEnabled,
      globalShakeEnabled: globalShakeEnabled ?? this.globalShakeEnabled,
      sensitivity: sensitivity ?? this.sensitivity,
    );
  }
}

class YoinShakeBridge {
  static const _shakeEvents = EventChannel('dev.yoin/shake');
  static const _sysUi = MethodChannel('dev.yoin/system_ui');

  static bool driveModeOpen = false;

  static Stream<void> shakeStream(ShakeSensitivity sensitivity) {
    if (!Platform.isAndroid) return const Stream.empty();
    return _shakeEvents
        .receiveBroadcastStream(sensitivity.name)
        .map((_) {});
  }

  static Future<void> setKeepScreenOn(bool on) async {
    if (!Platform.isAndroid) return;
    try {
      await _sysUi.invokeMethod<void>('setKeepScreenOn', {'on': on});
    } catch (_) {}
  }
}

class ShakeSettingsNotifier extends Notifier<ShakeConfig> {
  static const _prefKey = 'yoin_shake_cfg_v1';

  @override
  ShakeConfig build() {
    unawaited(_load());
    return const ShakeConfig();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefKey);
      if (raw == null || raw.isEmpty) return;
      final m = jsonDecode(raw) as ShakeJsonMap;
      final sensName = (m['sensitivity'] as String?) ?? 'medium';
      final sens = switch (sensName) {
        'low' => ShakeSensitivity.low,
        'high' => ShakeSensitivity.high,
        _ => ShakeSensitivity.medium,
      };
      state = ShakeConfig(
        driveShakeEnabled: (m['drive'] as bool?) ?? true,
        globalShakeEnabled: (m['global'] as bool?) ?? false,
        sensitivity: sens,
      );
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefKey,
        jsonEncode({
          'drive': state.driveShakeEnabled,
          'global': state.globalShakeEnabled,
          'sensitivity': state.sensitivity.name,
        }),
      );
    } catch (_) {}
  }

  Future<void> setDriveShake(bool v) async {
    state = state.copyWith(driveShakeEnabled: v);
    await _save();
  }

  Future<void> setGlobalShake(bool v) async {
    state = state.copyWith(globalShakeEnabled: v);
    await _save();
  }

  Future<void> setSensitivity(ShakeSensitivity s) async {
    state = state.copyWith(sensitivity: s);
    await _save();
  }
}

final shakeSettingsProvider =
    NotifierProvider<ShakeSettingsNotifier, ShakeConfig>(
  ShakeSettingsNotifier.new,
);