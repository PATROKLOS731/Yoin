import 'dart:convert';
import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';

class EqPreset {
  const EqPreset({
    required this.id,
    required this.label,
    required this.bands,
    this.bassBoost = 0.0,
  });

  final String id;
  final String label;
  final List<double> bands;
  final double bassBoost;
}

class SoundLabConfig {
  const SoundLabConfig({
    this.bands = defaultBands,
    this.bassBoost = 0.0,
    this.fxMode = 'normal',
    this.mono = false,
    this.balance = 0.0,
    this.trimSilence = false,
    this.normalizeLoudness = false,
    this.speed = 1.0,
    this.pitchSemitones = 0.0,
    this.preampDb = 0.0,
    this.peakLimiterEnabled = true,
    this.bypassDsp = false,
    this.replayGainMode = 'off',
    this.replayGainPreampDb = 0.0,
    this.replayGainFallbackDb = -1.0,
    this.replayGainPreventClip = true,
    this.exclusiveOutput = false,
    this.autoSwitchDeviceProfile = true,
    this.autoEqName,
    this.autoEqFilter = '',
    this.autoEqPreampDb = 0.0,
    this.bitPerfectMode = false,
    this.gaplessPlayback = true,
    this.crossfeedMode = 'off',
  });

  static const frequencies = <int>[
    31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000,
  ];
  static const bandLabels = <String>[
    '31', '62', '125', '250', '500', '1K', '2K', '4K', '8K', '16K',
  ];
  static const defaultBands = <double>[0, 0, 0, 0, 0, 0, 0, 0, 0, 0];

  static const crossfeedModes = <String, String>{
    'off': 'Off',
    'subtle': 'Subtle',
    'meier': 'Meier',
    'cmoy': 'Chu Moy',
    'studio': 'Studio',
  };

  static const replayGainModes = <String, String>{
    'off': 'Off',
    'track': 'Track',
    'album': 'Album',
  };

  static const eqPresets = <EqPreset>[
    EqPreset(
      id: 'flat',
      label: 'Flat',
      bands: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
      bassBoost: 0.0,
    ),
    EqPreset(
      id: 'bass',
      label: 'Bass Boost',
      bands: [5.5, 4.5, 3.0, 1.0, 0.0, 0.0, 0.5, 1.5, 2.0, 1.5],
      bassBoost: 4.5,
    ),
    EqPreset(
      id: 'vocal',
      label: 'Vocal',
      bands: [-1.5, -1.0, 0.0, 1.5, 3.5, 4.5, 3.5, 2.0, 0.5, 0.0],
      bassBoost: 0.0,
    ),
    EqPreset(
      id: 'late_night',
      label: 'Late Night',
      bands: [2.5, 2.0, 1.0, 0.0, -1.0, -1.5, -1.0, 0.5, 1.5, 1.0],
      bassBoost: 1.5,
    ),
    EqPreset(
      id: 'punchy',
      label: 'Punchy',
      bands: [4.0, 3.5, 1.5, -1.0, -0.5, 1.0, 2.5, 3.5, 4.0, 3.0],
      bassBoost: 2.5,
    ),
    EqPreset(
      id: 'warm_vinyl',
      label: 'Warm Vinyl',
      bands: [2.0, 2.5, 1.5, 1.0, 0.5, 0.0, -0.5, -1.0, -1.5, -2.0],
      bassBoost: 1.0,
    ),
  ];

  static const fxLabels = <String, String>{
    'normal': 'Normal',
    'slowed_reverb': 'Slowed + Reverb',
    '8d': '8D Spatial',
    'nightcore': 'Nightcore',
  };

  final List<double> bands;
  final double bassBoost;
  final String fxMode;
  final bool mono;
  final double balance;
  final bool trimSilence;
  final bool normalizeLoudness;
  final double speed;
  final double pitchSemitones;

  // Audiophile Output Hygiene, ReplayGain, AutoEQ, Bit-Perfect & True Gapless
  final double preampDb;
  final bool peakLimiterEnabled;
  final bool bypassDsp;
  final String replayGainMode;
  final double replayGainPreampDb;
  final double replayGainFallbackDb;
  final bool replayGainPreventClip;
  final bool exclusiveOutput;
  final bool autoSwitchDeviceProfile;
  final String? autoEqName;
  final String autoEqFilter;
  final double autoEqPreampDb;
  final bool bitPerfectMode;
  final bool gaplessPlayback;
  final String crossfeedMode;

  bool get hasAutoEq => autoEqFilter.trim().isNotEmpty;
  bool get dspEffectivelyBypassed => bypassDsp || bitPerfectMode;

