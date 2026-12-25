import 'dart:convert';
import 'dart:io';

/// Pure-Dart AutoEQ ParametricEQ.txt parser, expanded built-in headphone/IEM library,
/// and live on-demand catalog fetcher from Jaakko Pasanen's official AutoEQ repository
/// (5,000+ measured headphone/IEM models).
class AutoEqFilterBand {
  const AutoEqFilterBand({
    required this.type,
    required this.freqHz,
    required this.gainDb,
    required this.q,
    this.enabled = true,
  });

  final String type;
  final double freqHz;
  final double gainDb;
  final double q;
  final bool enabled;

  String? toLavfiToken() {
    if (!enabled || gainDb.abs() < 0.05) return null;
    final f = freqHz.clamp(15.0, 22000.0).toStringAsFixed(1);
    final g = gainDb.clamp(-24.0, 24.0).toStringAsFixed(2);
    final w = q.clamp(0.1, 18.0).toStringAsFixed(3);
    switch (type.toUpperCase()) {
      case 'LSC':
      case 'LS':
      case 'LOWSHELF':
        return 'lowshelf=f=$f:t=q:w=$w:g=$g';
      case 'HSC':
      case 'HS':
      case 'HIGHSHELF':
        return 'highshelf=f=$f:t=q:w=$w:g=$g';
      default:
        return 'equalizer=f=$f:t=q:w=$w:g=$g';
    }
  }
}

class AutoEqProfile {
  const AutoEqProfile({
    required this.id,
    required this.name,
    required this.category,
    required this.preampDb,
    required this.bands,
  });

  final String id;
  final String name;
  final String category;
  final double preampDb;
  final List<AutoEqFilterBand> bands;

  String buildLavfiFragment() {
    final parts = <String>[];
    for (final b in bands) {
      final token = b.toLavfiToken();
      if (token != null) parts.add(token);
    }
    return parts.join(',');
  }
}

class AutoEqOnlineEntry {
  const AutoEqOnlineEntry({
    required this.name,
    required this.source,
    required this.relativePath,
  });

  final String name;
  final String source;
  final String relativePath;
}

class AutoEqEngine {
  static final RegExp _preampRe = RegExp(
    r'Preamp:\s*([+-]?\d+(?:\.\d+)?)\s*dB',
    caseSensitive: false,
  );

  static final RegExp _filterRe = RegExp(
    r'Filter\s+\d+:\s*(ON|OFF)\s+(PK|LSC|LS|HSC|HS)\s+Fc\s+(\d+(?:\.\d+)?)\s*Hz\s+Gain\s+([+-]?\d+(?:\.\d+)?)\s*dB(?:\s+Q\s+(\d+(?:\.\d+)?))?',
    caseSensitive: false,
  );

  static final RegExp _indexLinkRe = RegExp(
    r'-\s+\[([^\]]+)\]\(\./([^)]+)\)',
  );

  static List<AutoEqOnlineEntry>? _cachedOnlineCatalog;

  /// Parses standard AutoEQ / EqualizerAPO `ParametricEQ.txt` text.
  static AutoEqProfile? parseParametricTxt({
    required String name,
    required String rawText,
  }) {
    final trimmedName = name.trim().isEmpty ? 'Custom AutoEQ' : name.trim();
    double preamp = 0.0;
    final preampMatch = _preampRe.firstMatch(rawText);
    if (preampMatch != null) {
      preamp = (double.tryParse(preampMatch.group(1) ?? '0') ?? 0.0)
          .clamp(-18.0, 12.0);
    }

    final bands = <AutoEqFilterBand>[];
    for (final line in rawText.split(RegExp(r'\r?\n'))) {
      final m = _filterRe.firstMatch(line);
      if (m == null) continue;
      final on = (m.group(1) ?? 'ON').toUpperCase() == 'ON';
      final type = (m.group(2) ?? 'PK').toUpperCase();
      final freq = double.tryParse(m.group(3) ?? '');
      final gain = double.tryParse(m.group(4) ?? '');
      final q = double.tryParse(m.group(5) ?? '1.41') ?? 1.41;
      if (freq == null || gain == null) continue;
      bands.add(AutoEqFilterBand(
        type: type,
        freqHz: freq,
        gainDb: gain,
        q: q,
        enabled: on,
      ));
    }

    if (bands.isEmpty) return null;

    if (preampMatch == null) {
      var maxGain = 0.0;
      for (final b in bands) {
        if (b.enabled && b.gainDb > maxGain) maxGain = b.gainDb;
      }
      if (maxGain > 0.5) {
        preamp = -(maxGain + 0.5).clamp(0.0, 12.0);
      }
    }

    return AutoEqProfile(
      id: 'custom_${trimmedName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}',
      name: trimmedName,
      category: 'AutoEQ',
      preampDb: preamp,
      bands: bands,
    );
  }

