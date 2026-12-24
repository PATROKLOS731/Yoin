import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/yoin_theme.dart';
import '../../core/theme/yoin_visual_settings.dart';
import '../../engine/sound_lab_store.dart';
import '../../engine/yoin_player.dart';
import '../../widgets/yoin_skin_studio.dart';
import '../../widgets/yoin_desktop_sound_lab.dart';
import '../../widgets/yoin_mobile_sound_lab.dart';

class SoundLabSheet extends ConsumerWidget {
  const SoundLabSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(yoinPlayerProvider);
    final notifier = ref.read(yoinPlayerProvider.notifier);
    final visual = ref.watch(yoinVisualSettingsProvider);
    final accent = YoinTheme.skinAccent(visual, state.shaderColors);
    final lab = state.soundLab;
    final activePreset = lab.activePresetId;

    final isMonoFont = visual.isHifi || visual.isMonolith || visual.isCyber;
    final fontFam = visual.isWarm ? 'serif' : (isMonoFont ? 'monospace' : null);
    final topRadius = visual.isMonolith ? 0.0 : (visual.isCyber ? 6.0 : 28.0);
    final chipRadius = YoinTheme.controlRadius(visual);
    final sheetBg = visual.isEditorial
        ? const Color(0xFF0C0E18)
        : yoinSkinBaseBg(visual);
    final labelStyle = TextStyle(
      fontFamily: fontFam,
      fontSize: 11,
      letterSpacing: 1.2,
      fontWeight: FontWeight.w800,
      color: visual.isWarm
          ? YoinTheme.warmBrass.withValues(alpha: 0.85)
          : (visual.isCyber
              ? YoinTheme.cyberCyan.withValues(alpha: 0.78)
              : Colors.white60),
    );

