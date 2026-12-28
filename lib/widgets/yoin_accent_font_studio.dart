import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../core/theme/yoin_theme.dart';
import '../core/theme/yoin_visual_settings.dart';
import '../engine/yoin_player.dart';
import '../engine/yoin_win_system.dart';
import 'yoin_skin_studio.dart';

/// Custom Accent (presets + #RRGGBB hex) & Typography Override (Auto / Sans / Mono)
/// studio card for Settings. Works seamlessly across all 9 themes.
class YoinAccentFontStudioCard extends ConsumerStatefulWidget {
  const YoinAccentFontStudioCard({super.key});

  @override
  ConsumerState<YoinAccentFontStudioCard> createState() =>
      _YoinAccentFontStudioCardState();
}

class _YoinAccentFontStudioCardState
    extends ConsumerState<YoinAccentFontStudioCard> {
  final TextEditingController _hexCtrl = TextEditingController();
  bool _hexError = false;

  static const List<(String, Color)> _swatches = [
    ('Cyber Cyan', Color(0xFF00F5D4)),
    ('Studio Orange', Color(0xFFFF5500)),
    ('24K Gold', Color(0xFFFFD166)),
    ('Synth Pink', Color(0xFFFF2A9D)),
    ('Emerald', Color(0xFF34D399)),
    ('Electric Blue', Color(0xFF38BDF8)),
    ('Royal Violet', Color(0xFFA855F7)),
    ('Crimson', Color(0xFFFF1E38)),
    ('Warm Brass', Color(0xFFE6A23C)),
    ('Pure White', Color(0xFFF4F4F8)),
  ];

  @override
  void dispose() {
    _hexCtrl.dispose();
    super.dispose();
  }

  String _colorToHex(Color c) {
    final rgb = c.toARGB32() & 0x00FFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  Color? _parseHex(String raw) {
    final clean = raw.trim().replaceFirst('#', '').toUpperCase();
    if (clean.length == 6 && RegExp(r'^[0-9A-F]{6}$').hasMatch(clean)) {
      return Color(int.parse('FF$clean', radix: 16));
    }
    return null;
  }

  void _applyHex() {
    final parsed = _parseHex(_hexCtrl.text);
    if (parsed == null) {
      setState(() => _hexError = true);
      return;
    }
    setState(() => _hexError = false);
    HapticFeedback.selectionClick();
    ref.read(yoinVisualSettingsProvider.notifier).setCustomAccent(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final playerState = ref.watch(yoinPlayerProvider);
    final visualNotif = ref.read(yoinVisualSettingsProvider.notifier);
    final accent = YoinTheme.skinAccent(visual, playerState.shaderColors);
    final isMono = visual.isMonolith;
    final ctrlR = YoinTheme.controlRadius(visual);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: yoinSkinSurfaceDecoration(
        visual: visual,
        accent: accent,
        selected: false,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              Icon(Icons.palette_outlined, color: accent, size: 18),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Accent & Typography Studio',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                ),
              ),
              if (visual.isCustomAccentActive)
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    _hexCtrl.clear();
                    setState(() => _hexError = false);
                    visualNotif.setCustomAccent(null);
                  },
                  child: Text(
                    'RESET',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      color: accent,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),

          // Preset Accent Swatches
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              // Theme Default chip
              Tooltip(
                message: 'Skin Default Accent',
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      visualNotif.setCustomAccent(null);
                    },
                    child: Container(
                      height: 28,
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      decoration: BoxDecoration(
                        color: !visual.isCustomAccentActive
                            ? accent.withValues(alpha: 0.22)
                            : Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(ctrlR),
                        border: Border.all(
                          color: !visual.isCustomAccentActive
                              ? accent
                              : Colors.white.withValues(alpha: 0.16),
                          width: !visual.isCustomAccentActive ? 1.4 : 1.0,
                        ),
                      ),
                      child: Center(
                        widthFactor: 1.0,
                        child: Text(
                          'SKIN',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                            color: !visual.isCustomAccentActive
                                ? accent
                                : Colors.white70,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              for (final s in _swatches)
                Tooltip(
                  message: '${s.$1} (${_colorToHex(s.$2)})',
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        _hexCtrl.text = _colorToHex(s.$2);
                        setState(() => _hexError = false);
                        visualNotif.setCustomAccent(s.$2);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: s.$2,
                          shape: isMono ? BoxShape.rectangle : BoxShape.circle,
                          border: Border.all(
                            color: visual.customAccentValue == s.$2.toARGB32()
                                ? Colors.white
                                : Colors.black.withValues(alpha: 0.45),
                            width: visual.customAccentValue == s.$2.toARGB32()
                                ? 2.4
                                : 1.0,
                          ),
                          boxShadow: visual.customAccentValue == s.$2.toARGB32()
                              ? [
                                  BoxShadow(
                                    color: s.$2.withValues(alpha: 0.55),
                                    blurRadius: 10,
                                  ),
                                ]
                              : null,
                        ),
                        child: visual.customAccentValue == s.$2.toARGB32()
                            ? const Icon(
                                Icons.check_rounded,
                                size: 15,
                                color: Colors.black,
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
            ],
          ),

          const SizedBox(height: 12),

          // Custom Hex Input
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 36,
                  child: TextField(
                    controller: _hexCtrl,
                    onSubmitted: (_) => _applyHex(),
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      color: Colors.white,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText:
                          'Custom Hex (e.g. ${_colorToHex(accent)})',
                      hintStyle: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                        color: Colors.white.withValues(alpha: 0.38),
                      ),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.05),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(ctrlR),
                        borderSide: BorderSide(
                          color: _hexError
                              ? Colors.redAccent
                              : Colors.white.withValues(alpha: 0.14),
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(ctrlR),
                        borderSide: BorderSide(
                          color: _hexError
                              ? Colors.redAccent
                              : Colors.white.withValues(alpha: 0.14),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _applyHex,
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.black,
                  minimumSize: const Size(68, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(ctrlR),
                  ),
                ),
                child: const Text(
                  'APPLY',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),
          Divider(height: 1, color: Colors.white.withValues(alpha: 0.08)),
          const SizedBox(height: 12),

          // Typography Override (Auto / Sans / Mono)
          Row(
            children: [
              const Text(
                'Typography',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(ctrlR),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.10),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final entry in const [
                      (YoinFontOverride.auto, 'AUTO'),
                      (YoinFontOverride.sans, 'SANS'),
                      (YoinFontOverride.mono, 'MONO'),
                    ])
                      MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            visualNotif.setFontOverride(entry.$1);
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: visual.fontOverride == entry.$1
                                  ? accent
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(ctrlR),
                            ),
                            child: Text(
                              entry.$2,
                              style: TextStyle(
                                fontFamily: entry.$1 == YoinFontOverride.mono
                                    ? 'monospace'
                                    : null,
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                color: visual.fontOverride == entry.$1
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
            ],
          ),
        ],
      ),
    );
  }
}

