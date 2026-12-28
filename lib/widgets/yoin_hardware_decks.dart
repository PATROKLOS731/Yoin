import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import '../engine/yoin_audio_fft.dart';

enum YoinDeckMode { cover, vinyl, cassette, vuMeters, cdCase }

extension YoinDeckModeLabel on YoinDeckMode {
  String get shortLabel => switch (this) {
        YoinDeckMode.cover => 'COVER',
        YoinDeckMode.vinyl => 'VINYL',
        YoinDeckMode.cassette => 'TAPE',
        YoinDeckMode.vuMeters => 'VU',
        YoinDeckMode.cdCase => 'CD',
      };

  IconData get icon => switch (this) {
        YoinDeckMode.cover => Icons.album_outlined,
        YoinDeckMode.vinyl => Icons.album_rounded,
        YoinDeckMode.cassette => Icons.voicemail_rounded,
        YoinDeckMode.vuMeters => Icons.speed_rounded,
        YoinDeckMode.cdCase => Icons.disc_full_rounded,
      };
}

class YoinHardwareDeckStage extends StatefulWidget {
  const YoinHardwareDeckStage({
    super.key,
    required this.mode,
    required this.size,
    required this.artBytes,
    required this.title,
    required this.subtitle,
    required this.isPlaying,
    required this.accent,
    required this.secondaryAccent,
    required this.positionListenable,
    required this.durationListenable,
    this.onCycleMode,
  });

  final YoinDeckMode mode;
  final double size;
  final Uint8List? artBytes;
  final String title;
  final String subtitle;
  final bool isPlaying;
  final Color accent;
  final Color secondaryAccent;
  final ValueListenable<Duration> positionListenable;
  final ValueListenable<Duration> durationListenable;
  final VoidCallback? onCycleMode;

  @override
  State<YoinHardwareDeckStage> createState() => _YoinHardwareDeckStageState();
}

