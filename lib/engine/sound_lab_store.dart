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
  });

  static const frequencies = <int>[
    31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000,
  ];
  static const bandLabels = <String>[
    '31', '62', '125', '250', '500', '1K', '2K', '4K', '8K', '16K',
  ];
  static const defaultBands = <double>[0, 0, 0, 0, 0, 0, 0, 0, 0, 0];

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
      fxMode != 'normal' ||
      bassBoost.abs() > 0.2 ||
      mono ||
      trimSilence ||
      normalizeLoudness ||
      hasSpeedOrPitch ||
      balance.abs() > 0.05 ||
      bands.any((b) => b.abs() > 0.2);

  double get fxSpeedMultiplier => switch (fxMode) {
        'slowed_reverb' => 0.85,
        'nightcore' => 1.24,
        _ => 1.0,
      };

  double get pitchRatio =>
      pitchSemitones.abs() < 0.05 ? 1.0 : pow(2.0, pitchSemitones / 12.0).toDouble();

  bool get pitchCorrectionEnabled =>
      fxMode != 'slowed_reverb' && fxMode != 'nightcore';

  String buildMpvFilter() {
    final filters = <String>[];

    if (trimSilence) {
      filters.add(
        'silenceremove=start_periods=1:start_silence=0.12:start_threshold=-48dB:detection=peak',
      );
    }

    if (normalizeLoudness) {
      filters.add('dynaudnorm=f=150:g=15:p=0.9:m=10:s=12');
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

    if (mono) {
      filters.add('pan=mono|c0=0.5*c0+0.5*c1');
    } else if (balance.abs() >= 0.05) {
      final left = (1.0 - balance).clamp(0.0, 1.0).toStringAsFixed(2);
      final right = (1.0 + balance).clamp(0.0, 1.0).toStringAsFixed(2);
      filters.add('pan=stereo|c0=$left*c0|c1=$right*c1');
    }

    if (filters.isEmpty) return '';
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
      };

  factory SoundLabConfig.fromJson(Map<String, dynamic> m) {
    final raw = (m['bands'] as List?)
            ?.map((e) => (e as num).toDouble().clamp(-12.0, 12.0))
            .toList() ??
        defaultBands;
    final fixed = raw.length == 10 ? raw : List<double>.from(defaultBands);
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
    );
  }
}

class SoundLabStore {
  static const _prefKey = 'yoin_sound_lab_v1';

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
}