    Widget buildChip({
      required String text,
      required bool selected,
      required VoidCallback onTap,
    }) {
      return GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? (visual.isMonolith
                    ? Colors.white
                    : (visual.isCyber
                        ? YoinTheme.cyberMagenta.withValues(alpha: 0.24)
                        : accent.withValues(alpha: 0.24)))
                : Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(chipRadius),
            border: Border.all(
              color: selected
                  ? (visual.isCyber ? YoinTheme.cyberMagenta : accent)
                  : Colors.white.withValues(alpha: 0.14),
              width: selected ? 1.3 : 0.9,
            ),
          ),
          child: Text(
            (visual.isMonolith || visual.isCyber) ? text.toUpperCase() : text,
            style: TextStyle(
              fontFamily: fontFam,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: selected
                  ? (visual.isMonolith
                      ? Colors.black
                      : (visual.isCyber ? YoinTheme.cyberCyan : Colors.white))
                  : (visual.isWarm
                      ? YoinTheme.warmCream.withValues(alpha: 0.85)
                      : Colors.white70),
            ),
          ),
        ),
      );
    }

    if (MediaQuery.sizeOf(context).width >= 900) {
      return const YoinDesktopSoundLab();
    }
    return const YoinMobileSoundLab();

    // ignore: dead_code
    return DraggableScrollableSheet(
      initialChildSize: 0.84,
      maxChildSize: 0.94,
      minChildSize: 0.5,
      expand: false,
      builder: (ctx, scrollCtrl) => Container(
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: BorderRadius.vertical(top: Radius.circular(topRadius)),
          border: visual.isMonolith || visual.isCyber || visual.isWarm
              ? Border(
                  top: BorderSide(
                    color: visual.isMonolith
                        ? Colors.white
                        : (visual.isCyber
                            ? YoinTheme.cyberCyan
                            : YoinTheme.warmBrass.withValues(alpha: 0.7)),
                    width: 1.4,
                  ),
                )
              : null,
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
                Icon(Icons.graphic_eq_rounded, color: accent),
                const SizedBox(width: 10),
                Text(
                  visual.isCyber
                      ? '// SOUND LAB'
                      : (visual.isMonolith || visual.isHifi
                          ? 'SOUND LAB'
                          : 'Sound Lab'),
                  style: TextStyle(
                    fontFamily: fontFam,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: visual.isWarm ? YoinTheme.warmCream : Colors.white,
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    notifier.updateSoundLab(const SoundLabConfig());
                  },
                  child: Text(
                    'Reset All',
                    style: TextStyle(
                      fontFamily: fontFam,
                      color: visual.isMonolith
                          ? YoinTheme.monoRed
                          : Colors.redAccent,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // 1-Tap EQ Presets
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  visual.isCyber ? '// 1-TAP EQ PRESETS' : '1-TAP EQ PRESETS',
                  style: labelStyle,
                ),
                Text(
                  activePreset == null ? 'CUSTOM' : activePreset.toUpperCase(),
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    color: accent,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: SoundLabConfig.eqPresets.map((preset) {
                return buildChip(
                  text: preset.label,
                  selected: activePreset == preset.id,
                  onTap: () => notifier.updateSoundLab(lab.applyPreset(preset)),
                );
              }).toList(),
            ),
            const SizedBox(height: 18),

            // 1-Tap Creative FX
            Text(
              visual.isCyber ? '// 1-TAP LIBMPV FX' : '1-TAP LIBMPV FX',
              style: labelStyle,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: SoundLabConfig.fxLabels.entries.map((e) {
                return buildChip(
                  text: e.value,
                  selected: lab.fxMode == e.key,
                  onTap: () =>
                      notifier.updateSoundLab(lab.copyWith(fxMode: e.key)),
                );
              }).toList(),
            ),
            const SizedBox(height: 18),

            // Bass Boost
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('BASS BOOST', style: labelStyle),
                Text(
                  '+${lab.bassBoost.toStringAsFixed(1)} dB',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    color: accent,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            Slider(
              value: lab.bassBoost,
              min: 0,
              max: 12,
              divisions: 24,
              activeColor: accent,
              onChanged: (v) =>
                  notifier.updateSoundLab(lab.copyWith(bassBoost: v)),
            ),

            // 10-Band Custom Equalizer
            const SizedBox(height: 8),
            Text('10-BAND EQUALIZER (-12 dB TO +12 dB)', style: labelStyle),
            const SizedBox(height: 10),
            Container(
              height: 220,
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
              decoration: YoinTheme.skinCard(
                visual,
                radiusOverride: visual.isMonolith ? 0 : 16,
              ),
              child: Row(
                children: List.generate(10, (i) {
                  final val = lab.bands[i];
                  return Expanded(
                    child: Column(
                      children: [
                        Text(
                          val >= 0 ? '+${val.round()}' : '${val.round()}',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            color: val.abs() > 0.3 ? accent : Colors.white54,
                          ),
                        ),
                        Expanded(
                          child: RotatedBox(
                            quarterTurns: 3,
                            child: SliderTheme(
                              data: SliderTheme.of(ctx).copyWith(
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
                                activeColor: accent,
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
                              fontFamily: 'monospace',
                              fontSize: 9,
                              color: Colors.white60),
                        ),
                      ],
                    ),
                  );
                }),
              ),
            ),

            const SizedBox(height: 16),

            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              activeThumbColor: accent,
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
              activeThumbColor: accent,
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
              activeThumbColor: accent,
              title: const Text('Mono Audio Downmix',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              value: lab.mono,
              onChanged: (v) => notifier.updateSoundLab(lab.copyWith(mono: v)),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('L / R STEREO BALANCE', style: labelStyle),
                Text(
                  lab.balance.abs() < 0.05
                      ? 'Center'
                      : (lab.balance < 0
                          ? 'L ${(lab.balance.abs() * 100).round()}%'
                          : 'R ${(lab.balance * 100).round()}%'),
                  style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      fontWeight: FontWeight.w700),
                ),
              ],
            ),
            Slider(
              value: lab.balance,
              min: -1.0,
              max: 1.0,
              divisions: 20,
              activeColor: accent,
              onChanged: lab.mono
                  ? null
                  : (v) => notifier.updateSoundLab(lab.copyWith(balance: v)),
            ),

            const SizedBox(height: 8),
            Text('SMOOTH CROSSFADE (GAPLESS ALWAYS ON)', style: labelStyle),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [0, 2, 4, 6].map((sec) {
                return buildChip(
                  text: sec == 0 ? 'Off' : '${sec}s',
                  selected: state.crossfadeSeconds == sec,
                  onTap: () => notifier.setCrossfadeSeconds(sec),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}