/// Windows Desktop System Tray & Shortcuts quick settings card.
class YoinWindowsTrayCard extends ConsumerWidget {
  const YoinWindowsTrayCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!YoinWinSystem.instance.isSupported) return const SizedBox.shrink();
    final visual = ref.watch(yoinVisualSettingsProvider);
    final playerState = ref.watch(yoinPlayerProvider);
    final accent = YoinTheme.skinAccent(visual, playerState.shaderColors);

    return ValueListenableBuilder<bool>(
      valueListenable: YoinWinSystem.instance.closeToTray,
      builder: (_, trayOn, _) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: yoinSkinSurfaceDecoration(
          visual: visual,
          accent: accent,
          selected: false,
        ),
        child: Column(
          children: [
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Minimize to System Tray on Close',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text(
                'Clicking X hides Yoin to the taskbar tray while music keeps playing (right-click tray to Play/Pause/Quit)',
              ),
              value: trayOn,
              activeThumbColor: accent,
              onChanged: (v) {
                HapticFeedback.selectionClick();
                YoinWinSystem.instance.setCloseToTray(v);
              },
            ),
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.keyboard_rounded, color: accent, size: 20),
              title: const Text(
                'Desktop Keyboard Shortcuts',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text(
                'F11 Fullscreen · F Player · L Lyrics · D Deck · ? Help',
              ),
              trailing: TextButton(
                onPressed: () =>
                    showYoinShortcutsDialog(context, visual: visual, accent: accent),
                child: Text(
                  'VIEW',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w900,
                    color: accent,
                  ),
                ),
              ),
              onTap: () =>
                  showYoinShortcutsDialog(context, visual: visual, accent: accent),
            ),
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(
                Icons.power_settings_new_rounded,
                color: Color(0xFFFF5A6E),
                size: 20,
              ),
              title: const Text(
                'Quit Yoin Completely',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFFF8896),
                ),
              ),
              subtitle: const Text('Exit app and remove system tray icon'),
              onTap: () => YoinWinSystem.instance.quit(),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sleek Keyboard Shortcuts cheatsheet overlay (`?` or `F1`).
Future<void> showYoinShortcutsDialog(
  BuildContext context, {
  required YoinVisualSettings visual,
  required Color accent,
}) async {
  final isMono = visual.isMonolith;
  final rows = const <(String, String)>[
    ('F11', 'Toggle Fullscreen Player (OS Fullscreen)'),
    ('F', 'Expand / Collapse Full Player'),
    ('L', 'Toggle Immersive Cinema Lyrics'),
    ('D', 'Cycle Hardware Deck (Cover / Vinyl / Tape / VU / CD)'),
    ('Space', 'Play / Pause'),
    ('← / →', 'Seek -5s / +5s'),
    ('Shift + ← / →  or  P / N', 'Previous / Next Track'),
    ('↑ / ↓', 'Volume +5% / -5%'),
    ('M', 'Mute / Unmute'),
    ('S / R', 'Toggle Shuffle / Cycle Repeat'),
    ('Ctrl + F  or  /', 'Offline Search'),
    ('Ctrl + M', 'Toggle Floating Glass Mini-Pill'),
    ('1 – 4', 'Switch Tabs (Home / Folders / Library / Settings)'),
    ('Esc', 'Exit Fullscreen / Close Overlay / Navigate Back'),
    ('?  or  F1', 'Open This Shortcuts Guide'),
  ];

  await showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: isMono ? Colors.black : const Color(0xF50B0E18),
            borderRadius: BorderRadius.circular(isMono ? 0 : 18),
            border: Border.all(
              color: accent.withValues(alpha: isMono ? 0.55 : 0.42),
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0xCC000000),
                blurRadius: 32,
                offset: Offset(0, 14),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.keyboard_rounded, color: accent, size: 20),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'YOIN DESKTOP SHORTCUTS',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.2,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded, color: Colors.white70),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (final r in rows)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(
                                    isMono ? 0 : 6,
                                  ),
                                  border: Border.all(
                                    color: accent.withValues(alpha: 0.42),
                                  ),
                                ),
                                child: Text(
                                  r.$1,
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w900,
                                    color: accent,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  r.$2,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: Colors.white.withValues(alpha: 0.86),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
