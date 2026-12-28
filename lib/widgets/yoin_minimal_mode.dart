import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../core/theme/yoin_visual_settings.dart';
import '../engine/folder_scanner.dart';
import '../engine/media_name_cleaner.dart';
import '../features/lyrics/lyrics_engine.dart';
import 'track_thumbnail.dart';

class YoinMinimalPalette {
  static const Color bg = Color(0xFF08080A);
  static const Color surface = Color(0xFF0F0F13);
  static const Color surfaceHover = Color(0xFF16161C);
  static const Color border = Color(0xFF1F1F26);
  static const Color ink = Color(0xFFEBEBF0);
  static const Color muted = Color(0xFF7B7B86);
  static const Color dim = Color(0xFF45454E);
}

String _fmtMinDur(Duration d) {
  if (d <= Duration.zero) return '0:00';
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

/// Master toggle card shown in both full Settings and Minimal Settings.
class YoinMinimalModeCard extends ConsumerWidget {
  const YoinMinimalModeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final enabled = visual.minimalMode;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: enabled
            ? YoinMinimalPalette.surface
            : Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(enabled ? 8 : 14),
        border: Border.all(
          color: enabled
              ? YoinMinimalPalette.ink.withValues(alpha: 0.28)
              : Colors.white.withValues(alpha: 0.14),
          width: 1.0,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: enabled
                  ? YoinMinimalPalette.ink.withValues(alpha: 0.10)
                  : Colors.white.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: Colors.white.withValues(alpha: enabled ? 0.22 : 0.10),
              ),
            ),
            child: Icon(
              enabled
                  ? Icons.nights_stay_rounded
                  : Icons.filter_b_and_w_rounded,
              size: 18,
              color: YoinMinimalPalette.ink,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Minimalistic Mode',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: YoinMinimalPalette.ink,
                    letterSpacing: 0.1,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  enabled
                      ? 'Silent theme active · Basic playback only · Shaders & FX off'
                      : 'Switch entire player to a silent minimal theme with basic controls only',
                  style: const TextStyle(
                    fontSize: 12,
                    color: YoinMinimalPalette.muted,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Switch.adaptive(
            value: enabled,
            activeTrackColor: YoinMinimalPalette.ink.withValues(alpha: 0.35),
            activeThumbColor: YoinMinimalPalette.ink,
            onChanged: (v) {
              HapticFeedback.selectionClick();
              ref.read(yoinVisualSettingsProvider.notifier).setMinimalMode(v);
            },
          ),
        ],
      ),
    );
  }
}

/// Complete Minimal Settings View (replaces heavy settings sections when Minimal Mode is ON).
class YoinMinimalSettingsView extends ConsumerWidget {
  const YoinMinimalSettingsView({
    super.key,
    required this.embedded,
    required this.clearingCache,
    required this.onRescan,
    required this.onClearCache,
    required this.onExportBackup,
    required this.onRestoreBackup,
  });

