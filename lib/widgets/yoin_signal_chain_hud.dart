import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../engine/audio_telemetry.dart';
import '../engine/folder_scanner.dart';
import 'yoin_tactile_chrome.dart';

/// Compact Hi-Fi Signal Chain & ReplayGain HUD strip for the Desktop Full Player.
/// Shows real-time codec, Hi-Res/Lossless status, sample rate, bit depth,
/// bitrate, WASAPI/Bit-Perfect/Gapless flags, and an interactive ReplayGain
/// control (click to cycle OFF -> TRACK -> ALBUM; right-click/long-press to scan).
class YoinSignalChainHud extends StatelessWidget {
  const YoinSignalChainHud({
    super.key,
    required this.track,
    required this.telemetry,
    required this.spec,
    required this.isPlaying,
    this.isScanningRg = false,
    this.onCycleReplayGain,
    this.onScanReplayGain,
    this.onOpenAudioSettings,
  });

  final YoinTrack track;
  final AudioTelemetry telemetry;
  final YoinHardwareSpec spec;
  final bool isPlaying;
  final bool isScanningRg;
  final VoidCallback? onCycleReplayGain;
  final VoidCallback? onScanReplayGain;
  final VoidCallback? onOpenAudioSettings;

  bool get _isHiRes {
    final sr = telemetry.sampleRate ?? 0;
    final fmt = (telemetry.format ?? '').toLowerCase();
    return sr >= 88200 || fmt.contains('24') || fmt.contains('32');
  }

  @override
  Widget build(BuildContext context) {
    final isMono = spec.skin.name == 'monolith';
    final r = isMono ? 0.0 : 5.0;
    final ext = track.extension.toUpperCase();
    final isLossless = track.isLossless;
    final hiRes = isLossless && _isHiRes;

    final chainParts = <String>[
      ext,
      if (telemetry.sampleRate != null && telemetry.sampleRate! > 0)
        telemetry.sampleRateLabel,
      if (telemetry.format != null && telemetry.format!.isNotEmpty)
        telemetry.bitDepthLabel
            .replaceAll('-bit float', 'f')
            .replaceAll('-bit', '-BIT'),
      if (telemetry.bitrateLabel.isNotEmpty) telemetry.bitrateLabel,
      if (telemetry.channelLabel.isNotEmpty) telemetry.channelLabel,
    ];

    final outputMode = telemetry.bitPerfect
        ? 'BIT-PERFECT'
        : (telemetry.isExclusive ? 'WASAPI EXCL' : 'DIRECT PCM');

    final rgMode = telemetry.replayGainMode.toUpperCase();
    final rgActive = !telemetry.bitPerfect && rgMode != 'OFF';
    final rgGainStr = telemetry.trackGainDb != null
        ? ' ${telemetry.trackGainDb! >= 0 ? '+' : ''}${telemetry.trackGainDb!.toStringAsFixed(1)}dB'
        : '';
    final rgLabel = isScanningRg
        ? 'RG: SCANNING...'
        : (telemetry.bitPerfect
            ? 'RG: BYPASS'
            : (rgActive ? 'RG: $rgMode$rgGainStr' : 'RG: OFF$rgGainStr'));

    return SizedBox(
      height: 24,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 1. Live Codec / Resolution Signal Chain Pill
            Tooltip(
              message:
                  'Output: ${telemetry.deviceDescription}\nClick to open Audio / Sound Lab tools',
              child: _HudPill(
                label: chainParts.join(' · '),
                icon: hiRes
                    ? Icons.high_quality_rounded
                    : (isLossless
                        ? Icons.graphic_eq_rounded
                        : Icons.audiotrack_rounded),
                accent: hiRes ? const Color(0xFFF5C84C) : spec.accent,
                active: isPlaying,
                radius: r,
                isMono: isMono,
                onTap: onOpenAudioSettings,
              ),
            ),
            const SizedBox(width: 6),

            // 2. Output Pipeline Stage
            Tooltip(
              message: 'Audio output device: ${telemetry.deviceDescription}',
              child: _HudPill(
                label: telemetry.gaplessEnabled
                    ? '$outputMode · GAPLESS'
                    : outputMode,
                accent: telemetry.bitPerfect
                    ? const Color(0xFF34D399)
                    : spec.secondary,
                active: telemetry.bitPerfect || telemetry.isExclusive,
                radius: r,
                isMono: isMono,
                onTap: onOpenAudioSettings,
              ),
            ),
            const SizedBox(width: 6),

            // 3. Interactive ReplayGain Pill
            Tooltip(
              message: telemetry.bitPerfect
                  ? 'ReplayGain bypassed in Bit-Perfect mode'
                  : 'Click: cycle ReplayGain (OFF → TRACK → ALBUM)\nRight-click / long-press: scan EBU R128 loudness for this track',
              child: _HudPill(
                label: rgLabel,
                icon: isScanningRg
                    ? Icons.sync_rounded
                    : (rgActive
                        ? Icons.equalizer_rounded
                        : Icons.tune_rounded),
                accent: rgActive ? const Color(0xFF38BDF8) : spec.textMuted,
                active: rgActive || isScanningRg,
                radius: r,
                isMono: isMono,
                onTap: telemetry.bitPerfect
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        onCycleReplayGain?.call();
                      },
                onSecondaryTap: telemetry.bitPerfect
                    ? null
                    : () {
                        HapticFeedback.mediumImpact();
                        onScanReplayGain?.call();
                      },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HudPill extends StatelessWidget {
  const _HudPill({
    required this.label,
    required this.accent,
    required this.active,
    required this.radius,
    required this.isMono,
    this.icon,
    this.onTap,
    this.onSecondaryTap,
  });

  final String label;
  final Color accent;
  final bool active;
  final double radius;
  final bool isMono;
  final IconData? icon;
  final VoidCallback? onTap;
  final VoidCallback? onSecondaryTap;

  @override
  Widget build(BuildContext context) {
    final interactive = onTap != null || onSecondaryTap != null;
    final fg = active
        ? (isMono ? Colors.white : accent)
        : Colors.white.withValues(alpha: 0.56);

    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: active
            ? (isMono
                ? Colors.white.withValues(alpha: 0.10)
                : accent.withValues(alpha: 0.13))
            : Colors.white.withValues(alpha: 0.045),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: active
              ? (isMono
                  ? Colors.white.withValues(alpha: 0.45)
                  : accent.withValues(alpha: 0.48))
              : Colors.white.withValues(alpha: 0.12),
          width: 0.9,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 9.0,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.65,
              color: fg,
            ),
          ),
        ],
      ),
    );

    if (!interactive) return pill;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        onSecondaryTap: onSecondaryTap,
        onLongPress: onSecondaryTap,
        child: pill,
      ),
    );
  }
}
