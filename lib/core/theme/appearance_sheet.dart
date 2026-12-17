import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'yoin_visual_settings.dart';

class AppearanceSheet extends ConsumerWidget {
  const AppearanceSheet({super.key, required this.accentColor});
  final Color accentColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final notifier = ref.read(yoinVisualSettingsProvider.notifier);

    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.paddingOf(context).bottom + 24,
      ),
      decoration: BoxDecoration(
        color: visual.isMonolith ? Colors.black : const Color(0xFF0C0F1A),
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(visual.isMonolith ? 0 : 26),
        ),
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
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
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          Row(
            children: [
              Icon(Icons.layers_rounded, color: accentColor),
              const SizedBox(width: 10),
              const Text(
                'YOIN SKIN ENGINE',
                style: TextStyle(
                  fontSize: 16,
                  letterSpacing: 1.4,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // 3 Signature Skins
          _SkinRow(
            title: 'HI-FI INSTRUMENT',
            subtitle: 'Walkman / Teenage Engineering matte hardware + LED FFT',
            badge: 'HI-FI',
            selected: visual.isHifi,
            accent: const Color(0xFFFF5500),
            onTap: () {
              HapticFeedback.mediumImpact();
              notifier.setSkin(YoinSkin.hifi);
            },
          ),
          const SizedBox(height: 8),
          _SkinRow(
            title: 'EDITORIAL LUXURY',
            subtitle: 'Full-bleed art, bold grotesque type, fluid aurora motion',
            badge: 'LUX',
            selected: visual.isEditorial,
            accent: accentColor,
            onTap: () {
              HapticFeedback.mediumImpact();
              notifier.setSkin(YoinSkin.editorial);
            },
          ),
          const SizedBox(height: 8),
          _SkinRow(
            title: 'CYBER-MONOLITH',
            subtitle: 'Pure #000 AMOLED, 1px Swiss grid, brutal live FFT',
            badge: 'MONO',
            selected: visual.isMonolith,
            accent: Colors.white,
            onTap: () {
              HapticFeedback.mediumImpact();
              notifier.setSkin(YoinSkin.monolith);
            },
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

class _SkinRow extends StatelessWidget {
  const _SkinRow({
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final String badge;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: 0.14)
              : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? accent : Colors.white.withValues(alpha: 0.12),
            width: selected ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              padding: const EdgeInsets.symmetric(vertical: 6),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? accent : Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                badge,
                style: TextStyle(
                  fontSize: 10,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w900,
                  color: selected ? Colors.black : Colors.white70,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      letterSpacing: 0.6,
                      fontWeight: FontWeight.w900,
                      color: selected ? accent : Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.white.withValues(alpha: 0.58),
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              Icon(Icons.check_circle_rounded, color: accent, size: 20),
          ],
        ),
      ),
    );
  }
}