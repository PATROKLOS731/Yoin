import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import '../core/theme/yoin_visual_settings.dart';
import '../engine/folder_scanner.dart';
import '../engine/media_name_cleaner.dart';
import '../engine/yoin_audio_fft.dart';
import '../engine/yoin_player.dart';
import '../features/audio/sound_lab_sheet.dart';
import 'yoin_tactile_chrome.dart';
import 'yoin_theme_fx_overlay.dart';
import 'yoin_window_titlebar.dart';
import 'yoin_minimal_mode.dart';

class YoinDesktopShell extends ConsumerStatefulWidget {
  const YoinDesktopShell({
    super.key,
    required this.tabIndex,
    required this.onSelectTab,
    required this.visual,
    required this.accent,
    required this.shaderColors,
    required this.customFolders,
    required this.onAddCustomFolder,
    required this.onOpenSearch,
    required this.currentTrack,
    this.artBytes,
    required this.isPlaying,
    required this.onTogglePlay,
    required this.onNext,
    required this.onPrev,
    required this.onExpandPlayer,
    this.onCycleSkin,
    this.positionListenable,
    this.durationListenable,
    this.onSeek,
    this.isShuffle = false,
    this.repeatMode = PlaylistMode.none,
    this.isFavorite = false,
    this.onToggleShuffle,
    this.onCycleRepeat,
    this.onToggleFavorite,
    this.volumeStream,
    this.initialVolume = 100.0,
    this.onVolumeChanged,
    required this.body,
  });

  final int tabIndex;
  final ValueChanged<int> onSelectTab;
  final YoinVisualSettings visual;
  final Color accent;
  final List<Color> shaderColors;
  final List<String> customFolders;
  final VoidCallback onAddCustomFolder;
  final VoidCallback onOpenSearch;
  final YoinTrack? currentTrack;
  final Uint8List? artBytes;
  final bool isPlaying;
  final VoidCallback onTogglePlay;
  final VoidCallback onNext;
  final VoidCallback onPrev;
  final VoidCallback onExpandPlayer;
  final VoidCallback? onCycleSkin;
  final ValueListenable<Duration>? positionListenable;
  final ValueListenable<Duration>? durationListenable;
  final ValueChanged<Duration>? onSeek;
  final bool isShuffle;
  final PlaylistMode repeatMode;
  final bool isFavorite;
  final VoidCallback? onToggleShuffle;
  final VoidCallback? onCycleRepeat;
  final VoidCallback? onToggleFavorite;
  final Stream<double>? volumeStream;
  final double initialVolume;
  final ValueChanged<double>? onVolumeChanged;
  final Widget body;

  @override
  ConsumerState<YoinDesktopShell> createState() => _YoinDesktopShellState();
}

class _YoinDesktopShellState extends ConsumerState<YoinDesktopShell> {
  bool _railCollapsed = false;
  bool _queueDrawerOpen = false;

  void _openSoundLab(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 1080),
      builder: (_) => const SoundLabSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final playerState = ref.watch(yoinPlayerProvider);
    final playerNotifier = ref.read(yoinPlayerProvider.notifier);
    final spec = YoinHardwareSpec.of(
      widget.visual,
      widget.accent,
      widget.shaderColors,
    );
    final c1 = widget.visual.isEditorial && widget.shaderColors.isNotEmpty
        ? widget.shaderColors.first
        : spec.accent;
    final c2 = widget.visual.isEditorial && widget.shaderColors.length > 1
        ? widget.shaderColors[1]
        : spec.secondary;

    if (widget.visual.minimalMode) {
      return YoinMinimalDesktopShell(
        titlebar: YoinWindowTitlebar(
          spec: spec,
          trackTitle: widget.currentTrack?.title,
          isPlaying: widget.isPlaying,
        ),
        tabIndex: widget.tabIndex,
        onSelectTab: widget.onSelectTab,
        onOpenSearch: widget.onOpenSearch,
        onAddCustomFolder: widget.onAddCustomFolder,
        currentTrack: widget.currentTrack,
        artBytes: widget.artBytes,
        isPlaying: widget.isPlaying,
        onTogglePlay: widget.onTogglePlay,
        onNext: widget.onNext,
        onPrev: widget.onPrev,
        onExpandPlayer: widget.onExpandPlayer,
        positionListenable: widget.positionListenable,
        durationListenable: widget.durationListenable,
        onSeek: widget.onSeek,
        volumeStream: widget.volumeStream,
        initialVolume: widget.initialVolume,
        onVolumeChanged: widget.onVolumeChanged,
        body: widget.body,
      );
    }

