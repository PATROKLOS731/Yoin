import 'package:material_ui/material_ui.dart';
import 'yoin_visual_settings.dart';

class YoinTheme {
  static const obsidian = Color(0xFF070914);
  static const amoled = Color(0xFF000000);
  static const hifiSurface = Color(0xFF232731);
  static const hifiBg = Color(0xFF1A1D24);
  static const hifiOrange = Color(0xFFFF5500);
  static const monoRed = Color(0xFFD71921);
  static const cyberBg = Color(0xFF04070E);
  static const cyberCyan = Color(0xFF00F5D4);
  static const cyberMagenta = Color(0xFFFF2A85);
  static const warmBg = Color(0xFF140F0B);
  static const warmSurface = Color(0xFF241B14);
  static const warmBrass = Color(0xFFE6A23C);
  static const warmCream = Color(0xFFF4E8D4);
  static const dockBg = Color(0xF50B0E1A);
  static const phosphorGreen = Color(0xFF00FF66);
  static const synthPink = Color(0xFFFF2A9D);
  static const synthCyan = Color(0xFF00E5FF);
  static const gold24k = Color(0xFFFFD166);
  static const bloodCrimson = Color(0xFFFF1E38);

  static Color accentFrom(List<Color> palette) {
    final base = palette.length > 1 ? palette[1] : const Color(0xFF22D3EE);
    final hsl = HSLColor.fromColor(base);
    if (hsl.saturation < 0.22) {
      return const Color(0xFF7DD3FC);
    }
    return hsl
        .withSaturation(hsl.saturation.clamp(0.64, 0.96))
        .withLightness(hsl.lightness.clamp(0.58, 0.76))
        .toColor();
  }

  static Color skinAccent(YoinVisualSettings visual, List<Color> palette) {
    if (visual.minimalMode) return const Color(0xFFDCDCE2);
    if (visual.customAccent != null) return visual.customAccent!;
    return switch (visual.skin) {
      YoinSkin.hifi => hifiOrange,
      YoinSkin.monolith => Colors.white,
      YoinSkin.cyber => cyberCyan,
      YoinSkin.warm => warmBrass,
      YoinSkin.editorial => accentFrom(palette),
      YoinSkin.phosphor => phosphorGreen,
      YoinSkin.synthwave => synthPink,
      YoinSkin.obsidianGold => gold24k,
      YoinSkin.bloodMoon => bloodCrimson,
    };
  }

  static double controlRadius(YoinVisualSettings visual) {
    return switch (visual.skin) {
      YoinSkin.monolith => 0.0,
      YoinSkin.cyber => 3.0,
      YoinSkin.hifi => 6.0,
      YoinSkin.warm => 12.0,
      YoinSkin.editorial => 22.0,
      YoinSkin.phosphor => 2.0,
      YoinSkin.synthwave => 8.0,
      YoinSkin.obsidianGold => 14.0,
      YoinSkin.bloodMoon => 3.0,
    };
  }

