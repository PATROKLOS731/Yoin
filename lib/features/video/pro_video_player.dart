import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../../engine/yoin_player.dart';

class ProVideoPlayerScreen extends ConsumerStatefulWidget {
  const ProVideoPlayerScreen({super.key});

  @override
  ConsumerState<ProVideoPlayerScreen> createState() =>
      _ProVideoPlayerScreenState();
}

class _ProVideoPlayerScreenState extends ConsumerState<ProVideoPlayerScreen> {
  static const _sysChannel = MethodChannel('dev.yoin/system_ui');

  bool _showHud = true;
  bool _locked = false;
  bool _coverFit = false;
  bool _holding2x = false;
  Timer? _hudTimer;
  Timer? _badgeTimer;

  String? _gestureBadge;
  double? _gestureMeter;
  double _brightness = 0.5;
  double _volume = 0.5;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    _readHardwareLevels();
    _scheduleHudHide();
  }

  Future<void> _readHardwareLevels() async {
    try {
      final b = await _sysChannel.invokeMethod<double>('getBrightness');
      final v = await _sysChannel.invokeMethod<double>('getVolume');
      if (b != null) _brightness = b.clamp(0.01, 1.0);
      if (v != null) _volume = v.clamp(0.0, 1.0);
    } catch (_) {}
  }

  @override
  void dispose() {
    _hudTimer?.cancel();
    _badgeTimer?.cancel();
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _scheduleHudHide() {
    _hudTimer?.cancel();
    _hudTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _showHud = false);
    });
  }

  void _flashBadge(String label, {double? meter}) {
    _badgeTimer?.cancel();
    setState(() {
      _gestureBadge = label;
      _gestureMeter = meter;
    });
    _badgeTimer = Timer(const Duration(milliseconds: 850), () {
      if (mounted) {
        setState(() {
          _gestureBadge = null;
          _gestureMeter = null;
        });
      }
    });
  }

  String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  void _openTrackSwitcher(YoinPlayerNotifier notifier) {
    final tracks = notifier.player.state.tracks;
    final activeAudio = notifier.player.state.track.audio;
    final activeSub = notifier.player.state.track.subtitle;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0E101B),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(20),
          children: [
            const Text('Audio Tracks',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            ...tracks.audio.map((a) {
              final label = [
                if ((a.title ?? '').isNotEmpty) a.title!,
                if ((a.language ?? '').isNotEmpty) a.language!.toUpperCase(),
                'ID ${a.id}',
              ].join(' • ');
              final selected = a.id == activeAudio.id;
              return ListTile(
                dense: true,
                leading: Icon(
                  selected ? Icons.check_circle_rounded : Icons.audiotrack_rounded,
                  color: selected ? Colors.cyanAccent : Colors.white60,
                ),
                title: Text(label),
                onTap: () {
                  notifier.player.setAudioTrack(a);
                  Navigator.pop(ctx);
                },
              );
            }),
            const Divider(height: 22),
            const Text('Subtitle Tracks',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            ListTile(
              dense: true,
              leading: Icon(
                activeSub.id == 'no'
                    ? Icons.check_circle_rounded
                    : Icons.subtitles_off_rounded,
                color: activeSub.id == 'no' ? Colors.cyanAccent : Colors.white60,
              ),
              title: const Text('Off'),
              onTap: () {
                notifier.player.setSubtitleTrack(SubtitleTrack.no());
                Navigator.pop(ctx);
              },
            ),
            ...tracks.subtitle
                .where((s) => s.id != 'no' && s.id != 'auto')
                .map((s) {
              final label = [
                if ((s.title ?? '').isNotEmpty) s.title!,
                if ((s.language ?? '').isNotEmpty) s.language!.toUpperCase(),
                'Sub ${s.id}',
              ].join(' • ');
              final selected = s.id == activeSub.id;
              return ListTile(
                dense: true,
                leading: Icon(
                  selected ? Icons.check_circle_rounded : Icons.subtitles_rounded,
                  color: selected ? Colors.cyanAccent : Colors.white60,
                ),
                title: Text(label),
                onTap: () {
                  notifier.player.setSubtitleTrack(s);
                  Navigator.pop(ctx);
                },
              );
            }),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(yoinPlayerProvider);
    final notifier = ref.read(yoinPlayerProvider.notifier);
    final track = state.currentTrack;
    final size = MediaQuery.sizeOf(context);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Live Video Surface
          Center(
            child: Video(
              controller: notifier.videoController,
              controls: NoVideoControls,
              fit: _coverFit ? BoxFit.cover : BoxFit.contain,
            ),
          ),

          // Full Gesture Overlay (Tap HUD, Double-Tap +/-10s, Hold 2x, Edge Volume/Brightness)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () {
                setState(() => _showHud = !_showHud);
                if (_showHud) _scheduleHudHide();
              },
              onDoubleTapDown: (d) {
                if (_locked) return;
                final isRight = d.localPosition.dx > size.width / 2;
                final cur = notifier.positionNotifier.value;
                final dur = notifier.durationNotifier.value;
                final target = isRight
                    ? cur + const Duration(seconds: 10)
                    : cur - const Duration(seconds: 10);
                final clamped = target.isNegative
                    ? Duration.zero
                    : (dur > Duration.zero && target > dur ? dur : target);
                notifier.seek(clamped);
                _flashBadge(isRight ? '+10s  »' : '«  -10s');
              },
              onLongPressStart: (_) {
                if (_locked) return;
                setState(() => _holding2x = true);
                notifier.setTemporarySpeed(2.0);
              },
              onLongPressEnd: (_) {
                if (!_holding2x) return;
                setState(() => _holding2x = false);
                notifier.restoreConfiguredSpeed();
              },
              onVerticalDragUpdate: (d) {
                if (_locked) return;
                final delta = -d.delta.dy / (size.height * 0.65);
                final isLeft = d.localPosition.dx < size.width / 2;
                if (isLeft) {
                  _brightness = (_brightness + delta).clamp(0.01, 1.0);
                  _sysChannel.invokeMethod('setBrightness', {'value': _brightness});
                  _flashBadge('Brightness ${(_brightness * 100).round()}%',
                      meter: _brightness);
                } else {
                  _volume = (_volume + delta).clamp(0.0, 1.0);
                  _sysChannel.invokeMethod('setVolume', {'value': _volume});
                  _flashBadge('Volume ${(_volume * 100).round()}%',
                      meter: _volume);
                }
              },
            ),
          ),

          // 2x Hold Speed Pill
          if (_holding2x)
            Positioned(
              top: 28,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: Colors.cyanAccent),
                  ),
                  child: const Text(
                    '2.0x Speed  »',
                    style: TextStyle(
                      color: Colors.cyanAccent,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ),

          // Center Gesture Indicator (Brightness / Volume / +/-10s)
          if (_gestureBadge != null)
            Center(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.75),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _gestureBadge!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (_gestureMeter != null) ...[
                      const SizedBox(height: 8),
                      SizedBox(
                        width: 130,
                        child: LinearProgressIndicator(
                          value: _gestureMeter,
                          color: Colors.cyanAccent,
                          backgroundColor: Colors.white24,
                          minHeight: 5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

          // Auto-Hiding Pro Controls HUD
          if (_showHud)
            Positioned.fill(
              child: IgnorePointer(
                ignoring: false,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.7),
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.78),
                      ],
                      stops: const [0.0, 0.45, 1.0],
                    ),
                  ),
                  child: SafeArea(
                    child: Column(
                      children: [
                        // Top Bar
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 4),
                          child: Row(
                            children: [
                              IconButton(
                                onPressed: () => Navigator.pop(context),
                                icon: const Icon(Icons.arrow_back_rounded,
                                    color: Colors.white),
                              ),
                              Expanded(
                                child: Text(
                                  track?.title ?? 'Video',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (!_locked) ...[
                                IconButton(
                                  tooltip: 'Audio & Subtitles',
                                  onPressed: () => _openTrackSwitcher(notifier),
                                  icon: const Icon(Icons.subtitles_rounded,
                                      color: Colors.white),
                                ),
                                IconButton(
                                  tooltip: 'Fit / Zoom',
                                  onPressed: () =>
                                      setState(() => _coverFit = !_coverFit),
                                  icon: Icon(
                                    _coverFit
                                        ? Icons.fit_screen_rounded
                                        : Icons.crop_free_rounded,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                              IconButton(
                                tooltip: _locked ? 'Unlock' : 'Lock Touch',
                                onPressed: () =>
                                    setState(() => _locked = !_locked),
                                icon: Icon(
                                  _locked
                                      ? Icons.lock_rounded
                                      : Icons.lock_open_rounded,
                                  color: _locked
                                      ? Colors.cyanAccent
                                      : Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        if (!_locked) ...[
                          // Center Play/Pause + Skip
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                iconSize: 38,
                                onPressed: notifier.previous,
                                icon: const Icon(Icons.skip_previous_rounded,
                                    color: Colors.white),
                              ),
                              const SizedBox(width: 24),
                              IconButton(
                                iconSize: 54,
                                onPressed: notifier.togglePlayPause,
                                icon: Icon(
                                  state.isPlaying
                                      ? Icons.pause_circle_filled_rounded
                                      : Icons.play_circle_filled_rounded,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(width: 24),
                              IconButton(
                                iconSize: 38,
                                onPressed: notifier.next,
                                icon: const Icon(Icons.skip_next_rounded,
                                    color: Colors.white),
                              ),
                            ],
                          ),
                          const Spacer(),
                          // Bottom Timeline (Isolated ValueListenableBuilder)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 6),
                            child: ValueListenableBuilder<Duration>(
                              valueListenable: notifier.positionNotifier,
                              builder: (_, pos, _) {
                                final dur = notifier.durationNotifier.value;
                                final maxMs = dur.inMilliseconds
                                    .clamp(1, 1 << 31)
                                    .toDouble();
                                final curMs = pos.inMilliseconds
                                    .toDouble()
                                    .clamp(0.0, maxMs);
                                return Row(
                                  children: [
                                    Text(_fmt(pos),
                                        style: const TextStyle(
                                            fontSize: 12, color: Colors.white)),
                                    Expanded(
                                      child: Slider(
                                        value: curMs,
                                        max: maxMs,
                                        activeColor: Colors.cyanAccent,
                                        inactiveColor: Colors.white30,
                                        onChanged: (v) {
                                          _scheduleHudHide();
                                          notifier.seek(Duration(
                                              milliseconds: v.round()));
                                        },
                                      ),
                                    ),
                                    Text(_fmt(dur),
                                        style: const TextStyle(
                                            fontSize: 12, color: Colors.white)),
                                  ],
                                );
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}