import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/yoin_theme.dart';
import '../../core/theme/yoin_visual_settings.dart';
import '../../engine/media_name_cleaner.dart';
import '../../engine/yoin_player.dart';
import '../../engine/yoin_shake_bridge.dart';
import '../../widgets/marquee_text.dart';
import '../../widgets/yoin_skin_studio.dart';
import '../lyrics/lyrics_engine.dart';

class DriveModeScreen extends ConsumerStatefulWidget {
  const DriveModeScreen({super.key});

  @override
  ConsumerState<DriveModeScreen> createState() => _DriveModeScreenState();
}

class _DriveModeScreenState extends ConsumerState<DriveModeScreen> {
  StreamSubscription<void>? _shakeSub;
  String? _hudBanner;
  Timer? _hudTimer;

  @override
  void initState() {
    super.initState();
    YoinShakeBridge.driveModeOpen = true;
    unawaited(YoinShakeBridge.setKeepScreenOn(true));
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncShakeListener());
  }

  void _syncShakeListener() {
    _shakeSub?.cancel();
    _shakeSub = null;
    if (!mounted) return;
    final cfg = ref.read(shakeSettingsProvider);
    if (!cfg.driveShakeEnabled) return;

    _shakeSub = YoinShakeBridge.shakeStream(cfg.sensitivity).listen((_) {
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      ref.read(yoinPlayerProvider.notifier).next();
      _flashHud('SHAKE → NEXT TRACK');
    });
  }

  void _flashHud(String msg) {
    _hudTimer?.cancel();
    if (!mounted) return;
    setState(() => _hudBanner = msg);
    _hudTimer = Timer(const Duration(milliseconds: 1100), () {
      if (mounted) setState(() => _hudBanner = null);
    });
  }

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  void dispose() {
    YoinShakeBridge.driveModeOpen = false;
    _shakeSub?.cancel();
    _hudTimer?.cancel();
    unawaited(YoinShakeBridge.setKeepScreenOn(false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<ShakeConfig>(shakeSettingsProvider, (prev, next) {
      if (prev?.driveShakeEnabled != next.driveShakeEnabled ||
          prev?.sensitivity != next.sensitivity) {
        _syncShakeListener();
      }
    });

    final state = ref.watch(yoinPlayerProvider);
    final notifier = ref.read(yoinPlayerProvider.notifier);
    final visual = ref.watch(yoinVisualSettingsProvider);
    final shakeCfg = ref.watch(shakeSettingsProvider);
    final shakeNotif = ref.read(shakeSettingsProvider.notifier);

    final accent = YoinTheme.skinAccent(visual, state.shaderColors);
    final ctrlR = visual.isMonolith ? 0.0 : (visual.isHifi ? 14.0 : 28.0);
    final track = state.currentTrack;

    String title = 'Nothing Playing';
    String artist = 'Pick any song in Yoin';
    if (track != null) {
      final parsed = MediaNameCleaner.parse(track.title);
      title = state.activeOverride?.customTitle ??
          (track.artistOverride != null ? track.title : parsed.title);
      artist = state.activeOverride?.customArtist ??
          track.artistOverride ??
          parsed.artist ??
          track.extension;
    }

    return Scaffold(
      backgroundColor: yoinSkinBaseBg(visual),
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                // Top Cockpit Bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: () {
                          HapticFeedback.lightImpact();
                          Navigator.pop(context);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(ctrlR),
                            border: Border.all(
                                color: Colors.white.withValues(alpha: 0.2)),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.close_rounded,
                                  color: Colors.white, size: 20),
                              SizedBox(width: 6),
                              Text(
                                'EXIT',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const Spacer(),
                      // Shake-to-Skip Toggle Pill
                      GestureDetector(
                        onTap: () {
                          HapticFeedback.mediumImpact();
                          final nextVal = !shakeCfg.driveShakeEnabled;
                          shakeNotif.setDriveShake(nextVal);
                          _flashHud(nextVal
                              ? 'SHAKE-TO-SKIP ON (${shakeCfg.sensitivity.shortLabel})'
                              : 'SHAKE-TO-SKIP OFF');
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: shakeCfg.driveShakeEnabled
                                ? accent.withValues(alpha: 0.22)
                                : Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(ctrlR),
                            border: Border.all(
                              color: shakeCfg.driveShakeEnabled
                                  ? accent
                                  : Colors.white.withValues(alpha: 0.2),
                              width: 1.4,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.vibration_rounded,
                                size: 18,
                                color: shakeCfg.driveShakeEnabled
                                    ? accent
                                    : Colors.white54,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                shakeCfg.driveShakeEnabled
                                    ? 'SHAKE: ${shakeCfg.sensitivity.shortLabel}'
                                    : 'SHAKE: OFF',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w900,
                                  color: shakeCfg.driveShakeEnabled
                                      ? accent
                                      : Colors.white60,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Giant Gesture Deck (Swipe Left = Next, Swipe Right = Prev, Double-Tap = Favorite)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onDoubleTap: () {
                      if (track == null) return;
                      HapticFeedback.heavyImpact();
                      notifier.toggleFavoriteCurrent();
                      _flashHud(state.isFavorite
                          ? 'REMOVED FAVORITE'
                          : 'ADDED TO FAVORITES');
                    },
                    onHorizontalDragEnd: (details) {
                      final vx = details.primaryVelocity ?? 0;
                      if (vx < -280) {
                        HapticFeedback.heavyImpact();
                        notifier.next();
                        _flashHud('SWIPE → NEXT');
                      } else if (vx > 280) {
                        HapticFeedback.heavyImpact();
                        notifier.previous();
                        _flashHud('SWIPE → PREVIOUS');
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 22),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          // High-Contrast 5-Skin Album Cover
                          Container(
                            width: 190,
                            height: 190,
                            decoration: visual.isCyber
                                ? ShapeDecoration(
                                    color: const Color(0xFF070E1F),
                                    shape: const BeveledRectangleBorder(
                                      borderRadius: BorderRadius.only(
                                        topLeft: Radius.circular(20),
                                        bottomRight: Radius.circular(20),
                                      ),
                                      side: BorderSide(
                                        color: YoinTheme.cyberCyan,
                                        width: 2.0,
                                      ),
                                    ),
                                    shadows: [
                                      BoxShadow(
                                        color: YoinTheme.cyberMagenta
                                            .withValues(alpha: 0.36),
                                        blurRadius: 20,
                                      ),
                                    ],
                                  )
                                : BoxDecoration(
                                    shape: visual.isWarm
                                        ? BoxShape.circle
                                        : BoxShape.rectangle,
                                    borderRadius: visual.isWarm
                                        ? null
                                        : BorderRadius.circular(
                                            visual.isMonolith
                                                ? 0
                                                : (visual.isHifi ? 12 : 24),
                                          ),
                                    border: Border.all(
                                      color: visual.isWarm
                                          ? YoinTheme.warmBrass
                                          : accent,
                                      width: 2,
                                    ),
                                    color: const Color(0xFF11141E),
                                  ),
                            clipBehavior: Clip.antiAlias,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                state.currentArtBytes != null
                                    ? Image.memory(
                                        state.currentArtBytes!,
                                        fit: BoxFit.cover,
                                        gaplessPlayback: true,
                                      )
                                    : Icon(Icons.music_note_rounded,
                                        size: 74, color: accent),
                                if (visual.isWarm)
                                  Center(
                                    child: Container(
                                      width: 26,
                                      height: 26,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: const Color(0xFF140F0B),
                                        border: Border.all(
                                          color: YoinTheme.warmBrass,
                                          width: 2.2,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 22),

                          // Giant Title
                          YoinMarqueeText(
                            text: (visual.isMonolith || visual.isCyber)
                                ? title.toUpperCase()
                                : title,
                            style: const TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.4,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            artist.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: accent,
                            ),
                          ),
                          const SizedBox(height: 12),

                          // Live Synced Lyric Line (for quick glance)
                          if (state.lyrics.isNotEmpty && state.lyricsSynced)
                            ValueListenableBuilder<Duration>(
                              valueListenable: notifier.positionNotifier,
                              builder: (_, pos, _) {
                                final effMs =
                                    pos.inMilliseconds + state.lyricsOffsetMs;
                                final idx = LyricsEngine.activeIndexFor(
                                  state.lyrics,
                                  Duration(milliseconds: effMs < 0 ? 0 : effMs),
                                );
                                final line =
                                    idx >= 0 ? state.lyrics[idx].text : '';
                                return Text(
                                  line,
                                  maxLines: 2,
                                  textAlign: TextAlign.center,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white.withValues(alpha: 0.72),
                                  ),
                                );
                              },
                            )
                          else
                            Text(
                              'SWIPE LEFT / RIGHT TO SKIP  •  DOUBLE-TAP TO LIKE',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 10.5,
                                letterSpacing: 1.0,
                                color: Colors.white.withValues(alpha: 0.42),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),

                // High-Visibility Progress Bar
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: ValueListenableBuilder<Duration>(
                    valueListenable: notifier.durationNotifier,
                    builder: (_, dur, _) => ValueListenableBuilder<Duration>(
                      valueListenable: notifier.positionNotifier,
                      builder: (_, pos, _) {
                        final maxMs =
                            dur.inMilliseconds > 0 ? dur.inMilliseconds : 1;
                        final frac =
                            (pos.inMilliseconds / maxMs).clamp(0.0, 1.0);
                        return Column(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(
                                  visual.isMonolith ? 0 : 99),
                              child: LinearProgressIndicator(
                                value: frac,
                                minHeight: 8,
                                backgroundColor:
                                    Colors.white.withValues(alpha: 0.16),
                                valueColor: AlwaysStoppedAnimation(accent),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  _fmt(pos),
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white70,
                                  ),
                                ),
                                Text(
                                  _fmt(dur),
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white70,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),

                const SizedBox(height: 18),

                // Oversized Tactile Hardware Controls
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _BigDriveBtn(
                        size: 78,
                        radius: ctrlR,
                        bg: Colors.white.withValues(alpha: 0.12),
                        borderColor: Colors.white.withValues(alpha: 0.25),
                        icon: Icons.skip_previous_rounded,
                        iconColor: Colors.white,
                        iconSize: 40,
                        onTap: () {
                          HapticFeedback.heavyImpact();
                          notifier.previous();
                        },
                      ),
                      _BigDriveBtn(
                        size: 98,
                        radius: ctrlR,
                        bg: accent,
                        borderColor: accent,
                        icon: state.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        iconColor: Colors.black,
                        iconSize: 52,
                        onTap: () {
                          HapticFeedback.heavyImpact();
                          notifier.togglePlayPause();
                        },
                      ),
                      _BigDriveBtn(
                        size: 78,
                        radius: ctrlR,
                        bg: Colors.white.withValues(alpha: 0.12),
                        borderColor: Colors.white.withValues(alpha: 0.25),
                        icon: Icons.skip_next_rounded,
                        iconColor: Colors.white,
                        iconSize: 40,
                        onTap: () {
                          HapticFeedback.heavyImpact();
                          notifier.next();
                        },
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 18),

                // Bottom Cockpit Quick Actions
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: () {
                            if (track == null) return;
                            HapticFeedback.mediumImpact();
                            notifier.toggleFavoriteCurrent();
                          },
                          child: Container(
                            height: 52,
                            decoration: BoxDecoration(
                              color: state.isFavorite
                                  ? accent.withValues(alpha: 0.22)
                                  : Colors.white.withValues(alpha: 0.09),
                              borderRadius: BorderRadius.circular(ctrlR),
                              border: Border.all(
                                color: state.isFavorite
                                    ? accent
                                    : Colors.white.withValues(alpha: 0.2),
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  state.isFavorite
                                      ? Icons.favorite_rounded
                                      : Icons.favorite_border_rounded,
                                  color: state.isFavorite
                                      ? accent
                                      : Colors.white,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  state.isFavorite ? 'LIKED' : 'LIKE',
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontWeight: FontWeight.w900,
                                    color: state.isFavorite
                                        ? accent
                                        : Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            final nextSens = shakeCfg.sensitivity.next;
                            shakeNotif.setSensitivity(nextSens);
                            _flashHud('SHAKE SENSITIVITY: ${nextSens.shortLabel}');
                          },
                          child: Container(
                            height: 52,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.09),
                              borderRadius: BorderRadius.circular(ctrlR),
                              border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.2)),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.sensors_rounded, color: accent),
                                const SizedBox(width: 8),
                                Text(
                                  'SENS: ${shakeCfg.sensitivity.shortLabel}',
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontWeight: FontWeight.w900,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            // Animated Feedback HUD Banner
            IgnorePointer(
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 180),
                opacity: _hudBanner == null ? 0.0 : 1.0,
                child: Align(
                  alignment: const Alignment(0, -0.72),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 10),
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(ctrlR),
                    ),
                    child: Text(
                      _hudBanner ?? '',
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                        color: Colors.black,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BigDriveBtn extends StatelessWidget {
  const _BigDriveBtn({
    required this.size,
    required this.radius,
    required this.bg,
    required this.borderColor,
    required this.icon,
    required this.iconColor,
    required this.iconSize,
    required this.onTap,
  });

  final double size;
  final double radius;
  final Color bg;
  final Color borderColor;
  final IconData icon;
  final Color iconColor;
  final double iconSize;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: borderColor, width: 1.5),
        ),
        child: Icon(icon, color: iconColor, size: iconSize),
      ),
    );
  }
}