  /// Searches Jaakko Pasanen's live 5,000+ AutoEQ database on GitHub (cached in memory).
  static Future<List<AutoEqOnlineEntry>> searchOnlineCatalog(
    String query, {
    int limit = 25,
  }) async {
    final q = query.trim().toLowerCase();
    if (q.length < 2) return const [];

    if (_cachedOnlineCatalog == null) {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      try {
        final req = await client.getUrl(Uri.parse(
          'https://raw.githubusercontent.com/jaakkopasanen/AutoEq/master/results/INDEX.md',
        ));
        final resp = await req.close().timeout(const Duration(seconds: 12));
        if (resp.statusCode == 200) {
          final body = await utf8.decoder.bind(resp).join();
          final entries = <AutoEqOnlineEntry>[];
          for (final m in _indexLinkRe.allMatches(body)) {
            final name = m.group(1)?.trim() ?? '';
            final rel = m.group(2)?.trim() ?? '';
            if (name.isEmpty || rel.isEmpty) continue;
            final src = rel.split('/').first;
            entries.add(AutoEqOnlineEntry(
              name: name,
              source: src,
              relativePath: rel,
            ));
          }
          _cachedOnlineCatalog = entries;
        }
      } catch (_) {
        return const [];
      } finally {
        client.close(force: true);
      }
    }

    final catalog = _cachedOnlineCatalog ?? const [];
    final tokens = q.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    final hits = <AutoEqOnlineEntry>[];
    for (final e in catalog) {
      final lower = '${e.name} ${e.source}'.toLowerCase();
      if (tokens.every(lower.contains)) {
        hits.add(e);
        if (hits.length >= limit) break;
      }
    }
    return hits;
  }

