import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/yoin_theme.dart';
import '../../core/theme/yoin_visual_settings.dart';
import '../../engine/yoin_player.dart';

class SpeedPitchSheet extends ConsumerWidget {
  const SpeedPitchSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(yoinPlayerProvider);
    final visual = ref.watch(yoinVisualSettingsProvider);
    final notifier = ref.read(yoinPlayerProvider.notifier);
    final lab = state.soundLab;

    final accent = YoinTheme.skinAccent(visual, state.shaderColors);
    final isMonoFont = visual.isHifi || visual.isMonolith;
    final ctrlR = YoinTheme.controlRadius(visual);
    final bg = visual.isMonolith
        ? Colors.black
        : (visual.isHifi ? YoinTheme.hifiBg : const Color(0xFF0C0F1A));

    final speedLabel = '${lab.speed.toStringAsFixed(2)}×';
    final pitchSign = lab.pitchSemitones > 0 ? '+' : '';
    final pitchLabel =
        '$pitchSign${lab.pitchSemitones.toStringAsFixed(1)} st';

    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.paddingOf(context).bottom + 22,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(visual.isMonolith ? 0 : 26),
        ),
        border: Border(
          top: BorderSide(
            color: visual.isMonolith
                ? Colors.white.withValues(alpha: 0.3)
                : Colors.white.withValues(alpha: 0.14),
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 38,
              height: 4,
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          Row(
            children: [
              Icon(Icons.speed_rounded, color: accent),
              const SizedBox(width: 10),
              Text(
                visual.isMonolith ? 'SPEED & PITCH DECK' : 'Speed & Pitch Deck',
                style: TextStyle(
                  fontFamily: isMonoFont ? 'monospace' : null,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const Spacer(),
              if (lab.hasSpeedOrPitch)
                TextButton(
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    notifier.updateSoundLab(
                      lab.copyWith(speed: 1.0, pitchSemitones: 0.0),
                    );
                  },
                  child: Text(
                    'Reset',
                    style: TextStyle(
                      fontFamily: isMonoFont ? 'monospace' : null,
                      fontWeight: FontWeight.w800,
                      color: accent,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),

          // 1-Tap Vibe Combos
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final combo in const [
                  ('Original', 1.0, 0.0),
                  ('Slowed', 0.85, -2.0),
                  ('Sped Up', 1.20, 2.0),
                  ('Deep Voice', 1.0, -3.0),
                  ('Daycore', 0.80, -1.5),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: GestureDetector(
                      onTap: () {
                        HapticFeedback.mediumImpact();
                        notifier.updateSoundLab(
                          lab.copyWith(
                            speed: combo.$2,
                            pitchSemitones: combo.$3,
                          ),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          color: ((lab.speed - combo.$2).abs() < 0.02 &&
                                  (lab.pitchSemitones - combo.$3).abs() < 0.1)
                              ? accent
                              : Colors.white.withValues(alpha: 0.07),
                          borderRadius: BorderRadius.circular(ctrlR),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                          ),
                        ),
                        child: Text(
                          visual.isMonolith
                              ? combo.$1.toUpperCase()
                              : combo.$1,
                          style: TextStyle(
                            fontFamily: isMonoFont ? 'monospace' : null,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: ((lab.speed - combo.$2).abs() < 0.02 &&
                                    (lab.pitchSemitones - combo.$3).abs() < 0.1)
                                ? Colors.black
                                : Colors.white70,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // TEMPO / SPEED SECTION
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'TEMPO / SPEED',
                style: TextStyle(
                  fontFamily: isMonoFont ? 'monospace' : null,
                  fontSize: 11,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w800,
                  color: Colors.white60,
                ),
              ),
              Text(
                speedLabel,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                  color: accent,
                ),
              ),
            ],
          ),
          Slider(
            value: lab.speed,
            min: 0.5,
            max: 2.0,
            divisions: 30,
            activeColor: accent,
            onChanged: (v) {
              final snapped = (v * 20).round() / 20.0;
              notifier.updateSoundLab(lab.copyWith(speed: snapped));
            },
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final s in const [0.75, 0.85, 1.0, 1.15, 1.25, 1.5])
                GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    notifier.updateSoundLab(lab.copyWith(speed: s));
                  },
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: (lab.speed - s).abs() < 0.02
                          ? accent.withValues(alpha: 0.22)
                          : Colors.white.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(ctrlR),
                      border: Border.all(
                        color: (lab.speed - s).abs() < 0.02
                            ? accent
                            : Colors.white.withValues(alpha: 0.1),
                      ),
                    ),
                    child: Text(
                      '$s×',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: (lab.speed - s).abs() < 0.02
                            ? accent
                            : Colors.white60,
                      ),
                    ),
                  ),
                ),
            ],
          ),

          const SizedBox(height: 18),

          // INDEPENDENT PITCH SHIFT SECTION
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'INDEPENDENT PITCH',
                style: TextStyle(
                  fontFamily: isMonoFont ? 'monospace' : null,
                  fontSize: 11,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w800,
                  color: Colors.white60,
                ),
              ),
              Text(
                '$pitchLabel  (×${lab.pitchRatio.toStringAsFixed(2)})',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w900,
                  color: accent,
                ),
              ),
            ],
          ),
          Slider(
            value: lab.pitchSemitones,
            min: -6.0,
            max: 6.0,
            divisions: 24,
            activeColor: accent,
            onChanged: (v) {
              final snapped = (v * 2).round() / 2.0;
              notifier.updateSoundLab(lab.copyWith(pitchSemitones: snapped));
            },
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final p in const [-4.0, -2.0, -1.0, 0.0, 1.0, 2.0, 4.0])
                GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    notifier.updateSoundLab(lab.copyWith(pitchSemitones: p));
                  },
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(
                      color: (lab.pitchSemitones - p).abs() < 0.1
                          ? accent.withValues(alpha: 0.22)
                          : Colors.white.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(ctrlR),
                      border: Border.all(
                        color: (lab.pitchSemitones - p).abs() < 0.1
                            ? accent
                            : Colors.white.withValues(alpha: 0.1),
                      ),
                    ),
                    child: Text(
                      p > 0 ? '+${p.toInt()}' : '${p.toInt()}',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: (lab.pitchSemitones - p).abs() < 0.1
                            ? accent
                            : Colors.white60,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}