  String? get activePresetId {
    for (final preset in eqPresets) {
      if ((bassBoost - preset.bassBoost).abs() > 0.25) continue;
      if (bands.length != preset.bands.length) continue;
      var matches = true;
      for (var i = 0; i < bands.length; i++) {
        if ((bands[i] - preset.bands[i]).abs() > 0.25) {
          matches = false;
          break;
        }
      }
      if (matches) return preset.id;
    }
    return null;
  }

  SoundLabConfig applyPreset(EqPreset preset) {
    return copyWith(
      bands: List<double>.from(preset.bands),
      bassBoost: preset.bassBoost,
    );
  }

  bool get hasSpeedOrPitch =>
      (speed - 1.0).abs() > 0.01 || pitchSemitones.abs() > 0.05;

  bool get isModified =>
      !dspEffectivelyBypassed &&
      (fxMode != 'normal' ||
          bassBoost.abs() > 0.2 ||
          preampDb.abs() > 0.2 ||
          hasAutoEq ||
          crossfeedMode != 'off' ||
          mono ||
          trimSilence ||
          normalizeLoudness ||
          hasSpeedOrPitch ||
          balance.abs() > 0.05 ||
          bands.any((b) => b.abs() > 0.2));

  double get fxSpeedMultiplier => dspEffectivelyBypassed
      ? 1.0
      : switch (fxMode) {
          'slowed_reverb' => 0.85,
          'nightcore' => 1.24,
          _ => 1.0,
        };

  double get pitchRatio => (dspEffectivelyBypassed || pitchSemitones.abs() < 0.05)
      ? 1.0
      : pow(2.0, pitchSemitones / 12.0).toDouble();

  bool get pitchCorrectionEnabled =>
      dspEffectivelyBypassed ||
      (fxMode != 'slowed_reverb' && fxMode != 'nightcore');

  String buildMpvFilter() {
    if (dspEffectivelyBypassed) return '';
    final filters = <String>[];

    final combinedPreamp =
        (preampDb + (hasAutoEq ? autoEqPreampDb : 0.0)).clamp(-18.0, 12.0);
    if (combinedPreamp.abs() >= 0.2) {
      filters.add('volume=${combinedPreamp.toStringAsFixed(1)}dB');
    }

    if (trimSilence) {
      filters.add(
        'silenceremove=start_periods=1:start_silence=0.12:start_threshold=-48dB:detection=peak',
      );
    }

    if (normalizeLoudness) {
      filters.add('dynaudnorm=f=150:g=15:p=0.9:m=10:s=12');
    }

    if (hasAutoEq) {
      filters.add(autoEqFilter.trim());
    }

    for (var i = 0; i < frequencies.length && i < bands.length; i++) {
      final gain = bands[i];
      if (gain.abs() >= 0.3) {
        filters.add(
          'equalizer=f=${frequencies[i]}:t=q:w=1.4:g=${gain.toStringAsFixed(1)}',
        );
      }
    }

    if (bassBoost >= 0.3) {
      final low = bassBoost.toStringAsFixed(1);
      final mid = (bassBoost * 0.55).toStringAsFixed(1);
      filters.add('equalizer=f=65:t=q:w=0.9:g=$low');
      filters.add('equalizer=f=130:t=q:w=1.1:g=$mid');
    }

    if (fxMode == 'slowed_reverb') {
      filters.add('aecho=0.8:0.88:60|90:0.35|0.25');
    } else if (fxMode == '8d') {
      filters.add('apulsator=hz=0.14:amount=0.85');
      filters.add('aecho=0.8:0.88:42:0.22');
    }

    if (!mono && crossfeedMode != 'off') {
      final cfFilter = switch (crossfeedMode) {
        'subtle' => 'crossfeed=strength=0.15:range=0.45:slope=0.5',
        'meier' => 'crossfeed=strength=0.25:range=0.5:slope=0.5',
        'cmoy' => 'crossfeed=strength=0.45:range=0.6:slope=0.5',
        'studio' => 'crossfeed=strength=0.35:range=0.55:slope=0.6',
        _ => '',
      };
      if (cfFilter.isNotEmpty) filters.add(cfFilter);
    }

    if (mono) {
      filters.add('pan=mono|c0=0.5*c0+0.5*c1');
    } else if (balance.abs() >= 0.05) {
      final left = (1.0 - balance).clamp(0.0, 1.0).toStringAsFixed(2);
      final right = (1.0 + balance).clamp(0.0, 1.0).toStringAsFixed(2);
      filters.add('pan=stereo|c0=$left*c0|c1=$right*c1');
    }

    if (filters.isEmpty) return '';

    if (peakLimiterEnabled) {
      filters.add('alimiter=limit=0.95:attack=5:release=50:level=disabled');
    }

    return 'lavfi=[${filters.join(',')}]';
  }

