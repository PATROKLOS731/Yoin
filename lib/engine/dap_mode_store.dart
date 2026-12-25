import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DapModeConfig {
  const DapModeConfig({
    this.enabled = false,
    this.offlineOnly = false,
    this.autoResumeOnLaunch = false,
    this.autoPlayOnHeadsetConnect = false,
    this.keepScreenOnWhilePlaying = false,
    this.volumeKeySkip = false,
  });

  final bool enabled;
  final bool offlineOnly;
  final bool autoResumeOnLaunch;
  final bool autoPlayOnHeadsetConnect;
  final bool keepScreenOnWhilePlaying;
  final bool volumeKeySkip;

  DapModeConfig copyWith({
    bool? enabled,
    bool? offlineOnly,
    bool? autoResumeOnLaunch,
    bool? autoPlayOnHeadsetConnect,
    bool? keepScreenOnWhilePlaying,
    bool? volumeKeySkip,
  }) {
    return DapModeConfig(
      enabled: enabled ?? this.enabled,
      offlineOnly: offlineOnly ?? this.offlineOnly,
      autoResumeOnLaunch: autoResumeOnLaunch ?? this.autoResumeOnLaunch,
      autoPlayOnHeadsetConnect:
          autoPlayOnHeadsetConnect ?? this.autoPlayOnHeadsetConnect,
      keepScreenOnWhilePlaying:
          keepScreenOnWhilePlaying ?? this.keepScreenOnWhilePlaying,
      volumeKeySkip: volumeKeySkip ?? this.volumeKeySkip,
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'offlineOnly': offlineOnly,
        'autoResumeOnLaunch': autoResumeOnLaunch,
        'autoPlayOnHeadsetConnect': autoPlayOnHeadsetConnect,
        'keepScreenOnWhilePlaying': keepScreenOnWhilePlaying,
        'volumeKeySkip': volumeKeySkip,
      };

  factory DapModeConfig.fromJson(Map<String, dynamic> m) => DapModeConfig(
        enabled: (m['enabled'] as bool?) ?? false,
        offlineOnly: (m['offlineOnly'] as bool?) ?? false,
        autoResumeOnLaunch: (m['autoResumeOnLaunch'] as bool?) ?? false,
        autoPlayOnHeadsetConnect:
            (m['autoPlayOnHeadsetConnect'] as bool?) ?? false,
        keepScreenOnWhilePlaying:
            (m['keepScreenOnWhilePlaying'] as bool?) ?? false,
        volumeKeySkip: (m['volumeKeySkip'] as bool?) ?? false,
      );
}

/// Dedicated Offline DAP (Digital Audio Player) controller for second-phone setups.
/// Manages Pure-Offline lock, Launch Auto-Resume, Wired/USB-DAC/Bluetooth Auto-Play,
/// and Desk Keep-Screen-On wake control.
class DapModeStore {
  static const _prefKey = 'yoin_dap_mode_v1';
  static const _dapChannel = MethodChannel('dev.yoin/dap');
  static const _sysUiChannel = MethodChannel('dev.yoin/system_ui');

  static DapModeConfig _cached = const DapModeConfig();
  static bool _loaded = false;
  static bool _bridgeBound = false;

  static DapModeConfig get cached => _cached;

  static Future<DapModeConfig> load() async {
    if (_loaded) return _cached;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefKey);
      if (raw != null && raw.isNotEmpty) {
        _cached = DapModeConfig.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      }
    } catch (_) {}
    return _cached;
  }

  static Future<void> save(DapModeConfig cfg) async {
    _cached = cfg;
    _loaded = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, jsonEncode(cfg.toJson()));
  }

  /// 1-Tap Dedicated Offline DAP Preset (locks offline, enables resume + headset/DAC auto-play).
  static Future<DapModeConfig> activateDedicatedDapPreset() async {
    const preset = DapModeConfig(
      enabled: true,
      offlineOnly: true,
      autoResumeOnLaunch: true,
      autoPlayOnHeadsetConnect: true,
      keepScreenOnWhilePlaying: false,
      volumeKeySkip: true,
    );
    await save(preset);
    return preset;
  }

  static void bindNativeOutputConnectListener({
    required VoidCallback onAudioOutputConnected,
    VoidCallback? onVolumeSkipNext,
    VoidCallback? onVolumeSkipPrev,
  }) {
    if (!Platform.isAndroid || _bridgeBound) return;
    _bridgeBound = true;
    _dapChannel.setMethodCallHandler((call) async {
      if (call.method == 'outputConnected') {
        final cfg = await load();
        if (cfg.autoPlayOnHeadsetConnect) {
          onAudioOutputConnected();
        }
      } else if (call.method == 'volumeSkip') {
        final cfg = await load();
        if (cfg.volumeKeySkip) {
          if (call.arguments == 'next') onVolumeSkipNext?.call();
          if (call.arguments == 'prev') onVolumeSkipPrev?.call();
        }
      }
    });
  }

  static Future<void> syncScreenWakeLock({required bool isPlaying}) async {
    if (!Platform.isAndroid) return;
    final cfg = await load();
    final keepOn = cfg.keepScreenOnWhilePlaying && isPlaying;
    try {
      await _sysUiChannel.invokeMethod<void>('setKeepScreenOn', {'on': keepOn});
    } catch (_) {}
  }
}
