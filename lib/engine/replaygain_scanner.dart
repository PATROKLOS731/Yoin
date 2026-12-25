import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'acoustic_analyzer.dart';
import 'file_tag_writer.dart';
import 'folder_scanner.dart';

class ReplayGainScanResult {
  const ReplayGainScanResult({
    required this.path,
    required this.integratedLufs,
    required this.trackGainDb,
    required this.trackPeak,
    required this.wroteToDisk,
    required this.method,
    this.drScore,
  });

  final String path;
  final double integratedLufs;
  final double trackGainDb;
  final double trackPeak;
  final bool wroteToDisk;
  final String method;
  final int? drScore;

  String get formattedGain =>
      '${trackGainDb >= 0 ? '+' : ''}${trackGainDb.toStringAsFixed(2)} dB';
  String get formattedPeak => trackPeak.toStringAsFixed(6);
}

class ReplayGainBatchSummary {
  const ReplayGainBatchSummary({
    required this.scannedCount,
    required this.writtenToDiskCount,
    required this.skippedExistingCount,
    required this.albumGainDb,
    required this.albumPeak,
  });

  final int scannedCount;
  final int writtenToDiskCount;
  final int skippedExistingCount;
  final double? albumGainDb;
  final double? albumPeak;
}

/// Cross-Platform ReplayGain 2.0 (-18.0 LUFS target) Loudness Scanner & Disk Tag Writer.
/// - Windows/Desktop: FFmpeg EBU R128 True-Peak
/// - Android: Native MediaExtractor + MediaCodec PCM Analyzer (MP3/FLAC/M4A/OGG/OPUS/WAV offline!)
/// - Writes standard REPLAYGAIN_* tags directly into FLAC & MP3 files on disk.
class ReplayGainScanner {
  static const double targetLufs = -18.0;

  static final RegExp _summaryIRe = RegExp(
    r'Integrated loudness:[\s\S]*?I:\s*([+-]?\d+(?:\.\d+)?)\s*LUFS',
    caseSensitive: false,
  );
  static final RegExp _truePeakRe = RegExp(
    r'True peak:[\s\S]*?Peak:\s*([+-]?\d+(?:\.\d+)?)\s*dBFS',
    caseSensitive: false,
  );

  static Future<ReplayGainScanResult?> scanTrack(
    YoinTrack track, {
    bool writeToFile = true,
    bool overwriteExisting = false,
  }) async {
    if (track.isStream || track.isVideo) return null;
    final filePath = track.playbackPath;
    if (!File(filePath).existsSync()) return null;

    if (!overwriteExisting) {
      final existing = FileTagWriter.readReplayGainTagsSync(filePath);
      if (existing.containsKey('REPLAYGAIN_TRACK_GAIN')) {
        final rawG = existing['REPLAYGAIN_TRACK_GAIN']!
            .replaceAll(RegExp(r'[^0-9.+\-]'), '');
        final g = double.tryParse(rawG) ?? 0.0;
        final pk =
            double.tryParse(existing['REPLAYGAIN_TRACK_PEAK'] ?? '') ?? 1.0;
        return ReplayGainScanResult(
          path: filePath,
          integratedLufs: targetLufs - g,
          trackGainDb: g,
          trackPeak: pk,
          wroteToDisk: false,
          method: 'existing_tag',
        );
      }
    }

    if (Platform.isAndroid) {
      final ac = await AcousticAnalyzer.analyzeTrack(
        track,
        forceRescan: overwriteExisting,
      );
      if (ac != null) {
        final gain = (targetLufs - ac.integratedLufs).clamp(-18.0, 18.0);
        var wrote = false;
        if (writeToFile && FileTagWriter.supportsOnDiskWrite(filePath)) {
          final res = await FileTagWriter.writeTags(
            filePath,
            FileTagWritePayload(
              replayGainTrackGain:
                  '${gain >= 0 ? '+' : ''}${gain.toStringAsFixed(2)} dB',
              replayGainTrackPeak: ac.truePeak.toStringAsFixed(6),
            ),
          );
          wrote = res.wroteToDisk;
        }
        return ReplayGainScanResult(
          path: filePath,
          integratedLufs: ac.integratedLufs,
          trackGainDb: gain,
          trackPeak: ac.truePeak,
          wroteToDisk: wrote,
          method: 'android_mediacodec',
          drScore: ac.drScore,
        );
      }
    }

    final ff = await _scanWithFfmpeg(filePath);
    if (ff != null) {
      final gain = (targetLufs - ff.lufs).clamp(-18.0, 18.0);
      final peak =
          math.pow(10.0, ff.peakDbfs / 20.0).toDouble().clamp(0.001, 2.0);
      var wrote = false;
      if (writeToFile && FileTagWriter.supportsOnDiskWrite(filePath)) {
        final res = await FileTagWriter.writeTags(
          filePath,
          FileTagWritePayload(
            replayGainTrackGain:
                '${gain >= 0 ? '+' : ''}${gain.toStringAsFixed(2)} dB',
            replayGainTrackPeak: peak.toStringAsFixed(6),
          ),
        );
        wrote = res.wroteToDisk;
      }
      return ReplayGainScanResult(
        path: filePath,
        integratedLufs: ff.lufs,
        trackGainDb: gain,
        trackPeak: peak,
        wroteToDisk: wrote,
        method: 'ffmpeg_ebur128',
      );
    }

    if (p.extension(filePath).toLowerCase() == '.wav') {
      final wav = await _scanWavPureDart(filePath);
      if (wav != null) {
        final gain = (targetLufs - wav.lufs).clamp(-18.0, 18.0);
        return ReplayGainScanResult(
          path: filePath,
          integratedLufs: wav.lufs,
          trackGainDb: gain,
          trackPeak: wav.peak,
          wroteToDisk: false,
          method: 'wav_pcm_rms',
        );
      }
    }

    return null;
  }

