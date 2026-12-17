import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../engine/sound_lab_store.dart';
import '../../engine/yoin_player.dart';

class SoundLabSheet extends ConsumerWidget {
  const SoundLabSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(yoinPlayerProvider);
    final notifier = ref.read(yoinPlayerProvider.notifier);
    final lab = state.soundLab;

    return DraggableScrollableSheet(
      initialChildSize: 0.82,
      maxChildSize: 0.94,
      minChildSize: 0.5,
      expand: false,
      builder: (ctx, scrollCtrl) => Container(
        decoration: const BoxDecoration(
          color: Color(0xFF0C0E18),
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: ListView(
          controller: scrollCtrl,
          padding: EdgeInsets.fromLTRB(
            20,
            16,
            20,
            MediaQuery.paddingOf(ctx).bottom + 24,
          ),
          children: [
            Row(
              children: [
                const Icon(Icons.graphic_eq_rounded, color: Colors.cyanAccent),
                const SizedBox(width: 10),
                const Text(
                  'Sound Lab',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => notifier.updateSoundLab(const SoundLabConfig()),
                  child: const Text('Reset All',
                      style: TextStyle(color: Colors.redAccent)),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // 1-Tap Creative FX
            const Text('1-TAP LIBMPV FX',
                style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w800,
                    color: Colors.white60)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: SoundLabConfig.fxLabels.entries.map((e) {
                final selected = lab.fxMode == e.key;
                return ChoiceChip(
                  label: Text(e.value),
                  selected: selected,
                  onSelected: (_) =>
                      notifier.updateSoundLab(lab.copyWith(fxMode: e.key)),
                );
              }).toList(),
            ),
            const SizedBox(height: 18),

            // Bass Boost
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('BASS BOOST',
                    style: TextStyle(
                        fontSize: 11,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.w800,
                        color: Colors.white60)),
                Text('+${lab.bassBoost.toStringAsFixed(1)} dB',
                    style: const TextStyle(
                        color: Colors.cyanAccent, fontWeight: FontWeight.w800)),
              ],
            ),
            Slider(
              value: lab.bassBoost,
              min: 0,
              max: 12,
              divisions: 24,
              activeColor: Colors.cyanAccent,
              onChanged: (v) =>
                  notifier.updateSoundLab(lab.copyWith(bassBoost: v)),
            ),

            // 10-Band Custom Equalizer
            const SizedBox(height: 8),
            const Text('10-BAND EQUALIZER (-12 dB TO +12 dB)',
                style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w800,
                    color: Colors.white60)),
            const SizedBox(height: 10),
            Container(
              height: 220,
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
              ),
              child: Row(
                children: List.generate(10, (i) {
                  final val = lab.bands[i];
                  return Expanded(
                    child: Column(
                      children: [
                        Text(
                          val >= 0
                              ? '+${val.round()}'
                              : '${val.round()}',
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            color: val.abs() > 0.3
                                ? Colors.cyanAccent
                                : Colors.white54,
                          ),
                        ),
                        Expanded(
                          child: RotatedBox(
                            quarterTurns: 3,
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 3,
                                thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 6),
                                overlayShape: const RoundSliderOverlayShape(
                                    overlayRadius: 12),
                              ),
                              child: Slider(
                                value: val,
                                min: -12,
                                max: 12,
                                activeColor: Colors.cyanAccent,
                                inactiveColor: Colors.white24,
                                onChanged: (v) {
                                  final next = List<double>.from(lab.bands);
                                  next[i] = v;
                                  notifier.updateSoundLab(
                                      lab.copyWith(bands: next));
                                },
                              ),
                            ),
                          ),
                        ),
                        Text(
                          SoundLabConfig.bandLabels[i],
                          style: const TextStyle(
                              fontSize: 9, color: Colors.white60),
                        ),
                      ],
                    ),
                  );
                }),
              ),
            ),

            const SizedBox(height: 16),

            // Mono / Stereo Balance + Crossfade
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Loudness Normalization',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              subtitle: Text('Auto-level quiet local rips & loud YT Music tracks',
                  style: TextStyle(
                      fontSize: 11,
                      color: Colors.white.withValues(alpha: 0.55))),
              value: lab.normalizeLoudness,
              onChanged: (v) =>
                  notifier.updateSoundLab(lab.copyWith(normalizeLoudness: v)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Auto Silence Trimming',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              subtitle: Text('Skip dead intro silence automatically',
                  style: TextStyle(
                      fontSize: 11,
                      color: Colors.white.withValues(alpha: 0.55))),
              value: lab.trimSilence,
              onChanged: (v) =>
                  notifier.updateSoundLab(lab.copyWith(trimSilence: v)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Mono Audio Downmix',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              value: lab.mono,
              onChanged: (v) => notifier.updateSoundLab(lab.copyWith(mono: v)),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('L / R STEREO BALANCE',
                    style: TextStyle(
                        fontSize: 11,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.w800,
                        color: Colors.white60)),
                Text(
                  lab.balance.abs() < 0.05
                      ? 'Center'
                      : (lab.balance < 0
                          ? 'L ${(lab.balance.abs() * 100).round()}%'
                          : 'R ${(lab.balance * 100).round()}%'),
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ],
            ),
            Slider(
              value: lab.balance,
              min: -1.0,
              max: 1.0,
              divisions: 20,
              onChanged: lab.mono
                  ? null
                  : (v) => notifier.updateSoundLab(lab.copyWith(balance: v)),
            ),

            const SizedBox(height: 8),
            const Text('SMOOTH CROSSFADE (GAPLESS ALWAYS ON)',
                style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w800,
                    color: Colors.white60)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [0, 2, 4, 6].map((sec) {
                return ChoiceChip(
                  label: Text(sec == 0 ? 'Off' : '${sec}s'),
                  selected: state.crossfadeSeconds == sec,
                  onSelected: (_) => notifier.setCrossfadeSeconds(sec),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}