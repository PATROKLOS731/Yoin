import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import '../core/theme/yoin_visual_settings.dart';
import '../engine/folder_scanner.dart';
import '../engine/yoin_audio_fft.dart';
import 'yoin_tactile_chrome.dart';
import 'yoin_window_titlebar.dart';
import 'yoin_theme_fx_overlay.dart';

class YoinDesktopShell extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final spec = YoinHardwareSpec.of(visual, accent, shaderColors);
    final c1 = visual.isEditorial && shaderColors.isNotEmpty
        ? shaderColors.first
        : spec.accent;
    final c2 = visual.isEditorial && shaderColors.length > 1
        ? shaderColors[1]
        : spec.secondary;

    return Stack(
      children: [
        // 1. Theme + Chameleon Ambient Backdrop
        Positioned.fill(
          child: YoinChameleonBackdrop(
            primary: c1,
            secondary: c2,
            isPlaying: isPlaying,
            isMonolith: visual.isMonolith,
          ),
        ),

        // 1b. Live RTX Theme FX Layer
        Positioned.fill(
          child: YoinThemeFxOverlay(visual: visual, isPlaying: isPlaying),
        ),

        // 2. Main Desktop Frame (Theme-Morphed Sidebar + Content + Hardware Deck)
        Column(
          children: [
            YoinWindowTitlebar(
              spec: spec,
              trackTitle: currentTrack?.title,
              isPlaying: isPlaying,
            ),
            Expanded(
              child: Row(
                children: [
                  _ThemeMorphedSidebar(
                    tabIndex: tabIndex,
                    onSelectTab: onSelectTab,
                    spec: spec,
                    customFolders: customFolders,
                    onAddCustomFolder: onAddCustomFolder,
                    onOpenSearch: onOpenSearch,
                    skinLabel: visual.skinShortLabel,
                    onCycleSkin: onCycleSkin,
                  ),
                  Expanded(
                    child: ClipRect(child: body),
                  ),
                ],
              ),
            ),
            if (currentTrack != null)
              _DockedHardwareDeck(
                track: currentTrack!,
                artBytes: artBytes,
                isPlaying: isPlaying,
                spec: spec,
                isShuffle: isShuffle,
                repeatMode: repeatMode,
                isFavorite: isFavorite,
                onTogglePlay: onTogglePlay,
                onNext: onNext,
                onPrev: onPrev,
                onToggleShuffle: onToggleShuffle,
                onCycleRepeat: onCycleRepeat,
                onToggleFavorite: onToggleFavorite,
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
      ],
    );
  }
}

class _ThemeMorphedSidebar extends StatelessWidget {
  const _ThemeMorphedSidebar({
    required this.tabIndex,
    required this.onSelectTab,
    required this.spec,
    required this.customFolders,
    required this.onAddCustomFolder,
    required this.onOpenSearch,
    required this.skinLabel,
    this.onCycleSkin,
  });

  final int tabIndex;
  final ValueChanged<int> onSelectTab;
  final YoinHardwareSpec spec;
  final List<String> customFolders;
  final VoidCallback onAddCustomFolder;
  final VoidCallback onOpenSearch;
  final String skinLabel;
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
        filter: ImageFilter.blur(sigmaX: isMono ? 0 : 28, sigmaY: isMono ? 0 : 28),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 350),
          width: 252,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                spec.surfaceTop.withValues(alpha: isMono ? 1.0 : 0.84),
                spec.surfaceBottom.withValues(alpha: isMono ? 1.0 : 0.90),
              ],
            ),
            border: Border(
              right: BorderSide(color: spec.borderColor, width: spec.borderWidth),
            ),
          ),
          child: Stack(
            children: [
              if (spec.showScrews) const Positioned.fill(child: YoinHardwareScrews(inset: 8)),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Brand Header
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(spec.controlRadius),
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
                                      color: spec.accent.withValues(alpha: 0.42),
                                      blurRadius: 16,
                                    ),
                                  ],
                          ),
                          child: Icon(
                            Icons.graphic_eq_rounded,
                            color: (spec.skin == YoinSkin.bloodMoon ||
                                    spec.skin == YoinSkin.synthwave)
                                ? Colors.white
                                : Colors.black,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              spec.skin == YoinSkin.cyber ? '// YOIN' : 'YOIN',
                              style: TextStyle(
                                fontFamily: spec.titleFontFamily ?? 'monospace',
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 2.0,
                                color: spec.textPrimary,
                              ),
                            ),
                            Text(
                              spec.stageLabel,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 8.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.0,
                                color: spec.accent.withValues(alpha: 0.85),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Recessed Search Bar
                    InkWell(
                      onTap: onOpenSearch,
                      borderRadius: BorderRadius.circular(spec.controlRadius),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: isMono ? 1.0 : 0.34),
                          borderRadius: BorderRadius.circular(spec.controlRadius),
                          border: Border.all(
                            color: spec.borderColor.withValues(alpha: 0.55),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.search_rounded, size: 15, color: spec.textMuted),
                            const SizedBox(width: 8),
                            Text(
                              spec.uppercaseHeaders ? 'SEARCH LIBRARY...' : 'Search library...',
                              style: TextStyle(
                                fontFamily: spec.fontFamily,
                                fontSize: 11.5,
                                color: spec.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Primary Nav
                    for (var i = 0; i < navItems.length; i++)
                      _SidebarNavTile(
                        icon: navItems[i].$1,
                        label: navItems[i].$2,
                        selected: tabIndex == i,
                        spec: spec,
                        onTap: () => onSelectTab(i),
                      ),

                    const SizedBox(height: 16),
                    Divider(color: spec.borderColor.withValues(alpha: 0.45), height: 1),
                    const SizedBox(height: 10),

                    // Custom Folders
                    Row(
                      children: [
                        Text(
                          'LIBRARY FOLDERS',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                            color: spec.textMuted,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Add Music Folder',
                          onPressed: onAddCustomFolder,
                          icon: Icon(Icons.add_rounded, size: 18, color: spec.accent),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                    Expanded(
                      child: customFolders.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                'Click + to mount folders.',
                                style: TextStyle(fontSize: 11.5, color: spec.textMuted),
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
                                  padding: const EdgeInsets.symmetric(vertical: 3),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.folder_outlined,
                                        size: 14,
                                        color: spec.accent.withValues(alpha: 0.82),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: spec.fontFamily,
                                            fontSize: 12,
                                            color: spec.textPrimary.withValues(alpha: 0.80),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),

                    // 1-Click Live RTX Theme Switcher
                    if (onCycleSkin != null) ...[
                      InkWell(
                        onTap: onCycleSkin,
                        borderRadius: BorderRadius.circular(spec.controlRadius),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                          decoration: BoxDecoration(
                            color: isMono
                                ? Colors.white
                                : spec.accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(spec.controlRadius),
                            border: Border.all(
                              color: spec.accent.withValues(alpha: 0.65),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.auto_awesome_rounded,
                                size: 15,
                                color: isMono ? Colors.black : spec.accent,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'THEME: $skinLabel',
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900,
                                    color: isMono ? Colors.black : spec.textPrimary,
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
                      const SizedBox(height: 10),
                    ],

                    Text(
                      'MADE IN INDIA \u{1F1EE}\u{1F1F3}  •  v1.0.0',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 9,
                        letterSpacing: 0.9,
                        color: spec.textMuted.withValues(alpha: 0.6),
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

class _SidebarNavTile extends StatefulWidget {
  const _SidebarNavTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.spec,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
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

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: active
                ? (isMono ? Colors.white : s.accent.withValues(alpha: 0.16))
                : (_hover ? Colors.white.withValues(alpha: 0.06) : Colors.transparent),
            borderRadius: BorderRadius.circular(s.controlRadius),
            border: Border.all(
              color: active ? s.accent.withValues(alpha: 0.65) : Colors.transparent,
            ),
          ),
          child: Row(
            children: [
              Icon(
                widget.icon,
                size: 17,
                color: active
                    ? (isMono ? Colors.black : s.accent)
                    : s.textMuted,
              ),
              const SizedBox(width: 11),
              Text(
                widget.label,
                style: TextStyle(
                  fontFamily: s.fontFamily,
                  fontSize: 13,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                  color: active
                      ? (isMono ? Colors.black : s.textPrimary)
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

class _DockedHardwareDeck extends StatelessWidget {
  const _DockedHardwareDeck({
    required this.track,
    this.artBytes,
    required this.isPlaying,
    required this.spec,
    required this.isShuffle,
    required this.repeatMode,
    required this.isFavorite,
    required this.onTogglePlay,
    required this.onNext,
    required this.onPrev,
    this.onToggleShuffle,
    this.onCycleRepeat,
    this.onToggleFavorite,
    required this.onExpand,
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
  final bool isShuffle;
  final PlaylistMode repeatMode;
  final bool isFavorite;
  final VoidCallback onTogglePlay;
  final VoidCallback onNext;
  final VoidCallback onPrev;
  final VoidCallback? onToggleShuffle;
  final VoidCallback? onCycleRepeat;
  final VoidCallback? onToggleFavorite;
  final VoidCallback onExpand;
  final ValueListenable<Duration>? positionListenable;
  final ValueListenable<Duration>? durationListenable;
  final ValueChanged<Duration>? onSeek;
  final Stream<double>? volumeStream;
  final double initialVolume;
  final ValueChanged<double>? onVolumeChanged;

  @override
  Widget build(BuildContext context) {
    final ext = track.extension.replaceAll('.', '').toUpperCase();
    final isLossless = ext == 'FLAC' || ext == 'WAV' || ext == 'ALAC';
    final isMono = spec.skin == YoinSkin.monolith;
    final artRadius = spec.skin == YoinSkin.warm ? 999.0 : spec.controlRadius;

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: isMono ? 0 : 34, sigmaY: isMono ? 0 : 34),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 350),
          height: 92,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                spec.surfaceTop.withValues(alpha: isMono ? 1.0 : 0.92),
                spec.surfaceBottom.withValues(alpha: isMono ? 1.0 : 0.96),
              ],
            ),
            border: Border(
              top: BorderSide(color: spec.borderColor, width: spec.borderWidth),
            ),
          ),
          child: Stack(
            children: [
              if (spec.showScrews) const Positioned.fill(child: YoinHardwareScrews(inset: 6)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    // LEFT: Album Art + Track Meta + Favorite + OLED Badge
                    Expanded(
                      flex: 3,
                      child: Row(
                        children: [
                          InkWell(
                            onTap: onExpand,
                            borderRadius: BorderRadius.circular(artRadius),
                            child: Container(
                              width: 54,
                              height: 54,
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(artRadius),
                                color: spec.accent.withValues(alpha: 0.14),
                                border: Border.all(
                                  color: spec.accent.withValues(alpha: 0.55),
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
                                  ? Image.memory(artBytes!, fit: BoxFit.cover, gaplessPlayback: true)
                                  : Icon(Icons.music_note_rounded, color: spec.accent),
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
                                    spec.uppercaseHeaders ? track.title.toUpperCase() : track.title,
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
                                          track.artistOverride ?? 'Local Library',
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
                                      YoinOledBadge(
                                        label: isLossless ? '$ext • HI-RES' : ext,
                                        accent: spec.accent,
                                        active: isPlaying,
                                        radius: isMono ? 0 : 4,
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

                    // CENTER: Muscle-Memory Transport Controls + Theme-Morphed Waveform Scrubber
                    Expanded(
                      flex: 5,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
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

                    // RIGHT: Live Spectrum + Tactile Rotary Volume Knob + Expand Stage
                    Expanded(
                      flex: 3,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          _MiniSpectrumBars(isPlaying: isPlaying, spec: spec),
                          const SizedBox(width: 14),
                          if (onVolumeChanged != null)
                            StreamBuilder<double>(
                              stream: volumeStream,
                              initialData: initialVolume,
                              builder: (_, snap) => YoinRotaryVolumeKnob(
                                volume: (snap.data ?? initialVolume).clamp(0.0, 100.0),
                                spec: spec,
                                onChanged: onVolumeChanged!,
                                size: 36,
                              ),
                            ),
                          const SizedBox(width: 10),
                          YoinMechanicalButton(
                            icon: Icons.open_in_full_rounded,
                            spec: spec,
                            size: 34,
                            iconSize: 16,
                            tooltip: 'Expand Studio Stage',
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
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
      ..repeat();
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
            children: List.generate(10, (i) {
              final double h;
              if (live) {
                final bIdx = (i * 5).clamp(0, YoinAudioFft.bandCount - 1);
                h = (3.5 + fft.bands[bIdx] * 20.0).clamp(3.5, 24.0);
              } else {
                final phase = _ctrl.value * 2 * math.pi + i * 0.72;
                h = widget.isPlaying ? 5.0 + (math.sin(phase).abs() * 18.0) : 4.0;
              }
              final c = Color.lerp(widget.spec.accent, widget.spec.secondary, i / 9.0)!;
              return Container(
                width: 3,
                height: h,
                margin: const EdgeInsets.symmetric(horizontal: 1.4),
                decoration: BoxDecoration(
                  color: c.withValues(alpha: (widget.isPlaying || live) ? 0.94 : 0.25),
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