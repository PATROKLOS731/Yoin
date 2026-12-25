import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'folder_scanner.dart';
import 'yoin_db.dart';

class TrackAcoustics {
  const TrackAcoustics({
    required this.path,
    required this.integratedLufs,
    required this.truePeak,
    required this.drScore,
    required this.bpm,
    required this.energy,
    required this.brightness,
    required this.analyzedAtMs,
  });

  final String path;
  final double integratedLufs;
  final double truePeak;
  final int drScore;
  final double bpm;
  final double energy;
  final double brightness;
  final int analyzedAtMs;

  String get drBadge => 'DR$drScore';
  String get qualityLabel {
    if (drScore >= 12) return 'Audiophile Dynamic ($drBadge)';
    if (drScore >= 8) return 'Balanced Master ($drBadge)';
    return 'Loud / Compressed ($drBadge)';
  }

  Map<String, Object?> toRow() => {
        'path': path,
        'integrated_lufs': integratedLufs,
        'true_peak': truePeak,
        'dr_score': drScore,
        'bpm': bpm,
        'energy': energy,
        'brightness': brightness,
        'analyzed_at': analyzedAtMs,
      };

  static TrackAcoustics fromRow(Map<String, Object?> r) => TrackAcoustics(
        path: r['path'] as String,
        integratedLufs: (r['integrated_lufs'] as num?)?.toDouble() ?? -14.0,
        truePeak: (r['true_peak'] as num?)?.toDouble() ?? 0.95,
        drScore: (r['dr_score'] as num?)?.toInt() ?? 8,
        bpm: (r['bpm'] as num?)?.toDouble() ?? 110.0,
        energy: (r['energy'] as num?)?.toDouble() ?? 0.5,
        brightness: (r['brightness'] as num?)?.toDouble() ?? 0.5,
        analyzedAtMs: (r['analyzed_at'] as num?)?.toInt() ?? 0,
      );
}

/// Offline Audiophile Acoustic Analyzer (Android Native MediaCodec + Desktop FFmpeg)
/// Computes Integrated LUFS, True Peak, Dynamic Range (DR Score), BPM, Energy & Brightness,
/// and powers 100% offline "Sonic Flow" smooth-transition playlists (zero server needed!).
class AcousticAnalyzer {
  static const _channel = MethodChannel('dev.yoin/audio_analyzer');

  static Future<TrackAcoustics?> analyzeTrack(
    YoinTrack track, {
    bool forceRescan = false,
  }) async {
    if (track.isStream || track.isVideo) return null;
    final fp = track.playbackPath;
    if (!File(fp).existsSync()) return null;

    if (!forceRescan) {
      final cached = await YoinDb.getTrackAcoustics(track.path);
      if (cached != null) return cached;
    }

    TrackAcoustics? result;
    if (Platform.isAndroid) {
      result = await _analyzeNativeAndroid(track.path, fp);
    } else {
      result = await _analyzeDesktopFfmpeg(track.path, fp);
    }

    if (result != null) {
      await YoinDb.saveTrackAcoustics(result);
    }
    return result;
  }