class _YoinHardwareDeckStageState extends State<YoinHardwareDeckStage>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  double _spinAngle = 0.0;
  double _smoothVuL = 0.0;
  double _smoothVuR = 0.0;
  double _peakL = 0.0;
  double _peakR = 0.0;
  double _smoothBass = 0.0;
  double _tonearmDrop = 0.0;

  // CD Jewel Case 3D parallax & disc-slide state
  Offset _targetTilt = Offset.zero;
  Offset _smoothTilt = Offset.zero;
  bool _hoverCd = false;
  double _discEject = 0.0;

  int _lastMs = 0;

  @override
  void initState() {
    super.initState();
    _tonearmDrop = widget.isPlaying ? 1.0 : 0.0;
    _discEject = widget.isPlaying ? 0.55 : 0.12;
    _ticker = createTicker(_onTick)..start();
  }

  void _onTick(Duration elapsed) {
    final ms = elapsed.inMilliseconds;
    final dt =
        _lastMs == 0 ? 0.016 : ((ms - _lastMs) / 1000.0).clamp(0.001, 0.05);
    _lastMs = ms;

    final fft = YoinAudioFft.instance;

    // Spin speed: 33.3 RPM for vinyl, faster optical spin for CD
    if (widget.isPlaying) {
      final rate = widget.mode == YoinDeckMode.cdCase ? 4.4 : 3.15;
      _spinAngle = (_spinAngle + dt * rate) % (math.pi * 2000);
    }

    // Smooth tonearm engage / park
    final targetArm = widget.isPlaying ? 1.0 : 0.0;
    _tonearmDrop += (targetArm - _tonearmDrop) * (dt * 6.5).clamp(0.0, 1.0);

    // Smooth CD Jewel Case 3D parallax & disc eject
    final tiltStep = (dt * 10.0).clamp(0.0, 1.0);
    _smoothTilt = Offset(
      _smoothTilt.dx + (_targetTilt.dx - _smoothTilt.dx) * tiltStep,
      _smoothTilt.dy + (_targetTilt.dy - _smoothTilt.dy) * tiltStep,
    );
    final targetEject = _hoverCd
        ? 1.0
        : (widget.isPlaying ? 0.55 : 0.12);
    _discEject += (targetEject - _discEject) * (dt * 7.5).clamp(0.0, 1.0);

    // Target VU levels (live WASAPI/Android FFT or gentle musical fallback)
    double tL = 0.0;
    double tR = 0.0;
    double tBass = 0.0;
    if (fft.isLive) {
      tL = (fft.vuLeft * 1.28).clamp(0.0, 1.0);
      tR = (fft.vuRight * 1.28).clamp(0.0, 1.0);
      tBass = (fft.bass * 1.25).clamp(0.0, 1.0);
    } else if (widget.isPlaying) {
      final t = ms / 1000.0;
      tL = (0.42 + 0.26 * math.sin(t * 3.8) + 0.14 * math.cos(t * 7.1))
          .clamp(0.05, 0.92);
      tR = (0.40 + 0.25 * math.cos(t * 3.4 + 0.6) + 0.14 * math.sin(t * 6.5))
          .clamp(0.05, 0.92);
      tBass = (0.28 + 0.22 * (0.5 + 0.5 * math.sin(t * 3.0))).clamp(0.0, 1.0);
    }

    // Analog ballistic needle physics (fast rise, realistic damping fall)
    _smoothVuL += (tL - _smoothVuL) * (tL > _smoothVuL ? 0.34 : 0.13);
    _smoothVuR += (tR - _smoothVuR) * (tR > _smoothVuR ? 0.34 : 0.13);
    _smoothBass += (tBass - _smoothBass) * (tBass > _smoothBass ? 0.35 : 0.14);

    if (_smoothVuL >= _peakL) {
      _peakL = _smoothVuL;
    } else {
      _peakL = (_peakL - dt * 0.28).clamp(0.0, 1.0);
    }
    if (_smoothVuR >= _peakR) {
      _peakR = _smoothVuR;
    } else {
      _peakR = (_peakR - dt * 0.28).clamp(0.0, 1.0);
    }

    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  double _currentProgress() {
    final durMs = widget.durationListenable.value.inMilliseconds;
    if (durMs <= 0) return 0.25;
    return (widget.positionListenable.value.inMilliseconds / durMs)
        .clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final progress = _currentProgress();

    return RepaintBoundary(
      child: GestureDetector(
        onDoubleTap: widget.onCycleMode,
        child: SizedBox(
          width: s,
          height: s,
          child: switch (widget.mode) {
            YoinDeckMode.vinyl => _buildVinylDeck(s, progress),
            YoinDeckMode.cassette => _buildCassetteDeck(s, progress),
            YoinDeckMode.vuMeters => _buildVuRackDeck(s),
            YoinDeckMode.cdCase => _buildCdJewelDeck(s),
            YoinDeckMode.cover => const SizedBox.shrink(),
          },
        ),
      ),
    );
  }

  // =========================================================================
  // 1. DIRECT-DRIVE QUARTZ TURNTABLE
  // =========================================================================
  Widget _buildVinylDeck(double s, double progress) {
    final discSize = s * 0.84;
    final labelSize = discSize * 0.38;

    return Container(
      width: s,
      height: s,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1A1D24), Color(0xFF0C0E13), Color(0xFF14171F)],
        ),
        border: Border.all(
          color: widget.accent.withValues(alpha: 0.35 + _smoothBass * 0.35),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: widget.accent.withValues(alpha: 0.14 + _smoothBass * 0.22),
            blurRadius: 28 + _smoothBass * 18,
            spreadRadius: 1,
          ),
          const BoxShadow(
            color: Color(0xAA000000),
            blurRadius: 22,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Stack(
        children: [
          // Plinth top HUD
          Positioned(
            left: 14,
            top: 10,
            child: Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.isPlaying
                        ? widget.accent
                        : Colors.white.withValues(alpha: 0.25),
                    boxShadow: widget.isPlaying
                        ? [BoxShadow(color: widget.accent, blurRadius: 8)]
                        : null,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  widget.isPlaying ? '33.3 RPM // QUARTZ' : 'STANDBY',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                    color: Colors.white.withValues(alpha: 0.58),
                  ),
                ),
              ],
            ),
          ),

          // Spinning Vinyl Record + Specular Grooves
          Positioned(
            left: s * 0.04,
            top: s * 0.09,
            width: discSize,
            height: discSize,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CustomPaint(
                  size: Size(discSize, discSize),
                  painter: _VinylPlatterPainter(
                    angle: _spinAngle,
                    accent: widget.accent,
                    bass: _smoothBass,
                  ),
                ),
                Transform.rotate(
                  angle: _spinAngle,
                  child: Container(
                    width: labelSize,
                    height: labelSize,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: widget.accent.withValues(alpha: 0.65),
                        width: 1.5,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: widget.artBytes != null
                        ? Image.memory(
                            widget.artBytes!,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                          )
                        : ColoredBox(
                            color: widget.accent.withValues(alpha: 0.35),
                            child: const Icon(
                              Icons.music_note_rounded,
                              color: Colors.white70,
                              size: 32,
                            ),
                          ),
                  ),
                ),
                // Center machined spindle
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const RadialGradient(
                      colors: [Color(0xFFE5E9F0), Color(0xFF474D59)],
                    ),
                    border: Border.all(color: Colors.black87, width: 1.2),
                  ),
                ),
              ],
            ),
          ),

          // Articulated S-Tonearm tracking live song progress
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _ProgressTonearmPainter(
                  engage: _tonearmDrop,
                  progress: progress,
                  accent: widget.accent,
                ),
              ),
            ),
          ),

          // Bottom right pitch slider decoration
          Positioned(
            right: 12,
            bottom: 10,
            child: Text(
              'DIRECT DRIVE',
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 8.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
                color: Colors.white.withValues(alpha: 0.35),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // 2. TRANSPARENT ACRYLIC CASSETTE DECK (TRUE DUAL-REEL PHYSICS)
  // =========================================================================
  Widget _buildCassetteDeck(double s, double progress) {
    final deckH = s * 0.72;
    return Center(
      child: Container(
        width: s,
        height: deckH,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              widget.accent.withValues(alpha: 0.24),
              const Color(0xE810131A),
              widget.secondaryAccent.withValues(alpha: 0.18),
            ],
          ),
          border: Border.all(
            color: widget.accent.withValues(alpha: 0.55),
            width: 1.4,
          ),
          boxShadow: [
            BoxShadow(
              color: widget.accent.withValues(alpha: 0.16 + _smoothBass * 0.24),
              blurRadius: 30,
              spreadRadius: 1,
            ),
            const BoxShadow(
              color: Color(0xAA000000),
              blurRadius: 20,
              offset: Offset(0, 10),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _CassetteDeckPainter(
                  angle: _spinAngle,
                  progress: progress,
                  accent: widget.accent,
                  secondary: widget.secondaryAccent,
                  bass: _smoothBass,
                  isPlaying: widget.isPlaying,
                ),
              ),
            ),
            // Top Cassette Label Strip with mini art + track title
            Positioned(
              left: s * 0.08,
              right: s * 0.08,
              top: deckH * 0.09,
              height: deckH * 0.24,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xE6F4F1E8),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: widget.accent.withValues(alpha: 0.65),
                    width: 1.0,
                  ),
                ),
                child: Row(
                  children: [
                    if (widget.artBytes != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: Image.memory(
                          widget.artBytes!,
                          width: deckH * 0.17,
                          height: deckH * 0.17,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                        ),
                      ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.title.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF12141A),
                              letterSpacing: 0.4,
                            ),
                          ),
                          Text(
                            '${widget.subtitle}  •  TYPE IV METAL',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 8.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.black.withValues(alpha: 0.62),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF12141A),
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: Text(
                        'A-90',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 8.5,
                          fontWeight: FontWeight.w900,
                          color: widget.accent,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // 3. DUAL GLOWING ANALOG VU METERS + LIVE SPECTRUM STRIP
  // =========================================================================
  Widget _buildVuRackDeck(double s) {
    final fft = YoinAudioFft.instance;
    return Container(
      width: s,
      height: s,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF181B22), Color(0xFF0A0C10)],
        ),
        border: Border.all(
          color: widget.accent.withValues(alpha: 0.45),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: widget.accent.withValues(alpha: 0.15 + _smoothBass * 0.22),
            blurRadius: 28,
          ),
          const BoxShadow(
            color: Color(0xAA000000),
            blurRadius: 20,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        children: [
          // Top Studio Rack Header + Mini Art
          Row(
            children: [
              if (widget.artBytes != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.memory(
                    widget.artBytes!,
                    width: 30,
                    height: 30,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                  ),
                ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'YOIN ANALOG VU-900',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.2,
                        color: widget.accent,
                      ),
                    ),
                    Text(
                      fft.isLive ? 'LIVE WASAPI SIGNAL' : 'PRECISION MONITOR',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 8.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white.withValues(alpha: 0.48),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                ),
                child: Text(
                  '${(((_smoothVuL + _smoothVuR) * 0.5) * 23 - 20).toStringAsFixed(1)} dB',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 9.5,
                    fontWeight: FontWeight.w900,
                    color: (_smoothVuL > 0.82 || _smoothVuR > 0.82)
                        ? const Color(0xFFFF4D5A)
                        : widget.accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Dual Glowing Analog VU Windows (stretched full height)
          Expanded(
            flex: 6,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _AnalogVuWindow(
                    label: 'CH-L',
                    level: _smoothVuL,
                    peak: _peakL,
                    accent: widget.accent,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _AnalogVuWindow(
                    label: 'CH-R',
                    level: _smoothVuR,
                    peak: _peakR,
                    accent: widget.accent,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          // Bottom Live 28-Band Spectrum Bar Strip
          Expanded(
            flex: 3,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
              decoration: BoxDecoration(
                color: const Color(0xFF06070B),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
              ),
              child: CustomPaint(
                size: Size.infinite,
                painter: _MiniSpectrumPainter(
                  bands: fft.bands,
                  peaks: fft.peaks,
                  isLive: fft.isLive,
                  isPlaying: widget.isPlaying,
                  phase: _spinAngle,
                  accent: widget.accent,
                  secondary: widget.secondaryAccent,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // 4. HOLOGRAPHIC 3D CD JEWEL CASE (MOUSE PARALLAX + EJECTING DISC)
  // =========================================================================
  Widget _buildCdJewelDeck(double s) {
    final caseH = s * 0.80;
    final caseW = caseH * 1.07; // Authentic 142mm x 125mm jewel case ratio
    final spineW = caseW * 0.088;
    final discDim = caseH * 0.88;

    // Shift case slightly left as the disc slides out to the right so the
    // whole assembly stays visually balanced inside the square stage
    final slideShift = _discEject * (s * 0.11);
    final discOffset = (caseW * 0.14) + _discEject * (caseW * 0.34);

    final tiltMatrix = Matrix4.identity()
      ..setEntry(3, 2, 0.00145)
      ..rotateX(-_smoothTilt.dy * 0.18)
      ..rotateY(_smoothTilt.dx * 0.22);

    return MouseRegion(
      onEnter: (_) => _hoverCd = true,
      onExit: (_) {
        _hoverCd = false;
        _targetTilt = Offset.zero;
      },
      onHover: (ev) {
        final nx = ((ev.localPosition.dx / s) - 0.5) * 2.0;
        final ny = ((ev.localPosition.dy / s) - 0.5) * 2.0;
        _targetTilt = Offset(nx.clamp(-1.0, 1.0), ny.clamp(-1.0, 1.0));
      },
      child: Center(
        child: Transform(
          alignment: Alignment.center,
          transform: tiltMatrix,
          child: SizedBox(
            width: s,
            height: s,
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                // Ambient bass-reactive floor glow
                Positioned(
                  bottom: s * 0.04,
                  child: IgnorePointer(
                    child: Container(
                      width: caseW * 0.96,
                      height: 22,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(99),
                        boxShadow: [
                          BoxShadow(
                            color: widget.accent
                                .withValues(alpha: 0.22 + _smoothBass * 0.28),
                            blurRadius: 30 + _smoothBass * 14,
                            spreadRadius: 3,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // Sliding Iridescent Compact Disc behind the acrylic case
                Transform.translate(
                  offset: Offset(discOffset - slideShift, 0),
                  child: SizedBox(
                    width: discDim,
                    height: discDim,
                    child: CustomPaint(
                      size: Size(discDim, discDim),
                      painter: _HolographicCdPainter(
                        angle: _spinAngle,
                        tilt: _smoothTilt,
                        accent: widget.accent,
                        secondary: widget.secondaryAccent,
                        bass: _smoothBass,
                      ),
                    ),
                  ),
                ),

                // Translucent Acrylic CD Jewel Case
                Transform.translate(
                  offset: Offset(-slideShift, 0),
                  child: Container(
                    width: caseW,
                    height: caseH,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(7),
                      color: const Color(0xFF10131A),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.34),
                        width: 1.4,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.72),
                          blurRadius: 24,
                          offset: Offset(-_smoothTilt.dx * 10, 14),
                        ),
                        BoxShadow(
                          color: widget.accent
                              .withValues(alpha: 0.12 + _smoothBass * 0.16),
                          blurRadius: 22,
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Row(
                          children: [
                            // Fluted clear plastic hinge spine
                            SizedBox(
                              width: spineW,
                              height: caseH,
                              child: CustomPaint(
                                size: Size(spineW, caseH),
                                painter: _JewelSpinePainter(
                                  accent: widget.accent,
                                ),
                              ),
                            ),
                            // Booklet Artwork Bay
                            Expanded(
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  if (widget.artBytes != null)
                                    Image.memory(
                                      widget.artBytes!,
                                      fit: BoxFit.cover,
                                      gaplessPlayback: true,
                                    )
                                  else
                                    Container(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                          colors: [
                                            widget.accent.withValues(alpha: 0.45),
                                            const Color(0xFF0E1118),
                                          ],
                                        ),
                                      ),
                                      child: const Center(
                                        child: Icon(
                                          Icons.album_rounded,
                                          size: 52,
                                          color: Colors.white54,
                                        ),
                                      ),
                                    ),

                                  // Micro PCM Digital Audio stamp bottom-right
                                  Positioned(
                                    right: 7,
                                    bottom: 6,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(alpha: 0.58),
                                        borderRadius: BorderRadius.circular(3),
                                        border: Border.all(
                                          color: Colors.white.withValues(alpha: 0.25),
                                          width: 0.7,
                                        ),
                                      ),
                                      child: const Text(
                                        'COMPACT DISC • PCM',
                                        style: TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 7.5,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0.7,
                                          color: Colors.white70,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),

                        // Acrylic lid gloss, inner bevel & booklet retention tabs
                        IgnorePointer(
                          child: CustomPaint(
                            size: Size(caseW, caseH),
                            painter: _JewelAcrylicOverlayPainter(
                              spineWidth: spineW,
                              tilt: _smoothTilt,
                              accent: widget.accent,
                              bass: _smoothBass,
                            ),
                          ),
                        ),
                      ],
                    ),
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

class _AnalogVuWindow extends StatelessWidget {
  const _AnalogVuWindow({
    required this.label,
    required this.level,
    required this.peak,
    required this.accent,
  });

  final String label;
  final double level;
  final double peak;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final isClip = peak > 0.82;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        gradient: RadialGradient(
          center: const Alignment(0, 0.85),
          radius: 1.15,
          colors: [
            accent.withValues(alpha: 0.24),
            const Color(0xFF14171E),
            const Color(0xFF090B0F),
          ],
        ),
        border: Border.all(
          color: isClip
              ? const Color(0xFFFF3B4E).withValues(alpha: 0.85)
              : accent.withValues(alpha: 0.42),
          width: 1.1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: CustomPaint(
        size: Size.infinite,
        painter: _VuGaugePainter(
          label: label,
          level: level,
          peak: peak,
          accent: accent,
        ),
      ),
    );
  }
}

class _HolographicCdPainter extends CustomPainter {
  _HolographicCdPainter({
    required this.angle,
    required this.tilt,
    required this.accent,
    required this.secondary,
    required this.bass,
  });

  final double angle;
  final Offset tilt;
  final Color accent;
  final Color secondary;
  final double bass;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2;
    final holeR = r * 0.16;

    // Punch out the center spindle hole cleanly
    final discPath = Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(Rect.fromCircle(center: c, radius: r))
      ..addOval(Rect.fromCircle(center: c, radius: holeR));

    canvas.save();
    canvas.clipPath(discPath);

    // Metallic polycarbonate silver base
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const RadialGradient(
          colors: [
            Color(0xFFDFE5EE),
            Color(0xFFB5BFC9),
            Color(0xFFE7EDF6),
            Color(0xFF9AA4B2),
          ],
          stops: [0.22, 0.55, 0.82, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );

    // Holographic rainbow diffraction bands rotating with spin + mouse parallax
    final holoRot = angle * 0.35 + tilt.dx * 1.1 - tilt.dy * 0.6;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = SweepGradient(
          transform: GradientRotation(holoRot),
          colors: [
            Colors.transparent,
            const Color(0x8838BDF8),
            const Color(0x99A855F7),
            const Color(0x88EC4899),
            const Color(0x88FACC15),
            const Color(0x882DD4BF),
            Colors.transparent,
            const Color(0x8838BDF8),
            const Color(0x99C084FC),
            const Color(0x88F472B6),
            const Color(0x8834D399),
            Colors.transparent,
          ],
          stops: const [
            0.0,
            0.09,
            0.16,
            0.23,
            0.30,
            0.37,
            0.46,
            0.56,
            0.64,
            0.72,
            0.80,
            0.92,
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );

    // Accent specular beam responding to bass
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = SweepGradient(
          transform: GradientRotation(-angle * 0.22 + 0.8),
          colors: [
            Colors.transparent,
            Colors.white.withValues(alpha: 0.34 + bass * 0.16),
            accent.withValues(alpha: 0.26 + bass * 0.20),
            Colors.transparent,
            Colors.transparent,
            Colors.white.withValues(alpha: 0.28),
            secondary.withValues(alpha: 0.22),
            Colors.transparent,
          ],
          stops: const [0.0, 0.06, 0.12, 0.20, 0.50, 0.56, 0.62, 0.72],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );

    // Fine optical data track rings
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6;
    for (var f = 0.38; f < 0.96; f += 0.036) {
      trackPaint.color = Colors.white.withValues(alpha: 0.14);
      canvas.drawCircle(c, r * f, trackPaint);
    }

    // Translucent inner clamping hub ring
    canvas.drawCircle(
      c,
      r * 0.33,
      Paint()..color = const Color(0x66141822),
    );
    canvas.drawCircle(
      c,
      r * 0.33,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = Colors.white.withValues(alpha: 0.55),
    );
    canvas.drawCircle(
      c,
      r * 0.24,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = Colors.black.withValues(alpha: 0.45),
    );

    // Outer polycarbonate edge highlight
    canvas.drawCircle(
      c,
      r - 0.8,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = Colors.white.withValues(alpha: 0.65),
    );

    canvas.restore();

    // Inner spindle hole bevel
    canvas.drawCircle(
      c,
      holeR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = Colors.white.withValues(alpha: 0.48),
    );
  }

  @override
  bool shouldRepaint(covariant _HolographicCdPainter old) =>
      old.angle != angle ||
      old.tilt != tilt ||
      old.bass != bass ||
      old.accent != accent;
}

class _JewelSpinePainter extends CustomPainter {
  _JewelSpinePainter({required this.accent});
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          colors: [
            Color(0xFF2A2F3A),
            Color(0xFF14171F),
            Color(0xFF232833),
            Color(0xFF0E1016),
          ],
          stops: [0.0, 0.35, 0.72, 1.0],
        ).createShader(rect),
    );

    // Authentic horizontal molded tray flutes
    final fluteLight = Paint()
      ..color = Colors.white.withValues(alpha: 0.14)
      ..strokeWidth = 1.0;
    final fluteDark = Paint()
      ..color = Colors.black.withValues(alpha: 0.45)
      ..strokeWidth = 1.0;
    for (var y = 6.0; y < size.height - 6.0; y += 5.0) {
      canvas.drawLine(Offset(3, y), Offset(size.width - 3, y), fluteLight);
      canvas.drawLine(
        Offset(3, y + 1.4),
        Offset(size.width - 3, y + 1.4),
        fluteDark,
      );
    }

    // Accent hinge edge
    canvas.drawLine(
      Offset(size.width - 1, 0),
      Offset(size.width - 1, size.height),
      Paint()
        ..color = accent.withValues(alpha: 0.42)
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(covariant _JewelSpinePainter old) => old.accent != accent;
}

class _JewelAcrylicOverlayPainter extends CustomPainter {
  _JewelAcrylicOverlayPainter({
    required this.spineWidth,
    required this.tilt,
    required this.accent,
    required this.bass,
  });

  final double spineWidth;
  final Offset tilt;
  final Color accent;
  final double bass;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // Dynamic diagonal acrylic glare driven by mouse tilt
    final shift = tilt.dx * 0.25 + tilt.dy * 0.15;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(-1.0 + shift, -1.0),
          end: Alignment(1.0 + shift, 1.0),
          colors: [
            Colors.white.withValues(alpha: 0.22),
            Colors.white.withValues(alpha: 0.04),
            Colors.transparent,
            Colors.white.withValues(alpha: 0.12 + bass * 0.06),
            Colors.transparent,
          ],
          stops: const [0.0, 0.24, 0.44, 0.56, 0.78],
        ).createShader(rect),
    );

    // Molded acrylic top/bottom booklet clip tabs
    final tabPaint = Paint()..color = Colors.white.withValues(alpha: 0.24);
    final tabBorder = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = Colors.white.withValues(alpha: 0.36);

    final artW = size.width - spineWidth;
    final tabPositions = [
      Rect.fromLTWH(spineWidth + artW * 0.24, 2, 20, 5),
      Rect.fromLTWH(spineWidth + artW * 0.70, 2, 20, 5),
      Rect.fromLTWH(spineWidth + artW * 0.24, size.height - 7, 20, 5),
      Rect.fromLTWH(spineWidth + artW * 0.70, size.height - 7, 20, 5),
    ];
    for (final tr in tabPositions) {
      final rr = RRect.fromRectAndRadius(tr, const Radius.circular(2));
      canvas.drawRRect(rr, tabPaint);
      canvas.drawRRect(rr, tabBorder);
    }

    // Inner specular frame rim
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rect.deflate(2.5),
        const Radius.circular(5),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = Colors.white.withValues(alpha: 0.18),
    );
  }

  @override
  bool shouldRepaint(covariant _JewelAcrylicOverlayPainter old) =>
      old.tilt != tilt || old.bass != bass || old.accent != accent;
}

class _VinylPlatterPainter extends CustomPainter {
  _VinylPlatterPainter({
    required this.angle,
    required this.accent,
    required this.bass,
  });

  final double angle;
  final Color accent;
  final double bass;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2;

    // Outer machined aluminum platter rim + strobe dots
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFF2B303A), Color(0xFF111318), Color(0xFF3E4552)],
          stops: [0.88, 0.95, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );

    final strobePaint = Paint()
      ..color = accent.withValues(alpha: 0.42 + bass * 0.45);
    const dotCount = 36;
    for (var i = 0; i < dotCount; i++) {
      final a = (i / dotCount) * math.pi * 2 + angle * 0.5;
      final p = Offset(
        c.dx + math.cos(a) * (r * 0.965),
        c.dy + math.sin(a) * (r * 0.965),
      );
      canvas.drawCircle(p, 1.25, strobePaint);
    }

    // Black vinyl body
    final vr = r * 0.92;
    canvas.drawCircle(c, vr, Paint()..color = const Color(0xFF090A0D));

    // Fine concentric micro-grooves
    final groovePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7;
    for (var frac = 0.42; frac < 0.91; frac += 0.022) {
      final alpha = (frac * 100).round().isEven ? 0.09 : 0.04;
      groovePaint.color = Colors.white.withValues(alpha: alpha);
      canvas.drawCircle(c, vr * frac, groovePaint);
    }

    // Dual-band anisotropic vinyl specular sheen
    final sheenRect = Rect.fromCircle(center: c, radius: vr);
    canvas.drawCircle(
      c,
      vr,
      Paint()
        ..shader = SweepGradient(
          transform: GradientRotation(angle * 0.12 - 0.6),
          colors: [
            Colors.transparent,
            Colors.white.withValues(alpha: 0.14),
            accent.withValues(alpha: 0.12 + bass * 0.14),
            Colors.transparent,
            Colors.transparent,
            Colors.white.withValues(alpha: 0.12),
            accent.withValues(alpha: 0.10),
            Colors.transparent,
          ],
          stops: const [0.0, 0.08, 0.13, 0.22, 0.50, 0.58, 0.63, 0.72],
        ).createShader(sheenRect),
    );
  }

  @override
  bool shouldRepaint(covariant _VinylPlatterPainter old) =>
      old.angle != angle || old.bass != bass || old.accent != accent;
}

class _ProgressTonearmPainter extends CustomPainter {
  _ProgressTonearmPainter({
    required this.engage,
    required this.progress,
    required this.accent,
  });

  final double engage;
  final double progress;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final pivot = Offset(size.width * 0.88, size.height * 0.17);

    // Pivot gimbal housing
    canvas.drawCircle(
      pivot,
      16,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFF474E5D), Color(0xFF171A21)],
        ).createShader(Rect.fromCircle(center: pivot, radius: 16)),
    );
    canvas.drawCircle(
      pivot,
      16,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withValues(alpha: 0.22),
    );

    // Angle sweeps from parked (0.0 rad) -> outer groove (0.34 rad) -> inner groove (0.64 rad)
    final targetOnDisc = 0.34 + progress * 0.28;
    final armAngle = targetOnDisc * engage;

    canvas.save();
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(armAngle);

    final armLen = size.height * 0.54;

    // Counterweight behind pivot
    final cwPaint = Paint()
      ..color = const Color(0xFF6B7384)
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(0, -14), const Offset(0, -28), cwPaint);

    // S-curved chrome tonearm tube
    final path = Path()
      ..moveTo(0, 0)
      ..cubicTo(
        -2,
        armLen * 0.38,
        -18,
        armLen * 0.72,
        -26,
        armLen,
      );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.2
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFD5DCE6),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.8),
    );

    // Headshell & glowing stylus tip
    canvas.save();
    canvas.translate(-26, armLen);
    canvas.rotate(0.32);
    final shellRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-6, -2, 12, 22),
      const Radius.circular(3),
    );
    canvas.drawRRect(shellRect, Paint()..color = const Color(0xFF1B1F28));
    canvas.drawRRect(
      shellRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = accent.withValues(alpha: 0.8),
    );
    canvas.drawCircle(
      const Offset(0, 17),
      2.6,
      Paint()..color = engage > 0.5 ? accent : Colors.white38,
    );
    canvas.restore();
    canvas.restore();

    // Pivot center cap
    canvas.drawCircle(pivot, 5, Paint()..color = const Color(0xFFCFD6E2));
  }

  @override
  bool shouldRepaint(covariant _ProgressTonearmPainter old) =>
      old.engage != engage || old.progress != progress || old.accent != accent;
}

class _CassetteDeckPainter extends CustomPainter {
  _CassetteDeckPainter({
    required this.angle,
    required this.progress,
    required this.accent,
    required this.secondary,
    required this.bass,
    required this.isPlaying,
  });

  final double angle;
  final double progress;
  final Color accent;
  final Color secondary;
  final double bass;
  final bool isPlaying;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Subtle internal PCB / mechanical ribs
    final ribPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.05)
      ..strokeWidth = 1.0;
    for (var i = 1; i < 6; i++) {
      canvas.drawLine(
        Offset(w * 0.05, h * i / 6),
        Offset(w * 0.95, h * i / 6),
        ribPaint,
      );
    }

    // Corner Torx screws
    final screwOffsets = [
      const Offset(14, 14),
      Offset(w - 14, 14),
      Offset(14, h - 14),
      Offset(w - 14, h - 14),
    ];
    for (final s in screwOffsets) {
      canvas.drawCircle(s, 4.5, Paint()..color = const Color(0xFF2B303C));
      canvas.drawCircle(
        s,
        4.5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8
          ..color = Colors.white.withValues(alpha: 0.35),
      );
      canvas.drawLine(
        s + const Offset(-2.2, 0),
        s + const Offset(2.2, 0),
        Paint()
          ..color = Colors.black87
          ..strokeWidth = 1.1,
      );
    }

    // Center transparent viewing window
    final winRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.14, h * 0.39, w * 0.72, h * 0.36),
      const Radius.circular(12),
    );
    canvas.drawRRect(winRect, Paint()..color = const Color(0xCC06080D));
    canvas.drawRRect(
      winRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = accent.withValues(alpha: 0.45),
    );

    final leftCenter = Offset(w * 0.31, h * 0.57);
    final rightCenter = Offset(w * 0.69, h * 0.57);
    final hubR = h * 0.095;

    // Realistic tape pack radius: supply reel shrinks as take-up reel grows
    final leftTapeR = hubR + (h * 0.135) * (1.0 - progress * 0.72);
    final rightTapeR = hubR + (h * 0.135) * (0.28 + progress * 0.72);

    // Clip tape rolls inside viewing window
    canvas.save();
    canvas.clipRRect(winRect);

    // Magnetic tape pack rings
    for (final pair in [(leftCenter, leftTapeR), (rightCenter, rightTapeR)]) {
      final c = pair.$1;
      final tr = pair.$2;
      canvas.drawCircle(c, tr, Paint()..color = const Color(0xFF1E1716));
      canvas.drawCircle(
        c,
        tr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = accent.withValues(alpha: 0.32 + bass * 0.25),
      );
      for (var r = hubR + 4; r < tr; r += 4.2) {
        canvas.drawCircle(
          c,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.6
            ..color = Colors.white.withValues(alpha: 0.06),
        );
      }
    }

    // Live tape ribbon traveling across bottom guides
    final tapeLine = Paint()
      ..color = accent.withValues(alpha: 0.55)
      ..strokeWidth = 1.4;
    canvas.drawLine(
      Offset(leftCenter.dx, leftCenter.dy + leftTapeR * 0.85),
      Offset(rightCenter.dx, rightCenter.dy + rightTapeR * 0.85),
      tapeLine,
    );

    // Center progress ticks between reels
    final midX = w * 0.5;
    final barW = w * 0.16;
    final barY = h * 0.57;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(midX, barY), width: barW, height: 5),
        const Radius.circular(3),
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.14),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(midX - barW / 2, barY - 2.5, barW * progress, 5),
        const Radius.circular(3),
      ),
      Paint()..color = accent,
    );

    canvas.restore();

    // Draw 6-tooth spinning reel hubs
    _drawReelHub(canvas, leftCenter, hubR, -angle * 1.15, accent);
    _drawReelHub(
      canvas,
      rightCenter,
      hubR,
      -angle * (0.85 + (1 - progress) * 0.45),
      secondary,
    );

    // Bottom trapezoidal tape-head bridge
    final bridge = Path()
      ..moveTo(w * 0.18, h)
      ..lineTo(w * 0.24, h * 0.81)
      ..lineTo(w * 0.76, h * 0.81)
      ..lineTo(w * 0.82, h)
      ..close();
    canvas.drawPath(bridge, Paint()..color = const Color(0xFF171B24));
    canvas.drawPath(
      bridge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = Colors.white.withValues(alpha: 0.2),
    );

    // Capstan holes & glowing playback LED
    for (final fx in [0.32, 0.68]) {
      canvas.drawCircle(
        Offset(w * fx, h * 0.90),
        5.5,
        Paint()..color = const Color(0xFF06070B),
      );
      canvas.drawCircle(
        Offset(w * fx, h * 0.90),
        5.5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..color = Colors.white.withValues(alpha: 0.28),
      );
    }
    canvas.drawCircle(
      Offset(w * 0.50, h * 0.90),
      4.0,
      Paint()
        ..color = isPlaying ? accent : Colors.white.withValues(alpha: 0.22),
    );
  }

  void _drawReelHub(
    Canvas canvas,
    Offset center,
    double radius,
    double rot,
    Color glow,
  ) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(rot);

    canvas.drawCircle(
      Offset.zero,
      radius,
      Paint()..color = const Color(0xFFE4E7EE),
    );
    canvas.drawCircle(
      Offset.zero,
      radius * 0.58,
      Paint()..color = const Color(0xFF0C0E14),
    );

    final toothPaint = Paint()..color = const Color(0xFFE4E7EE);
    for (var i = 0; i < 6; i++) {
      canvas.save();
      canvas.rotate(i * math.pi / 3);
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(0, -radius * 0.52),
          width: radius * 0.22,
          height: radius * 0.34,
        ),
        toothPaint,
      );
      canvas.restore();
    }

    canvas.drawCircle(
      Offset.zero,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = glow.withValues(alpha: 0.55),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CassetteDeckPainter old) =>
      old.angle != angle ||
      old.progress != progress ||
      old.bass != bass ||
      old.isPlaying != isPlaying ||
      old.accent != accent;
}