  final bool embedded;
  final bool clearingCache;
  final VoidCallback onRescan;
  final VoidCallback onClearCache;
  final VoidCallback onExportBackup;
  final VoidCallback onRestoreBackup;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final content = ListView(
      padding: EdgeInsets.fromLTRB(
        20,
        embedded ? 16 : 12,
        20,
        MediaQuery.paddingOf(context).bottom + 120,
      ),
      children: [
        if (embedded) ...[
          const Padding(
            padding: EdgeInsets.only(bottom: 14),
            child: Text(
              'Settings',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: YoinMinimalPalette.ink,
                letterSpacing: -0.2,
              ),
            ),
          ),
        ],
        const YoinMinimalModeCard(),
        const SizedBox(height: 22),
        const _MinimalSectionLabel('BASIC LIBRARY'),
        const SizedBox(height: 8),
        _MinimalSettingTile(
          icon: Icons.refresh_rounded,
          title: 'Rescan Local Folders',
          subtitle: 'Refresh audio files from your offline folders',
          onTap: onRescan,
        ),
        const SizedBox(height: 8),
        _MinimalSettingTile(
          icon: Icons.cleaning_services_outlined,
          title: clearingCache ? 'Clearing Cache...' : 'Clear Cache',
          subtitle: 'Remove temporary cached files',
          onTap: clearingCache ? null : onClearCache,
        ),
        const SizedBox(height: 22),
        const _MinimalSectionLabel('BACKUP'),
        const SizedBox(height: 8),
        _MinimalSettingTile(
          icon: Icons.download_outlined,
          title: 'Export Backup',
          subtitle: 'Save playlists, favorites, and settings to file',
          onTap: onExportBackup,
        ),
        const SizedBox(height: 8),
        _MinimalSettingTile(
          icon: Icons.restore_rounded,
          title: 'Restore Backup',
          subtitle: 'Load a previously saved backup',
          onTap: onRestoreBackup,
        ),
      ],
    );

    if (embedded) {
      return ColoredBox(color: YoinMinimalPalette.bg, child: content);
    }
    return Scaffold(
      backgroundColor: YoinMinimalPalette.bg,
      appBar: AppBar(
        backgroundColor: YoinMinimalPalette.bg,
        elevation: 0,
        title: const Text(
          'Settings',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: YoinMinimalPalette.ink,
          ),
        ),
      ),
      body: content,
    );
  }
}

class _MinimalSectionLabel extends StatelessWidget {
  const _MinimalSectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontFamily: 'monospace',
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.4,
        color: YoinMinimalPalette.muted,
      ),
    );
  }
}

class _MinimalSettingTile extends StatelessWidget {
  const _MinimalSettingTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: YoinMinimalPalette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: YoinMinimalPalette.border),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Icon(icon, size: 18, color: YoinMinimalPalette.muted),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: YoinMinimalPalette.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: YoinMinimalPalette.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: YoinMinimalPalette.dim,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Whisper-quiet monochrome Desktop Shell (replaces studio chrome, shaders & FX when Minimal Mode is ON).
class YoinMinimalDesktopShell extends ConsumerWidget {
  const YoinMinimalDesktopShell({
    super.key,
    required this.titlebar,
    required this.tabIndex,
    required this.onSelectTab,
    required this.onOpenSearch,
    required this.onAddCustomFolder,
    required this.currentTrack,
    required this.artBytes,
    required this.isPlaying,
    required this.onTogglePlay,
    required this.onNext,
    required this.onPrev,
    required this.onExpandPlayer,
    required this.positionListenable,
    required this.durationListenable,
    required this.onSeek,
    required this.volumeStream,
    required this.initialVolume,
    required this.onVolumeChanged,
    required this.body,
  });

  final Widget titlebar;
  final int tabIndex;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onOpenSearch;
  final VoidCallback onAddCustomFolder;
  final YoinTrack? currentTrack;
  final Uint8List? artBytes;
  final bool isPlaying;
  final VoidCallback onTogglePlay;
  final VoidCallback onNext;
  final VoidCallback onPrev;
  final VoidCallback onExpandPlayer;
  final ValueListenable<Duration>? positionListenable;
  final ValueListenable<Duration>? durationListenable;
  final ValueChanged<Duration>? onSeek;
  final Stream<double>? volumeStream;
  final double initialVolume;
  final ValueChanged<double>? onVolumeChanged;
  final Widget body;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final effectiveTab = tabIndex == 0 ? 1 : tabIndex;

