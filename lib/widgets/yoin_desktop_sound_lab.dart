import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../core/theme/yoin_theme.dart';
import '../core/theme/yoin_visual_settings.dart';
import '../engine/sound_lab_store.dart';
import '../engine/yoin_audio_fft.dart';
import '../engine/yoin_player.dart';
import 'yoin_audio_hygiene_panel.dart';
import 'yoin_tactile_chrome.dart';

class YoinDesktopSoundLab extends ConsumerStatefulWidget {
  const YoinDesktopSoundLab({super.key});

  @override
  ConsumerState<YoinDesktopSoundLab> createState() =>
      _YoinDesktopSoundLabState();
}

class _YoinDesktopSoundLabState extends ConsumerState<YoinDesktopSoundLab> {
  SoundLabConfig? _draft;
  Timer? _commitTimer;
  int _activeBand = -1;
  bool _isPlayingRef = false;

  @override
  void initState() {
    super.initState();
    _isPlayingRef = ref.read(yoinPlayerProvider).isPlaying;
    YoinAudioFft.instance.attach(isPlaying: _isPlayingRef);
  }

  @override
  void dispose() {
    _commitTimer?.cancel();
    if (_draft != null) {
      unawaited(ref.read(yoinPlayerProvider.notifier).updateSoundLab(_draft!));
    }
    YoinAudioFft.instance.detach();
    super.dispose();
  }

  SoundLabConfig _effective(SoundLabConfig live) => _draft ?? live;

  double _bandAt(SoundLabConfig cfg, int idx) =>
      idx < cfg.bands.length ? cfg.bands[idx] : 0.0;

  void _stageUpdate(SoundLabConfig next, {bool immediate = false}) {
    setState(() {
      _draft = next;
    });

    if (immediate) {
      _commitTimer?.cancel();
      _commitTimer = null;
      unawaited(_commitNow(next));
      return;
    }

    _commitTimer ??= Timer(const Duration(milliseconds: 70), () {
      _commitTimer = null;
      final pending = _draft;
      if (pending != null && mounted) {
        unawaited(_commitNow(pending));
      }
    });
  }

  Future<void> _commitNow(SoundLabConfig cfg) async {
    await ref.read(yoinPlayerProvider.notifier).updateSoundLab(cfg);
    if (mounted && _draft == cfg && _commitTimer == null) {
      setState(() => _draft = null);
    }
  }

  void _flushDraft() {
    _commitTimer?.cancel();
    _commitTimer = null;
    final pending = _draft;
    if (pending != null) {
      unawaited(_commitNow(pending));
    }
  }

  void _setBandGain(SoundLabConfig base, int index, double rawDb,
      {bool immediate = false}) {
    final nextBands = List<double>.generate(
      SoundLabConfig.frequencies.length,
      (i) => _bandAt(base, i),
    );
    var v = rawDb.clamp(-12.0, 12.0);
    if (v.abs() < 0.35 && !immediate) v = 0.0;
    nextBands[index] = double.parse(v.toStringAsFixed(1));
    _stageUpdate(base.copyWith(bands: nextBands), immediate: immediate);
  }

  void _toggleBypass(SoundLabConfig current) {
    HapticFeedback.selectionClick();
    _stageUpdate(
      current.copyWith(bypassDsp: !current.bypassDsp),
      immediate: true,
    );
  }

  void _resetAll() {
    HapticFeedback.lightImpact();
    _stageUpdate(const SoundLabConfig(), immediate: true);
  }

  String _rackTitle(YoinSkin skin) => switch (skin) {
        YoinSkin.cyber => '// SOUND LAB',
        YoinSkin.phosphor => '[ DSP_RACK // 10-BAND ]',
        YoinSkin.bloodMoon => 'NOIR // SIGNAL RACK',
        YoinSkin.synthwave => 'OUTRUN // MASTER EQ',
        YoinSkin.obsidianGold => 'Atelier Mastering Console',
        YoinSkin.warm => 'Analog Tone & EQ Console',
        YoinSkin.monolith => 'SOUND LAB // 00-DSP',
        YoinSkin.hifi => 'HI-FI // DSP RACK UNIT',
        YoinSkin.editorial => 'Sound Lab Studio',
      };

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(yoinPlayerProvider);
    final visual = ref.watch(yoinVisualSettingsProvider);
    final accent = YoinTheme.skinAccent(visual, state.shaderColors);
    final spec = YoinHardwareSpec.of(visual, accent, state.shaderColors);
    final isMono = spec.skin == YoinSkin.monolith;

    if (state.isPlaying != _isPlayingRef) {
      _isPlayingRef = state.isPlaying;
      YoinAudioFft.instance.setPlaying(_isPlayingRef);
    }

    final lab = _effective(state.soundLab);
    final activePresetId = lab.activePresetId;
    final isBypassed = lab.bypassDsp;
    final effectiveRate = (lab.speed * lab.fxSpeedMultiplier).clamp(0.5, 2.0);
    final screenH = MediaQuery.sizeOf(context).height;
    final isCompact = screenH < 700;
    final curveH = isCompact ? 102.0 : 126.0;
    final faderH = isCompact ? 148.0 : 182.0;