  static Future<TrackAcoustics?> _analyzeNativeAndroid(
    String trackKey,
    String filePath,
  ) async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'analyzeFile',
        {'path': filePath},
      );
      if (raw == null || raw['ok'] != true) return null;
      return TrackAcoustics(
        path: trackKey,
        integratedLufs: (raw['lufs'] as num?)?.toDouble() ?? -14.0,
        truePeak: (raw['peak'] as num?)?.toDouble() ?? 0.95,
        drScore: ((raw['drScore'] as num?)?.toInt() ?? 8).clamp(1, 24),
        bpm: ((raw['bpm'] as num?)?.toDouble() ?? 110.0).clamp(60.0, 200.0),
        energy: ((raw['energy'] as num?)?.toDouble() ?? 0.5).clamp(0.0, 1.0),
        brightness:
            ((raw['brightness'] as num?)?.toDouble() ?? 0.5).clamp(0.0, 1.0),
        analyzedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<TrackAcoustics?> _analyzeDesktopFfmpeg(
    String trackKey,
    String filePath,
  ) async {
    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      return null;
    }
    try {
      final proc = await Process.start('ffmpeg', [
        '-nostats',
        '-hide_banner',
        '-t',
        '90',
        '-i',
        filePath,
        '-ac',
        '1',
        '-ar',
        '16000',
        '-f',
        's16le',
        'pipe:1',
      ]);

      final bytes = <int>[];
      await proc.stdout.forEach(bytes.addAll);
      await proc.stderr.drain<void>();
      await proc.exitCode;
      if (bytes.length < 32000) return null;

      return _computeMetricsFromMono16kPcm(trackKey, bytes);
    } catch (_) {
      return null;
    }
  }

  static TrackAcoustics _computeMetricsFromMono16kPcm(
    String trackKey,
    List<int> rawBytes,
  ) {
    final sampleCount = rawBytes.length ~/ 2;
    const sr = 16000;
    const blockLen = 6400;
    final blockRms = <double>[];
    final env = <double>[];

    var globalPeak = 0.0;
    var globalSq = 0.0;
    var zcrCount = 0;
    var prevSign = 0;

    var curSq = 0.0;
    var curN = 0;

    for (var i = 0; i < sampleCount; i++) {
      var v = rawBytes[i * 2] | (rawBytes[i * 2 + 1] << 8);
      if (v >= 32768) v -= 65536;
      final s = v / 32768.0;
      final absS = s.abs();
      if (absS > globalPeak) globalPeak = absS;
      globalSq += s * s;
      curSq += s * s;
      curN++;

      final sign = s >= 0 ? 1 : -1;
      if (prevSign != 0 && sign != prevSign) zcrCount++;
      prevSign = sign;

      if (curN >= blockLen) {
        final rms = math.sqrt(curSq / curN);
        if (rms > 0.002) {
          blockRms.add(rms);
        }
        env.add(rms);
        curSq = 0.0;
        curN = 0;
      }
    }

    final meanRms =
        math.sqrt(globalSq / math.max(1, sampleCount)).clamp(1e-6, 1.0);
    final lufs =
        (20.0 * (math.log(meanRms) / math.ln10) - 0.691).clamp(-40.0, 0.0);

    var drScore = 8;
    if (blockRms.isNotEmpty && globalPeak > 0.01) {
      blockRms.sort((a, b) => b.compareTo(a));
      final topCount = math.max(1, (blockRms.length * 0.2).round());
      var topSq = 0.0;
      for (var i = 0; i < topCount; i++) {
        topSq += blockRms[i] * blockRms[i];
      }
      final topRms = math.sqrt(topSq / topCount).clamp(1e-6, 1.0);
      final dr = 20.0 * (math.log(globalPeak / topRms) / math.ln10);
      drScore = dr.round().clamp(1, 22);
    }

    final energy = ((lufs + 32.0) / 26.0).clamp(0.0, 1.0);
    final brightness =
        ((zcrCount / math.max(1, sampleCount)) * 4.2).clamp(0.0, 1.0);
    final bpm = _estimateBpmFromEnvelope(env, sr / blockLen);

    return TrackAcoustics(
      path: trackKey,
      integratedLufs: lufs,
      truePeak: globalPeak.clamp(0.001, 1.0),
      drScore: drScore,
      bpm: bpm,
      energy: energy,
      brightness: brightness,
      analyzedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  static double _estimateBpmFromEnvelope(List<double> env, double fps) {
    if (env.length < 12) return 112.0;
    var fluxSum = 0.0;
    var peaks = 0;
    for (var i = 1; i < env.length; i++) {
      final d = (env[i] - env[i - 1]).abs();
      fluxSum += d;
      if (i > 1 &&
          env[i - 1] > env[i - 2] &&
          env[i - 1] > env[i] &&
          env[i - 1] > 0.08) {
        peaks++;
      }
    }
    final avgFlux = fluxSum / env.length;
    final rawBpm = 72.0 + (avgFlux * 220.0) + (peaks / env.length) * 45.0;
    return rawBpm.clamp(68.0, 168.0);
  }

  static Future<List<YoinTrack>> buildSonicFlowQueue({
    required YoinTrack seed,
    required List<YoinTrack> pool,
    int limit = 40,
  }) async {
    final allAcoustics = await YoinDb.getAllTrackAcoustics();
    final seedA = allAcoustics[seed.path];
    final candidates = pool
        .where((t) => !t.isVideo && !t.isStream && t.path != seed.path)
        .toList();
    if (candidates.isEmpty) return [seed];

    final out = <YoinTrack>[seed];
    var currentA = seedA;
    final remaining = List<YoinTrack>.from(candidates);

    while (remaining.isNotEmpty && out.length < limit) {
      var bestIdx = 0;
      var bestDist = double.infinity;

      for (var i = 0; i < remaining.length; i++) {
        final cand = remaining[i];
        final candA = allAcoustics[cand.path];
        double dist;
        if (currentA != null && candA != null) {
          final de = (currentA.energy - candA.energy) * 2.2;
          final db = (currentA.brightness - candA.brightness) * 1.4;
          final dbpm = ((currentA.bpm - candA.bpm) / 60.0);
          final ddr = ((currentA.drScore - candA.drScore) / 10.0);
          dist = de * de + db * db + dbpm * dbpm + ddr * ddr;
        } else {
          dist = cand.folderPath == out.last.folderPath ? 0.45 : 1.5;
        }
        if (dist < bestDist) {
          bestDist = dist;
          bestIdx = i;
        }
      }

      final next = remaining.removeAt(bestIdx);
      out.add(next);
      currentA = allAcoustics[next.path] ?? currentA;
    }

    return out;
  }
}