    final screenW = MediaQuery.sizeOf(context).width;
    final showRightDrawer = _queueDrawerOpen && screenW >= 1060;

    return Stack(
      children: [
        // 1. Theme + Chameleon Ambient Backdrop
        Positioned.fill(
          child: YoinChameleonBackdrop(
            primary: c1,
            secondary: c2,
            isPlaying: widget.isPlaying,
            isMonolith: widget.visual.isMonolith,
          ),
        ),

        // 1b. Live RTX Theme FX Layer
        Positioned.fill(
          child: YoinThemeFxOverlay(
            visual: widget.visual,
            isPlaying: widget.isPlaying,
          ),
        ),

        // 2. Main 3-Pane Desktop Studio Frame
        Column(
          children: [
            YoinWindowTitlebar(
              spec: spec,
              trackTitle: widget.currentTrack?.title,
              isPlaying: widget.isPlaying,
            ),
            Expanded(
              child: Row(
                children: [
                  _StudioSidebar(
                    tabIndex: widget.tabIndex,
                    onSelectTab: widget.onSelectTab,
                    spec: spec,
                    collapsed: _railCollapsed,
                    onToggleCollapse: () =>
                        setState(() => _railCollapsed = !_railCollapsed),
                    customFolders: widget.customFolders,
                    onAddCustomFolder: widget.onAddCustomFolder,
                    onOpenSearch: widget.onOpenSearch,
                    onOpenSoundLab: () => _openSoundLab(context),
                    onOpenMiniDeck: () =>
                        YoinWindowController.instance.setMiniMode(true),
                    skinLabel: widget.visual.skinShortLabel,
                    onCycleSkin: widget.onCycleSkin,
                    telemetryBadge: playerState.audioTelemetry.compactBadge,
                    deviceLabel: playerState.audioTelemetry.deviceDescription,
                  ),
                  Expanded(
                    child: ClipRect(child: widget.body),
                  ),
                  if (showRightDrawer)
                    _StudioRightQueueDrawer(
                      spec: spec,
                      queue: playerState.queue,
                      currentIndex: playerState.currentIndex,
                      isPlaying: widget.isPlaying,
                      onClose: () => setState(() => _queueDrawerOpen = false),
                      onJump: (idx) => playerNotifier.jumpToQueueIndex(idx),
                      onRemove: (idx) => playerNotifier.removeFromQueue(idx),
                      onReorder: (o, n) => playerNotifier.reorderQueue(o, n),
                      onClearUpcoming: () => playerNotifier.clearUpcomingQueue(),
                    ),
                ],
              ),
            ),
            if (widget.currentTrack != null)
              _StudioTransportDock(
                track: widget.currentTrack!,
                artBytes: widget.artBytes,
                isPlaying: widget.isPlaying,
                spec: spec,
                telemetryBadge: playerState.audioTelemetry.compactBadge,
                dspActive: playerState.soundLab.isModified ||
                    playerState.soundLab.bitPerfectMode,
                isShuffle: widget.isShuffle,
                repeatMode: widget.repeatMode,
                isFavorite: widget.isFavorite,
                queueOpen: showRightDrawer,
                queueCount: playerState.queue.length,
                onTogglePlay: widget.onTogglePlay,
                onNext: widget.onNext,
                onPrev: widget.onPrev,
                onToggleShuffle: widget.onToggleShuffle,
                onCycleRepeat: widget.onCycleRepeat,
                onToggleFavorite: widget.onToggleFavorite,
                onExpand: widget.onExpandPlayer,
                onOpenSoundLab: () => _openSoundLab(context),
                onToggleQueueDrawer: () =>
                    setState(() => _queueDrawerOpen = !_queueDrawerOpen),
                onPopOutMiniDeck: () =>
                    YoinWindowController.instance.setMiniMode(true),
                positionListenable: widget.positionListenable,
                durationListenable: widget.durationListenable,
                onSeek: widget.onSeek,
                volumeStream: widget.volumeStream,
                initialVolume: widget.initialVolume,
                onVolumeChanged: widget.onVolumeChanged,
              ),
          ],
        ),
      ],
    );
  }
}

// =============================================================================
// LEFT COLLAPSIBLE STUDIO RAIL
// =============================================================================

class _StudioSidebar extends StatelessWidget {
  const _StudioSidebar({
    required this.tabIndex,
    required this.onSelectTab,
    required this.spec,
    required this.collapsed,
    required this.onToggleCollapse,
    required this.customFolders,
    required this.onAddCustomFolder,
    required this.onOpenSearch,
    required this.onOpenSoundLab,
    required this.onOpenMiniDeck,
    required this.skinLabel,
    required this.telemetryBadge,
    required this.deviceLabel,
    this.onCycleSkin,
  });