class _VuGaugePainter extends CustomPainter {
  _VuGaugePainter({
    required this.label,
    required this.level,
    required this.peak,
    required this.accent,
  });

  final String label;
  final double level;
  final double peak;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final pivot = Offset(size.width * 0.5, size.height * 0.94);
    final arcR = math.min(size.width * 0.56, size.height * 0.72);
    const startA = -math.pi * 0.78;
    const sweepA = math.pi * 0.56;

    // Normal scale arc (-20 dB .. 0 dB)
    canvas.drawArc(
      Rect.fromCircle(center: pivot, radius: arcR),
      startA,
      sweepA * 0.76,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..color = Colors.white.withValues(alpha: 0.45),
    );

    // Hot red zone arc (0 dB .. +3 dB)
    canvas.drawArc(
      Rect.fromCircle(center: pivot, radius: arcR),
      startA + sweepA * 0.76,
      sweepA * 0.24,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..color = const Color(0xFFFF3B4E),
    );

    // Scale ticks
    const tickCount = 12;
    for (var i = 0; i <= tickCount; i++) {
      final frac = i / tickCount;
      final a = startA + sweepA * frac;
      final isMajor = i % 3 == 0;
      final inner = arcR - (isMajor ? 10.0 : 5.5);
      final p1 = pivot + Offset(math.cos(a) * inner, math.sin(a) * inner);
      final p2 = pivot + Offset(math.cos(a) * arcR, math.sin(a) * arcR);
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..strokeWidth = isMajor ? 1.5 : 0.9
          ..color = frac >= 0.76
              ? const Color(0xFFFF4D5A)
              : Colors.white.withValues(alpha: isMajor ? 0.75 : 0.38),
      );
    }

    // Channel label & VU stamp
    final tp = TextPainter(
      text: TextSpan(
        text: '$label  •  VU',
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 9.5,
          fontWeight: FontWeight.w900,
          letterSpacing: 1.0,
          color: accent.withValues(alpha: 0.85),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset((size.width - tp.width) / 2, size.height * 0.56));

    // Peak-hold ghost tick
    final peakA = startA + sweepA * peak.clamp(0.0, 1.0);
    final pk1 = pivot +
        Offset(math.cos(peakA) * (arcR - 11), math.sin(peakA) * (arcR - 11));
    final pk2 = pivot +
        Offset(math.cos(peakA) * (arcR + 2), math.sin(peakA) * (arcR + 2));
    canvas.drawLine(
      pk1,
      pk2,
      Paint()
        ..strokeWidth = 2.0
        ..color = (peak > 0.78 ? const Color(0xFFFF3B4E) : accent)
            .withValues(alpha: 0.75),
    );

    // Glowing needle
    final needleA = startA + sweepA * level.clamp(0.0, 1.0);
    final tip = pivot +
        Offset(math.cos(needleA) * (arcR + 3), math.sin(needleA) * (arcR + 3));
    canvas.drawLine(
      pivot,
      tip,
      Paint()
        ..strokeWidth = 4.0
        ..strokeCap = StrokeCap.round
        ..color = accent.withValues(alpha: 0.25),
    );
    canvas.drawLine(
      pivot,
      tip,
      Paint()
        ..strokeWidth = 1.9
        ..strokeCap = StrokeCap.round
        ..color = level > 0.80 ? const Color(0xFFFF4D5A) : Colors.white,
    );

    // Pivot cap
    canvas.drawCircle(pivot, 7, Paint()..color = const Color(0xFF232833));
    canvas.drawCircle(pivot, 3, Paint()..color = accent);

    // Clip LED top right
    canvas.drawCircle(
      Offset(size.width - 10, 10),
      3.2,
      Paint()
        ..color = peak > 0.82
            ? const Color(0xFFFF3B4E)
            : Colors.white.withValues(alpha: 0.14),
    );
  }

  @override
  bool shouldRepaint(covariant _VuGaugePainter old) =>
      old.level != level || old.peak != peak || old.accent != accent;
}