    return SafeArea(
      child: Center(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 12, 20, isCompact ? 12 : 20),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 1020,
              maxHeight: screenH * 0.90,
            ),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(spec.radius),
                boxShadow: isMono
                    ? null
                    : [
                        BoxShadow(
                          color: spec.accent.withValues(alpha: 0.24),
                          blurRadius: 42,
                          spreadRadius: 1,
                        ),
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.85),
                          blurRadius: 36,
                          offset: const Offset(0, 14),
                        ),
                      ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(spec.radius),
                child: BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: isMono ? 0 : 34,
                    sigmaY: isMono ? 0 : 34,
                  ),
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          spec.surfaceTop.withValues(alpha: isMono ? 1.0 : 0.95),
                          spec.surfaceBottom
                              .withValues(alpha: isMono ? 1.0 : 0.98),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(spec.radius),
                      border: Border.all(
                        color: spec.borderColor,
                        width: spec.borderWidth,
                      ),
                    ),
                    child: Stack(
                      children: [
                        if (!isMono)
                          const Positioned.fill(
                            child: YoinGrainOverlay(opacity: 0.025),
                          ),
                        if (spec.showScrews)
                          const Positioned.fill(
                            child: YoinHardwareScrews(inset: 9),
                          ),
                        SingleChildScrollView(
                          padding: EdgeInsets.fromLTRB(
                            24,
                            isCompact ? 16 : 20,
                            24,
                            isCompact ? 16 : 20,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // 1. TOP HARDWARE FACEPLATE HEADER
                              _buildHeader(context, spec, lab, state.audioTelemetry.compactBadge, isBypassed),
                              const SizedBox(height: 12),

                              // 2. PRESETS STRIP + CUSTOM INDICATOR
                              _buildPresetsRow(spec, lab, activePresetId),
                              const SizedBox(height: 12),

                              // 3. LIVE FFT + INTERACTIVE EQ RESPONSE CURVE
                              _buildAnalyzerDeck(spec, lab, curveH),
                              const SizedBox(height: 10),

                              // 4. 10-BAND GLOWING VERTICAL LED FADERS
                              _buildFaderBank(spec, lab, faderH),
                              const SizedBox(height: 14),

                              // 5. BOTTOM DSP BAY (FX MATRIX + 4 ROTARY KNOBS + 3 SWITCHES)
                              _buildLowerDspBay(
                                spec,
                                lab,
                                effectiveRate,
                                isCompact,
                              ),
                              const SizedBox(height: 12),

                              // 6. SPRINT 1 OUTPUT HYGIENE, REPLAYGAIN & AUTOEQ BAY
                              YoinAudioHygienePanel(
                                spec: spec,
                                lab: lab,
                                telemetry: state.audioTelemetry,
                                devices: state.availableAudioDevices,
                                onStageConfig: (next, {bool immediate = false}) =>
                                    _stageUpdate(next, immediate: immediate),
                                onSelectDevice: (dev) => ref
                                    .read(yoinPlayerProvider.notifier)
                                    .setAudioOutputDevice(dev),
                                onApplyAutoEq: (profile) => ref
                                    .read(yoinPlayerProvider.notifier)
                                    .applyAutoEqPreset(profile),
                                onImportAutoEqTxt: (name, txt) => ref
                                    .read(yoinPlayerProvider.notifier)
                                    .importAutoEqParametricTxt(name, txt),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    YoinHardwareSpec spec,
    SoundLabConfig lab,
    String telemetryLine,
    bool isBypassed,
  ) {
    final isMono = spec.skin == YoinSkin.monolith;
    final badgeRadius = isMono ? 0.0 : 4.0;

    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(spec.controlRadius),
            color: isMono ? Colors.white : spec.accent.withValues(alpha: 0.16),
            border: Border.all(color: spec.accent.withValues(alpha: 0.65)),
          ),
          child: Icon(
            Icons.graphic_eq_rounded,
            size: 19,
            color: isMono ? Colors.black : spec.accent,
          ),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _rackTitle(spec.skin),
              style: TextStyle(
                fontFamily: spec.titleFontFamily ?? spec.fontFamily,
                fontSize: 16.5,
                fontWeight: FontWeight.w900,
                letterSpacing: spec.uppercaseHeaders ? 1.4 : 0.3,
                color: spec.textPrimary,
              ),
            ),
            Text(
              telemetryLine,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 9.0,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.1,
                color: spec.textMuted,
              ),
            ),
          ],
        ),
        const Spacer(),
        ListenableBuilder(
          listenable: YoinAudioFft.instance,
          builder: (_, _) => YoinOledBadge(
            label: YoinAudioFft.instance.isLive ? 'WASAPI • LIVE' : 'FFT • IDLE',
            accent: spec.accent,
            active: YoinAudioFft.instance.isLive,
            radius: badgeRadius,
          ),
        ),
        const SizedBox(width: 8),
        YoinOledBadge(
          label: isBypassed
              ? 'A/B • FLAT'
              : (lab.isModified ? 'DSP • ACTIVE' : 'DSP • FLAT'),
          accent: isBypassed ? const Color(0xFFFFB020) : spec.accent,
          active: lab.isModified || isBypassed,
          radius: badgeRadius,
        ),
        const SizedBox(width: 12),
        _RackActionPill(
          label: isBypassed ? 'A/B: RESTORE' : 'A/B: BYPASS',
          icon: Icons.compare_arrows_rounded,
          spec: spec,
          active: isBypassed,
          enabled: isBypassed || lab.isModified,
          onTap: () => _toggleBypass(lab),
        ),
        const SizedBox(width: 8),
        _RackActionPill(
          label: 'RESET',
          icon: Icons.restart_alt_rounded,
          spec: spec,
          danger: true,
          enabled: lab.isModified || isBypassed || lab.replayGainMode != 'off' || lab.exclusiveOutput || lab.hasAutoEq,
          onTap: _resetAll,
        ),
        const SizedBox(width: 8),
        YoinMechanicalButton(
          icon: Icons.close_rounded,
          spec: spec,
          size: 32,
          iconSize: 17,
          tooltip: 'Close Sound Lab',
          onTap: () {
            _flushDraft();
            Navigator.of(context).pop();
          },
        ),
      ],
    );
  }

  Widget _buildPresetsRow(
    YoinHardwareSpec spec,
    SoundLabConfig lab,
    String? activePresetId,
  ) {
    final isMono = spec.skin == YoinSkin.monolith;
    final hasCustomCurve = activePresetId == null &&
        (lab.bands.any((b) => b.abs() > 0.25) || lab.bassBoost.abs() > 0.25);

    return Row(
      children: [
        Text(
          'PRESETS',
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.3,
            color: spec.textMuted,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final preset in SoundLabConfig.eqPresets) ...[
                  _PresetLedButton(
                    label: spec.uppercaseHeaders
                        ? preset.label.toUpperCase()
                        : preset.label,
                    selected: activePresetId == preset.id,
                    spec: spec,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      
                      _stageUpdate(lab.applyPreset(preset), immediate: true);
                    },
                  ),
                  const SizedBox(width: 8),
                ],
                if (hasCustomCurve)
                  YoinOledBadge(
                    label: 'CUSTOM',
                    accent: spec.secondary,
                    active: true,
                    radius: isMono ? 0 : 4,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAnalyzerDeck(
    YoinHardwareSpec spec,
    SoundLabConfig lab,
    double height,
  ) {
    final isMono = spec.skin == YoinSkin.monolith;
    final screenBg = switch (spec.skin) {
      YoinSkin.phosphor => const Color(0xFF010A04),
      YoinSkin.warm => const Color(0xFF140E09),
      YoinSkin.bloodMoon => const Color(0xFF0B0204),
      YoinSkin.synthwave => const Color(0xFF0E041C),
      YoinSkin.obsidianGold => const Color(0xFF0B0905),
      _ => Colors.black.withValues(alpha: isMono ? 1.0 : 0.65),
    };

    final bands10 = List<double>.generate(
      SoundLabConfig.frequencies.length,
      (i) => _bandAt(lab, i),
    );

    return Container(
      height: height,
      decoration: BoxDecoration(
        color: screenBg,
        borderRadius: BorderRadius.circular(spec.controlRadius),
        border: Border.all(
          color: spec.borderColor.withValues(alpha: 0.72),
          width: 1.0,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (_, box) {
          void handleCurvePointer(Offset localPos) {
            final slot = box.maxWidth / 10.0;
            final idx = (localPos.dx / slot).floor().clamp(0, 9);
            const padY = 12.0;
            final usableH = (box.maxHeight - padY * 2).clamp(1.0, 999.0);
            final norm = ((localPos.dy - padY) / usableH).clamp(0.0, 1.0);
            final db = 12.0 - norm * 24.0;
            if (_activeBand != idx) setState(() => _activeBand = idx);
            _setBandGain(lab, idx, db);
          }

          return MouseRegion(
            cursor: SystemMouseCursors.precise,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => handleCurvePointer(d.localPosition),
              onPanStart: (d) => handleCurvePointer(d.localPosition),
              onPanUpdate: (d) => handleCurvePointer(d.localPosition),
              onPanEnd: (_) {
                setState(() => _activeBand = -1);
                _flushDraft();
              },
              onTapUp: (_) {
                setState(() => _activeBand = -1);
                _flushDraft();
              },
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: YoinAudioFft.instance,
                  builder: (_, _) => CustomPaint(
                    size: Size(box.maxWidth, box.maxHeight),
                    painter: _EqResponseCurvePainter(
                      bands: bands10,
                      bassBoost: lab.bassBoost,
                      activeBand: _activeBand,
                      spec: spec,
                      fft: YoinAudioFft.instance,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFaderBank(
    YoinHardwareSpec spec,
    SoundLabConfig lab,
    double faderHeight,
  ) {
    final isMono = spec.skin == YoinSkin.monolith;

    return Container(
      padding: const EdgeInsets.fromLTRB(6, 12, 6, 10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: isMono ? 1.0 : 0.36),
        borderRadius: BorderRadius.circular(spec.controlRadius),
        border: Border.all(color: spec.borderColor.withValues(alpha: 0.48)),
      ),
      child: Row(
        children: List.generate(SoundLabConfig.frequencies.length, (i) {
          final gain = _bandAt(lab, i);
          return Expanded(
            child: _VerticalEqFader(
              freqLabel: SoundLabConfig.bandLabels[i],
              gainDb: gain,
              trackHeight: faderHeight,
              spec: spec,
              isActive: _activeBand == i,
              onDragStart: () => setState(() => _activeBand = i),
              onChanged: (db) => _setBandGain(lab, i, db),
              onCommit: (db) {
                setState(() => _activeBand = -1);
                _setBandGain(lab, i, db, immediate: true);
              },
              onReset: () {
                HapticFeedback.selectionClick();
                _setBandGain(lab, i, 0.0, immediate: true);
              },
            ),
          );
        }),
      ),
    );
  }

  Widget _buildLowerDspBay(
    YoinHardwareSpec spec,
    SoundLabConfig lab,
    double effectiveRate,
    bool isCompact,
  ) {
    final isMono = spec.skin == YoinSkin.monolith;
    final fxEntries = SoundLabConfig.fxLabels.entries.toList();
    final knobSize = isCompact ? 46.0 : 52.0;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // LEFT: Spatial & Time FX Mode Matrix + Mechanical Switches
        Expanded(
          flex: 5,
          child: Container(
            constraints: BoxConstraints(minHeight: isCompact ? 138 : 154),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: isMono ? 1.0 : 0.36),
              borderRadius: BorderRadius.circular(spec.controlRadius),
              border:
                  Border.all(color: spec.borderColor.withValues(alpha: 0.48)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'FX ENGINE',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                        color: spec.textMuted,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      'EFF ${effectiveRate.toStringAsFixed(2)}x • ${lab.pitchCorrectionEnabled ? 'PITCH LOCK' : 'TAPE MODE'}',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 8.8,
                        fontWeight: FontWeight.w700,
                        color: spec.accent.withValues(alpha: 0.82),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: [
                    for (final entry in fxEntries)
                      _PresetLedButton(
                        label: spec.uppercaseHeaders
                            ? entry.value.toUpperCase()
                            : entry.value,
                        selected: lab.fxMode == entry.key,
                        spec: spec,
                        compact: true,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          _stageUpdate(
                            lab.copyWith(fxMode: entry.key),
                            immediate: true,
                          );
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _HardwareToggleSwitch(
                        label: 'LOUD NORM',
                        active: lab.normalizeLoudness,
                        spec: spec,
                        onTap: () => _stageUpdate(
                          lab.copyWith(
                            normalizeLoudness: !lab.normalizeLoudness,
                          ),
                          immediate: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: _HardwareToggleSwitch(
                        label: 'TRIM SIL',
                        active: lab.trimSilence,
                        spec: spec,
                        onTap: () => _stageUpdate(
                          lab.copyWith(trimSilence: !lab.trimSilence),
                          immediate: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: _HardwareToggleSwitch(
                        label: 'MONO SUM',
                        active: lab.mono,
                        spec: spec,
                        onTap: () => _stageUpdate(
                          lab.copyWith(mono: !lab.mono),
                          immediate: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),

        // RIGHT: 4 Tactile Rotary Control Knobs
        Expanded(
          flex: 6,
          child: Container(
            constraints: BoxConstraints(minHeight: isCompact ? 138 : 154),
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: isMono ? 1.0 : 0.36),
              borderRadius: BorderRadius.circular(spec.controlRadius),
              border:
                  Border.all(color: spec.borderColor.withValues(alpha: 0.48)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'MASTER & TONE',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                        color: spec.textMuted,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      'DRAG / SCROLL • DBL-CLICK RESET',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 8.5,
                        color: spec.textMuted.withValues(alpha: 0.65),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _StudioRotaryKnob(
                      label: 'BASS BOOST',
                      value: lab.bassBoost,
                      min: 0.0,
                      max: 10.0,
                      defaultValue: 0.0,
                      step: 0.5,
                      size: knobSize,
                      spec: spec,
                      readout: lab.bassBoost >= 0.3
                          ? '+${lab.bassBoost.toStringAsFixed(1)} dB'
                          : 'OFF',
                      onChanged: (v) => _stageUpdate(
                        lab.copyWith(
                          bassBoost: double.parse(v.toStringAsFixed(1)),
                        ),
                      ),
                      onCommit: (v) => _stageUpdate(
                        lab.copyWith(
                          bassBoost: double.parse(v.toStringAsFixed(1)),
                        ),
                        immediate: true,
                      ),
                    ),
                    _StudioRotaryKnob(
                      label: lab.mono ? 'BAL (MONO)' : 'L/R BAL',
                      value: lab.balance,
                      min: -1.0,
                      max: 1.0,
                      defaultValue: 0.0,
                      step: 0.05,
                      bipolar: true,
                      size: knobSize,
                      spec: spec,
                      muted: lab.mono,
                      readout: lab.balance.abs() < 0.05
                          ? 'CTR'
                          : (lab.balance < 0
                              ? 'L ${(lab.balance.abs() * 100).round()}%'
                              : 'R ${(lab.balance * 100).round()}%'),
                      onChanged: (v) {
                        final snapped = v.abs() < 0.04 ? 0.0 : v;
                        _stageUpdate(
                          lab.copyWith(
                            balance: double.parse(snapped.toStringAsFixed(2)),
                          ),
                        );
                      },
                      onCommit: (v) {
                        final snapped = v.abs() < 0.04 ? 0.0 : v;
                        _stageUpdate(
                          lab.copyWith(
                            balance: double.parse(snapped.toStringAsFixed(2)),
                          ),
                          immediate: true,
                        );
                      },
                    ),
                    _StudioRotaryKnob(
                      label: 'SPEED',
                      value: lab.speed,
                      min: 0.5,
                      max: 2.0,
                      defaultValue: 1.0,
                      step: 0.05,
                      size: knobSize,
                      spec: spec,
                      readout: '${lab.speed.toStringAsFixed(2)}x',
                      onChanged: (v) {
                        final snapped = (v - 1.0).abs() < 0.025 ? 1.0 : v;
                        _stageUpdate(
                          lab.copyWith(
                            speed: double.parse(snapped.toStringAsFixed(2)),
                          ),
                        );
                      },
                      onCommit: (v) {
                        final snapped = (v - 1.0).abs() < 0.025 ? 1.0 : v;
                        _stageUpdate(
                          lab.copyWith(
                            speed: double.parse(snapped.toStringAsFixed(2)),
                          ),
                          immediate: true,
                        );
                      },
                    ),
                    _StudioRotaryKnob(
                      label: 'PITCH',
                      value: lab.pitchSemitones,
                      min: -12.0,
                      max: 12.0,
                      defaultValue: 0.0,
                      step: 0.5,
                      bipolar: true,
                      size: knobSize,
                      spec: spec,
                      readout: lab.pitchSemitones.abs() < 0.05
                          ? '0.0 st'
                          : '${lab.pitchSemitones > 0 ? '+' : ''}${lab.pitchSemitones.toStringAsFixed(1)} st',
                      onChanged: (v) {
                        final snapped = v.abs() < 0.25 ? 0.0 : v;
                        _stageUpdate(
                          lab.copyWith(
                            pitchSemitones:
                                double.parse(snapped.toStringAsFixed(1)),
                          ),
                        );
                      },
                      onCommit: (v) {
                        final snapped = v.abs() < 0.25 ? 0.0 : v;
                        _stageUpdate(
                          lab.copyWith(
                            pitchSemitones:
                                double.parse(snapped.toStringAsFixed(1)),
                          ),
                          immediate: true,
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// EQ RESPONSE CURVE + LIVE WASAPI FFT OVERLAY PAINTER
// =============================================================================

class _EqResponseCurvePainter extends CustomPainter {
  const _EqResponseCurvePainter({
    required this.bands,
    required this.bassBoost,
    required this.activeBand,
    required this.spec,
    required this.fft,
  });

  final List<double> bands;
  final double bassBoost;
  final int activeBand;
  final YoinHardwareSpec spec;
  final YoinAudioFft fft;

  @override
  void paint(Canvas canvas, Size size) {
    const padY = 12.0;
    final usableH = size.height - padY * 2;
    double yForDb(double db) => padY + ((12.0 - db.clamp(-12.0, 12.0)) / 24.0) * usableH;

    final zeroY = yForDb(0.0);

    // 1. Subtle CRT scanlines on Phosphor skin
    if (spec.skin == YoinSkin.phosphor) {
      final scanP = Paint()
        ..color = YoinTheme.phosphorGreen.withValues(alpha: 0.05)
        ..strokeWidth = 1.0;
      for (double y = 0; y < size.height; y += 3.5) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), scanP);
      }
    }

    // 2. dB Horizontal Gridlines (+12 / +6 / 0 / -6 / -12)
    for (final db in const [12.0, 6.0, 0.0, -6.0, -12.0]) {
      final y = yForDb(db);
      final isZero = db == 0.0;
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        Paint()
          ..color = isZero
              ? Colors.white.withValues(alpha: 0.24)
              : Colors.white.withValues(alpha: 0.07)
          ..strokeWidth = isZero ? 1.1 : 0.7,
      );
      if (db == 12.0 || db == 0.0 || db == -12.0) {
        final lbl = db > 0 ? '+12' : (db < 0 ? '-12' : ' 0dB');
        final tp = TextPainter(
          text: TextSpan(
            text: lbl,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 8.0,
              color: Colors.white.withValues(alpha: 0.34),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(6, y - (db == 12.0 ? 0 : (db == -12.0 ? 9 : 4.5))));
      }
    }

    // 3. Live WASAPI 64-band FFT silhouette in background
    if (fft.isLive) {
      final barStep = size.width / YoinAudioFft.bandCount;
      for (var i = 0; i < YoinAudioFft.bandCount; i++) {
        final x = i * barStep + 1.0;
        final w = (barStep - 2.0).clamp(1.5, 16.0);
        final v = fft.bands[i];
        final h = v * (size.height - 6.0);
        final col = Color.lerp(
          spec.accent,
          spec.secondary,
          i / (YoinAudioFft.bandCount - 1),
        )!;
        canvas.drawRect(
          Rect.fromLTWH(x, size.height - h, w, h),
          Paint()..color = col.withValues(alpha: 0.14 + v * 0.16),
        );
      }
    }

    // 4. Vertical band guide lines + spline control points
    final slot = size.width / 10.0;
    final eqPoints = <Offset>[];
    final totalPoints = <Offset>[];

    for (var i = 0; i < 10; i++) {
      final x = (i + 0.5) * slot;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = (i == activeBand ? spec.accent : Colors.white)
              .withValues(alpha: i == activeBand ? 0.32 : 0.05)
          ..strokeWidth = i == activeBand ? 1.1 : 0.6,
      );

      final db = bands[i];
      eqPoints.add(Offset(x, yForDb(db)));

      double shelf = 0.0;
      if (bassBoost >= 0.3) {
        if (i == 0) shelf = bassBoost * 0.55;
        if (i == 1) shelf = bassBoost * 0.95;
        if (i == 2) shelf = bassBoost * 0.55;
        if (i == 3) shelf = bassBoost * 0.15;
      }
      totalPoints.add(Offset(x, yForDb(db + shelf)));
    }

    // 5. Bass Boost + EQ Combined Shelf Hint (subtle secondary line)
    if (bassBoost >= 0.3) {
      final shelfPath = _buildSmoothPath(totalPoints);
      canvas.drawPath(
        shelfPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = spec.secondary.withValues(alpha: 0.62),
      );
    }

    // 6. Main Smooth EQ Spline + Filled Area to 0dB axis
    final curvePath = _buildSmoothPath(eqPoints);
    final fillPath = Path.from(curvePath)
      ..lineTo(eqPoints.last.dx, zeroY)
      ..lineTo(eqPoints.first.dx, zeroY)
      ..close();

    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            spec.accent.withValues(alpha: 0.30),
            spec.accent.withValues(alpha: 0.04),
            spec.secondary.withValues(alpha: 0.22),
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(Offset.zero & size),
    );

    // Glow halo
    if (spec.skin != YoinSkin.monolith) {
      canvas.drawPath(
        curvePath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5.5
          ..strokeCap = StrokeCap.round
          ..color = spec.accent.withValues(alpha: 0.26)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }

    // Crisp spline line
    canvas.drawPath(
      curvePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          colors: [spec.accent, spec.secondary],
        ).createShader(Offset.zero & size),
    );

    // 7. Band control nodes
    for (var i = 0; i < eqPoints.length; i++) {
      final pt = eqPoints[i];
      final isHot = i == activeBand;
      final col = Color.lerp(spec.accent, spec.secondary, i / 9.0)!;
      if (isHot) {
        canvas.drawCircle(
          pt,
          8.5,
          Paint()..color = col.withValues(alpha: 0.32),
        );
      }
      canvas.drawCircle(
        pt,
        isHot ? 4.8 : 3.4,
        Paint()..color = isHot ? Colors.white : col,
      );
      canvas.drawCircle(
        pt,
        isHot ? 4.8 : 3.4,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = Colors.black.withValues(alpha: 0.72),
      );
    }
  }

  Path _buildSmoothPath(List<Offset> pts) {
    final path = Path();
    if (pts.isEmpty) return path;
    path.moveTo(0, pts.first.dy);
    path.lineTo(pts.first.dx, pts.first.dy);

    for (var i = 0; i < pts.length - 1; i++) {
      final p0 = i == 0 ? pts[i] : pts[i - 1];
      final p1 = pts[i];
      final p2 = pts[i + 1];
      final p3 = (i + 2 < pts.length) ? pts[i + 2] : p2;

      final cp1 = Offset(
        p1.dx + (p2.dx - p0.dx) / 6.0,
        p1.dy + (p2.dy - p0.dy) / 6.0,
      );
      final cp2 = Offset(
        p2.dx - (p3.dx - p1.dx) / 6.0,
        p2.dy - (p3.dy - p1.dy) / 6.0,
      );
      path.cubicTo(cp1.dx, cp1.dy, cp2.dx, cp2.dy, p2.dx, p2.dy);
    }
    path.lineTo(pts.last.dx + (pts[1].dx - pts[0].dx) * 0.5, pts.last.dy);
    return path;
  }

  @override
  bool shouldRepaint(covariant _EqResponseCurvePainter old) => true;
}

// =============================================================================
// GLOWING VERTICAL LED EQ FADER
// =============================================================================

class _VerticalEqFader extends StatefulWidget {
  const _VerticalEqFader({
    required this.freqLabel,
    required this.gainDb,
    required this.trackHeight,
    required this.spec,
    required this.isActive,
    required this.onDragStart,
    required this.onChanged,
    required this.onCommit,
    required this.onReset,
  });

  final String freqLabel;
  final double gainDb;
  final double trackHeight;
  final YoinHardwareSpec spec;
  final bool isActive;
  final VoidCallback onDragStart;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onCommit;
  final VoidCallback onReset;

  @override
  State<_VerticalEqFader> createState() => _VerticalEqFaderState();
}

class _VerticalEqFaderState extends State<_VerticalEqFader> {
  bool _hover = false;

  double _dbFromLocalY(double dy) {
    const pad = 12.0;
    final usable = (widget.trackHeight - pad * 2).clamp(1.0, 999.0);
    final norm = ((dy - pad) / usable).clamp(0.0, 1.0);
    return (12.0 - norm * 24.0).clamp(-12.0, 12.0);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.spec;
    final isMono = s.skin == YoinSkin.monolith;
    final db = widget.gainDb;
    final fmtDb = db.abs() < 0.05
        ? '0.0'
        : '${db > 0 ? '+' : ''}${db.toStringAsFixed(1)}';
    final hot = widget.isActive || _hover;

    return Listener(
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) {
          GestureBinding.instance.pointerSignalResolver.register(event, (_) {
            final delta = event.scrollDelta.dy < 0 ? 0.5 : -0.5;
            widget.onCommit((db + delta).clamp(-12.0, 12.0));
          });
        }
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeUpDown,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Top OLED dB readout
            AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: hot
                    ? s.accent.withValues(alpha: isMono ? 1.0 : 0.18)
                    : Colors.black.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(isMono ? 0 : 4),
                border: Border.all(
                  color: hot
                      ? s.accent.withValues(alpha: 0.72)
                      : Colors.white.withValues(alpha: 0.10),
                  width: 0.8,
                ),
              ),
              child: Text(
                fmtDb,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: hot
                      ? (isMono ? Colors.black : Colors.white)
                      : (db.abs() >= 0.3 ? s.accent : s.textMuted),
                ),
              ),
            ),
            const SizedBox(height: 6),

            // Draggable LED Ladder + Brushed Fader Cap
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onDoubleTap: widget.onReset,
              onTapDown: (d) {
                widget.onDragStart();
                widget.onCommit(_dbFromLocalY(d.localPosition.dy));
              },
              onVerticalDragStart: (d) {
                widget.onDragStart();
                widget.onChanged(_dbFromLocalY(d.localPosition.dy));
              },
              onVerticalDragUpdate: (d) =>
                  widget.onChanged(_dbFromLocalY(d.localPosition.dy)),
              onVerticalDragEnd: (_) => widget.onCommit(db),
              child: SizedBox(
                width: double.infinity,
                height: widget.trackHeight,
                child: CustomPaint(
                  painter: _FaderChannelPainter(
                    gainDb: db,
                    spec: s,
                    hot: hot,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),

            // Frequency Label
            Text(
              widget.freqLabel,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 10.0,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
                color: hot ? s.accent : s.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FaderChannelPainter extends CustomPainter {
  const _FaderChannelPainter({
    required this.gainDb,
    required this.spec,
    required this.hot,
  });

  final double gainDb;
  final YoinHardwareSpec spec;
  final bool hot;

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 12.0;
    final cx = size.width * 0.5;
    final topY = pad;
    final botY = size.height - pad;
    final usable = botY - topY;
    final zeroY = topY + usable * 0.5;
    final knobY = topY + ((12.0 - gainDb.clamp(-12.0, 12.0)) / 24.0) * usable;
    final isMono = spec.skin == YoinSkin.monolith;

    // 1. LED Scale Ladder (13 segments on left & right)
    const segCount = 13;
    for (var i = 0; i < segCount; i++) {
      final frac = i / (segCount - 1);
      final y = topY + frac * usable;
      final segDb = 12.0 - frac * 24.0;
      final isCenter = i == 6;

      final bool lit;
      if (gainDb >= 0.3) {
        lit = segDb <= gainDb + 0.25 && segDb >= -0.01;
      } else if (gainDb <= -0.3) {
        lit = segDb >= gainDb - 0.25 && segDb <= 0.01;
      } else {
        lit = isCenter;
      }

      Color ledCol;
      if (!lit) {
        ledCol = Colors.white.withValues(alpha: isCenter ? 0.28 : 0.09);
      } else if (spec.skin == YoinSkin.hifi) {
        ledCol = segDb.abs() >= 9.0
            ? YoinTheme.hifiOrange
            : (segDb.abs() >= 5.0
                ? const Color(0xFFFFB020)
                : const Color(0xFF22C55E));
      } else if (isMono) {
        ledCol = segDb.abs() >= 9.0 ? YoinTheme.monoRed : Colors.white;
      } else {
        ledCol = gainDb >= 0 ? spec.accent : spec.secondary;
      }

      final tickW = isCenter ? 7.5 : 4.5;
      final p = Paint()
        ..color = ledCol
        ..strokeWidth = isCenter ? 2.0 : 1.5
        ..strokeCap = StrokeCap.square;
      canvas.drawLine(Offset(cx - 13 - tickW, y), Offset(cx - 13, y), p);
      canvas.drawLine(Offset(cx + 13, y), Offset(cx + 13 + tickW, y), p);
    }

    // 2. Recessed Center Rail Slot
    final railRect = RRect.fromRectAndRadius(
      Rect.fromLTRB(cx - 2.6, topY - 2, cx + 2.6, botY + 2),
      Radius.circular(isMono ? 0 : 3),
    );
    canvas.drawRRect(railRect, Paint()..color = const Color(0xFF07080C));
    canvas.drawRRect(
      railRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = Colors.white.withValues(alpha: 0.14),
    );

    // Active neon fill strip from 0 dB to knob
    if (gainDb.abs() >= 0.3) {
      final fillTop = math.min(zeroY, knobY);
      final fillBot = math.max(zeroY, knobY);
      final fillCol = gainDb >= 0 ? spec.accent : spec.secondary;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(cx - 1.6, fillTop, cx + 1.6, fillBot),
          Radius.circular(isMono ? 0 : 2),
        ),
        Paint()..color = fillCol,
      );
    }

    // 3. Physical Brushed Fader Cap
    final capRect = Rect.fromCenter(center: Offset(cx, knobY), width: 22, height: 15);
    final capRRect = RRect.fromRectAndRadius(
      capRect,
      Radius.circular(isMono ? 0 : 3),
    );

    if (hot && !isMono) {
      canvas.drawRRect(
        capRRect.inflate(2),
        Paint()
          ..color = spec.accent.withValues(alpha: 0.28)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
      );
    }

    canvas.drawRRect(
      capRRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isMono
              ? [const Color(0xFF222222), const Color(0xFF050505)]
              : [const Color(0xFF3E4452), const Color(0xFF161922)],
        ).createShader(capRect),
    );
    canvas.drawRRect(
      capRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = hot ? 1.2 : 0.9
        ..color = hot ? spec.accent : Colors.white.withValues(alpha: 0.34),
    );

    // Center illuminated indicator stripe
    canvas.drawLine(
      Offset(capRect.left + 3, knobY),
      Offset(capRect.right - 3, knobY),
      Paint()
        ..color = gainDb.abs() >= 0.3 || hot
            ? (gainDb < -0.3 ? spec.secondary : spec.accent)
            : Colors.white.withValues(alpha: 0.78)
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.square,
    );
  }

  @override
  bool shouldRepaint(covariant _FaderChannelPainter old) =>
      old.gainDb != gainDb || old.hot != hot || old.spec.skin != spec.skin;
}

// =============================================================================
// STUDIO ROTARY KNOB (SUPPORTING UNIPOLAR & BIPOLAR CENTER-DETENT ARCS)
// =============================================================================

class _StudioRotaryKnob extends StatefulWidget {
  const _StudioRotaryKnob({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.defaultValue,
    required this.step,
    required this.readout,
    required this.spec,
    required this.onChanged,
    required this.onCommit,
    this.bipolar = false,
    this.muted = false,
    this.size = 50,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final double defaultValue;
  final double step;
  final String readout;
  final YoinHardwareSpec spec;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onCommit;
  final bool bipolar;
  final bool muted;
  final double size;

  @override
  State<_StudioRotaryKnob> createState() => _StudioRotaryKnobState();
}

class _StudioRotaryKnobState extends State<_StudioRotaryKnob> {
  bool _hover = false;
  double? _dragVal;

  double get _eff => (_dragVal ?? widget.value).clamp(widget.min, widget.max);

  @override
  Widget build(BuildContext context) {
    final s = widget.spec;
    final val = _eff;
    final norm = ((val - widget.min) / (widget.max - widget.min)).clamp(0.0, 1.0);
    final isChanged = (val - widget.defaultValue).abs() > 0.03;

    return Listener(
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) {
          GestureBinding.instance.pointerSignalResolver.register(event, (_) {
            final dir = event.scrollDelta.dy < 0 ? 1.0 : -1.0;
            final next = (val + dir * widget.step).clamp(widget.min, widget.max);
            widget.onCommit(next);
          });
        }
      },
      child: Opacity(
        opacity: widget.muted ? 0.45 : 1.0,
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeUpDown,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onDoubleTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _dragVal = null);
                  widget.onCommit(widget.defaultValue);
                },
                onVerticalDragStart: (_) => setState(() => _dragVal = widget.value),
                onVerticalDragUpdate: (d) {
                  final span = widget.max - widget.min;
                  final next = (_eff - (d.delta.dy / 110.0) * span)
                      .clamp(widget.min, widget.max);
                  setState(() => _dragVal = next);
                  widget.onChanged(next);
                },
                onVerticalDragEnd: (_) {
                  final finalVal = _eff;
                  setState(() => _dragVal = null);
                  widget.onCommit(finalVal);
                },
                child: SizedBox(
                  width: widget.size,
                  height: widget.size,
                  child: CustomPaint(
                    painter: _StudioKnobPainter(
                      norm: norm,
                      bipolar: widget.bipolar,
                      active: isChanged,
                      hot: _hover || _dragVal != null,
                      spec: s,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 5),
              Text(
                widget.label,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 9.0,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.7,
                  color: s.textMuted,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                widget.readout,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: isChanged ? s.accent : s.textPrimary.withValues(alpha: 0.74),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StudioKnobPainter extends CustomPainter {
  const _StudioKnobPainter({
    required this.norm,
    required this.bipolar,
    required this.active,
    required this.hot,
    required this.spec,
  });

  final double norm;
  final bool bipolar;
  final bool active;
  final bool hot;
  final YoinHardwareSpec spec;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final arcR = (size.width / 2) - 3.0;
    final bodyR = arcR - 6.0;
    const startA = math.pi * 0.75;
    const sweepTotal = math.pi * 1.5;
    final isMono = spec.skin == YoinSkin.monolith;

    // Surrounding LED scale ticks
    const ticks = 11;
    for (var i = 0; i < ticks; i++) {
      final f = i / (ticks - 1);
      final a = startA + f * sweepTotal;
      final bool lit;
      if (bipolar) {
        lit = (norm >= 0.5 && f >= 0.5 && f <= norm + 0.02) ||
            (norm < 0.5 && f <= 0.5 && f >= norm - 0.02);
      } else {
        lit = f <= norm + 0.02 && norm > 0.01;
      }
      final p1 = Offset(c.dx + math.cos(a) * (arcR - 1.5), c.dy + math.sin(a) * (arcR - 1.5));
      final p2 = Offset(c.dx + math.cos(a) * (arcR + 1.8), c.dy + math.sin(a) * (arcR + 1.8));
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = lit
              ? (bipolar && norm < 0.5 ? spec.secondary : spec.accent)
              : Colors.white.withValues(alpha: 0.16)
          ..strokeWidth = (bipolar && i == 5) ? 2.0 : 1.3
          ..strokeCap = StrokeCap.round,
      );
    }

    // Active continuous arc
    if (bipolar) {
      final midA = startA + sweepTotal * 0.5;
      final diff = (norm - 0.5) * sweepTotal;
      if (diff.abs() > 0.02) {
        canvas.drawArc(
          Rect.fromCircle(center: c, radius: arcR - 3.0),
          midA,
          diff,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = hot ? 2.8 : 2.2
            ..strokeCap = StrokeCap.round
            ..color = diff < 0 ? spec.secondary : spec.accent,
        );
      }
    } else if (norm > 0.01) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: arcR - 3.0),
        startA,
        sweepTotal * norm,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = hot ? 2.8 : 2.2
          ..strokeCap = StrokeCap.round
          ..color = spec.accent,
      );
    }

    // Knurled metallic dial face
    canvas.drawCircle(
      c,
      bodyR,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isMono
              ? [const Color(0xFF1F1F1F), const Color(0xFF000000)]
              : [const Color(0xFF393F4D), const Color(0xFF12141C)],
        ).createShader(Rect.fromCircle(center: c, radius: bodyR)),
    );
    canvas.drawCircle(
      c,
      bodyR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = hot ? 1.2 : 0.9
        ..color = hot || active
            ? spec.accent.withValues(alpha: hot ? 0.90 : 0.45)
            : Colors.white.withValues(alpha: 0.22),
    );

    // Dial needle indicator
    final angle = startA + sweepTotal * norm;
    canvas.drawLine(
      Offset(c.dx + math.cos(angle) * (bodyR * 0.28),
          c.dy + math.sin(angle) * (bodyR * 0.28)),
      Offset(c.dx + math.cos(angle) * (bodyR - 2.0),
          c.dy + math.sin(angle) * (bodyR - 2.0)),
      Paint()
        ..color = active || hot
            ? (bipolar && norm < 0.5 ? spec.secondary : spec.accent)
            : Colors.white.withValues(alpha: 0.85)
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _StudioKnobPainter old) =>
      old.norm != norm || old.hot != hot || old.active != active || old.spec.skin != spec.skin;
}

// =============================================================================
// MECHANICAL RACK BUTTONS, PRESETS & LED SWITCHES
// =============================================================================

class _PresetLedButton extends StatefulWidget {
  const _PresetLedButton({
    required this.label,
    required this.selected,
    required this.spec,
    required this.onTap,
    this.compact = false,
  });

  final String label;
  final bool selected;
  final YoinHardwareSpec spec;
  final VoidCallback onTap;
  final bool compact;

  @override
  State<_PresetLedButton> createState() => _PresetLedButtonState();
}

class _PresetLedButtonState extends State<_PresetLedButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.spec;
    final isMono = s.skin == YoinSkin.monolith;
    final sel = widget.selected;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: EdgeInsets.symmetric(
            horizontal: widget.compact ? 10 : 12,
            vertical: widget.compact ? 6 : 7,
          ),
          decoration: BoxDecoration(
            color: sel
                ? (isMono ? Colors.white : s.accent.withValues(alpha: 0.20))
                : (_hover
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.white.withValues(alpha: 0.03)),
            borderRadius: BorderRadius.circular(s.controlRadius),
            border: Border.all(
              color: sel
                  ? s.accent
                  : (_hover
                      ? s.borderColor
                      : Colors.white.withValues(alpha: 0.12)),
              width: sel ? 1.2 : 0.9,
            ),
            boxShadow: sel && !isMono
                ? [BoxShadow(color: s.accent.withValues(alpha: 0.24), blurRadius: 10)]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  shape: isMono ? BoxShape.rectangle : BoxShape.circle,
                  color: sel
                      ? (isMono ? Colors.black : s.accent)
                      : Colors.white.withValues(alpha: 0.24),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                widget.label,
                style: TextStyle(
                  fontFamily: s.fontFamily,
                  fontSize: widget.compact ? 10.5 : 11.0,
                  fontWeight: FontWeight.w800,
                  letterSpacing: s.uppercaseHeaders ? 0.6 : 0.1,
                  color: sel
                      ? (isMono ? Colors.black : Colors.white)
                      : s.textPrimary.withValues(alpha: 0.72),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HardwareToggleSwitch extends StatefulWidget {
  const _HardwareToggleSwitch({
    required this.label,
    required this.active,
    required this.spec,
    required this.onTap,
  });

  final String label;
  final bool active;
  final YoinHardwareSpec spec;
  final VoidCallback onTap;

  @override
  State<_HardwareToggleSwitch> createState() => _HardwareToggleSwitchState();
}

class _HardwareToggleSwitchState extends State<_HardwareToggleSwitch> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.spec;
    final isMono = s.skin == YoinSkin.monolith;
    final on = widget.active;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            color: on
                ? (isMono ? Colors.white : s.accent.withValues(alpha: 0.16))
                : (_hover
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.white.withValues(alpha: 0.03)),
            borderRadius: BorderRadius.circular(s.controlRadius),
            border: Border.all(
              color: on
                  ? s.accent.withValues(alpha: 0.85)
                  : Colors.white.withValues(alpha: 0.12),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: isMono ? BoxShape.rectangle : BoxShape.circle,
                  color: on
                      ? (isMono ? YoinTheme.monoRed : s.accent)
                      : Colors.white.withValues(alpha: 0.22),
                  boxShadow: on && !isMono
                      ? [BoxShadow(color: s.accent, blurRadius: 7)]
                      : null,
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 9.2,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                    color: on
                        ? (isMono ? Colors.black : Colors.white)
                        : s.textMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RackActionPill extends StatefulWidget {
  const _RackActionPill({
    required this.label,
    required this.icon,
    required this.spec,
    required this.onTap,
    this.active = false,
    this.danger = false,
    this.enabled = true,
  });

  final String label;
  final IconData icon;
  final YoinHardwareSpec spec;
  final VoidCallback onTap;
  final bool active;
  final bool danger;
  final bool enabled;

  @override
  State<_RackActionPill> createState() => _RackActionPillState();
}

class _RackActionPillState extends State<_RackActionPill> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.spec;
    final isMono = s.skin == YoinSkin.monolith;
    final tint = widget.danger
        ? (isMono ? YoinTheme.monoRed : Colors.redAccent)
        : (widget.active ? const Color(0xFFFFB020) : s.accent);

    return Opacity(
      opacity: widget.enabled ? 1.0 : 0.38,
      child: MouseRegion(
        cursor: widget.enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.enabled ? widget.onTap : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6.5),
            decoration: BoxDecoration(
              color: widget.active
                  ? tint.withValues(alpha: 0.20)
                  : (_hover && widget.enabled
                      ? tint.withValues(alpha: 0.14)
                      : Colors.white.withValues(alpha: 0.04)),
              borderRadius: BorderRadius.circular(s.controlRadius),
              border: Border.all(
                color: (widget.active || (_hover && widget.enabled))
                    ? tint.withValues(alpha: 0.72)
                    : Colors.white.withValues(alpha: 0.14),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(widget.icon, size: 13.5, color: tint),
                const SizedBox(width: 5),
                Text(
                  widget.label,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                    color: widget.active ? Colors.white : tint,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}