  /// Downloads and parses a specific model's `ParametricEQ.txt` from AutoEQ GitHub.
  static Future<AutoEqProfile?> downloadOnlineProfile(
    AutoEqOnlineEntry entry,
  ) async {
    final decodedRel = Uri.decodeComponent(entry.relativePath);
    final fileName = '${entry.name} ParametricEQ.txt';
    final encodedRel = decodedRel
        .split('/')
        .map(Uri.encodeComponent)
        .join('/');
    final url =
        'https://raw.githubusercontent.com/jaakkopasanen/AutoEq/master/results/$encodedRel/${Uri.encodeComponent(fileName)}';

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(Uri.parse(url));
      final resp = await req.close().timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return null;
      final rawTxt = await utf8.decoder.bind(resp).join();
      return parseParametricTxt(name: '${entry.name} (AutoEQ)', rawText: rawTxt);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Expanded built-in offline AutoEQ library (popular IEMs, Bluetooth, Studio & Open-Backs).
  static const List<AutoEqProfile> builtInProfiles = [
    AutoEqProfile(
      id: 'harman_over_ear_warm',
      name: 'Harman Over-Ear Target',
      category: 'Reference',
      preampDb: -3.5,
      bands: [
        AutoEqFilterBand(type: 'LSC', freqHz: 105, gainDb: 3.2, q: 0.71),
        AutoEqFilterBand(type: 'PK', freqHz: 250, gainDb: -1.2, q: 1.1),
        AutoEqFilterBand(type: 'PK', freqHz: 3000, gainDb: 1.8, q: 1.4),
        AutoEqFilterBand(type: 'HSC', freqHz: 9500, gainDb: -0.8, q: 0.71),
      ],
    ),
    AutoEqProfile(
      id: 'sony_wh1000xm5',
      name: 'Sony WH-1000XM5',
      category: 'Bluetooth',
      preampDb: -4.2,
      bands: [
        AutoEqFilterBand(type: 'PK', freqHz: 120, gainDb: -4.5, q: 0.7),
        AutoEqFilterBand(type: 'PK', freqHz: 260, gainDb: -2.6, q: 1.1),
        AutoEqFilterBand(type: 'PK', freqHz: 1450, gainDb: 2.1, q: 1.6),
        AutoEqFilterBand(type: 'PK', freqHz: 3400, gainDb: 3.8, q: 1.8),
        AutoEqFilterBand(type: 'PK', freqHz: 6200, gainDb: -2.2, q: 2.4),
        AutoEqFilterBand(type: 'HSC', freqHz: 11000, gainDb: 2.0, q: 0.71),
      ],
    ),
    AutoEqProfile(
      id: 'sony_wh1000xm4',
      name: 'Sony WH-1000XM4',
      category: 'Bluetooth',
      preampDb: -5.2,
      bands: [
        AutoEqFilterBand(type: 'PK', freqHz: 135, gainDb: -5.1, q: 0.65),
        AutoEqFilterBand(type: 'PK', freqHz: 310, gainDb: -1.8, q: 1.3),
        AutoEqFilterBand(type: 'PK', freqHz: 2100, gainDb: 3.6, q: 1.7),
        AutoEqFilterBand(type: 'PK', freqHz: 4600, gainDb: 4.5, q: 2.1),
        AutoEqFilterBand(type: 'HSC', freqHz: 10500, gainDb: 2.2, q: 0.71),
      ],
    ),
    AutoEqProfile(
      id: 'airpods_pro_2',
      name: 'AirPods Pro 2',
      category: 'TWS',
      preampDb: -3.0,
      bands: [
        AutoEqFilterBand(type: 'LSC', freqHz: 85, gainDb: 1.6, q: 0.71),
        AutoEqFilterBand(type: 'PK', freqHz: 220, gainDb: -1.4, q: 1.2),
        AutoEqFilterBand(type: 'PK', freqHz: 2800, gainDb: 2.2, q: 1.8),
        AutoEqFilterBand(type: 'PK', freqHz: 5800, gainDb: 2.5, q: 2.2),
        AutoEqFilterBand(type: 'HSC', freqHz: 12000, gainDb: 1.5, q: 0.71),
      ],
    ),
    AutoEqProfile(
      id: 'galaxy_buds2_pro',
      name: 'Samsung Galaxy Buds2 Pro',
      category: 'TWS',
      preampDb: -2.6,
      bands: [
        AutoEqFilterBand(type: 'PK', freqHz: 110, gainDb: -1.5, q: 0.9),
        AutoEqFilterBand(type: 'PK', freqHz: 450, gainDb: 1.1, q: 1.4),
        AutoEqFilterBand(type: 'PK', freqHz: 3200, gainDb: -1.4, q: 2.0),
        AutoEqFilterBand(type: 'PK', freqHz: 7500, gainDb: -2.8, q: 2.8),
        AutoEqFilterBand(type: 'HSC', freqHz: 12000, gainDb: 1.6, q: 0.71),
      ],
    ),
    AutoEqProfile(
      id: 'bose_qc45',
      name: 'Bose QuietComfort 45 / Ultra',
      category: 'Bluetooth',
      preampDb: -3.8,
      bands: [
        AutoEqFilterBand(type: 'LSC', freqHz: 90, gainDb: 2.4, q: 0.71),
        AutoEqFilterBand(type: 'PK', freqHz: 220, gainDb: -2.2, q: 1.1),
        AutoEqFilterBand(type: 'PK', freqHz: 3600, gainDb: 2.8, q: 1.8),
        AutoEqFilterBand(type: 'PK', freqHz: 6800, gainDb: -3.4, q: 2.5),
      ],
    ),
    AutoEqProfile(
      id: 'sennheiser_hd650',
      name: 'Sennheiser HD 650 / 6XX',
      category: 'Open-Back',
      preampDb: -5.4,
      bands: [
        AutoEqFilterBand(type: 'LSC', freqHz: 80, gainDb: 5.0, q: 0.71),
        AutoEqFilterBand(type: 'PK', freqHz: 175, gainDb: -2.1, q: 0.9),
        AutoEqFilterBand(type: 'PK', freqHz: 3400, gainDb: 1.5, q: 1.9),
        AutoEqFilterBand(type: 'PK', freqHz: 5500, gainDb: 2.2, q: 2.5),
        AutoEqFilterBand(type: 'HSC', freqHz: 10000, gainDb: 1.4, q: 0.71),
      ],
    ),
    AutoEqProfile(
      id: 'sennheiser_hd600',
      name: 'Sennheiser HD 600',
      category: 'Open-Back',
      preampDb: -5.6,
      bands: [
        AutoEqFilterBand(type: 'LSC', freqHz: 85, gainDb: 5.4, q: 0.71),
        AutoEqFilterBand(type: 'PK', freqHz: 200, gainDb: -1.4, q: 1.0),
        AutoEqFilterBand(type: 'PK', freqHz: 3500, gainDb: -1.8, q: 2.2),
        AutoEqFilterBand(type: 'HSC', freqHz: 11000, gainDb: 1.2, q: 0.71),
      ],
    ),
    AutoEqProfile(
      id: 'sennheiser_hd560s',
      name: 'Sennheiser HD 560S',
      category: 'Open-Back',
      preampDb: -4.2,
      bands: [
        AutoEqFilterBand(type: 'LSC', freqHz: 90, gainDb: 3.8, q: 0.71),
        AutoEqFilterBand(type: 'PK', freqHz: 1600, gainDb: 1.4, q: 1.6),
        AutoEqFilterBand(type: 'PK', freqHz: 4600, gainDb: -2.9, q: 2.6),
        AutoEqFilterBand(type: 'PK', freqHz: 8200, gainDb: -1.5, q: 3.0),
      ],
    ),
    AutoEqProfile(
      id: 'beyerdynamic_dt770',
      name: 'Beyerdynamic DT 770 Pro',
      category: 'Studio',
      preampDb: -4.5,
      bands: [
        AutoEqFilterBand(type: 'PK', freqHz: 215, gainDb: 3.6, q: 1.6),
        AutoEqFilterBand(type: 'PK', freqHz: 3800, gainDb: 2.4, q: 2.2),
        AutoEqFilterBand(type: 'PK', freqHz: 6100, gainDb: -3.2, q: 3.2),
        AutoEqFilterBand(type: 'PK', freqHz: 8500, gainDb: -5.5, q: 3.8),
      ],
    ),
    AutoEqProfile(
      id: 'beyerdynamic_dt990',
      name: 'Beyerdynamic DT 990 Pro',
      category: 'Studio',
      preampDb: -4.8,
      bands: [
        AutoEqFilterBand(type: 'LSC', freqHz: 85, gainDb: 4.2, q: 0.71),
        AutoEqFilterBand(type: 'PK', freqHz: 190, gainDb: -3.4, q: 1.0),
        AutoEqFilterBand(type: 'PK', freqHz: 3000, gainDb: 2.1, q: 1.9),
        AutoEqFilterBand(type: 'PK', freqHz: 8300, gainDb: -6.4, q: 3.5),
      ],
    ),
    AutoEqProfile(
      id: 'ath_m50x',
      name: 'Audio-Technica ATH-M50x',
      category: 'Studio',
      preampDb: -3.9,
      bands: [
        AutoEqFilterBand(type: 'PK', freqHz: 140, gainDb: -3.2, q: 0.9),
        AutoEqFilterBand(type: 'PK', freqHz: 340, gainDb: 2.6, q: 1.7),
        AutoEqFilterBand(type: 'PK', freqHz: 4200, gainDb: -2.4, q: 2.4),
        AutoEqFilterBand(type: 'PK', freqHz: 9400, gainDb: -2.2, q: 3.2),
      ],
    ),
    AutoEqProfile(
      id: 'hifiman_sundara',
      name: 'HiFiMAN Sundara',
      category: 'Planar',
      preampDb: -5.8,
      bands: [
        AutoEqFilterBand(type: 'LSC', freqHz: 95, gainDb: 5.5, q: 0.71),
        AutoEqFilterBand(type: 'PK', freqHz: 2050, gainDb: 2.6, q: 1.8),
        AutoEqFilterBand(type: 'PK', freqHz: 6200, gainDb: -2.1, q: 2.8),
        AutoEqFilterBand(type: 'PK', freqHz: 9000, gainDb: -2.8, q: 3.2),
      ],
    ),
    AutoEqProfile(
      id: 'moondrop_chu2',
      name: 'Moondrop Chu II',
      category: 'IEM',
      preampDb: -2.4,
      bands: [
        AutoEqFilterBand(type: 'LSC', freqHz: 90, gainDb: 1.5, q: 0.71),
        AutoEqFilterBand(type: 'PK', freqHz: 240, gainDb: -1.1, q: 1.3),
        AutoEqFilterBand(type: 'PK', freqHz: 4600, gainDb: -1.8, q: 2.6),
        AutoEqFilterBand(type: 'PK', freqHz: 8200, gainDb: -2.2, q: 3.5),
        AutoEqFilterBand(type: 'HSC', freqHz: 12500, gainDb: 1.8, q: 0.71),
      ],
    ),
    AutoEqProfile(
      id: 'moondrop_blessing3',
      name: 'Moondrop Blessing 3',
      category: 'IEM',
      preampDb: -3.2,
      bands: [
        AutoEqFilterBand(type: 'LSC', freqHz: 100, gainDb: 2.8, q: 0.71),
        AutoEqFilterBand(type: 'PK', freqHz: 2800, gainDb: -1.2, q: 1.8),
        AutoEqFilterBand(type: 'PK', freqHz: 5600, gainDb: -1.6, q: 2.5),
        AutoEqFilterBand(type: 'HSC', freqHz: 11000, gainDb: -1.0, q: 0.71),
      ],
    ),
    AutoEqProfile(
      id: 'truthear_zero_red',
      name: 'Truthear x Crinacle ZERO:RED',
      category: 'IEM',
      preampDb: -2.2,
      bands: [
        AutoEqFilterBand(type: 'LSC', freqHz: 85, gainDb: 1.8, q: 0.71),
        AutoEqFilterBand(type: 'PK', freqHz: 1600, gainDb: 0.9, q: 1.4),
        AutoEqFilterBand(type: 'PK', freqHz: 6200, gainDb: -1.5, q: 2.6),
        AutoEqFilterBand(type: 'HSC', freqHz: 12000, gainDb: 1.2, q: 0.71),
      ],
    ),
    AutoEqProfile(
      id: 'truthear_hexa',
      name: 'Truthear Hexa',
      category: 'IEM',
      preampDb: -3.4,
      bands: [
        AutoEqFilterBand(type: 'LSC', freqHz: 105, gainDb: 3.1, q: 0.71),
        AutoEqFilterBand(type: 'PK', freqHz: 3200, gainDb: -1.2, q: 2.0),
        AutoEqFilterBand(type: 'PK', freqHz: 8000, gainDb: -1.8, q: 3.2),
      ],
    ),
    AutoEqProfile(
      id: 'salnotes_zero',
      name: '7Hz Salnotes Zero / Zero:2',
      category: 'IEM',
      preampDb: -2.8,
      bands: [
        AutoEqFilterBand(type: 'LSC', freqHz: 95, gainDb: 2.4, q: 0.71),
        AutoEqFilterBand(type: 'PK', freqHz: 2500, gainDb: -1.5, q: 1.9),
        AutoEqFilterBand(type: 'PK', freqHz: 6400, gainDb: -1.8, q: 2.8),
      ],
    ),
    AutoEqProfile(
      id: 'kz_zs10_pro',
      name: 'KZ ZS10 Pro / Pro X',
      category: 'IEM',
      preampDb: -3.0,
      bands: [
        AutoEqFilterBand(type: 'PK', freqHz: 180, gainDb: -2.2, q: 1.1),
        AutoEqFilterBand(type: 'PK', freqHz: 2700, gainDb: -3.1, q: 2.2),
        AutoEqFilterBand(type: 'PK', freqHz: 5100, gainDb: -4.2, q: 2.8),
        AutoEqFilterBand(type: 'PK', freqHz: 8400, gainDb: -3.5, q: 3.4),
      ],
    ),
    AutoEqProfile(
      id: 'studio_monitor_clear',
      name: 'Nearfield Desk Monitor',
      category: 'Speaker',
      preampDb: -2.0,
      bands: [
        AutoEqFilterBand(type: 'PK', freqHz: 135, gainDb: -3.0, q: 1.6),
        AutoEqFilterBand(type: 'PK', freqHz: 320, gainDb: -1.4, q: 1.4),
        AutoEqFilterBand(type: 'PK', freqHz: 2600, gainDb: 1.2, q: 1.5),
        AutoEqFilterBand(type: 'HSC', freqHz: 10000, gainDb: 1.0, q: 0.71),
      ],
    ),
  ];
}