  static Future<ReplayGainBatchSummary> scanAlbumFolder(
    List<YoinTrack> tracks, {
    bool writeToFile = true,
    bool overwriteExisting = false,
    void Function(int done, int total, String currentTitle)? onProgress,
  }) async {
    final results = <ReplayGainScanResult>[];
    var skipped = 0;

    for (var i = 0; i < tracks.length; i++) {
      final t = tracks[i];
      onProgress?.call(i, tracks.length, t.title);
      final res = await scanTrack(
        t,
        writeToFile: false,
        overwriteExisting: overwriteExisting,
      );
      if (res != null) {
        if (res.method == 'existing_tag') skipped++;
        results.add(res);
      }
    }
    onProgress?.call(tracks.length, tracks.length, 'Computing album gain...');

    if (results.isEmpty) {
      return const ReplayGainBatchSummary(
        scannedCount: 0,
        writtenToDiskCount: 0,
        skippedExistingCount: 0,
        albumGainDb: null,
        albumPeak: null,
      );
    }

    var linearEnergySum = 0.0;
    var maxPeak = 0.0;
    for (final r in results) {
      linearEnergySum += math.pow(10.0, r.integratedLufs / 10.0).toDouble();
      if (r.trackPeak > maxPeak) maxPeak = r.trackPeak;
    }
    final albumLufs =
        10.0 * (math.log(linearEnergySum / results.length) / math.ln10);
    final albumGain = (targetLufs - albumLufs).clamp(-18.0, 18.0);
    final albumGainStr =
        '${albumGain >= 0 ? '+' : ''}${albumGain.toStringAsFixed(2)} dB';
    final albumPeakStr = maxPeak.toStringAsFixed(6);

    var written = 0;
    if (writeToFile) {
      for (final r in results) {
        if (!FileTagWriter.supportsOnDiskWrite(r.path)) continue;
        if (!overwriteExisting && r.method == 'existing_tag') continue;
        final w = await FileTagWriter.writeTags(
          r.path,
          FileTagWritePayload(
            replayGainTrackGain: r.formattedGain,
            replayGainTrackPeak: r.formattedPeak,
            replayGainAlbumGain: albumGainStr,
            replayGainAlbumPeak: albumPeakStr,
          ),
        );
        if (w.wroteToDisk) written++;
      }
    }

    return ReplayGainBatchSummary(
      scannedCount: results.length,
      writtenToDiskCount: written,
      skippedExistingCount: skipped,
      albumGainDb: albumGain,
      albumPeak: maxPeak,
    );
  }

  static Future<({double lufs, double peakDbfs})?> _scanWithFfmpeg(
    String filePath,
  ) async {
    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      return null;
    }
    try {
      final res = await Process.run(
        'ffmpeg',
        [
          '-nostats',
          '-hide_banner',
          '-i',
          filePath,
          '-filter_complex',
          'ebur128=peak=true',
          '-f',
          'null',
          Platform.isWindows ? 'NUL' : '/dev/null',
        ],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      ).timeout(const Duration(seconds: 45));

      final err = res.stderr.toString();
      final iMatches = _summaryIRe.allMatches(err).toList();
      if (iMatches.isEmpty) return null;
      final lufs = double.tryParse(iMatches.last.group(1) ?? '');
      if (lufs == null) return null;

      final pMatches = _truePeakRe.allMatches(err).toList();
      final peakDbfs = pMatches.isNotEmpty
          ? (double.tryParse(pMatches.last.group(1) ?? '') ?? -0.5)
          : -0.5;
      return (lufs: lufs, peakDbfs: peakDbfs);
    } catch (_) {
      return null;
    }
  }

  static Future<({double lufs, double peak})?> _scanWavPureDart(
    String filePath,
  ) async {
    try {
      final bytes = await File(filePath).readAsBytes();
      if (bytes.length < 44) return null;
      final bd = ByteData.sublistView(bytes);
      final bitsPerSample = bd.getUint16(34, Endian.little);
      if (bitsPerSample != 16) return null;
      var sumSq = 0.0;
      var peak = 0.0;
      var samples = 0;
      for (var i = 44; i + 1 < bytes.length; i += 2) {
        final s = bd.getInt16(i, Endian.little) / 32768.0;
        final absS = s.abs();
        if (absS > peak) peak = absS;
        sumSq += s * s;
        samples++;
      }
      if (samples == 0) return null;
      final rms = math.sqrt(sumSq / samples).clamp(1e-6, 1.0);
      final lufsApprox = 20.0 * (math.log(rms) / math.ln10) - 0.691;
      return (lufs: lufsApprox, peak: peak.clamp(0.001, 1.0));
    } catch (_) {
      return null;
    }
  }
}
