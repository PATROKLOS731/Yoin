import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

typedef FolderProfileMap = Map<String, FolderProfile>;

class FolderProfile {
  const FolderProfile({
    this.eqPreset = 'flat',
    this.speed = 1.0,
    this.shuffle = false,
    this.lastTrackPath,
    this.lastPositionMs = 0,
  });

  final String eqPreset;
  final double speed;
  final bool shuffle;
  final String? lastTrackPath;
  final int lastPositionMs;

  static const presets = <String, String>{
    'flat': 'Flat',
    'bass': 'Bass Boost',
    'vocal': 'Vocal Focus',
    'night': 'Night Drive',
    'acoustic': 'Acoustic',
  };

  String get mpvAudioFilter => switch (eqPreset) {
        'bass' =>
          'lavfi=[equalizer=f=65:t=q:w=1.1:g=6,equalizer=f=150:t=q:w=1.1:g=3]',
        'vocal' =>
          'lavfi=[equalizer=f=220:t=q:w=1.2:g=-2,equalizer=f=2400:t=q:w=1.3:g=4,equalizer=f=5000:t=q:w=1.2:g=2]',
        'night' =>
          'lavfi=[equalizer=f=75:t=q:w=1.1:g=4,equalizer=f=3200:t=q:w=1.4:g=-2,equalizer=f=10000:t=q:w=1.4:g=2.5]',
        'acoustic' =>
          'lavfi=[equalizer=f=120:t=q:w=1.2:g=2,equalizer=f=1400:t=q:w=1.2:g=2,equalizer=f=8500:t=q:w=1.4:g=3]',
        _ => '',
      };

  FolderProfile copyWith({
    String? eqPreset,
    double? speed,
    bool? shuffle,
    String? lastTrackPath,
    int? lastPositionMs,
  }) {
    return FolderProfile(
      eqPreset: eqPreset ?? this.eqPreset,
      speed: speed ?? this.speed,
      shuffle: shuffle ?? this.shuffle,
      lastTrackPath: lastTrackPath ?? this.lastTrackPath,
      lastPositionMs: lastPositionMs ?? this.lastPositionMs,
    );
  }

  Map<String, dynamic> toJson() => {
        'eqPreset': eqPreset,
        'speed': speed,
        'shuffle': shuffle,
        'lastTrackPath': lastTrackPath,
        'lastPositionMs': lastPositionMs,
      };

  factory FolderProfile.fromJson(Map<String, dynamic> m) => FolderProfile(
        eqPreset: (m['eqPreset'] as String?) ?? 'flat',
        speed: ((m['speed'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 2.0),
        shuffle: (m['shuffle'] as bool?) ?? false,
        lastTrackPath: m['lastTrackPath'] as String?,
        lastPositionMs: (m['lastPositionMs'] as int?) ?? 0,
      );
}

class FolderProfileStore {
  static const _prefKey = 'yoin_folder_profiles_v1';
  static FolderProfileMap? _cache;

  static Future<FolderProfileMap> _loadAll() async {
    if (_cache != null) return _cache!;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefKey);
    final map = <String, FolderProfile>{};
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          if (entry.value is Map<String, dynamic>) {
            map[entry.key] = FolderProfile.fromJson(entry.value);
          }
        }
      } catch (_) {}
    }
    _cache = map;
    return map;
  }

  static Future<FolderProfile> get(String folderPath) async {
    final all = await _loadAll();
    return all[folderPath] ?? const FolderProfile();
  }

  static Future<void> save(String folderPath, FolderProfile profile) async {
    final all = await _loadAll();
    all[folderPath] = profile;
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(all.map((k, v) => MapEntry(k, v.toJson())));
    await prefs.setString(_prefKey, encoded);
  }
}