  final int tabIndex;
  final ValueChanged<int> onSelectTab;
  final YoinHardwareSpec spec;
  final bool collapsed;
  final VoidCallback onToggleCollapse;
  final List<String> customFolders;
  final VoidCallback onAddCustomFolder;
  final VoidCallback onOpenSearch;
  final VoidCallback onOpenSoundLab;
  final VoidCallback onOpenMiniDeck;
  final String skinLabel;
  final String telemetryBadge;
  final String deviceLabel;
  final VoidCallback? onCycleSkin;

  @override
  Widget build(BuildContext context) {
    final navItems = [
      (Icons.home_rounded, spec.uppercaseHeaders ? 'HOME' : 'Home'),
      (Icons.folder_rounded, spec.uppercaseHeaders ? 'FOLDERS' : 'Folders'),
      (Icons.library_music_rounded, spec.uppercaseHeaders ? 'LIBRARY' : 'Library'),
      (Icons.tune_rounded, spec.uppercaseHeaders ? 'SETTINGS' : 'Settings'),
    ];
    final isMono = spec.skin == YoinSkin.monolith;

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: isMono ? 0 : 28,
          sigmaY: isMono ? 0 : 28,
        ),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          width: collapsed ? 72 : 248,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                spec.surfaceTop.withValues(alpha: isMono ? 1.0 : 0.86),
                spec.surfaceBottom.withValues(alpha: isMono ? 1.0 : 0.92),
              ],
            ),
            border: Border(
              right: BorderSide(
                color: spec.borderColor,
                width: spec.borderWidth,
              ),
            ),
          ),
          child: Stack(
            children: [
              if (spec.showScrews && !collapsed)
                const Positioned.fill(child: YoinHardwareScrews(inset: 8)),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  collapsed ? 10 : 15,
                  14,
                  collapsed ? 10 : 15,
                  12,
                ),
                child: Column(
                  crossAxisAlignment: collapsed
                      ? CrossAxisAlignment.center
                      : CrossAxisAlignment.start,
                  children: [
                    // Brand + Rail Collapse Button
                    Row(
                      mainAxisAlignment: collapsed
                          ? MainAxisAlignment.center
                          : MainAxisAlignment.start,
                      children: [
                        GestureDetector(
                          onTap: onToggleCollapse,
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              borderRadius:
                                  BorderRadius.circular(spec.controlRadius),
                              color: isMono ? Colors.white : null,
                              gradient: isMono
                                  ? null
                                  : LinearGradient(
                                      colors: [spec.accent, spec.secondary],
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    ),
                              boxShadow: isMono
                                  ? null
                                  : [
                                      BoxShadow(
                                        color:
                                            spec.accent.withValues(alpha: 0.38),
                                        blurRadius: 14,
                                      ),
                                    ],
                            ),
                            child: Icon(
                              Icons.graphic_eq_rounded,
                              color: (spec.skin == YoinSkin.bloodMoon ||
                                      spec.skin == YoinSkin.synthwave)
                                  ? Colors.white
                                  : Colors.black,
                              size: 19,
                            ),
                          ),
                        ),
                        if (!collapsed) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  spec.skin == YoinSkin.cyber
                                      ? '// YOIN'
                                      : 'YOIN',
                                  style: TextStyle(
                                    fontFamily:
                                        spec.titleFontFamily ?? 'monospace',
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 2.0,
                                    color: spec.textPrimary,
                                  ),
                                ),
                                Text(
                                  'STUDIO · v2.0',
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.1,
                                    color: spec.accent.withValues(alpha: 0.88),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Collapse Sidebar',
                            onPressed: onToggleCollapse,
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.chevron_left_rounded,
                              size: 18,
                              color: spec.textMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Search Bar / Icon
                    InkWell(
                      canRequestFocus: false,
                      onTap: onOpenSearch,
                      borderRadius: BorderRadius.circular(spec.controlRadius),
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: collapsed ? 0 : 11,
                          vertical: 9,
                        ),
                        alignment: collapsed ? Alignment.center : null,
                        decoration: BoxDecoration(
                          color: Colors.black
                              .withValues(alpha: isMono ? 1.0 : 0.34),
                          borderRadius:
                              BorderRadius.circular(spec.controlRadius),
                          border: Border.all(
                            color: spec.borderColor.withValues(alpha: 0.55),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: collapsed
                              ? MainAxisAlignment.center
                              : MainAxisAlignment.start,
                          children: [
                            Icon(Icons.search_rounded,
                                size: 15, color: spec.textMuted),
                            if (!collapsed) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  spec.uppercaseHeaders
                                      ? 'SEARCH LIBRARY...'
                                      : 'Search library...',
                                  style: TextStyle(
                                    fontFamily: spec.fontFamily,
                                    fontSize: 11.5,
                                    color: spec.textMuted,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Primary Navigation
                    for (var i = 0; i < navItems.length; i++)
                      _SidebarNavTile(
                        icon: navItems[i].$1,
                        label: navItems[i].$2,
                        selected: tabIndex == i,
                        collapsed: collapsed,
                        spec: spec,
                        onTap: () => onSelectTab(i),
                      ),

                    const SizedBox(height: 6),
                    // Studio Utilities (Sound Lab + Mini-Deck Popout)
                    _SidebarNavTile(
                      icon: Icons.equalizer_rounded,
                      label: spec.uppercaseHeaders ? 'SOUND LAB' : 'Sound Lab',
                      selected: false,
                      collapsed: collapsed,
                      spec: spec,
                      onTap: onOpenSoundLab,
                    ),
                    _SidebarNavTile(
                      icon: Icons.picture_in_picture_alt_rounded,
                      label: spec.uppercaseHeaders ? 'MINI DECK' : 'Mini Deck',
                      selected: false,
                      collapsed: collapsed,
                      spec: spec,
                      onTap: onOpenMiniDeck,
                    ),

                    if (!collapsed) ...[
                      const SizedBox(height: 12),
                      Divider(
                        color: spec.borderColor.withValues(alpha: 0.45),
                        height: 1,
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Text(
                            'MUSIC FOLDERS',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 9.2,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.2,
                              color: spec.textMuted,
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            tooltip: 'Add Music Folder',
                            onPressed: onAddCustomFolder,
                            icon: Icon(Icons.add_rounded,
                                size: 17, color: spec.accent),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                      Expanded(
                        child: customFolders.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  'Click + to mount folders.',
                                  style: TextStyle(
                                    fontSize: 11.2,
                                    color: spec.textMuted,
                                  ),
                                ),
                              )
                            : ListView.builder(
                                itemCount: customFolders.length,
                                itemBuilder: (_, idx) {
                                  final fp = customFolders[idx];
                                  final name = fp
                                          .split(RegExp(r'[\\/]'))
                                          .where((s) => s.isNotEmpty)
                                          .lastOrNull ??
                                      fp;
                                  return Padding(
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 3),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.folder_outlined,
                                          size: 13.5,
                                          color: spec.accent
                                              .withValues(alpha: 0.82),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontFamily: spec.fontFamily,
                                              fontSize: 11.8,
                                              color: spec.textPrimary
                                                  .withValues(alpha: 0.82),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                      ),

                      // Active Hardware Output Telemetry Card
                      GestureDetector(
                        onTap: onOpenSoundLab,
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(
                            color: Colors.black
                                .withValues(alpha: isMono ? 1.0 : 0.36),
                            borderRadius:
                                BorderRadius.circular(spec.controlRadius),
                            border: Border.all(
                              color: spec.borderColor.withValues(alpha: 0.55),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.speaker_rounded,
                                      size: 12, color: spec.accent),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Text(
                                      deviceLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                        color: spec.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                telemetryBadge,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w700,
                                  color: spec.accent.withValues(alpha: 0.88),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // 1-Click Live Skin Switcher
                      if (onCycleSkin != null)
                        InkWell(
                          onTap: onCycleSkin,
                          borderRadius:
                              BorderRadius.circular(spec.controlRadius),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 8.5,
                            ),
                            decoration: BoxDecoration(
                              color: isMono
                                  ? Colors.white
                                  : spec.accent.withValues(alpha: 0.14),
                              borderRadius:
                                  BorderRadius.circular(spec.controlRadius),
                              border: Border.all(
                                color: spec.accent.withValues(alpha: 0.65),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.auto_awesome_rounded,
                                  size: 14.5,
                                  color: isMono ? Colors.black : spec.accent,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'SKIN: $skinLabel',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w900,
                                      color: isMono
                                          ? Colors.black
                                          : spec.textPrimary,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 16,
                                  color: isMono ? Colors.black : spec.accent,
                                ),
                              ],
                            ),
                          ),
                        ),
                    ] else ...[
                      const Spacer(),
                      if (onCycleSkin != null)
                        IconButton(
                          tooltip: 'Switch Skin ($skinLabel)',
                          onPressed: onCycleSkin,
                          icon: Icon(Icons.auto_awesome_rounded,
                              size: 18, color: spec.accent),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarNavTile extends StatefulWidget {
  const _SidebarNavTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.collapsed,
    required this.spec,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final bool collapsed;
  final YoinHardwareSpec spec;
  final VoidCallback onTap;

  @override
  State<_SidebarNavTile> createState() => _SidebarNavTileState();
}

class _SidebarNavTileState extends State<_SidebarNavTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.spec;
    final active = widget.selected;
    final isMono = s.skin == YoinSkin.monolith;

    final tile = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          margin: const EdgeInsets.only(bottom: 5),
          padding: EdgeInsets.symmetric(
            horizontal: widget.collapsed ? 0 : 12,
            vertical: 9.5,
          ),
          alignment: widget.collapsed ? Alignment.center : null,
          decoration: BoxDecoration(
            color: active
                ? (isMono ? Colors.white : s.accent.withValues(alpha: 0.16))
                : (_hover
                    ? Colors.white.withValues(alpha: 0.06)
                    : Colors.transparent),
            borderRadius: BorderRadius.circular(s.controlRadius),
            border: Border.all(
              color:
                  active ? s.accent.withValues(alpha: 0.65) : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisAlignment: widget.collapsed
                ? MainAxisAlignment.center
                : MainAxisAlignment.start,
            children: [
              Icon(
                widget.icon,
                size: 17,
                color: active
                    ? (isMono ? Colors.black : s.accent)
                    : s.textMuted,
              ),
              if (!widget.collapsed) ...[
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: s.fontFamily,
                      fontSize: 12.8,
                      fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                      color: active
                          ? (isMono ? Colors.black : s.textPrimary)
                          : s.textPrimary.withValues(alpha: 0.74),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    if (widget.collapsed) {
      return Tooltip(message: widget.label, child: tile);
    }
    return tile;
  }
}

// =============================================================================
// RIGHT COLLAPSIBLE LIVE QUEUE DRAWER (STUDIO 3RD PANE)
// =============================================================================

class _StudioRightQueueDrawer extends StatelessWidget {
  const _StudioRightQueueDrawer({
    required this.spec,
    required this.queue,
    required this.currentIndex,
    required this.isPlaying,
    required this.onClose,
    required this.onJump,
    required this.onRemove,
    required this.onReorder,
    required this.onClearUpcoming,
  });

  final YoinHardwareSpec spec;
  final List<YoinTrack> queue;
  final int currentIndex;
  final bool isPlaying;
  final VoidCallback onClose;
  final ValueChanged<int> onJump;
  final ValueChanged<int> onRemove;
  final void Function(int oldIdx, int newIdx) onReorder;
  final VoidCallback onClearUpcoming;

  @override
  Widget build(BuildContext context) {
    final isMono = spec.skin == YoinSkin.monolith;

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: isMono ? 0 : 28,
          sigmaY: isMono ? 0 : 28,
        ),
        child: Container(
          width: 304,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                spec.surfaceTop.withValues(alpha: isMono ? 1.0 : 0.88),
                spec.surfaceBottom.withValues(alpha: isMono ? 1.0 : 0.94),
              ],
            ),
            border: Border(
              left: BorderSide(
                color: spec.borderColor,
                width: spec.borderWidth,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 8, 10),
                child: Row(
                  children: [
                    Icon(Icons.queue_music_rounded,
                        size: 17, color: spec.accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'UP NEXT QUEUE',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.1,
                              color: spec.textPrimary,
                            ),
                          ),
                          Text(
                            queue.isEmpty
                                ? 'Empty'
                                : '${currentIndex + 1} of ${queue.length} · Drag to reorder',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 9.2,
                              color: spec.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (queue.length > 1)
                      IconButton(
                        tooltip: 'Clear Upcoming',
                        onPressed: onClearUpcoming,
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.clear_all_rounded,
                            size: 17, color: spec.textMuted),
                      ),
                    IconButton(
                      tooltip: 'Close Queue Panel',
                      onPressed: onClose,
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.close_rounded,
                          size: 17, color: spec.textMuted),
                    ),
                  ],
                ),
              ),
              Divider(
                height: 1,
                color: spec.borderColor.withValues(alpha: 0.45),
              ),
              Expanded(
                child: queue.isEmpty
                    ? Center(
                        child: Text(
                          'No tracks queued',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11.5,
                            color: spec.textMuted,
                          ),
                        ),
                      )
                    : ReorderableListView.builder(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                        buildDefaultDragHandles: false,
                        itemCount: queue.length,
                        onReorderItem: (oldIndex, newIndex) {
                          onReorder(oldIndex, newIndex);
                        },
                        itemBuilder: (_, idx) {
                          final t = queue[idx];
                          final active = idx == currentIndex;
                          final parsed = MediaNameCleaner.parse(t.title);
                          final title =
                              t.artistOverride != null ? t.title : parsed.title;
                          final artist =
                              t.artistOverride ?? parsed.artist ?? t.extension;

                          return Container(
                            key: ValueKey('desk_q_${t.path}_$idx'),
                            margin: const EdgeInsets.only(bottom: 4),
                            decoration: BoxDecoration(
                              color: active
                                  ? (isMono
                                      ? Colors.white
                                      : spec.accent.withValues(alpha: 0.16))
                                  : Colors.white.withValues(alpha: 0.025),
                              borderRadius:
                                  BorderRadius.circular(spec.controlRadius),
                              border: Border.all(
                                color: active
                                    ? spec.accent.withValues(alpha: 0.72)
                                    : Colors.transparent,
                              ),
                            ),
                            child: ListTile(
                              dense: true,
                              visualDensity: VisualDensity.compact,
                              contentPadding: const EdgeInsets.fromLTRB(
                                8,
                                0,
                                4,
                                0,
                              ),
                              onTap: () => onJump(idx),
                              leading: ReorderableDragStartListener(
                                index: idx,
                                child: SizedBox(
                                  width: 24,
                                  child: Text(
                                    active
                                        ? (isPlaying ? '▶' : '❚❚')
                                        : '${idx + 1}'.padLeft(2, '0'),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 10,
                                      fontWeight: FontWeight.w900,
                                      color: active
                                          ? (isMono
                                              ? Colors.black
                                              : spec.accent)
                                          : spec.textMuted,
                                    ),
                                  ),
                                ),
                              ),
                              title: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: spec.fontFamily,
                                  fontSize: 12,
                                  fontWeight: active
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  color: active && isMono
                                      ? Colors.black
                                      : spec.textPrimary,
                                ),
                              ),
                              subtitle: Text(
                                '$artist · ${t.extension}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 9.5,
                                  color: active && isMono
                                      ? Colors.black54
                                      : spec.textMuted,
                                ),
                              ),
                              trailing: IconButton(
                                tooltip: 'Remove from Queue',
                                icon: Icon(
                                  Icons.close_rounded,
                                  size: 14,
                                  color: active && isMono
                                      ? Colors.black54
                                      : spec.textMuted.withValues(alpha: 0.65),
                                ),
                                onPressed: () => onRemove(idx),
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
    );
  }
}

// =============================================================================
// PRECISION STUDIO BOTTOM TRANSPORT DOCK
// =============================================================================

class _StudioTransportDock extends StatelessWidget {
  const _StudioTransportDock({
    required this.track,
    this.artBytes,
    required this.isPlaying,
    required this.spec,
    required this.telemetryBadge,
    required this.dspActive,
    required this.isShuffle,
    required this.repeatMode,
    required this.isFavorite,
    required this.queueOpen,
    required this.queueCount,
    required this.onTogglePlay,
    required this.onNext,
    required this.onPrev,
    this.onToggleShuffle,
    this.onCycleRepeat,
    this.onToggleFavorite,
    required this.onExpand,
    required this.onOpenSoundLab,
    required this.onToggleQueueDrawer,
    required this.onPopOutMiniDeck,
    this.positionListenable,
    this.durationListenable,
    this.onSeek,
    this.volumeStream,
    this.initialVolume = 100.0,
    this.onVolumeChanged,
  });

  final YoinTrack track;
  final Uint8List? artBytes;
  final bool isPlaying;
  final YoinHardwareSpec spec;
  final String telemetryBadge;
  final bool dspActive;
  final bool isShuffle;
  final PlaylistMode repeatMode;
  final bool isFavorite;
  final bool queueOpen;
  final int queueCount;
  final VoidCallback onTogglePlay;
  final VoidCallback onNext;
  final VoidCallback onPrev;
  final VoidCallback? onToggleShuffle;
  final VoidCallback? onCycleRepeat;
  final VoidCallback? onToggleFavorite;
  final VoidCallback onExpand;
  final VoidCallback onOpenSoundLab;
  final VoidCallback onToggleQueueDrawer;
  final VoidCallback onPopOutMiniDeck;
  final ValueListenable<Duration>? positionListenable;
  final ValueListenable<Duration>? durationListenable;
  final ValueChanged<Duration>? onSeek;
  final Stream<double>? volumeStream;
  final double initialVolume;
  final ValueChanged<double>? onVolumeChanged;

  @override
  Widget build(BuildContext context) {
    final isMono = spec.skin == YoinSkin.monolith;
    final artRadius = spec.skin == YoinSkin.warm ? 999.0 : spec.controlRadius;

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: isMono ? 0 : 34,
          sigmaY: isMono ? 0 : 34,
        ),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          height: 92,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                spec.surfaceTop.withValues(alpha: isMono ? 1.0 : 0.94),
                spec.surfaceBottom.withValues(alpha: isMono ? 1.0 : 0.98),
              ],
            ),
            border: Border(
              top: BorderSide(
                color: spec.borderColor,
                width: spec.borderWidth,
              ),
            ),
          ),
          child: Stack(
            children: [
              if (spec.showScrews)
                const Positioned.fill(child: YoinHardwareScrews(inset: 6)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Row(
                  children: [
                    // LEFT: Album Art + Track Meta + Clickable Signal Path Badge
                    Expanded(
                      flex: 3,
                      child: Row(
                        children: [
                          InkWell(
                            onTap: onExpand,
                            borderRadius: BorderRadius.circular(artRadius),
                            child: Container(
                              width: 56,
                              height: 56,
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(artRadius),
                                color: spec.accent.withValues(alpha: 0.14),
                                border: Border.all(
                                  color: spec.accent.withValues(alpha: 0.58),
                                  width: 1.1,
                                ),
                                boxShadow: isMono
                                    ? null
                                    : [
                                        BoxShadow(
                                          color: spec.accent.withValues(
                                            alpha: isPlaying ? 0.30 : 0.08,
                                          ),
                                          blurRadius: 16,
                                        ),
                                      ],
                              ),
                              child: artBytes != null
                                  ? Image.memory(
                                      artBytes!,
                                      fit: BoxFit.cover,
                                      gaplessPlayback: true,
                                    )
                                  : Icon(
                                      Icons.music_note_rounded,
                                      color: spec.accent,
                                    ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: InkWell(
                              onTap: onExpand,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    spec.uppercaseHeaders
                                        ? track.title.toUpperCase()
                                        : track.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: spec.titleFontFamily,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                      color: spec.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          track.artistOverride ??
                                              'Local Library',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: spec.fontFamily,
                                            fontSize: 11,
                                            color: spec.textMuted,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      GestureDetector(
                                        onTap: onOpenSoundLab,
                                        child: YoinOledBadge(
                                          label: telemetryBadge,
                                          accent: spec.accent,
                                          active: isPlaying,
                                          radius: isMono ? 0 : 4,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (onToggleFavorite != null) ...[
                            const SizedBox(width: 6),
                            YoinMechanicalButton(
                              icon: isFavorite
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              active: isFavorite,
                              spec: spec,
                              size: 32,
                              iconSize: 16,
                              tooltip: 'Favorite',
                              onTap: onToggleFavorite,
                            ),
                          ],
                        ],
                      ),
                    ),

                    // CENTER: Precision Transport + Live Waveform Scrubber
                    Expanded(
                      flex: 5,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (onToggleShuffle != null) ...[
                                  YoinMechanicalButton(
                                    icon: Icons.shuffle_rounded,
                                    active: isShuffle,
                                    spec: spec,
                                    size: 30,
                                    iconSize: 15,
                                    tooltip: 'Shuffle',
                                    onTap: onToggleShuffle,
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                YoinMechanicalButton(
                                  icon: Icons.skip_previous_rounded,
                                  spec: spec,
                                  size: 32,
                                  iconSize: 19,
                                  tooltip: 'Previous (Shift+Left)',
                                  onTap: onPrev,
                                ),
                                const SizedBox(width: 10),
                                YoinMechanicalButton(
                                  icon: isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  primary: true,
                                  spec: spec,
                                  size: 38,
                                  iconSize: 22,
                                  tooltip: 'Play / Pause (Space)',
                                  onTap: onTogglePlay,
                                ),
                                const SizedBox(width: 10),
                                YoinMechanicalButton(
                                  icon: Icons.skip_next_rounded,
                                  spec: spec,
                                  size: 32,
                                  iconSize: 19,
                                  tooltip: 'Next (Shift+Right)',
                                  onTap: onNext,
                                ),
                                if (onCycleRepeat != null) ...[
                                  const SizedBox(width: 8),
                                  YoinMechanicalButton(
                                    icon: repeatMode == PlaylistMode.single
                                        ? Icons.repeat_one_rounded
                                        : Icons.repeat_rounded,
                                    active: repeatMode != PlaylistMode.none,
                                    spec: spec,
                                    size: 30,
                                    iconSize: 15,
                                    tooltip: 'Repeat Mode',
                                    onTap: onCycleRepeat,
                                  ),
                                ],
                              ],
                            ),
                            if (positionListenable != null &&
                                durationListenable != null &&
                                onSeek != null) ...[
                              const SizedBox(height: 5),
                              YoinWaveformScrubber(
                                positionListenable: positionListenable!,
                                durationListenable: durationListenable!,
                                accent: spec.accent,
                                secondary: spec.secondary,
                                skin: spec.skin,
                                seed: track.path,
                                onSeek: onSeek!,
                                height: 22,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),

                    // RIGHT: Spectrum + Sound Lab + Queue Drawer + Volume Knob + Mini Deck + Expand
                    Expanded(
                      flex: 3,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          _MiniSpectrumBars(isPlaying: isPlaying, spec: spec),
                          const SizedBox(width: 10),
                          YoinMechanicalButton(
                            icon: Icons.equalizer_rounded,
                            active: dspActive,
                            spec: spec,
                            size: 32,
                            iconSize: 16,
                            tooltip: 'Sound Lab DSP & AutoEQ',
                            onTap: onOpenSoundLab,
                          ),
                          const SizedBox(width: 6),
                          YoinMechanicalButton(
                            icon: Icons.queue_music_rounded,
                            active: queueOpen,
                            spec: spec,
                            size: 32,
                            iconSize: 16,
                            tooltip: 'Queue Panel ($queueCount)',
                            onTap: onToggleQueueDrawer,
                          ),
                          const SizedBox(width: 10),
                          if (onVolumeChanged != null)
                            StreamBuilder<double>(
                              stream: volumeStream,
                              initialData: initialVolume,
                              builder: (_, snap) => YoinRotaryVolumeKnob(
                                volume: (snap.data ?? initialVolume)
                                    .clamp(0.0, 100.0),
                                spec: spec,
                                onChanged: onVolumeChanged!,
                                size: 35,
                              ),
                            ),
                          const SizedBox(width: 8),
                          YoinMechanicalButton(
                            icon: Icons.picture_in_picture_alt_rounded,
                            spec: spec,
                            size: 32,
                            iconSize: 15,
                            tooltip: 'Pop-Out Floating Mini-Deck',
                            onTap: onPopOutMiniDeck,
                          ),
                          const SizedBox(width: 6),
                          YoinMechanicalButton(
                            icon: Icons.open_in_full_rounded,
                            spec: spec,
                            size: 32,
                            iconSize: 15,
                            tooltip: 'Expand Immersive Stage',
                            onTap: onExpand,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniSpectrumBars extends StatefulWidget {
  const _MiniSpectrumBars({required this.isPlaying, required this.spec});
  final bool isPlaying;
  final YoinHardwareSpec spec;

  @override
  State<_MiniSpectrumBars> createState() => _MiniSpectrumBarsState();
}

class _MiniSpectrumBarsState extends State<_MiniSpectrumBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    YoinAudioFft.instance.attach(isPlaying: widget.isPlaying);
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
  }

  @override
  void didUpdateWidget(covariant _MiniSpectrumBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying) {
      YoinAudioFft.instance.setPlaying(widget.isPlaying);
    }
  }

  @override
  void dispose() {
    YoinAudioFft.instance.detach();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fft = YoinAudioFft.instance;
    final isSquare = widget.spec.skin == YoinSkin.monolith ||
        widget.spec.skin == YoinSkin.hifi ||
        widget.spec.skin == YoinSkin.phosphor;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: Listenable.merge([_ctrl, fft]),
        builder: (_, _) {
          final live = fft.isLive;
          return Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(8, (i) {
              final double h;
              if (live) {
                final bIdx = (i * 7).clamp(0, YoinAudioFft.bandCount - 1);
                h = (3.5 + fft.bands[bIdx] * 19.0).clamp(3.5, 22.0);
              } else {
                final phase = _ctrl.value * 2 * math.pi + i * 0.72;
                h = widget.isPlaying
                    ? 4.5 + (math.sin(phase).abs() * 16.0)
                    : 3.5;
              }
              final c = Color.lerp(
                widget.spec.accent,
                widget.spec.secondary,
                i / 7.0,
              )!;
              return Container(
                width: 2.8,
                height: h,
                margin: const EdgeInsets.symmetric(horizontal: 1.2),
                decoration: BoxDecoration(
                  color: c.withValues(
                    alpha: (widget.isPlaying || live) ? 0.94 : 0.25,
                  ),
                  borderRadius: BorderRadius.circular(isSquare ? 0 : 2),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}