  static BoxDecoration skinCard(
    YoinVisualSettings visual, {
    Color? tint,
    Color? borderColor,
    bool elevated = false,
    bool solid = false,
    double? radiusOverride,
  }) {
    final r = radiusOverride ?? visual.cardRadius;
    switch (visual.skin) {
      case YoinSkin.monolith:
        return BoxDecoration(
          color: tint ?? Colors.black,
          borderRadius: BorderRadius.zero,
          border: Border.all(
            color: borderColor ?? Colors.white.withValues(alpha: 0.45),
            width: 1.0,
          ),
        );
      case YoinSkin.cyber:
        return BoxDecoration(
          color: tint ?? const Color(0xFF091021),
          borderRadius: BorderRadius.circular(r),
          border: Border.all(
            color: borderColor ?? cyberCyan.withValues(alpha: 0.42),
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: cyberMagenta.withValues(alpha: 0.14),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        );
      case YoinSkin.warm:
        return BoxDecoration(
          borderRadius: BorderRadius.circular(r),
          gradient: tint != null
              ? null
              : const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF2B2018), Color(0xFF1A130E)],
                ),
          color: tint,
          border: Border.all(
            color: borderColor ?? warmBrass.withValues(alpha: 0.34),
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.45),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        );
      case YoinSkin.hifi:
        return BoxDecoration(
          borderRadius: BorderRadius.circular(r),
          gradient: tint != null
              ? null
              : const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF2D3341), Color(0xFF1B1F29)],
                ),
          color: tint,
          border: Border.all(
            color: borderColor ?? Colors.white.withValues(alpha: 0.18),
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.50),
              blurRadius: 12,
              offset: const Offset(0, 5),
            ),
          ],
        );
      case YoinSkin.phosphor:
        return BoxDecoration(
          color: tint ?? const Color(0xFF030C06),
          borderRadius: BorderRadius.circular(r),
          border: Border.all(
            color: borderColor ?? phosphorGreen.withValues(alpha: 0.45),
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: phosphorGreen.withValues(alpha: 0.14),
              blurRadius: 18,
            ),
          ],
        );
      case YoinSkin.synthwave:
        return BoxDecoration(
          borderRadius: BorderRadius.circular(r),
          gradient: tint != null
              ? null
              : const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF1A092B), Color(0xFF0B0618)],
                ),
          color: tint,
          border: Border.all(
            color: borderColor ?? synthPink.withValues(alpha: 0.52),
            width: 1.1,
          ),
          boxShadow: [
            BoxShadow(
              color: synthCyan.withValues(alpha: 0.16),
              blurRadius: 20,
              offset: const Offset(0, 6),
            ),
          ],
        );
      case YoinSkin.obsidianGold:
        return BoxDecoration(
          borderRadius: BorderRadius.circular(r),
          gradient: tint != null
              ? null
              : const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF14110B), Color(0xFF070604)],
                ),
          color: tint,
          border: Border.all(
            color: borderColor ?? gold24k.withValues(alpha: 0.42),
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: gold24k.withValues(alpha: 0.12),
              blurRadius: 22,
              offset: const Offset(0, 6),
            ),
          ],
        );
      case YoinSkin.bloodMoon:
        return BoxDecoration(
          color: tint ?? const Color(0xFF0D0406),
          borderRadius: BorderRadius.circular(r),
          border: Border.all(
            color: borderColor ?? bloodCrimson.withValues(alpha: 0.50),
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: bloodCrimson.withValues(alpha: 0.18),
              blurRadius: 20,
              offset: const Offset(0, 4),
            ),
          ],
        );
      case YoinSkin.editorial:
        return BoxDecoration(
          borderRadius: BorderRadius.circular(r),
          gradient: tint != null
              ? null
              : LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Colors.white.withValues(alpha: 0.16),
                    Colors.white.withValues(alpha: 0.04),
                  ],
                ),
          color: tint,
          border: Border.all(
            color: borderColor ?? Colors.white.withValues(alpha: 0.22),
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.32),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        );
    }
  }

  static BoxDecoration glassCard({
    double radius = 20,
    Color? tint,
    Color? borderColor,
    bool elevated = false,
    bool solid = false,
    bool amoled = false,
  }) {
    if (amoled) {
      return BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        color: solid ? Colors.black : const Color(0xFF060608),
        border: Border.all(
          color: borderColor ?? Colors.white.withValues(alpha: 0.28),
          width: 1,
        ),
      );
    }

    final topAlpha = solid ? 0.92 : 0.64;
    final botAlpha = solid ? 0.96 : 0.78;
    return BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          (tint ?? const Color(0xFF1C233B)).withValues(alpha: topAlpha),
          const Color(0xFF0B0F1E).withValues(alpha: botAlpha),
        ],
      ),
      border: Border.all(
        color: borderColor ?? Colors.white.withValues(alpha: 0.17),
        width: 1,
      ),
      boxShadow: elevated
          ? [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.50),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ]
          : null,
    );
  }

  static TextStyle tabular({
    double size = 12,
    FontWeight weight = FontWeight.w600,
    Color? color,
  }) {
    return TextStyle(
      fontSize: size,
      fontWeight: weight,
      color: color ?? Colors.white.withValues(alpha: 0.68),
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  static String cleanFolderLabel(String raw) {
    return raw
        .replaceAll(RegExp(r'[_]+'), ' ')
        .replaceAll(RegExp(r'\s+-\s+'), ' - ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}