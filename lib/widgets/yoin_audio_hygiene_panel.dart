import 'dart:io';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import '../core/theme/yoin_visual_settings.dart';
import '../engine/audio_telemetry.dart';
import '../engine/autoeq_engine.dart';
import '../engine/sound_lab_store.dart';
import 'yoin_tactile_chrome.dart';

/// Shared hardware-styled Audiophile Output Hygiene, Bit-Perfect, Gapless,
/// ReplayGain & 5,000+ AutoEQ bay for both Desktop and Mobile Sound Lab.
class YoinAudioHygienePanel extends StatelessWidget {
  const YoinAudioHygienePanel({
    super.key,
    required this.spec,
    required this.lab,
    required this.telemetry,
    required this.devices,
    required this.onStageConfig,
    required this.onSelectDevice,
    required this.onApplyAutoEq,
    required this.onImportAutoEqTxt,
    this.compact = false,
  });

  final YoinHardwareSpec spec;
  final SoundLabConfig lab;
  final AudioTelemetry telemetry;
  final List<AudioDevice> devices;
  final void Function(SoundLabConfig next, {bool immediate}) onStageConfig;
  final ValueChanged<AudioDevice> onSelectDevice;
  final ValueChanged<AutoEqProfile?> onApplyAutoEq;
  final Future<String?> Function(String name, String rawTxt) onImportAutoEqTxt;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final isMono = spec.skin == YoinSkin.monolith;