class _MiniSpectrumPainter extends CustomPainter {
  _MiniSpectrumPainter({
    required this.bands,
    required this.peaks,
    required this.isLive,
    required this.isPlaying,
    required this.phase,
    required this.accent,
    required this.secondary,
  });

  final Float32List bands;
  final Float32List peaks;
  final bool isLive;
  final bool isPlaying;
  final double phase;
  final Color accent;
  final Color secondary;

  @override
  void paint(Canvas canvas, Size size) {
    const count = 28;
    const gap = 2.5;
    final barW = ((size.width - gap * (count - 1)) / count).clamp(2.0, 20.0);

    for (var i = 0; i < count; i++) {
      final frac = i / (count - 1);
      final idx = (i * 2).clamp(0, bands.length - 1);
      double v;
      double pk;
      if (isLive) {
        v = bands[idx].clamp(0.03, 1.0);
        pk = peaks[idx].clamp(0.03, 1.0);
      } else if (isPlaying) {
        v = (0.14 +
                0.42 *
                    (0.5 + 0.5 * math.sin(phase * 1.4 + i * 0.45)) *
                    math.sin(frac * math.pi))
            .clamp(0.06, 0.85);
        pk = (v + 0.08).clamp(0.0, 1.0);
      } else {
        v = 0.05;
        pk = 0.05;
      }

      final x = i * (barW + gap);
      final bh = size.height * v;
      final col = Color.lerp(accent, secondary, frac) ?? accent;

      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, size.height - bh, barW, bh),
          const Radius.circular(1.5),
        ),
        Paint()..color = col.withValues(alpha: 0.85),
      );

      final py = (size.height - size.height * pk).clamp(0.0, size.height - 2);
      canvas.drawRect(
        Rect.fromLTWH(x, py, barW, 1.8),
        Paint()..color = Colors.white.withValues(alpha: 0.75),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MiniSpectrumPainter old) => true;
}