  SoundLabConfig copyWith({
    List<double>? bands,
    double? bassBoost,
    String? fxMode,
    bool? mono,
    double? balance,
    bool? trimSilence,
    bool? normalizeLoudness,
    double? speed,
    double? pitchSemitones,
    double? preampDb,
    bool? peakLimiterEnabled,
    bool? bypassDsp,
    String? replayGainMode,
    double? replayGainPreampDb,
    double? replayGainFallbackDb,
    bool? replayGainPreventClip,
    bool? exclusiveOutput,
    bool? autoSwitchDeviceProfile,
    String? autoEqName,
    bool clearAutoEq = false,
    String? autoEqFilter,
    double? autoEqPreampDb,
    bool? bitPerfectMode,
    bool? gaplessPlayback,
    String? crossfeedMode,
  }) {
    return SoundLabConfig(
      bands: bands ?? this.bands,
      bassBoost: bassBoost ?? this.bassBoost,
      fxMode: fxMode ?? this.fxMode,
      mono: mono ?? this.mono,
      balance: balance ?? this.balance,
      trimSilence: trimSilence ?? this.trimSilence,
      normalizeLoudness: normalizeLoudness ?? this.normalizeLoudness,
      speed: speed ?? this.speed,
      pitchSemitones: pitchSemitones ?? this.pitchSemitones,
      preampDb: preampDb ?? this.preampDb,
      peakLimiterEnabled: peakLimiterEnabled ?? this.peakLimiterEnabled,
      bypassDsp: bypassDsp ?? this.bypassDsp,
      replayGainMode: replayGainMode ?? this.replayGainMode,
      replayGainPreampDb: replayGainPreampDb ?? this.replayGainPreampDb,
      replayGainFallbackDb: replayGainFallbackDb ?? this.replayGainFallbackDb,
      replayGainPreventClip:
          replayGainPreventClip ?? this.replayGainPreventClip,
      exclusiveOutput: exclusiveOutput ?? this.exclusiveOutput,
      autoSwitchDeviceProfile:
          autoSwitchDeviceProfile ?? this.autoSwitchDeviceProfile,
      autoEqName: clearAutoEq ? null : (autoEqName ?? this.autoEqName),
      autoEqFilter: clearAutoEq ? '' : (autoEqFilter ?? this.autoEqFilter),
      autoEqPreampDb:
          clearAutoEq ? 0.0 : (autoEqPreampDb ?? this.autoEqPreampDb),
      bitPerfectMode: bitPerfectMode ?? this.bitPerfectMode,
      gaplessPlayback: gaplessPlayback ?? this.gaplessPlayback,
      crossfeedMode: crossfeedMode ?? this.crossfeedMode,
    );
  }

  Map<String, dynamic> toJson() => {
        'bands': bands,
        'bassBoost': bassBoost,
        'fxMode': fxMode,
        'mono': mono,
        'balance': balance,
        'trimSilence': trimSilence,
        'normalizeLoudness': normalizeLoudness,
        'speed': speed,
        'pitchSemitones': pitchSemitones,
        'preampDb': preampDb,
        'peakLimiterEnabled': peakLimiterEnabled,
        'bypassDsp': bypassDsp,
        'replayGainMode': replayGainMode,
        'replayGainPreampDb': replayGainPreampDb,
        'replayGainFallbackDb': replayGainFallbackDb,
        'replayGainPreventClip': replayGainPreventClip,
        'exclusiveOutput': exclusiveOutput,
        'autoSwitchDeviceProfile': autoSwitchDeviceProfile,
        'autoEqName': autoEqName,
        'autoEqFilter': autoEqFilter,
        'autoEqPreampDb': autoEqPreampDb,
        'bitPerfectMode': bitPerfectMode,
        'gaplessPlayback': gaplessPlayback,
        'crossfeedMode': crossfeedMode,
      };

