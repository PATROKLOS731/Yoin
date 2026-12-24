import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../widgets/yoin_skin_studio.dart';
import 'yoin_theme.dart';
import 'yoin_visual_settings.dart';

class AppearanceSheet extends ConsumerWidget {
  const AppearanceSheet({super.key, required this.accentColor});
  final Color accentColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final notifier = ref.read(yoinVisualSettingsProvider.notifier);

    final isMonoFont = visual.isHifi || visual.isMonolith || visual.isCyber;
    final fontFam = visual.isWarm ? 'serif' : (isMonoFont ? 'monospace' : null);
    final topRadius = visual.isMonolith ? 0.0 : (visual.isCyber ? 6.0 : 26.0);
    final sheetBg = visual.isEditorial
        ? const Color(0xFF0C0F1A)
        : yoinSkinBaseBg(visual);
    final borderCol = switch (visual.skin) {
      YoinSkin.monolith => Colors.white,
      YoinSkin.cyber => YoinTheme.cyberCyan,
      YoinSkin.phosphor => YoinTheme.phosphorGreen,
      YoinSkin.synthwave => YoinTheme.synthPink,
      YoinSkin.obsidianGold => YoinTheme.gold24k,
      YoinSkin.bloodMoon => YoinTheme.bloodCrimson,
      YoinSkin.warm => YoinTheme.warmBrass.withValues(alpha: 0.72),
      YoinSkin.hifi => YoinTheme.hifiOrange.withValues(alpha: 0.55),
      YoinSkin.editorial => Colors.white.withValues(alpha: 0.18),
    };
    final skinSummary = switch (visual.skin) {
      YoinSkin.hifi =>
        'Brushed studio rack chassis, corner hardware & 3-zone LED meter',
      YoinSkin.editorial =>
        'Frosted liquid glass capsules, full-bleed art & fluid aurora motion',
      YoinSkin.monolith =>
        'Pure #000000 OLED, 1px Swiss wireframes & inverted active ledger',
      YoinSkin.cyber => 'Beveled cut-corner HUD cartridges & dual-tone neon spectrum',
      YoinSkin.phosphor => 'Green phosphor CRT terminal, scanlines & oscilloscope',
      YoinSkin.synthwave => 'Outrun retro sunset grid & twin vertical neon EQ towers',
      YoinSkin.obsidianGold => '24K gold atelier hairlines, spotlight & liquid ribbon',
      YoinSkin.bloodMoon => 'Tactical crimson noir reticles & seismic heartbeat wave',
      YoinSkin.warm =>
        '1970s walnut lounge, brass LP sleeves, serif type & spinning vinyl',
    };

    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.paddingOf(context).bottom + 24,
      ),
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: BorderRadius.vertical(top: Radius.circular(topRadius)),
        border: Border(top: BorderSide(color: borderCol, width: 1.3)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 38,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: borderCol.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(visual.isMonolith ? 0 : 99),
              ),
            ),
          ),
          Row(
            children: [
              Icon(Icons.layers_rounded, color: accentColor),
              const SizedBox(width: 10),
              Text(
                visual.isCyber ? '// YOIN SKIN ENGINE' : 'YOIN SKIN ENGINE',
                style: TextStyle(
                  fontFamily: fontFam,
                  fontSize: 16,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w900,
                  color: visual.isWarm ? YoinTheme.warmCream : Colors.white,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Live 5-Card Architectural Skin Gallery
          YoinSkinGalleryPicker(
            visual: visual,
            accent: accentColor,
            onSelect: notifier.setSkin,
          ),
          const SizedBox(height: 10),
          Text(
            skinSummary,
            style: TextStyle(
              fontFamily: visual.isWarm ? 'serif' : null,
              fontSize: 11.5,
              color: visual.isWarm
                  ? YoinTheme.warmBrass.withValues(alpha: 0.88)
                  : Colors.white.withValues(alpha: 0.62),
            ),
          ),

          const SizedBox(height: 16),

          // Stage Style + Ring Visualizer
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    notifier.setArtStyle(
                      visual.isVinyl ? YoinArtStyle.card : YoinArtStyle.vinyl,
                    );
                  },
                  icon: Icon(
                    visual.isVinyl
                        ? Icons.album_rounded
                        : Icons.crop_square_rounded,
                    size: 16,
                  ),
                  label: Text(visual.isVinyl ? 'Vinyl: ON' : 'Stage: Card'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    notifier.setRingVisualizer(!visual.ringVisualizerEnabled);
                  },
                  icon: Icon(
                    Icons.blur_circular_rounded,
                    size: 16,
                    color: visual.ringVisualizerEnabled
                        ? accentColor
                        : Colors.white54,
                  ),
                  label: Text(
                    visual.ringVisualizerEnabled ? 'Ring FFT: ON' : 'Ring: OFF',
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