/// Live libmpv audio pipeline telemetry snapshot for the Yoin player & Sound Lab.
class AudioTelemetry {
  const AudioTelemetry({
    this.sampleRate,
    this.format,
    this.channels,
    this.channelCount,
    this.bitrateBps,
    this.deviceName = 'auto',
    this.deviceDescription = 'System Default',
    this.isExclusive = false,
    this.isBuffering = false,
    this.replayGainMode = 'off',
    this.dspBypassed = false,
    this.bitPerfect = false,
    this.gaplessEnabled = true,
    this.trackGainDb,
  });

  final int? sampleRate;
  final String? format;
  final String? channels;
  final int? channelCount;
  final double? bitrateBps;
  final String deviceName;
  final String deviceDescription;
  final bool isExclusive;
  final bool isBuffering;
  final String replayGainMode;
  final bool dspBypassed;
  final bool bitPerfect;
  final bool gaplessEnabled;
  final double? trackGainDb;

  String get sampleRateLabel {
    final sr = sampleRate;
    if (sr == null || sr <= 0) return '-- kHz';
    final khz = sr / 1000.0;
    final clean = (sr % 1000 == 0)
        ? khz.toStringAsFixed(0)
        : khz.toStringAsFixed(1);
    return '$clean kHz';
  }

  String get bitDepthLabel {
    final f = (format ?? '').toLowerCase();
    if (f.isEmpty) return '--';
    if (f.contains('float') || f.contains('32f') || f == 'flt' || f == 'fltp') {
      return '32-bit float';
    }
    if (f.contains('double') || f == 'dbl' || f == 'dblp') {
      return '64-bit float';
    }
    if (f.contains('32')) return '32-bit';
    if (f.contains('24')) return '24-bit';
    if (f.contains('16')) return '16-bit';
    if (f.contains('u8') || f.contains('s8')) return '8-bit';
    return f.toUpperCase();
  }

  String get bitrateLabel {
    final br = bitrateBps;
    if (br == null || br <= 0) return '';
    return '${(br / 1000.0).round()} kbps';
  }

  String get channelLabel {
    if (channels != null && channels!.trim().isNotEmpty) {
      return channels!.toUpperCase();
    }
    if (channelCount == 1) return 'MONO';
    if (channelCount == 2) return 'STEREO';
    if (channelCount != null && channelCount! > 2) return '${channelCount}CH';
    return '';
  }

  String get compactBadge {
    final parts = <String>[];
    if (bitPerfect) {
      parts.add('BIT-PERFECT');
    } else if (isExclusive) {
      parts.add('EXCL');
    }
    if (sampleRate != null && sampleRate! > 0) parts.add(sampleRateLabel);
    if (format != null && format!.isNotEmpty) {
      final bd =
          bitDepthLabel.replaceAll('-bit float', 'f').replaceAll('-bit', 'b');
      parts.add(bd);
    }
    if (bitrateLabel.isNotEmpty) parts.add(bitrateLabel);
    if (!bitPerfect && replayGainMode != 'off') {
      parts.add('RG:${replayGainMode.toUpperCase()}');
    }
    if (gaplessEnabled) parts.add('GAPLESS');
    if (!bitPerfect && dspBypassed) parts.add('BYPASS');
    return parts.isEmpty ? 'DIRECT PCM' : parts.join(' · ');
  }

  AudioTelemetry copyWith({
    int? sampleRate,
    String? format,
    String? channels,
    int? channelCount,
    double? bitrateBps,
    String? deviceName,
    String? deviceDescription,
    bool? isExclusive,
    bool? isBuffering,
    String? replayGainMode,
    bool? dspBypassed,
    bool? bitPerfect,
    bool? gaplessEnabled,
    double? trackGainDb,
    bool clearTrackGain = false,
  }) {
    return AudioTelemetry(
      sampleRate: sampleRate ?? this.sampleRate,
      format: format ?? this.format,
      channels: channels ?? this.channels,
      channelCount: channelCount ?? this.channelCount,
      bitrateBps: bitrateBps ?? this.bitrateBps,
      deviceName: deviceName ?? this.deviceName,
      deviceDescription: deviceDescription ?? this.deviceDescription,
      isExclusive: isExclusive ?? this.isExclusive,
      isBuffering: isBuffering ?? this.isBuffering,
      replayGainMode: replayGainMode ?? this.replayGainMode,
      dspBypassed: dspBypassed ?? this.dspBypassed,
      bitPerfect: bitPerfect ?? this.bitPerfect,
      gaplessEnabled: gaplessEnabled ?? this.gaplessEnabled,
      trackGainDb: clearTrackGain ? null : (trackGainDb ?? this.trackGainDb),
    );
  }
}