  factory SoundLabConfig.fromJson(Map<String, dynamic> m) {
    final raw = (m['bands'] as List?)
            ?.map((e) => (e as num).toDouble().clamp(-12.0, 12.0))
            .toList() ??
        defaultBands;
    final fixed = raw.length == 10 ? raw : List<double>.from(defaultBands);
    final rgMode = (m['replayGainMode'] as String?) ?? 'off';
    return SoundLabConfig(
      bands: fixed,
      bassBoost: ((m['bassBoost'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 12.0),
      fxMode: (m['fxMode'] as String?) ?? 'normal',
      mono: (m['mono'] as bool?) ?? false,
      balance: ((m['balance'] as num?)?.toDouble() ?? 0.0).clamp(-1.0, 1.0),
      trimSilence: (m['trimSilence'] as bool?) ?? false,
      normalizeLoudness: (m['normalizeLoudness'] as bool?) ?? false,
      speed: ((m['speed'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 2.0),
      pitchSemitones:
          ((m['pitchSemitones'] as num?)?.toDouble() ?? 0.0).clamp(-6.0, 6.0),
      preampDb:
          ((m['preampDb'] as num?)?.toDouble() ?? 0.0).clamp(-12.0, 12.0),
      peakLimiterEnabled: (m['peakLimiterEnabled'] as bool?) ?? true,
      bypassDsp: (m['bypassDsp'] as bool?) ?? false,
      replayGainMode: replayGainModes.containsKey(rgMode) ? rgMode : 'off',
      replayGainPreampDb:
          ((m['replayGainPreampDb'] as num?)?.toDouble() ?? 0.0)
              .clamp(-12.0, 12.0),
      replayGainFallbackDb:
          ((m['replayGainFallbackDb'] as num?)?.toDouble() ?? -1.0)
              .clamp(-12.0, 6.0),
      replayGainPreventClip: (m['replayGainPreventClip'] as bool?) ?? true,
      exclusiveOutput: (m['exclusiveOutput'] as bool?) ?? false,
      autoSwitchDeviceProfile: (m['autoSwitchDeviceProfile'] as bool?) ?? true,
      autoEqName: m['autoEqName'] as String?,
      autoEqFilter: (m['autoEqFilter'] as String?) ?? '',
      autoEqPreampDb:
          ((m['autoEqPreampDb'] as num?)?.toDouble() ?? 0.0).clamp(-18.0, 12.0),
      bitPerfectMode: (m['bitPerfectMode'] as bool?) ?? false,
      gaplessPlayback: (m['gaplessPlayback'] as bool?) ?? true,
      crossfeedMode: crossfeedModes.containsKey(m['crossfeedMode']) ? (m['crossfeedMode'] as String) : 'off',
    );
  }
}

class SoundLabStore {
  static const _prefKey = 'yoin_sound_lab_v1';
  static const _deviceMapKey = 'yoin_sound_lab_devices_v1';

  static String _normalizeDeviceKey(String raw) =>
      raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  static Future<SoundLabConfig> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefKey);
      if (raw != null && raw.isNotEmpty) {
        return SoundLabConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      }
    } catch (_) {}
    return const SoundLabConfig();
  }

  static Future<void> save(SoundLabConfig cfg) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, jsonEncode(cfg.toJson()));
  }

  static Future<SoundLabConfig?> loadForDevice(String deviceKey) async {
    final norm = _normalizeDeviceKey(deviceKey);
    if (norm.isEmpty || norm == 'auto') return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_deviceMapKey);
      if (raw == null || raw.isEmpty) return null;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final entry = map[norm];
      if (entry is Map<String, dynamic>) {
        return SoundLabConfig.fromJson(entry);
      }
    } catch (_) {}
    return null;
  }

  static Future<void> saveForDevice(
    String deviceKey,
    SoundLabConfig cfg,
  ) async {
    final norm = _normalizeDeviceKey(deviceKey);
    if (norm.isEmpty || norm == 'auto') return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_deviceMapKey);
      final map = (raw != null && raw.isNotEmpty)
          ? Map<String, dynamic>.from(jsonDecode(raw) as Map)
          : <String, dynamic>{};
      map[norm] = cfg.toJson();
      await prefs.setString(_deviceMapKey, jsonEncode(map));
    } catch (_) {}
  }

  static Future<void> clearForDevice(String deviceKey) async {
    final norm = _normalizeDeviceKey(deviceKey);
    if (norm.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_deviceMapKey);
      if (raw == null || raw.isEmpty) return;
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      map.remove(norm);
      await prefs.setString(_deviceMapKey, jsonEncode(map));
    } catch (_) {}
  }

  static Future<List<String>> listSavedDeviceKeys() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_deviceMapKey);
      if (raw == null || raw.isEmpty) return const [];
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return map.keys.toList(growable: false);
    } catch (_) {
      return const [];
    }
  }
}