    return ColoredBox(
      color: YoinMinimalPalette.bg,
      child: Column(
        children: [
          titlebar,
          const Divider(height: 1, thickness: 1, color: YoinMinimalPalette.border),
          Expanded(
            child: Row(
              children: [
                // Minimal 184px Sidebar (Essentials Only)
                Container(
                  width: 184,
                  decoration: const BoxDecoration(
                    color: YoinMinimalPalette.bg,
                    border: Border(
                      right: BorderSide(color: YoinMinimalPalette.border),
                    ),
                  ),
                  padding: const EdgeInsets.fromLTRB(12, 16, 12, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          'YOIN  ·  SILENT',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.8,
                            color: YoinMinimalPalette.muted,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      _MinimalNavBtn(
                        icon: Icons.folder_outlined,
                        label: 'Folders',
                        selected: effectiveTab == 1,
                        onTap: () => onSelectTab(1),
                      ),
                      const SizedBox(height: 4),
                      _MinimalNavBtn(
                        icon: Icons.library_music_outlined,
                        label: 'Library',
                        selected: effectiveTab == 2,
                        onTap: () => onSelectTab(2),
                      ),
                      const SizedBox(height: 4),
                      _MinimalNavBtn(
                        icon: Icons.search_rounded,
                        label: 'Search',
                        selected: false,
                        onTap: onOpenSearch,
                      ),
                      const SizedBox(height: 4),
                      _MinimalNavBtn(
                        icon: Icons.settings_outlined,
                        label: 'Settings',
                        selected: effectiveTab == 3,
                        onTap: () => onSelectTab(3),
                      ),
                      const Spacer(),
                      _MinimalNavBtn(
                        icon: Icons.create_new_folder_outlined,
                        label: 'Add Folder',
                        selected: false,
                        onTap: onAddCustomFolder,
                      ),
                      const SizedBox(height: 4),
                      _MinimalNavBtn(
                        icon: Icons.auto_awesome_outlined,
                        label: 'Full Mode',
                        selected: false,
                        onTap: () => ref
                            .read(yoinVisualSettingsProvider.notifier)
                            .setMinimalMode(false),
                      ),
                    ],
                  ),
                ),
                Expanded(child: ClipRect(child: body)),
              ],
            ),
          ),
          if (currentTrack != null)
            _MinimalTransportDock(
              track: currentTrack!,
              artBytes: artBytes,
              isPlaying: isPlaying,
              onTogglePlay: onTogglePlay,
              onNext: onNext,
              onPrev: onPrev,
              onExpand: onExpandPlayer,
              positionListenable: positionListenable,
              durationListenable: durationListenable,
              onSeek: onSeek,
              volumeStream: volumeStream,
              initialVolume: initialVolume,
              onVolumeChanged: onVolumeChanged,
            ),
        ],
      ),
    );
  }
}