    return Container(
      padding: EdgeInsets.all(compact ? 12 : 14),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: isMono ? 1.0 : 0.36),
        borderRadius: BorderRadius.circular(spec.controlRadius),
        border: Border.all(color: spec.borderColor.withValues(alpha: 0.48)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. LIVE OUTPUT TELEMETRY & SIGNAL PATH
          Row(
            children: [
              Text(
                'OUTPUT HYGIENE & SIGNAL PATH',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                  color: spec.textMuted,
                ),
              ),
              const Spacer(),
              YoinOledBadge(
                label: telemetry.isBuffering
                    ? 'BUFFERING'
                    : telemetry.compactBadge,
                accent: (telemetry.bitPerfect || telemetry.isExclusive)
                    ? const Color(0xFFFFB020)
                    : spec.accent,
                active: !telemetry.isBuffering,
                radius: isMono ? 0 : 4,
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Device Switcher + Bit-Perfect + True Gapless + Per-Device + Exclusive + Limiter
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _HygieneChip(
                icon: Icons.speaker_rounded,
                label: 'OUT: ${telemetry.deviceDescription}',
                active: telemetry.deviceName != 'auto',
                spec: spec,
                maxWidth: compact ? 230 : 280,
                onTap: () => _openDevicePicker(context),
              ),
              _HygieneChip(
                icon: Icons.high_quality_rounded,
                label: lab.bitPerfectMode
                    ? 'BIT-PERFECT: ON'
                    : 'BIT-PERFECT: OFF',
                active: lab.bitPerfectMode,
                warnTint: lab.bitPerfectMode,
                spec: spec,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onStageConfig(
                    lab.copyWith(bitPerfectMode: !lab.bitPerfectMode),
                    immediate: true,
                  );
                },
              ),
              _HygieneChip(
                icon: Icons.all_inclusive_rounded,
                label: lab.gaplessPlayback ? 'GAPLESS: ON' : 'GAPLESS: OFF',
                active: lab.gaplessPlayback,
                spec: spec,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onStageConfig(
                    lab.copyWith(gaplessPlayback: !lab.gaplessPlayback),
                    immediate: true,
                  );
                },
              ),
              _HygieneChip(
                icon: Icons.headphones_rounded,
                label: lab.autoSwitchDeviceProfile
                    ? 'PER-DEVICE: ON'
                    : 'PER-DEVICE: OFF',
                active: lab.autoSwitchDeviceProfile,
                spec: spec,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onStageConfig(
                    lab.copyWith(
                      autoSwitchDeviceProfile: !lab.autoSwitchDeviceProfile,
                    ),
                    immediate: true,
                  );
                },
              ),
              if (Platform.isWindows)
                _HygieneChip(
                  icon: Icons.lock_outline_rounded,
                  label: (lab.exclusiveOutput || lab.bitPerfectMode)
                      ? 'WASAPI EXCL: ON'
                      : 'WASAPI EXCL: OFF',
                  active: lab.exclusiveOutput || lab.bitPerfectMode,
                  warnTint: lab.exclusiveOutput || lab.bitPerfectMode,
                  spec: spec,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onStageConfig(
                      lab.copyWith(exclusiveOutput: !lab.exclusiveOutput),
                      immediate: true,
                    );
                  },
                ),
              _HygieneChip(
                icon: Icons.shield_outlined,
                label: lab.peakLimiterEnabled
                    ? 'PEAK LIMITER: ON'
                    : 'PEAK LIMITER: OFF',
                active: lab.peakLimiterEnabled && !lab.bitPerfectMode,
                spec: spec,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onStageConfig(
                    lab.copyWith(peakLimiterEnabled: !lab.peakLimiterEnabled),
                    immediate: true,
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'HEADPHONE CROSSFEED',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 9.0,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.9,
                  color: spec.textMuted,
                ),
              ),
              for (final entry in SoundLabConfig.crossfeedModes.entries)
                _HygieneChip(
                  label: entry.value.toUpperCase(),
                  active: !lab.bitPerfectMode && lab.crossfeedMode == entry.key,
                  spec: spec,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onStageConfig(
                      lab.copyWith(
                        bitPerfectMode: false,
                        crossfeedMode: entry.key,
                      ),
                      immediate: true,
                    );
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),

          // 2. REPLAYGAIN + PREAMP BAR
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.03),
              borderRadius: BorderRadius.circular(spec.controlRadius),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'REPLAYGAIN',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 9.2,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                        color: spec.textMuted,
                      ),
                    ),
                    for (final entry in SoundLabConfig.replayGainModes.entries)
                      _HygieneChip(
                        label: entry.value.toUpperCase(),
                        active: !lab.bitPerfectMode &&
                            lab.replayGainMode == entry.key,
                        spec: spec,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          onStageConfig(
                            lab.copyWith(
                              bitPerfectMode: false,
                              replayGainMode: entry.key,
                            ),
                            immediate: true,
                          );
                        },
                      ),
                    if (!lab.bitPerfectMode && lab.replayGainMode != 'off')
                      _HygieneChip(
                        label: lab.replayGainPreventClip
                            ? 'CLIP GUARD: ON'
                            : 'CLIP GUARD: OFF',
                        active: lab.replayGainPreventClip,
                        spec: spec,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          onStageConfig(
                            lab.copyWith(
                              replayGainPreventClip: !lab.replayGainPreventClip,
                            ),
                            immediate: true,
                          );
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                if (compact) ...[
                  _MiniGainSlider(
                    label: 'DSP PREAMP',
                    value: lab.preampDb,
                    min: -12.0,
                    max: 6.0,
                    spec: spec,
                    onChanged: (v) => onStageConfig(
                      lab.copyWith(preampDb: _snapZero(v)),
                      immediate: false,
                    ),
                    onChangeEnd: (v) => onStageConfig(
                      lab.copyWith(preampDb: _snapZero(v)),
                      immediate: true,
                    ),
                  ),
                  if (lab.replayGainMode != 'off')
                    _MiniGainSlider(
                      label: 'RG PREAMP',
                      value: lab.replayGainPreampDb,
                      min: -6.0,
                      max: 6.0,
                      spec: spec,
                      onChanged: (v) => onStageConfig(
                        lab.copyWith(replayGainPreampDb: _snapZero(v)),
                        immediate: false,
                      ),
                      onChangeEnd: (v) => onStageConfig(
                        lab.copyWith(replayGainPreampDb: _snapZero(v)),
                        immediate: true,
                      ),
                    ),
                ] else
                  Row(
                    children: [
                      Expanded(
                        child: _MiniGainSlider(
                          label: 'DSP PREAMP',
                          value: lab.preampDb,
                          min: -12.0,
                          max: 6.0,
                          spec: spec,
                          onChanged: (v) => onStageConfig(
                            lab.copyWith(preampDb: _snapZero(v)),
                            immediate: false,
                          ),
                          onChangeEnd: (v) => onStageConfig(
                            lab.copyWith(preampDb: _snapZero(v)),
                            immediate: true,
                          ),
                        ),
                      ),
                      if (lab.replayGainMode != 'off') ...[
                        const SizedBox(width: 14),
                        Expanded(
                          child: _MiniGainSlider(
                            label: 'RG PREAMP',
                            value: lab.replayGainPreampDb,
                            min: -6.0,
                            max: 6.0,
                            spec: spec,
                            onChanged: (v) => onStageConfig(
                              lab.copyWith(replayGainPreampDb: _snapZero(v)),
                              immediate: false,
                            ),
                            onChangeEnd: (v) => onStageConfig(
                              lab.copyWith(replayGainPreampDb: _snapZero(v)),
                              immediate: true,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 3. AUTOEQ HEADPHONE / IEM TARGETS + 5,000+ ONLINE SEARCH + .TXT IMPORT
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(
                lab.hasAutoEq
                    ? 'AUTOEQ: ${lab.autoEqName} (${lab.autoEqPreampDb.toStringAsFixed(1)} dB)'
                    : 'AUTOEQ PARAMETRIC TARGETS',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 9.2,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.9,
                  color: lab.hasAutoEq ? spec.accent : spec.textMuted,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _HygieneChip(
                    icon: Icons.search_rounded,
                    label: 'SEARCH 5,000+',
                    active: true,
                    spec: spec,
                    onTap: () => _openOnlineAutoEqSearch(context),
                  ),
                  const SizedBox(width: 6),
                  _HygieneChip(
                    icon: Icons.upload_file_rounded,
                    label: 'IMPORT .TXT',
                    active: false,
                    spec: spec,
                    onTap: () => _openAutoEqImportDialog(context),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 30,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _HygieneChip(
                  label: 'OFF',
                  active: !lab.hasAutoEq,
                  spec: spec,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onApplyAutoEq(null);
                  },
                ),
                const SizedBox(width: 6),
                for (final profile in AutoEqEngine.builtInProfiles) ...[
                  _HygieneChip(
                    label: profile.name,
                    active: lab.hasAutoEq && lab.autoEqName == profile.name,
                    spec: spec,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onApplyAutoEq(profile);
                    },
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  double _snapZero(double v) {
    final rounded = double.parse(v.toStringAsFixed(1));
    return rounded.abs() < 0.25 ? 0.0 : rounded;
  }

  Future<void> _openOnlineAutoEqSearch(BuildContext context) async {
    final qCtrl = TextEditingController();
    List<AutoEqOnlineEntry> hits = const [];
    bool searching = false;
    String? statusMsg;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Dialog(
          backgroundColor: spec.surfaceTop,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(spec.radius),
            side: BorderSide(color: spec.borderColor),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520, maxHeight: 540),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.headphones_rounded,
                          color: spec.accent, size: 18),
                      const SizedBox(width: 8),
                      Text(
                        'AUTOEQ 5,000+ DATABASE',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                          color: spec.textPrimary,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: Icon(Icons.close_rounded,
                            size: 18, color: spec.textMuted),
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: qCtrl,
                          autofocus: true,
                          style: TextStyle(
                            fontFamily: spec.fontFamily,
                            fontSize: 12.5,
                            color: spec.textPrimary,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: 'Search model (e.g. HD 600, XM5, Aria, AirPods)',
                            hintStyle: TextStyle(
                                color: spec.textMuted, fontSize: 11.5),
                            border: OutlineInputBorder(
                              borderRadius:
                                  BorderRadius.circular(spec.controlRadius),
                            ),
                          ),
                          onSubmitted: (_) async {
                            setLocal(() {
                              searching = true;
                              statusMsg = 'Fetching AutoEQ catalog...';
                            });
                            final res = await AutoEqEngine.searchOnlineCatalog(
                                qCtrl.text);
                            if (ctx.mounted) {
                              setLocal(() {
                                searching = false;
                                hits = res;
                                statusMsg = res.isEmpty
                                    ? 'No matching models found.'
                                    : '${res.length} matches — tap any to download & apply';
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      _HygieneChip(
                        label: searching ? '...' : 'SEARCH',
                        active: true,
                        spec: spec,
                        onTap: () async {
                          setLocal(() {
                            searching = true;
                            statusMsg = 'Fetching AutoEQ catalog...';
                          });
                          final res = await AutoEqEngine.searchOnlineCatalog(
                              qCtrl.text);
                          if (ctx.mounted) {
                            setLocal(() {
                              searching = false;
                              hits = res;
                              statusMsg = res.isEmpty
                                  ? 'No matching models found.'
                                  : '${res.length} matches — tap any to download & apply';
                            });
                          }
                        },
                      ),
                    ],
                  ),
                  if (statusMsg != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      statusMsg!,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10,
                        color: spec.accent,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView.separated(
                      itemCount: hits.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (_, i) {
                        final entry = hits[i];
                        return ListTile(
                          dense: true,
                          tileColor: Colors.white.withValues(alpha: 0.04),
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(spec.controlRadius),
                          ),
                          title: Text(
                            entry.name,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: spec.textPrimary,
                            ),
                          ),
                          subtitle: Text(
                            'Source: ${entry.source}',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 10,
                              color: spec.textMuted,
                            ),
                          ),
                          trailing: Icon(Icons.download_rounded,
                              size: 18, color: spec.accent),
                          onTap: () async {
                            setLocal(() {
                              searching = true;
                              statusMsg = 'Downloading ${entry.name}...';
                            });
                            final profile =
                                await AutoEqEngine.downloadOnlineProfile(entry);
                            if (!ctx.mounted) return;
                            if (profile == null) {
                              setLocal(() {
                                searching = false;
                                statusMsg =
                                    'Could not download ParametricEQ.txt for ${entry.name}.';
                              });
                            } else {
                              onApplyAutoEq(profile);
                              Navigator.of(ctx).pop();
                            }
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    qCtrl.dispose();
  }

  Future<void> _openDevicePicker(BuildContext context) async {
    final list = devices.isNotEmpty
        ? devices
        : <AudioDevice>[AudioDevice.auto()];
    final isMono = spec.skin == YoinSkin.monolith;

    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: spec.surfaceTop,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(spec.radius),
          side: BorderSide(color: spec.borderColor),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460, maxHeight: 420),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.speaker_rounded, color: spec.accent, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      'AUDIO OUTPUT DEVICE',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.0,
                        color: spec.textPrimary,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: Icon(Icons.close_rounded,
                          size: 18, color: spec.textMuted),
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (_, i) {
                      final d = list[i];
                      final selected = d.name == telemetry.deviceName;
                      final label = d.description.trim().isNotEmpty
                          ? d.description.trim()
                          : (d.name == 'auto' ? 'System Default' : d.name);
                      return GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          onSelectDevice(d);
                          Navigator.of(ctx).pop();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? (isMono
                                    ? Colors.white
                                    : spec.accent.withValues(alpha: 0.18))
                                : Colors.white.withValues(alpha: 0.04),
                            borderRadius:
                                BorderRadius.circular(spec.controlRadius),
                            border: Border.all(
                              color: selected
                                  ? spec.accent
                                  : Colors.white.withValues(alpha: 0.12),
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  shape: isMono
                                      ? BoxShape.rectangle
                                      : BoxShape.circle,
                                  color: selected
                                      ? (isMono ? Colors.black : spec.accent)
                                      : Colors.white.withValues(alpha: 0.2),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: spec.fontFamily,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                        color: selected && isMono
                                            ? Colors.black
                                            : spec.textPrimary,
                                      ),
                                    ),
                                    if (d.name != 'auto')
                                      Text(
                                        d.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 9.0,
                                          color: selected && isMono
                                              ? Colors.black54
                                              : spec.textMuted,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openAutoEqImportDialog(BuildContext context) async {
    final nameCtrl = TextEditingController(text: lab.autoEqName ?? '');
    final txtCtrl = TextEditingController();
    String? errorText;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Dialog(
          backgroundColor: spec.surfaceTop,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(spec.radius),
            side: BorderSide(color: spec.borderColor),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.tune_rounded, color: spec.accent, size: 18),
                      const SizedBox(width: 8),
                      Text(
                        'IMPORT AUTOEQ PARAMETRIC .TXT',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.9,
                          color: spec.textPrimary,
                        ),
                      ),
                      const Spacer(),
                      _HygieneChip(
                        label: 'PASTE',
                        active: false,
                        spec: spec,
                        onTap: () async {
                          final data = await Clipboard.getData('text/plain');
                          if (data?.text != null) {
                            txtCtrl.text = data!.text!;
                            setLocal(() => errorText = null);
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: nameCtrl,
                    style: TextStyle(
                      fontFamily: spec.fontFamily,
                      fontSize: 12.5,
                      color: spec.textPrimary,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Profile Name (e.g. Moondrop Blessing 3)',
                      labelStyle: TextStyle(color: spec.textMuted, fontSize: 11),
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(spec.controlRadius),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: txtCtrl,
                    maxLines: 7,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10.5,
                      color: spec.textPrimary,
                    ),
                    decoration: InputDecoration(
                      hintText:
                          'Preamp: -4.2 dB\nFilter 1: ON PK Fc 105 Hz Gain 3.2 dB Q 0.71\nFilter 2: ON PK Fc 3000 Hz Gain -1.8 dB Q 1.40',
                      hintStyle: TextStyle(
                        color: spec.textMuted.withValues(alpha: 0.6),
                        fontSize: 10.0,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(spec.controlRadius),
                      ),
                    ),
                  ),
                  if (errorText != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      errorText!,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10.0,
                        color: Colors.redAccent,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      _HygieneChip(
                        label: 'CANCEL',
                        active: false,
                        spec: spec,
                        onTap: () => Navigator.of(ctx).pop(),
                      ),
                      const SizedBox(width: 8),
                      _HygieneChip(
                        label: 'APPLY AUTOEQ',
                        active: true,
                        spec: spec,
                        onTap: () async {
                          final err = await onImportAutoEqTxt(
                            nameCtrl.text,
                            txtCtrl.text,
                          );
                          if (err != null) {
                            setLocal(() => errorText = err);
                          } else if (ctx.mounted) {
                            Navigator.of(ctx).pop();
                          }
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    nameCtrl.dispose();
    txtCtrl.dispose();
  }
}

class _HygieneChip extends StatelessWidget {
  const _HygieneChip({
    required this.label,
    required this.active,
    required this.spec,
    required this.onTap,
    this.icon,
    this.warnTint = false,
    this.maxWidth,
  });

  final String label;
  final bool active;
  final YoinHardwareSpec spec;
  final VoidCallback onTap;
  final IconData? icon;
  final bool warnTint;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    final isMono = spec.skin == YoinSkin.monolith;
    final tint = warnTint ? const Color(0xFFFFB020) : spec.accent;

    Widget child = Container(
      constraints:
          maxWidth != null ? BoxConstraints(maxWidth: maxWidth!) : null,
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: active
            ? (isMono ? Colors.white : tint.withValues(alpha: 0.20))
            : Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(spec.controlRadius),
        border: Border.all(
          color: active ? tint : Colors.white.withValues(alpha: 0.14),
          width: active ? 1.1 : 0.85,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(
              icon,
              size: 12.5,
              color: active
                  ? (isMono ? Colors.black : tint)
                  : spec.textMuted,
            ),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 9.2,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
                color: active
                    ? (isMono ? Colors.black : Colors.white)
                    : spec.textMuted,
              ),
            ),
          ),
        ],
      ),
    );

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(onTap: onTap, child: child),
    );
  }
}

class _MiniGainSlider extends StatelessWidget {
  const _MiniGainSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.spec,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final YoinHardwareSpec spec;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final readout = value.abs() < 0.05
        ? '0.0 dB'
        : '${value > 0 ? '+' : ''}${value.toStringAsFixed(1)} dB';
    return Row(
      children: [
        SizedBox(
          width: 72,
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 8.8,
              fontWeight: FontWeight.w800,
              color: spec.textMuted,
            ),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2.5,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
              activeTrackColor: spec.accent,
              inactiveTrackColor: Colors.white.withValues(alpha: 0.14),
              thumbColor: spec.accent,
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
            ),
          ),
        ),
        SizedBox(
          width: 50,
          child: Text(
            readout,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 9.0,
              fontWeight: FontWeight.w800,
              color: value.abs() >= 0.2 ? spec.accent : spec.textMuted,
            ),
          ),
        ),
      ],
    );
  }
}
