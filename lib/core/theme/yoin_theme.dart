import 'package:material_ui/material_ui.dart';
import 'yoin_visual_settings.dart';

class YoinTheme {
  static const obsidian = Color(0xFF06070E);
  static const amoled = Color(0xFF000000);
  static const hifiSurface = Color(0xFF14161C);
  static const hifiBg = Color(0xFF0E0F13);
  static const hifiOrange = Color(0xFFFF5500);
  static const dockBg = Color(0xF50B0E1A);

  static Color accentFrom(List<Color> palette) {
    final base = palette.length > 1 ? palette[1] : const Color(0xFF22D3EE);
    final hsl = HSLColor.fromColor(base);
    if (hsl.saturation < 0.22) {
      return const Color(0xFFE2E8F0);
    }
    return hsl
        .withSaturation(hsl.saturation.clamp(0.58, 0.94))
        .withLightness(hsl.lightness.clamp(0.60, 0.78))
        .toColor();
  }

  static Color skinAccent(YoinVisualSettings visual, List<Color> palette) {
    if (visual.isHifi) return hifiOrange;
    if (visual.isMonolith) return Colors.white;
    return accentFrom(palette);
  }

  static double controlRadius(YoinVisualSettings visual) {
    if (visual.isMonolith) return 0.0;
    if (visual.isHifi) return 6.0;
    return 18.0;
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
    if (visual.isMonolith) {
      return BoxDecoration(
        borderRadius: BorderRadius.circular(0),
        color: Colors.black,
        border: Border.all(
          color: borderColor ?? Colors.white.withValues(alpha: 0.24),
          width: 1,
        ),
      );
    }
    if (visual.isHifi) {
      return BoxDecoration(
        borderRadius: BorderRadius.circular(r),
        color: tint != null
            ? Color.lerp(hifiSurface, tint, 0.14)
            : hifiSurface,
        border: Border.all(
          color: borderColor ?? Colors.white.withValues(alpha: 0.14),
          width: 1,
        ),
      );
    }
    return glassCard(
      radius: r,
      tint: tint,
      borderColor: borderColor,
      elevated: elevated,
      solid: solid,
      amoled: visual.isAmoled,
    );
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
        color: solid ? const Color(0xFF06070A) : const Color(0xFF0A0B10),
        border: Border.all(
          color: borderColor ?? Colors.white.withValues(alpha: 0.14),
          width: 1,
        ),
        boxShadow: elevated
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.85),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ]
            : null,
      );
    }

    final topAlpha = solid ? 0.94 : 0.72;
    final botAlpha = solid ? 0.97 : 0.84;
    return BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          (tint ?? const Color(0xFF171C30)).withValues(alpha: topAlpha),
          const Color(0xFF090C16).withValues(alpha: botAlpha),
        ],
      ),
      border: Border.all(
        color: borderColor ?? Colors.white.withValues(alpha: 0.13),
        width: 1,
      ),
      boxShadow: elevated
          ? [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.56),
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