class _MinimalNavBtn extends StatelessWidget {
  const _MinimalNavBtn({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? YoinMinimalPalette.surface : Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        hoverColor: YoinMinimalPalette.surfaceHover,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(7),
            border: selected
                ? Border.all(color: YoinMinimalPalette.border)
                : null,
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: 16,
                color: selected
                    ? YoinMinimalPalette.ink
                    : YoinMinimalPalette.muted,
              ),
              const SizedBox(width: 10),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected
                      ? YoinMinimalPalette.ink
                      : YoinMinimalPalette.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MinimalTransportDock extends StatelessWidget {
  const _MinimalTransportDock({
    required this.track,
    required this.artBytes,
    required this.isPlaying,
    required this.onTogglePlay,
    required this.onNext,
    required this.onPrev,
    required this.onExpand,
    required this.positionListenable,
    required this.durationListenable,
    required this.onSeek,
    required this.volumeStream,
    required this.initialVolume,
    required this.onVolumeChanged,
  });

  final YoinTrack track;
  final Uint8List? artBytes;
  final bool isPlaying;
  final VoidCallback onTogglePlay;
  final VoidCallback onNext;
  final VoidCallback onPrev;
  final VoidCallback onExpand;
  final ValueListenable<Duration>? positionListenable;
  final ValueListenable<Duration>? durationListenable;
  final ValueChanged<Duration>? onSeek;
  final Stream<double>? volumeStream;
  final double initialVolume;
  final ValueChanged<double>? onVolumeChanged;

  @override
  Widget build(BuildContext context) {
    final parsed = MediaNameCleaner.parse(
      track.title,
      knownArtist: track.artistOverride,
    );
    final title = track.artistOverride != null ? track.title : parsed.title;
    final artist = track.artistOverride ?? parsed.artist ?? 'Offline';

    return Container(
      color: YoinMinimalPalette.surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (positionListenable != null && durationListenable != null)
            _MinimalHairlineProgress(
              positionListenable: positionListenable!,
              durationListenable: durationListenable!,
              onSeek: onSeek,
              height: 3.0,
            )
          else
            const Divider(
                height: 1, thickness: 1, color: YoinMinimalPalette.border),
          SizedBox(
            height: 66,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(
                children: [
                  // Track info (tap to open Minimal Full Player)
                  Expanded(
                    flex: 4,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onExpand,
                        child: Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: YoinMinimalPalette.bg,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                    color: YoinMinimalPalette.border),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: artBytes != null
                                  ? Image.memory(
                                      artBytes!,
                                      fit: BoxFit.cover,
                                      gaplessPlayback: true,
                                    )
                                  : TrackThumbnail(
                                      track: track,
                                      size: 40,
                                      radius: 4,
                                    ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: YoinMinimalPalette.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: YoinMinimalPalette.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Basic Transport: Prev · Play/Pause · Next
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        onPressed: onPrev,
                        icon: const Icon(Icons.skip_previous_rounded, size: 22),
                        color: YoinMinimalPalette.muted,
                        tooltip: 'Previous',
                      ),
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: onTogglePlay,
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: const BoxDecoration(
                            color: YoinMinimalPalette.ink,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            color: YoinMinimalPalette.bg,
                            size: 20,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        onPressed: onNext,
                        icon: const Icon(Icons.skip_next_rounded, size: 22),
                        color: YoinMinimalPalette.muted,
                        tooltip: 'Next',
                      ),
                    ],
                  ),

                  // Right: Time + Volume + Expand
                  Expanded(
                    flex: 4,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (positionListenable != null &&
                            durationListenable != null)
                          ValueListenableBuilder<Duration>(
                            valueListenable: positionListenable!,
                            builder: (_, pos, _) =>
                                ValueListenableBuilder<Duration>(
                              valueListenable: durationListenable!,
                              builder: (_, dur, _) => Text(
                                '${_fmtMinDur(pos)} / ${_fmtMinDur(dur)}',
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11,
                                  color: YoinMinimalPalette.muted,
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(width: 16),
                        if (volumeStream != null && onVolumeChanged != null)
                          SizedBox(
                            width: 96,
                            child: StreamBuilder<double>(
                              stream: volumeStream,
                              initialData: initialVolume,
                              builder: (_, snap) {
                                final vol =
                                    (snap.data ?? initialVolume).clamp(0.0, 100.0);
                                return SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    trackHeight: 2,
                                    thumbShape: const RoundSliderThumbShape(
                                        enabledThumbRadius: 4.5),
                                    overlayShape: const RoundSliderOverlayShape(
                                        overlayRadius: 10),
                                    activeTrackColor: YoinMinimalPalette.ink,
                                    inactiveTrackColor: YoinMinimalPalette.border,
                                    thumbColor: YoinMinimalPalette.ink,
                                  ),
                                  child: Slider(
                                    value: vol,
                                    min: 0,
                                    max: 100,
                                    onChanged: onVolumeChanged,
                                  ),
                                );
                              },
                            ),
                          ),
                        const SizedBox(width: 4),
                        IconButton(
                          onPressed: onExpand,
                          icon: const Icon(Icons.open_in_full_rounded, size: 15),
                          color: YoinMinimalPalette.muted,
                          tooltip: 'Open Minimal Player',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Complete Silent Minimalist Full Player (Desktop & Mobile).
class YoinMinimalFullPlayer extends StatefulWidget {
  const YoinMinimalFullPlayer({
    super.key,
    required this.track,
    required this.title,
    required this.subtitle,
    required this.artBytes,
    required this.isPlaying,
    required this.queue,
    required this.currentIndex,
    required this.lyrics,
    required this.lyricsSynced,
    required this.positionListenable,
    required this.durationListenable,
    required this.volumeStream,
    required this.initialVolume,
    required this.onVolumeChanged,
    required this.onTogglePlay,
    required this.onNext,
    required this.onPrev,
    required this.onSeek,
    required this.onSelectQueueIndex,
    required this.onCollapse,
    required this.isDesktop,
  });

  final YoinTrack track;
  final String title;
  final String subtitle;
  final Uint8List? artBytes;
  final bool isPlaying;
  final List<YoinTrack> queue;
  final int currentIndex;
  final List<LyricLine> lyrics;
  final bool lyricsSynced;
  final ValueListenable<Duration> positionListenable;
  final ValueListenable<Duration> durationListenable;
  final Stream<double> volumeStream;
  final double initialVolume;
  final ValueChanged<double> onVolumeChanged;
  final VoidCallback onTogglePlay;
  final VoidCallback onNext;
  final VoidCallback onPrev;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<int> onSelectQueueIndex;
  final VoidCallback onCollapse;
  final bool isDesktop;

  @override
  State<YoinMinimalFullPlayer> createState() => _YoinMinimalFullPlayerState();
}

enum _MinimalSideTab { none, lyrics, queue }

class _YoinMinimalFullPlayerState extends State<YoinMinimalFullPlayer> {
  _MinimalSideTab _sideTab = _MinimalSideTab.none;
  final ScrollController _lyricsScroll = ScrollController();
  int _lastActiveLyricIdx = -1;

  @override
  void dispose() {
    _lyricsScroll.dispose();
    super.dispose();
  }

  void _toggleTab(_MinimalSideTab tab) {
    setState(() {
      _sideTab = _sideTab == tab ? _MinimalSideTab.none : tab;
    });
  }

  int _activeLyricIndex(Duration pos) {
    final list = widget.lyrics;
    if (list.isEmpty || !widget.lyricsSynced) return -1;
    var active = -1;
    for (var i = 0; i < list.length; i++) {
      if (list[i].start <= pos) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final showSplit = widget.isDesktop && _sideTab != _MinimalSideTab.none;
    final artDim = widget.isDesktop
        ? (screen.height * 0.42).clamp(220.0, 340.0)
        : (screen.width * 0.72).clamp(210.0, 310.0);

    return ColoredBox(
      color: YoinMinimalPalette.bg,
      child: SafeArea(
        child: Column(
          children: [
            // Quiet Top Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: widget.onCollapse,
                    icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 24),
                    color: YoinMinimalPalette.muted,
                    tooltip: 'Close (Esc)',
                  ),
                  const SizedBox(width: 8),
                  Text(
                    widget.queue.isNotEmpty
                        ? '${widget.currentIndex + 1} / ${widget.queue.length}'
                        : 'SILENT',
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      letterSpacing: 1.2,
                      color: YoinMinimalPalette.muted,
                    ),
                  ),
                  const Spacer(),
                  _MinimalTextPill(
                    label: 'LYRICS',
                    active: _sideTab == _MinimalSideTab.lyrics,
                    onTap: () => _toggleTab(_MinimalSideTab.lyrics),
                  ),
                  const SizedBox(width: 8),
                  _MinimalTextPill(
                    label: 'QUEUE',
                    active: _sideTab == _MinimalSideTab.queue,
                    onTap: () => _toggleTab(_MinimalSideTab.queue),
                  ),
                ],
              ),
            ),

            // Main Silent Stage
            Expanded(
              child: showSplit
                  ? Row(
                      children: [
                        Expanded(
                          flex: 5,
                          child: _buildCorePlayer(context, artDim),
                        ),
                        const VerticalDivider(
                          width: 1,
                          thickness: 1,
                          color: YoinMinimalPalette.border,
                        ),
                        Expanded(
                          flex: 5,
                          child: _buildSidePanel(),
                        ),
                      ],
                    )
                  : (!widget.isDesktop && _sideTab != _MinimalSideTab.none)
                      ? Column(
                          children: [
                            Expanded(child: _buildSidePanel()),
                            const Divider(
                              height: 1,
                              color: YoinMinimalPalette.border,
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                                vertical: 14,
                              ),
                              child: _buildBasicControls(context, compact: true),
                            ),
                          ],
                        )
                      : _buildCorePlayer(context, artDim),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCorePlayer(BuildContext context, double artDim) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Flat, shadowless, dead-quiet artwork frame
              Container(
                width: artDim,
                height: artDim,
                decoration: BoxDecoration(
                  color: YoinMinimalPalette.surface,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: YoinMinimalPalette.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: widget.artBytes != null
                    ? Image.memory(
                        widget.artBytes!,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                      )
                    : const Center(
                        child: Icon(
                          Icons.music_note_rounded,
                          size: 48,
                          color: YoinMinimalPalette.dim,
                        ),
                      ),
              ),
              const SizedBox(height: 28),
              Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: YoinMinimalPalette.ink,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                widget.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13.5,
                  color: YoinMinimalPalette.muted,
                ),
              ),
              const SizedBox(height: 28),
              _buildBasicControls(context, compact: false),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBasicControls(BuildContext context, {required bool compact}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _MinimalHairlineProgress(
          positionListenable: widget.positionListenable,
          durationListenable: widget.durationListenable,
          onSeek: widget.onSeek,
          height: 3.0,
          showLabels: true,
        ),
        SizedBox(height: compact ? 14 : 22),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              onPressed: widget.onPrev,
              icon: const Icon(Icons.skip_previous_rounded, size: 28),
              color: YoinMinimalPalette.muted,
            ),
            const SizedBox(width: 24),
            InkWell(
              onTap: widget.onTogglePlay,
              borderRadius: BorderRadius.circular(30),
              child: Container(
                width: compact ? 48 : 56,
                height: compact ? 48 : 56,
                decoration: const BoxDecoration(
                  color: YoinMinimalPalette.ink,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  widget.isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  color: YoinMinimalPalette.bg,
                  size: compact ? 26 : 30,
                ),
              ),
            ),
            const SizedBox(width: 24),
            IconButton(
              onPressed: widget.onNext,
              icon: const Icon(Icons.skip_next_rounded, size: 28),
              color: YoinMinimalPalette.muted,
            ),
          ],
        ),
        if (widget.isDesktop && !compact) ...[
          const SizedBox(height: 20),
          SizedBox(
            width: 170,
            child: StreamBuilder<double>(
              stream: widget.volumeStream,
              initialData: widget.initialVolume,
              builder: (_, snap) {
                final vol =
                    (snap.data ?? widget.initialVolume).clamp(0.0, 100.0);
                return Row(
                  children: [
                    Icon(
                      vol <= 1
                          ? Icons.volume_off_rounded
                          : Icons.volume_down_rounded,
                      size: 16,
                      color: YoinMinimalPalette.dim,
                    ),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 2,
                          thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 4.5),
                          overlayShape:
                              const RoundSliderOverlayShape(overlayRadius: 10),
                          activeTrackColor: YoinMinimalPalette.muted,
                          inactiveTrackColor: YoinMinimalPalette.border,
                          thumbColor: YoinMinimalPalette.ink,
                        ),
                        child: Slider(
                          value: vol,
                          min: 0,
                          max: 100,
                          onChanged: widget.onVolumeChanged,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSidePanel() {
    if (_sideTab == _MinimalSideTab.queue) {
      return ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        itemCount: widget.queue.length,
        itemBuilder: (_, i) {
          final t = widget.queue[i];
          final active = i == widget.currentIndex;
          final parsed = MediaNameCleaner.parse(
            t.title,
            knownArtist: t.artistOverride,
          );
          final label = t.artistOverride != null ? t.title : parsed.title;
          return InkWell(
            onTap: () => widget.onSelectQueueIndex(i),
            borderRadius: BorderRadius.circular(6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: active ? YoinMinimalPalette.surface : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 24,
                    child: active
                        ? const Icon(
                            Icons.play_arrow_rounded,
                            size: 14,
                            color: YoinMinimalPalette.ink,
                          )
                        : Text(
                            '${i + 1}',
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              color: YoinMinimalPalette.dim,
                            ),
                          ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                        color: active
                            ? YoinMinimalPalette.ink
                            : YoinMinimalPalette.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    }

    // Silent Plain Lyrics View
    if (widget.lyrics.isEmpty) {
      return const Center(
        child: Text(
          'No lyrics cached',
          style: TextStyle(fontSize: 13, color: YoinMinimalPalette.muted),
        ),
      );
    }

    return ValueListenableBuilder<Duration>(
      valueListenable: widget.positionListenable,
      builder: (_, pos, _) {
        final activeIdx = _activeLyricIndex(pos);
        if (activeIdx >= 0 &&
            activeIdx != _lastActiveLyricIdx &&
            _lyricsScroll.hasClients) {
          _lastActiveLyricIdx = activeIdx;
          final target = (activeIdx * 42.0 - 120.0)
              .clamp(0.0, _lyricsScroll.position.maxScrollExtent);
          _lyricsScroll.animateTo(
            target,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOut,
          );
        }

        return ListView.builder(
          controller: _lyricsScroll,
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 32),
          itemCount: widget.lyrics.length,
          itemBuilder: (_, i) {
            final line = widget.lyrics[i];
            final active = i == activeIdx;
            return GestureDetector(
              onTap: widget.lyricsSynced
                  ? () => widget.onSeek(line.start)
                  : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  line.text,
                  style: TextStyle(
                    fontSize: active ? 18 : 15,
                    height: 1.45,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                    color: active
                        ? YoinMinimalPalette.ink
                        : YoinMinimalPalette.dim,
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _MinimalTextPill extends StatelessWidget {
  const _MinimalTextPill({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? YoinMinimalPalette.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: active
                ? YoinMinimalPalette.ink.withValues(alpha: 0.35)
                : YoinMinimalPalette.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.0,
            color:
                active ? YoinMinimalPalette.ink : YoinMinimalPalette.muted,
          ),
        ),
      ),
    );
  }
}

class _MinimalHairlineProgress extends StatelessWidget {
  const _MinimalHairlineProgress({
    required this.positionListenable,
    required this.durationListenable,
    required this.onSeek,
    this.height = 3.0,
    this.showLabels = false,
  });

  final ValueListenable<Duration> positionListenable;
  final ValueListenable<Duration> durationListenable;
  final ValueChanged<Duration>? onSeek;
  final double height;
  final bool showLabels;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Duration>(
      valueListenable: positionListenable,
      builder: (_, pos, _) => ValueListenableBuilder<Duration>(
        valueListenable: durationListenable,
        builder: (_, dur, _) {
          final maxMs = dur.inMilliseconds > 0 ? dur.inMilliseconds : 1;
          final curMs = pos.inMilliseconds.clamp(0, maxMs);
          final frac = (curMs / maxMs).clamp(0.0, 1.0);

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LayoutBuilder(
                builder: (_, box) {
                  void seekAt(double dx) {
                    if (onSeek == null || dur <= Duration.zero) return;
                    final f = (dx / box.maxWidth).clamp(0.0, 1.0);
                    onSeek!(Duration(milliseconds: (maxMs * f).round()));
                  }

                  return MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (d) => seekAt(d.localPosition.dx),
                      onHorizontalDragUpdate: (d) => seekAt(d.localPosition.dx),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                            vertical: showLabels ? 8 : 2),
                        child: Container(
                          height: height,
                          width: double.infinity,
                          color: YoinMinimalPalette.border,
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: frac,
                            child: Container(
                              height: height,
                              color: YoinMinimalPalette.ink,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              if (showLabels)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _fmtMinDur(pos),
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        color: YoinMinimalPalette.muted,
                      ),
                    ),
                    Text(
                      _fmtMinDur(dur),
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        color: YoinMinimalPalette.muted,
                      ),
                    ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}
