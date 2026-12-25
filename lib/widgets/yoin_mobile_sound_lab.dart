import 'dart:async';
import 'dart:math' as math;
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

/// Portrait-optimized Hardware Rack Sound Lab for Android & narrow screens.
class YoinMobileSoundLab extends ConsumerStatefulWidget {
  const YoinMobileSoundLab({super.key});

  @override
  ConsumerState<YoinMobileSoundLab> createState() => _YoinMobileSoundLabState();
}

class _YoinMobileSoundLabState extends ConsumerState<YoinMobileSoundLab> {
  SoundLabConfig? _draft;
  Timer? _commitTimer;
  int _activeBand = -1;

  @override
  void initState() {
    super.initState();
    YoinAudioFft.instance.attach(
      isPlaying: ref.read(yoinPlayerProvider).isPlaying,
    );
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

  SoundLabConfig _eff(SoundLabConfig live) => _draft ?? live;

  double _bandAt(SoundLabConfig cfg, int idx) =>
      idx < cfg.bands.length ? cfg.bands[idx] : 0.0;

  void _stage(SoundLabConfig next, {bool immediate = false}) {
    setState(() {
      _draft = next;
    });
    if (immediate) {
      _commitTimer?.cancel();
      _commitTimer = null;
      unawaited(_commit(next));
      return;
    }
    _commitTimer ??= Timer(const Duration(milliseconds: 70), () {
      _commitTimer = null;
      final p = _draft;
      if (p != null && mounted) unawaited(_commit(p));
    });
  }

  Future<void> _commit(SoundLabConfig cfg) async {
    await ref.read(yoinPlayerProvider.notifier).updateSoundLab(cfg);
    if (mounted && _draft == cfg && _commitTimer == null) {
      setState(() => _draft = null);
    }
  }

  void _setBand(SoundLabConfig base, int idx, double rawDb,
      {bool immediate = false}) {
    final list = List<double>.generate(
      SoundLabConfig.frequencies.length,
      (i) => _bandAt(base, i),
    );
    var v = rawDb.clamp(-12.0, 12.0);
    if (v.abs() < 0.35 && !immediate) v = 0.0;
    list[idx] = double.parse(v.toStringAsFixed(1));
    _stage(base.copyWith(bands: list), immediate: immediate);
  }

  void _toggleBypass(SoundLabConfig current) {
    HapticFeedback.selectionClick();
    _stage(current.copyWith(bypassDsp: !current.bypassDsp), immediate: true);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(yoinPlayerProvider);
    final visual = ref.watch(yoinVisualSettingsProvider);
    final accent = YoinTheme.skinAccent(visual, state.shaderColors);
    final spec = YoinHardwareSpec.of(visual, accent, state.shaderColors);
    final isMono = spec.skin == YoinSkin.monolith;
    final lab = _eff(state.soundLab);
    final activePreset = lab.activePresetId;
    final isBypassed = lab.bypassDsp;

    return DraggableScrollableSheet(
      initialChildSize: 0.86,
      maxChildSize: 0.95,
      minChildSize: 0.55,
      expand: false,
      builder: (ctx, scrollCtrl) => Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              spec.surfaceTop.withValues(alpha: 0.98),
              spec.surfaceBottom.withValues(alpha: 0.99),
            ],
          ),
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(isMono ? 0 : 24),
          ),
          border: Border(
            top: BorderSide(color: spec.borderColor, width: 1.3),
          ),
        ),
        child: ListView(
          controller: scrollCtrl,
          padding: EdgeInsets.fromLTRB(
            16,
            12,
            16,
            MediaQuery.paddingOf(ctx).bottom + 24,
          ),
          children: [
            // Drag Handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: spec.borderColor.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(isMono ? 0 : 99),
                ),
              ),
            ),

            // Header
            Row(
              children: [
                Icon(Icons.graphic_eq_rounded, color: spec.accent, size: 20),
                const SizedBox(width: 8),
                Text(
                  spec.uppercaseHeaders ? 'SOUND LAB RACK' : 'Sound Lab Rack',
                  style: TextStyle(
                    fontFamily: spec.titleFontFamily ?? spec.fontFamily,
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: spec.textPrimary,
                  ),
                ),
                const Spacer(),
                ListenableBuilder(
                  listenable: YoinAudioFft.instance,
                  builder: (_, _) => YoinOledBadge(
                    label: YoinAudioFft.instance.isLive ? 'FFT • LIVE' : 'DSP',
                    accent: spec.accent,
                    active: YoinAudioFft.instance.isLive,
                    radius: isMono ? 0 : 4,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Bypass + Reset Strip
            Row(
              children: [
                Expanded(
                  child: _MobPillBtn(
                    label: isBypassed ? 'A/B: RESTORE' : 'A/B: BYPASS',
                    active: isBypassed,
                    spec: spec,
                    onTap: () => _toggleBypass(lab),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _MobPillBtn(
                    label: 'RESET ALL',
                    danger: true,
                    spec: spec,
                    onTap: () {
                      HapticFeedback.lightImpact();
                      _stage(const SoundLabConfig(), immediate: true);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Presets Horizontal Strip
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: SoundLabConfig.eqPresets.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final p = SoundLabConfig.eqPresets[i];
                  return _MobPillBtn(
                    label: spec.uppercaseHeaders ? p.label.toUpperCase() : p.label,
                    active: activePreset == p.id,
                    spec: spec,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      _stage(lab.applyPreset(p), immediate: true);
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 12),

            // Live FFT + Interactive EQ Response Curve
            Container(
              height: 112,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(spec.controlRadius),
                border: Border.all(color: spec.borderColor.withValues(alpha: 0.6)),
              ),
              clipBehavior: Clip.antiAlias,
              child: LayoutBuilder(
                builder: (_, box) {
                  void handle(Offset lp) {
                    final slot = box.maxWidth / 10.0;
                    final idx = (lp.dx / slot).floor().clamp(0, 9);
                    final norm = ((lp.dy - 10) / (box.maxHeight - 20)).clamp(0.0, 1.0);
                    final db = 12.0 - norm * 24.0;
                    setState(() => _activeBand = idx);
                    _setBand(lab, idx, db);
                  }

                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) => handle(d.localPosition),
                    onPanUpdate: (d) => handle(d.localPosition),
                    onPanEnd: (_) {
                      setState(() => _activeBand = -1);
                      _commit(lab);
                    },
                    child: RepaintBoundary(
                      child: AnimatedBuilder(
                        animation: YoinAudioFft.instance,
                        builder: (_, _) => CustomPaint(
                          size: Size(box.maxWidth, box.maxHeight),
                          painter: _MobEqCurvePainter(
                            bands: List.generate(10, (i) => _bandAt(lab, i)),
                            bassBoost: lab.bassBoost,
                            activeBand: _activeBand,
                            spec: spec,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),

            // 10-Band Horizontal Scrollable Fader Bank
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.38),
                borderRadius: BorderRadius.circular(spec.controlRadius),
                border: Border.all(color: spec.borderColor.withValues(alpha: 0.45)),
              ),
              child: Row(
                children: List.generate(10, (i) {
                  final db = _bandAt(lab, i);
                  return Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          db.abs() < 0.1
                              ? '0'
                              : '${db > 0 ? '+' : ''}${db.round()}',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 8.5,
                            fontWeight: FontWeight.w800,
                            color: db.abs() >= 0.3 ? spec.accent : spec.textMuted,
                          ),
                        ),
                        const SizedBox(height: 4),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onDoubleTap: () => _setBand(lab, i, 0.0, immediate: true),
                          onVerticalDragUpdate: (d) {
                            final next = (db - d.delta.dy * 0.16).clamp(-12.0, 12.0);
                            setState(() => _activeBand = i);
                            _setBand(lab, i, next);
                          },
                          onVerticalDragEnd: (_) {
                            setState(() => _activeBand = -1);
                            _setBand(lab, i, db, immediate: true);
                          },
                          child: SizedBox(
                            height: 118,
                            width: double.infinity,
                            child: CustomPaint(
                              painter: _MobFaderPainter(
                                gainDb: db,
                                spec: spec,
                                active: _activeBand == i,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          SoundLabConfig.bandLabels[i],
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 8.2,
                            fontWeight: FontWeight.w700,
                            color: _activeBand == i ? spec.accent : spec.textMuted,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ),
            ),
            const SizedBox(height: 12),

            // Bass, Balance, Speed, Pitch Sliders
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.38),
                borderRadius: BorderRadius.circular(spec.controlRadius),
                border: Border.all(color: spec.borderColor.withValues(alpha: 0.45)),
              ),
              child: Column(
                children: [
                  _MobDialSlider(
                    label: 'BASS BOOST',
                    readout: lab.bassBoost >= 0.3
                        ? '+${lab.bassBoost.toStringAsFixed(1)} dB'
                        : 'OFF',
                    value: lab.bassBoost,
                    min: 0.0,
                    max: 10.0,
                    spec: spec,
                    onChanged: (v) => _stage(
                      lab.copyWith(bassBoost: double.parse(v.toStringAsFixed(1))),
                    ),
                    onChangeEnd: (v) => _stage(
                      lab.copyWith(bassBoost: double.parse(v.toStringAsFixed(1))),
                      immediate: true,
                    ),
                  ),
                  _MobDialSlider(
                    label: lab.mono ? 'BALANCE (MONO)' : 'L/R BALANCE',
                    readout: lab.balance.abs() < 0.05
                        ? 'CENTER'
                        : (lab.balance < 0
                            ? 'L ${(lab.balance.abs() * 100).round()}%'
                            : 'R ${(lab.balance * 100).round()}%'),
                    value: lab.balance,
                    min: -1.0,
                    max: 1.0,
                    spec: spec,
                    onChanged: (v) => _stage(
                      lab.copyWith(balance: double.parse(v.toStringAsFixed(2))),
                    ),
                    onChangeEnd: (v) => _stage(
                      lab.copyWith(balance: double.parse(v.toStringAsFixed(2))),
                      immediate: true,
                    ),
                  ),
                  _MobDialSlider(
                    label: 'SPEED',
                    readout: '${lab.speed.toStringAsFixed(2)}x',
                    value: lab.speed,
                    min: 0.5,
                    max: 2.0,
                    spec: spec,
                    onChanged: (v) => _stage(
                      lab.copyWith(speed: double.parse(v.toStringAsFixed(2))),
                    ),
                    onChangeEnd: (v) => _stage(
                      lab.copyWith(speed: double.parse(v.toStringAsFixed(2))),
                      immediate: true,
                    ),
                  ),
                  _MobDialSlider(
                    label: 'PITCH',
                    readout: '${lab.pitchSemitones > 0 ? '+' : ''}${lab.pitchSemitones.toStringAsFixed(1)} st',
                    value: lab.pitchSemitones,
                    min: -12.0,
                    max: 12.0,
                    spec: spec,
                    onChanged: (v) => _stage(
                      lab.copyWith(pitchSemitones: double.parse(v.toStringAsFixed(1))),
                    ),
                    onChangeEnd: (v) => _stage(
                      lab.copyWith(pitchSemitones: double.parse(v.toStringAsFixed(1))),
                      immediate: true,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // FX Mode Matrix
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final e in SoundLabConfig.fxLabels.entries)
                  _MobPillBtn(
                    label: spec.uppercaseHeaders ? e.value.toUpperCase() : e.value,
                    active: lab.fxMode == e.key,
                    spec: spec,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      _stage(lab.copyWith(fxMode: e.key), immediate: true);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),

            // Hardware Switches
            Row(
              children: [
                Expanded(
                  child: _MobPillBtn(
                    label: 'LOUD NORM',
                    active: lab.normalizeLoudness,
                    spec: spec,
                    onTap: () => _stage(
                      lab.copyWith(normalizeLoudness: !lab.normalizeLoudness),
                      immediate: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _MobPillBtn(
                    label: 'TRIM SIL',
                    active: lab.trimSilence,
                    spec: spec,
                    onTap: () => _stage(
                      lab.copyWith(trimSilence: !lab.trimSilence),
                      immediate: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _MobPillBtn(
                    label: 'MONO',
                    active: lab.mono,
                    spec: spec,
                    onTap: () => _stage(
                      lab.copyWith(mono: !lab.mono),
                      immediate: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Sprint 1 Output Hygiene, ReplayGain & AutoEQ Bay
            YoinAudioHygienePanel(
              spec: spec,
              lab: lab,
              telemetry: state.audioTelemetry,
              devices: state.availableAudioDevices,
              compact: true,
              onStageConfig: (next, {bool immediate = false}) =>
                  _stage(next, immediate: immediate),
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
    );
  }
}

class _MobPillBtn extends StatelessWidget {
  const _MobPillBtn({
    required this.label,
    required this.spec,
    required this.onTap,
    this.active = false,
    this.danger = false,
  });

  final String label;
  final YoinHardwareSpec spec;
  final VoidCallback onTap;
  final bool active;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final isMono = spec.skin == YoinSkin.monolith;
    final tint = danger ? Colors.redAccent : spec.accent;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active
              ? (isMono ? Colors.white : tint.withValues(alpha: 0.22))
              : Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(spec.controlRadius),
          border: Border.all(
            color: active ? tint : Colors.white.withValues(alpha: 0.14),
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 10,
            fontWeight: FontWeight.w800,
            color: active
                ? (isMono ? Colors.black : Colors.white)
                : (danger ? Colors.redAccent : spec.textMuted),
          ),
        ),
      ),
    );
  }
}

class _MobDialSlider extends StatelessWidget {
  const _MobDialSlider({
    required this.label,
    required this.readout,
    required this.value,
    required this.min,
    required this.max,
    required this.spec,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final String label;
  final String readout;
  final double value;
  final double min;
  final double max;
  final YoinHardwareSpec spec;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                color: spec.textMuted,
              ),
            ),
            Text(
              readout,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                color: spec.accent,
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3,
            activeTrackColor: spec.accent,
            inactiveTrackColor: Colors.white.withValues(alpha: 0.12),
            thumbColor: spec.accent,
            overlayColor: spec.accent.withValues(alpha: 0.18),
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
          ),
        ),
      ],
    );
  }
}

class _MobEqCurvePainter extends CustomPainter {
  const _MobEqCurvePainter({
    required this.bands,
    required this.bassBoost,
    required this.activeBand,
    required this.spec,
  });

  final List<double> bands;
  final double bassBoost;
  final int activeBand;
  final YoinHardwareSpec spec;

  @override
  void paint(Canvas canvas, Size size) {
    final fft = YoinAudioFft.instance;
    const padY = 10.0;
    final usableH = size.height - padY * 2;
    double yFor(double db) => padY + ((12.0 - db.clamp(-12.0, 12.0)) / 24.0) * usableH;

    canvas.drawLine(
      Offset(0, yFor(0)),
      Offset(size.width, yFor(0)),
      Paint()..color = Colors.white.withValues(alpha: 0.22),
    );

    if (fft.isLive) {
      final step = size.width / 32;
      for (var i = 0; i < 32; i++) {
        final v = fft.bands[(i * 2).clamp(0, YoinAudioFft.bandCount - 1)];
        final h = v * (size.height - 6);
        canvas.drawRect(
          Rect.fromLTWH(i * step + 1, size.height - h, step - 2, h),
          Paint()..color = spec.accent.withValues(alpha: 0.18 + v * 0.18),
        );
      }
    }

    final slot = size.width / 10.0;
    final pts = List.generate(10, (i) => Offset((i + 0.5) * slot, yFor(bands[i])));
    final path = Path()..moveTo(0, pts.first.dy);
    for (final p in pts) {
      path.lineTo(p.dx, p.dy);
    }
    path.lineTo(size.width, pts.last.dy);

    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = spec.accent,
    );

    for (var i = 0; i < pts.length; i++) {
      canvas.drawCircle(
        pts[i],
        i == activeBand ? 4.5 : 3.0,
        Paint()..color = i == activeBand ? Colors.white : spec.secondary,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MobEqCurvePainter old) => true;
}

class _MobFaderPainter extends CustomPainter {
  const _MobFaderPainter({
    required this.gainDb,
    required this.spec,
    required this.active,
  });

  final double gainDb;
  final YoinHardwareSpec spec;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final zeroY = size.height * 0.5;
    final knobY = 10.0 + ((12.0 - gainDb.clamp(-12.0, 12.0)) / 24.0) * (size.height - 20.0);

    canvas.drawLine(
      Offset(cx, 10),
      Offset(cx, size.height - 10),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.14)
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round,
    );

    if (gainDb.abs() >= 0.3) {
      canvas.drawLine(
        Offset(cx, math.min(zeroY, knobY)),
        Offset(cx, math.max(zeroY, knobY)),
        Paint()
          ..color = gainDb >= 0 ? spec.accent : spec.secondary
          ..strokeWidth = 3.0,
      );
    }

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, knobY), width: 16, height: 10),
        Radius.circular(spec.skin == YoinSkin.monolith ? 0 : 2.5),
      ),
      Paint()..color = active ? Colors.white : spec.accent,
    );
  }

  @override
  bool shouldRepaint(covariant _MobFaderPainter old) =>
      old.gainDb != gainDb || old.active != active;
}