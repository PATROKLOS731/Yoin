import 'package:flutter_test/flutter_test.dart';
import 'package:yoin/engine/sound_lab_store.dart';

void main() {
  test('1-tap EQ presets apply cleanly and detect active preset id', () {
    const base = SoundLabConfig();
    expect(base.activePresetId, 'flat');
    expect(base.buildMpvFilter(), isEmpty);

    final bassPreset = SoundLabConfig.eqPresets.firstWhere((p) => p.id == 'bass');
    final boosted = base.applyPreset(bassPreset);
    expect(boosted.activePresetId, 'bass');
    expect(boosted.bassBoost, bassPreset.bassBoost);
    expect(boosted.buildMpvFilter(), contains('equalizer=f=31'));

    final customBands = List<double>.from(boosted.bands)..[5] = 6.0;
    final custom = boosted.copyWith(bands: customBands);
    expect(custom.activePresetId, isNull);
  });
}