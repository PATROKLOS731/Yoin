import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';

class ColorExtractor {
  static const defaultPalette = <Color>[
    Color(0xFF4F46E5),
    Color(0xFF0EA5E9),
    Color(0xFFEC4899),
  ];

  static const monochromePalette = <Color>[
    Color(0xFF334155),
    Color(0xFF94A3B8),
    Color(0xFF475569),
  ];

  static Future<List<Color>> extractPalette(Uint8List? imageBytes) async {
    if (imageBytes == null || imageBytes.isEmpty) return defaultPalette;
    try {
      final codec = await ui.instantiateImageCodec(
        imageBytes,
        targetWidth: 28,
        targetHeight: 28,
      );
      final frame = await codec.getNextFrame();
      final rgba = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
      frame.image.dispose();
      codec.dispose();
      if (rgba == null) return defaultPalette;

      final bytes = rgba.buffer.asUint8List();
      final buckets = <int, List<Color>>{};
      var colorfulPixels = 0;
      var totalVisible = 0;

      for (var i = 0; i + 3 < bytes.length; i += 4) {
        final a = bytes[i + 3];
        if (a < 180) continue;
        totalVisible++;
        final c = Color.fromARGB(255, bytes[i], bytes[i + 1], bytes[i + 2]);
        final hsl = HSLColor.fromColor(c);
        if (hsl.lightness < 0.10 || hsl.lightness > 0.92) continue;
        // Ignore near-gray / monochrome chroma noise
        if (hsl.saturation < 0.16) continue;
        colorfulPixels++;
        final key = (hsl.hue / 30).floor() % 12;
        buckets.putIfAbsent(key, () => []).add(c);
      }

      // If artwork is mostly monochrome/B&W (like Cigarettes After Sex), use editorial silver-slate!
      if (buckets.isEmpty ||
          (totalVisible > 0 && colorfulPixels / totalVisible < 0.08)) {
        return monochromePalette;
      }

      final scored = buckets.entries.map((e) {
        var r = 0, g = 0, b = 0;
        for (final c in e.value) {
          r += (c.r * 255).round();
          g += (c.g * 255).round();
          b += (c.b * 255).round();
        }
        final n = e.value.length;
        final avg = Color.fromARGB(255, r ~/ n, g ~/ n, b ~/ n);
        final hsl = HSLColor.fromColor(avg);
        // Penalize muddy brown/olive hues slightly so richer jewel tones win
        final isMuddyOlive = hsl.hue >= 42 && hsl.hue <= 76 && hsl.saturation < 0.48;
        final huePenalty = isMuddyOlive ? 0.45 : 1.0;

        final boosted = hsl
            .withSaturation((hsl.saturation * 1.18).clamp(0.42, 0.90))
            .withLightness(hsl.lightness.clamp(0.30, 0.56))
            .toColor();
        final score = n * (0.35 + hsl.saturation * 1.8) * huePenalty;
        return (color: boosted, hue: hsl.hue, score: score);
      }).toList()
        ..sort((a, b) => b.score.compareTo(a.score));

      final picked = <Color>[scored.first.color];
      var lastHue = scored.first.hue;

      for (final item in scored.skip(1)) {
        final diff = ((item.hue - lastHue).abs()) % 360;
        final dist = diff > 180 ? 360 - diff : diff;
        if (dist >= 42) {
          picked.add(item.color);
          lastHue = item.hue;
          if (picked.length == 3) break;
        }
      }

      final baseHsl = HSLColor.fromColor(picked.first);
      while (picked.length < 3) {
        final shift = picked.length == 1 ? 38.0 : 160.0;
        picked.add(
          baseHsl
              .withHue((baseHsl.hue + shift) % 360)
              .withSaturation(baseHsl.saturation.clamp(0.45, 0.88))
              .withLightness(0.48)
              .toColor(),
        );
      }

      return picked;
    } catch (_) {
      return defaultPalette;
    }
  }
}