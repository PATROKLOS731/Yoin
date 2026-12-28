import 'dart:math' as math;
import 'dart:ui';
import 'package:material_ui/material_ui.dart';
import '../core/theme/yoin_visual_settings.dart';
import '../engine/folder_scanner.dart';
import '../engine/media_name_cleaner.dart';
import '../engine/yoin_audio_fft.dart';
import 'track_thumbnail.dart';
import 'yoin_tactile_chrome.dart';

class YoinDesktopPlayerStage extends StatefulWidget {
  const YoinDesktopPlayerStage({
    super.key,
    required this.track,
    required this.title,
    required this.subtitle,
    required this.artBytes,
    required this.isPlaying,
    required this.accent,
    required this.secondaryAccent,
    required this.visual,
    required this.queue,
    required this.currentIndex,
    required this.onSelectQueueIndex,
    required this.lyricsWidget,
  });

  final YoinTrack track;
  final String title;
  final String subtitle;
  final dynamic artBytes;
  final bool isPlaying;
  final Color accent;
  final Color secondaryAccent;
  final YoinVisualSettings visual;
  final List<YoinTrack> queue;
  final int currentIndex;
  final ValueChanged<int> onSelectQueueIndex;
  final Widget lyricsWidget;

  @override
  State<YoinDesktopPlayerStage> createState() => _YoinDesktopPlayerStageState();
}

class _YoinDesktopPlayerStageState extends State<YoinDesktopPlayerStage>
    with SingleTickerProviderStateMixin {
  bool _showLyrics = false;
  bool _panelHidden = false;
  late final AnimationController _anim;

  @override
  void initState() {
    super.initState();
    YoinAudioFft.instance.attach(isPlaying: widget.isPlaying);
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
  }

  @override
  void didUpdateWidget(covariant YoinDesktopPlayerStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying) {
      YoinAudioFft.instance.setPlaying(widget.isPlaying);
    }
  }

  @override
  void dispose() {
    YoinAudioFft.instance.detach();
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spec = YoinHardwareSpec.of(
      widget.visual,
      widget.accent,
      [widget.accent, widget.secondaryAccent],
    );
    final isMono = widget.visual.isMonolith;

    return LayoutBuilder(
      builder: (context, box) {
        final artSize = math.min(
          _panelHidden ? box.maxWidth * 0.44 : box.maxWidth * 0.34,
          box.maxHeight * 0.62,
        ).clamp(180.0, 460.0);

        return Stack(
          children: [
            Row(
              children: [
                Expanded(
                  flex: _panelHidden ? 1 : 5,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: artSize,
                        height: artSize,
                        decoration: BoxDecoration(
                          color: Colors.black,
                          borderRadius: BorderRadius.circular(isMono ? 0 : 12),
                          border: Border.all(
                            color: isMono
                                ? Colors.white.withValues(alpha: 0.55)
                                : spec.accent.withValues(alpha: 0.55),
                            width: isMono ? 1.4 : 1.1,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: widget.artBytes != null
                            ? Image.memory(
                                widget.artBytes!,
                                fit: BoxFit.cover,
                                gaplessPlayback: true,
                              )
                            : TrackThumbnail(
                                track: widget.track,
                                size: artSize,
                                radius: 0,
                              ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: artSize,
                        height: 36,
                        child: AnimatedBuilder(
                          animation: Listenable.merge([_anim, YoinAudioFft.instance]),
                          builder: (_, _) {
                            final fft = YoinAudioFft.instance;
                            const n = 36;
                            final phase = _anim.value * 2 * math.pi;
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: List.generate(n, (i) {
                                final bIdx = (i * (YoinAudioFft.bandCount - 1) / (n - 1)).round();
                                final liveVal = fft.isLive ? fft.bands[bIdx] : 0.0;
                                final fallback = widget.isPlaying
                                    ? (0.25 + 0.65 * (0.5 + 0.5 * math.sin(phase + i * 0.35)))
                                    : 0.08;
                                final lvl = (liveVal > 0.01 ? liveVal : fallback).clamp(0.06, 1.0);
                                return Expanded(
                                  child: Container(
                                    height: (lvl * 34).clamp(3, 34),
                                    margin: const EdgeInsets.symmetric(horizontal: 1),
                                    color: isMono
                                        ? Colors.white.withValues(alpha: i < n * 0.45 ? 0.95 : 0.38)
                                        : Color.lerp(spec.accent, spec.secondary, i / (n - 1))!,
                                  ),
                                );
                              }),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                if (!_panelHidden) ...[
                  const SizedBox(width: 22),
                  Expanded(
                    flex: 6,
                    child: ClipRect(
                      child: BackdropFilter(
                        filter: ImageFilter.blur(
                          sigmaX: isMono ? 0 : 18,
                          sigmaY: isMono ? 0 : 18,
                        ),
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: isMono ? 0.92 : 0.55),
                            borderRadius: BorderRadius.circular(isMono ? 0 : 14),
                            border: Border.all(
                              color: isMono
                                  ? Colors.white.withValues(alpha: 0.35)
                                  : spec.accent.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Column(
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
                                child: Row(
                                  children: [
                                    ChoiceChip(
                                      label: const Text('LYRICS'),
                                      selected: _showLyrics,
                                      onSelected: (_) => setState(() => _showLyrics = true),
                                    ),
                                    const SizedBox(width: 8),
                                    ChoiceChip(
                                      label: Text('UP NEXT (${widget.queue.length})'),
                                      selected: !_showLyrics,
                                      onSelected: (_) => setState(() => _showLyrics = false),
                                    ),
                                    const Spacer(),
                                    IconButton(
                                      tooltip: 'Close Right Panel (Art Only)',
                                      onPressed: () => setState(() => _panelHidden = true),
                                      icon: const Icon(Icons.close_rounded, size: 18),
                                    ),
                                  ],
                                ),
                              ),
                              const Divider(height: 1),
                              Expanded(
                                child: _showLyrics
                                    ? widget.lyricsWidget
                                    : ListView.builder(
                                        itemCount: widget.queue.length,
                                        itemBuilder: (_, i) {
                                          final t = widget.queue[i];
                                          final active = i == widget.currentIndex;
                                          final parsed = MediaNameCleaner.parse(t.title);
                                          return ListTile(
                                            dense: true,
                                            selected: active,
                                            onTap: () => widget.onSelectQueueIndex(i),
                                            leading: Text(
                                              '${i + 1}'.padLeft(2, '0'),
                                              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                                            ),
                                            title: Text(
                                              t.artistOverride != null ? t.title : parsed.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontWeight: active ? FontWeight.w900 : FontWeight.w600,
                                                color: active ? spec.accent : Colors.white,
                                              ),
                                            ),
                                            subtitle: Text(
                                              t.artistOverride ?? parsed.artist ?? t.extension,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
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
                  ),
                ],
              ],
            ),
            if (_panelHidden)
              Positioned(
                top: 10,
                right: 12,
                child: OutlinedButton.icon(
                  onPressed: () => setState(() => _panelHidden = false),
                  icon: const Icon(Icons.queue_music_rounded, size: 16),
                  label: const Text(
                    'PANEL',
                    style: TextStyle(fontFamily: 'monospace', fontSize: 11, fontWeight: FontWeight.w800),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: isMono ? Colors.white : spec.accent,
                    backgroundColor: Colors.black.withValues(alpha: 0.72),
                    side: BorderSide(
                      color: (isMono ? Colors.white : spec.accent).withValues(alpha: 0.65),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
