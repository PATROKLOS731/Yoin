import 'widgets/yoin_desktop_full_player.dart';
import 'widgets/yoin_accent_font_studio.dart';
import 'engine/crash_diagnostics.dart';
import 'dart:async';
import 'dart:io';
import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'core/shaders/fluid_background.dart';
import 'core/theme/yoin_theme.dart';
import 'core/theme/yoin_visual_settings.dart';
import 'engine/album_order_resolver.dart';
import 'engine/folder_blacklist_store.dart';
import 'engine/folder_profile_store.dart';
import 'engine/folder_scanner.dart';
import 'engine/custom_folders_store.dart';
import 'engine/folder_sort_store.dart';
import 'engine/hybrid_folder_store.dart';
import 'engine/media_name_cleaner.dart';
import 'engine/thumbnail_cache.dart';
import 'engine/yoin_audio_handler.dart';
import 'engine/yoin_db.dart';
import 'engine/yoin_downloader.dart';
import 'engine/yoin_player.dart';
import 'engine/yoin_win_system.dart';
import 'features/discover/discover_tab.dart';
import 'features/library/library_tab.dart';
import 'features/library/tag_cover_editor_sheet.dart';
import 'features/lyrics/lyrics_engine.dart';
import 'features/player/morphing_player_overlay.dart';
import 'features/search/global_search_screen.dart';
import 'features/library/vibe_mixer_screen.dart';
import 'features/library/vibe_tag_sheet.dart';
import 'features/home/home_screen.dart';
import 'features/player/drive_mode_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/wifi_drop/wifi_drop_sheet.dart';
import 'features/wrapped/wrapped_tab.dart';
import 'widgets/folder_mosaic_art.dart';
import 'widgets/yoin_dock_chrome.dart';
import 'widgets/yoin_skin_studio.dart';
import 'widgets/yoin_ui_kit.dart';
import 'widgets/yoin_desktop_shell.dart';
import 'widgets/yoin_floating_mini_deck.dart';
import 'widgets/yoin_window_titlebar.dart';
import 'widgets/live_eq_bars.dart';
import 'widgets/track_thumbnail.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  CrashDiagnostics.instance.attachGlobalErrorHooks();
  YoinWinSystem.instance.queueInitialLaunchArgs(args);
  MediaKit.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
  ));

  final corePlayer = Player(
    configuration: const PlayerConfiguration(title: 'Yoin', pitch: true),
  );

  YoinAudioHandler? audioHandler;
  if (Platform.isAndroid) {
    try {
      audioHandler = await AudioService.init(
        builder: () => YoinAudioHandler(corePlayer),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'dev.yoin.channel.audio',
          androidNotificationChannelName: 'Yoin Playback',
          androidNotificationOngoing: true,
          androidStopForegroundOnPause: true,
        ),
      );
    } catch (_) {}
  }

  runApp(
    ProviderScope(
      overrides: [
        yoinCorePlayerProvider.overrideWithValue(corePlayer),
        yoinAudioHandlerProvider.overrideWithValue(audioHandler),
      ],
      child: const YoinApp(),
    ),
  );
}

class YoinApp extends StatelessWidget {
  const YoinApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Yoin',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: YoinTheme.obsidian,
      ),
      home: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (_, event) {
          if (event.logicalKey == LogicalKeyboardKey.space) {
            final w = FocusManager.instance.primaryFocus?.context?.widget;
            if (w is EditableText) return KeyEventResult.ignored;
            if (event is KeyDownEvent) {
              _YoinHomeScreenState.onSpaceShortcut?.call();
            }
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: const YoinHomeScreen(),
      ),
    );
  }
}

class YoinHomeScreen extends ConsumerStatefulWidget {
  const YoinHomeScreen({super.key});

  @override
  ConsumerState<YoinHomeScreen> createState() => _YoinHomeScreenState();
}

class _YoinHomeScreenState extends ConsumerState<YoinHomeScreen> {
  static VoidCallback? onSpaceShortcut;
  int _lastSpaceKeyMs = 0;

  void _triggerSpacePlayPause() {
    if (!mounted) return;
    final routeIsCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    if (!routeIsCurrent) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastSpaceKeyMs < 90) return;
    _lastSpaceKeyMs = now;
    ref.read(yoinPlayerProvider.notifier).togglePlayPause();
  }
  final List<YoinFolder> _breadcrumbs = [];
  final GlobalKey<MorphingPlayerOverlayState> _morphKey =
      GlobalKey<MorphingPlayerOverlayState>();

  int _tabIndex = 0;
  bool _loading = true;
  bool _permissionDenied = false;
  FolderProfile _currentFolderProfile = const FolderProfile();

  bool _folderGridMode = true;
  String _trackFilter = 'all';
  TrackSortMode _sortMode = TrackSortMode.titleAsc;
  Map<String, TrackMetadata> _trackMetadata = const {};
  List<String> _customFolders = const [];
  SavedAlbumOrder? _savedAlbumOrder;
  OrderMap _allSavedOrders = {};
  List<String> _customTrackOrder = const [];
  bool _resolvingAlbumOrder = false;


  Set<String> _hiddenPaths = {};
  bool _hideNoisy = false;
  OverrideMap _overrides = {};
  List<YoinTrack> _recentTracks = [];
  List<YoinTrack> _pinnedHybridTracks = [];

  bool _batchFetching = false;
  bool _cancelBatch = false;
  int _batchDone = 0;
  int _batchTotal = 0;

  void _onOverridesVersionChanged() {
    unawaited(_loadFilterAndOverrides());
  }

  Future<void> _onDownloadCompleted(String? savedPath) async {
    if (_breadcrumbs.isNotEmpty && savedPath != null && savedPath.isNotEmpty) {
      final currentRoot = _breadcrumbs.first;
      final currentPath = _breadcrumbs.last.path;
      final updatedRoot = FolderScanner.insertTrackIntoTree(
        currentRoot,
        savedPath,
      );
      if (updatedRoot != null) {
        ref
            .read(yoinPlayerProvider.notifier)
            .setLocalLibraryReference(updatedRoot.allTracksRecursive);
        final trail = _findFolderTrail(updatedRoot, currentPath);
        if (mounted) {
          setState(() {
            if (trail != null && trail.isNotEmpty) {
              _breadcrumbs
                ..clear()
                ..addAll(trail);
            } else {
              _setRootWithSmartEntry(updatedRoot);
            }
          });
        }
        unawaited(YoinDb.saveCachedLibrary(updatedRoot));
        unawaited(_loadRecentTracks(updatedRoot));
        return;
      }
    }
    await _initLibrary(silent: true);
  }

  @override
  void initState() {
    super.initState();
    _YoinHomeScreenState.onSpaceShortcut = _triggerSpacePlayPause;
    HardwareKeyboard.instance.addHandler(_handleDesktopKeyEvent);
    YoinDb.overridesVersion.addListener(_onOverridesVersionChanged);
    _bootInstantLibrary();
  }

  @override
  void dispose() {
    YoinDb.overridesVersion.removeListener(_onOverridesVersionChanged);
    if (identical(_YoinHomeScreenState.onSpaceShortcut, _triggerSpacePlayPause)) {
      _YoinHomeScreenState.onSpaceShortcut = null;
    }
    HardwareKeyboard.instance.removeHandler(_handleDesktopKeyEvent);
    super.dispose();
  }

  Future<void> _loadFilterAndOverrides() async {
    final hidden = await FolderBlacklistStore.getHiddenPaths();
    final noisy = await FolderBlacklistStore.isHideNoisyEnabled();
    final ov = await YoinDb.getAllOverrides();
    final orders = await FolderSortStore.getAllSavedOrders();
    final metaMap = await YoinDb.getAllTrackMetadata();
    if (mounted) _trackMetadata = Map<String, TrackMetadata>.from(metaMap);
    if (mounted) {
      setState(() {
        _hiddenPaths = hidden;
        _hideNoisy = noisy;
        _overrides = OverrideMap.from(ov);
        _allSavedOrders = orders;
      });
    }
  }

  Future<void> _loadRecentTracks(YoinFolder root) async {
    final paths = await YoinDb.getRecentTrackPaths(limit: 10);
    if (paths.isEmpty) return;
    final byPath = {for (final t in root.allTracksRecursive) t.path: t};
    final resolved = <YoinTrack>[];
    for (final path in paths) {
      final hit = byPath[path];
      if (hit != null) resolved.add(hit);
    }
    if (mounted) setState(() => _recentTracks = resolved);
  }

  bool _isFolderHidden(YoinFolder f) {
    if (_hiddenPaths.contains(f.path)) return true;
    if (_hideNoisy && FolderBlacklistStore.defaultNoisyNames.contains(f.name)) {
      return true;
    }
    return false;
  }

  void _setRootWithSmartEntry(YoinFolder root) {
    _breadcrumbs
      ..clear()
      ..add(root);
    var cur = root;
    while (cur.tracks.isEmpty && cur.subfolders.length == 1) {
      cur = cur.subfolders.first;
      _breadcrumbs.add(cur);
    }
  }

  List<YoinFolder>? _findFolderTrail(YoinFolder node, String targetPath) {
    if (node.path == targetPath) return [node];
    for (final sub in node.subfolders) {
      final trail = _findFolderTrail(sub, targetPath);
      if (trail != null) return [node, ...trail];
    }
    return null;
  }

  Future<void> _bootInstantLibrary() async {
    await _loadFilterAndOverrides();
    final cached = await YoinDb.loadCachedLibrary();
    if (mounted && cached != null && cached.totalTracks > 0) {
      ref
          .read(yoinPlayerProvider.notifier)
          .setLocalLibraryReference(cached.allTracksRecursive);
      setState(() {
        _setRootWithSmartEntry(cached);
        _loading = false;
      });
      _loadCurrentFolderProfile();
      _loadRecentTracks(cached);
    }
    await _initLibrary(silent: cached != null && cached.totalTracks > 0);
  }

  Future<void> _loadCurrentFolderProfile() async {
    if (_breadcrumbs.isEmpty) return;
    final folderPath = _breadcrumbs.last.path;
    final profile = await FolderProfileStore.get(folderPath);
    final hybrid = await HybridFolderStore.getForFolder(folderPath);
    final sortMode = await FolderSortStore.getSortMode(folderPath);
    final savedOrder = await FolderSortStore.getSavedAlbumOrder(folderPath);
    final customOrder = await FolderSortStore.getCustomOrder(folderPath);
    if (mounted) {
      setState(() {
        _currentFolderProfile = profile;
        _pinnedHybridTracks = hybrid;
        _sortMode = sortMode;
        _savedAlbumOrder = savedOrder;
        _customTrackOrder = customOrder;
      });
    }
  }

  Future<void> _autoFetchAlbumOrder(YoinFolder folder, {String? customQuery}) async {
    if (_resolvingAlbumOrder) return;
    final combined = <YoinTrack>[...folder.tracks, ..._pinnedHybridTracks];
    if (combined.isEmpty) return;

    setState(() => _resolvingAlbumOrder = true);
    try {
      final match = await AlbumOrderResolver.resolveForFolder(
        folderName: folder.name,
        tracks: combined,
        overrides: _overrides,
        customQuery: customQuery,
      );
      if (!mounted) return;
      if (match != null) {
        await FolderSortStore.saveAlbumOrder(folder.path, match);
        if (!mounted) return;
        final orders = await FolderSortStore.getAllSavedOrders();
    final metaMap = await YoinDb.getAllTrackMetadata();
    if (mounted) _trackMetadata = Map<String, TrackMetadata>.from(metaMap);
        if (!mounted) return;
        setState(() {
          _savedAlbumOrder = match;
          _allSavedOrders = orders;
          _sortMode = TrackSortMode.albumOrder;
        });
        ref.read(yoinPlayerProvider.notifier).refreshCurrentMetadata();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Ordered ${match.matchedCount}/${combined.length} tracks → ${match.albumTitle}${match.artistName.isNotEmpty ? ' (${match.artistName})' : ''}',
            ),
          ),
        );
      } else {
        // Fall back to natural filename track numbering if online lookup misses
        await FolderSortStore.setSortMode(
            folder.path, TrackSortMode.albumOrder);
        if (!mounted) return;
        setState(() => _sortMode = TrackSortMode.albumOrder);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Looks like a playlist (not a single album) — kept original covers & singers.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _resolvingAlbumOrder = false);
    }
  }

  Future<void> _clearAlbumOrder(YoinFolder folder) async {
    await FolderSortStore.clearAlbumOrder(folder.path);
    if (!mounted) return;
    final orders = await FolderSortStore.getAllSavedOrders();
    final metaMap = await YoinDb.getAllTrackMetadata();
    if (mounted) _trackMetadata = Map<String, TrackMetadata>.from(metaMap);
    if (!mounted) return;
    setState(() {
      _savedAlbumOrder = null;
      _allSavedOrders = orders;
      _sortMode = TrackSortMode.titleAsc;
    });
    ref.read(yoinPlayerProvider.notifier).refreshCurrentMetadata();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Cleared album sync — restored original covers & singers.'),
      ),
    );
  }

  void _openSortSheet(
    YoinFolder folder,
    YoinVisualSettings visual,
    Color accent,
  ) {
    final isMono = visual.isHifi || visual.isMonolith;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: visual.isMonolith
          ? Colors.black
          : (visual.isHifi ? YoinTheme.hifiBg : const Color(0xFF0C0F1A)),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(visual.isMonolith ? 0 : 26),
        ),
        side: visual.isMonolith
            ? BorderSide(color: Colors.white.withValues(alpha: 0.25))
            : BorderSide.none,
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(18, 14, 18, MediaQuery.viewInsetsOf(ctx).bottom + 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              Row(
                children: [
                  Icon(Icons.sort_rounded, color: accent),
                  const SizedBox(width: 10),
                  Text(
                    visual.isMonolith ? 'SORT & ALBUM ORDER' : 'Sort & Album Order',
                    style: TextStyle(
                      fontFamily: isMono ? 'monospace' : null,
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // 1-Tap Official Album Order + Cover Fetcher (with manual Album + Artist hint!)
              Builder(builder: (_) {
                final queryCtrl = TextEditingController(
                  text: _savedAlbumOrder != null
                      ? '${_savedAlbumOrder!.albumTitle} ${_savedAlbumOrder!.artistName}'.trim()
                      : YoinTheme.cleanFolderLabel(folder.name),
                );
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: YoinTheme.skinCard(
                    visual,
                    borderColor: accent.withValues(alpha: 0.5),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.auto_fix_high_rounded,
                              color: accent, size: 19),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _savedAlbumOrder != null
                                  ? 'Synced: ${_savedAlbumOrder!.albumTitle} (${_savedAlbumOrder!.matchedCount} tracks)'
                                  : 'Auto-Fetch Album Order & Official Cover',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 12.5, fontWeight: FontWeight.w800),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: queryCtrl,
                              style: TextStyle(
                                fontFamily: isMono ? 'monospace' : null,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                              decoration: InputDecoration(
                                isDense: true,
                                hintText: 'Album + Artist, or Apple/Spotify URL',
                                hintStyle: TextStyle(
                                  fontSize: 12,
                                  color: Colors.white.withValues(alpha: 0.4),
                                ),
                                filled: true,
                                fillColor: Colors.white.withValues(alpha: 0.07),
                                contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 9),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(
                                      YoinTheme.controlRadius(visual)),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: _resolvingAlbumOrder
                                ? null
                                : () {
                                    final hint = queryCtrl.text.trim();
                                    Navigator.pop(ctx);
                                    _autoFetchAlbumOrder(
                                      folder,
                                      customQuery:
                                          hint.isNotEmpty ? hint : null,
                                    );
                                  },
                            style: FilledButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor: Colors.black,
                              visualDensity: VisualDensity.compact,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                    YoinTheme.controlRadius(visual)),
                              ),
                            ),
                            child: Text(
                              _savedAlbumOrder != null ? 'Re-Sync' : 'Fetch',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w900),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }),
                            if (_savedAlbumOrder != null)
                              TextButton(
                                onPressed: () { Navigator.pop(ctx); _clearAlbumOrder(folder); },
                                child: const Text('Clear', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w800)),
                              ),

              const SizedBox(height: 10),
              ...TrackSortMode.values.map((mode) {
                final selected = _sortMode == mode;
                return ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                  leading: Icon(
                    selected
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_off_rounded,
                    color: selected ? accent : Colors.white38,
                    size: 20,
                  ),
                  title: Text(
                    visual.isMonolith
                        ? mode.fullLabel.toUpperCase()
                        : mode.fullLabel,
                    style: TextStyle(
                      fontFamily: isMono ? 'monospace' : null,
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                      color: selected ? accent : Colors.white,
                    ),
                  ),
                  onTap: () async {
                    HapticFeedback.selectionClick();
                    await FolderSortStore.setSortMode(folder.path, mode);
                    if (mounted) setState(() => _sortMode = mode);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                );
              }),
            ],
          ),
        ),
      ),
    );
  }
  double _preMuteVolume = 100.0;

  bool _handleDesktopKeyEvent(KeyEvent event) {
    if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) {
      return false;
    }
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;

    final key = event.logicalKey;
    final isDown = event is KeyDownEvent;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final ctrl = HardwareKeyboard.instance.isControlPressed;

    // F11 toggles true OS Fullscreen + opens Full Player even from anywhere
    if (key == LogicalKeyboardKey.f11 && isDown) {
      FocusManager.instance.primaryFocus?.unfocus();
      unawaited(
        YoinWindowController.instance.toggleFullscreen().then((entered) {
          if (entered &&
              mounted &&
              ref.read(yoinPlayerProvider).currentTrack != null &&
              _morphKey.currentState?.isExpanded != true) {
            _morphKey.currentState?.expand();
          }
        }),
      );
      return true;
    }

    // Never hijack keys while typing in a text field or when a modal/dialog is active
    final focusWidget = FocusManager.instance.primaryFocus?.context?.widget;
    if (focusWidget is EditableText) return false;
    final routeIsCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    if (!routeIsCurrent) return false;

    final notifier = ref.read(yoinPlayerProvider.notifier);
    final playerState = ref.read(yoinPlayerProvider);
    final corePlayer = ref.read(yoinCorePlayerProvider);
    final visual = ref.read(yoinVisualSettingsProvider);
    final accent = YoinTheme.skinAccent(visual, playerState.shaderColors);

    // Esc: Exit OS Fullscreen -> Exit Immersive -> Collapse Player -> Breadcrumb Back -> Home
    if (key == LogicalKeyboardKey.escape && isDown) {
      if (YoinWindowController.instance.isFullscreen.value) {
        unawaited(YoinWindowController.instance.setFullscreen(false));
        return true;
      }
      final intercept = YoinDesktopFullPlayer.escapeIntercept;
      if (intercept != null && intercept()) {
        return true;
      }
      if (_morphKey.currentState?.isExpanded == true) {
        _morphKey.currentState?.collapse();
        return true;
      }
      if (_tabIndex == 1 && _breadcrumbs.length > 1) {
        setState(() => _breadcrumbs.removeLast());
        _loadCurrentFolderProfile();
        return true;
      }
      if (_tabIndex != 0) {
        setState(() => _tabIndex = 0);
        return true;
      }
      return false;
    }

    // Ctrl + F or '/' -> Global Offline Search
    if (((ctrl && key == LogicalKeyboardKey.keyF) ||
            (!ctrl && !shift && key == LogicalKeyboardKey.slash)) &&
        isDown) {
      _openGlobalSearch(accent, notifier);
      return true;
    }

    // Ctrl + M -> Toggle Always-On-Top Floating Glass Mini-Pill
    if (ctrl && key == LogicalKeyboardKey.keyM && isDown) {
      unawaited(YoinWindowController.instance.toggleMiniMode());
      return true;
    }

    // '?' (Shift + /) or F1 -> Keyboard Shortcuts Guide
    if ((((shift && key == LogicalKeyboardKey.slash) ||
                key == LogicalKeyboardKey.question ||
                key == LogicalKeyboardKey.f1)) &&
        isDown) {
      unawaited(
        showYoinShortcutsDialog(context, visual: visual, accent: accent),
      );
      return true;
    }

    if (ctrl) return false;

    // Space -> Play / Pause
    if (key == LogicalKeyboardKey.space && isDown) {
      _triggerSpacePlayPause();
      return true;
    }

    // F -> Toggle Full Player
    if (key == LogicalKeyboardKey.keyF && isDown) {
      if (playerState.currentTrack != null) {
        if (_morphKey.currentState?.isExpanded == true) {
          _morphKey.currentState?.collapse();
        } else {
          _morphKey.currentState?.expand();
        }
        return true;
      }
    }

    // L -> Toggle Immersive Cinema Lyrics
    if (key == LogicalKeyboardKey.keyL && isDown) {
      if (playerState.currentTrack != null) {
        if (_morphKey.currentState?.isExpanded != true) {
          _morphKey.currentState?.expand();
          Future<void>.delayed(const Duration(milliseconds: 220), () {
            YoinDesktopFullPlayer.toggleImmersiveLyricsShortcut?.call();
          });
        } else {
          YoinDesktopFullPlayer.toggleImmersiveLyricsShortcut?.call();
        }
        return true;
      }
    }

    // D -> Cycle Hardware Deck (Cover / Vinyl / Tape / VU / CD)
    if (key == LogicalKeyboardKey.keyD && isDown) {
      if (_morphKey.currentState?.isExpanded == true) {
        YoinDesktopFullPlayer.cycleDeckShortcut?.call();
        return true;
      }
    }

    // N / P -> Next / Previous Track
    if (key == LogicalKeyboardKey.keyN && isDown) {
      notifier.next();
      return true;
    }
    if (key == LogicalKeyboardKey.keyP && isDown) {
      notifier.previous();
      return true;
    }

    // S / R -> Shuffle / Repeat
    if (key == LogicalKeyboardKey.keyS && isDown) {
      notifier.toggleShuffle();
      return true;
    }
    if (key == LogicalKeyboardKey.keyR && isDown) {
      notifier.cycleRepeat();
      return true;
    }

    // M -> Mute / Unmute
    if (key == LogicalKeyboardKey.keyM && isDown) {
      final curVol = corePlayer.state.volume;
      if (curVol > 0.5) {
        _preMuteVolume = curVol;
        corePlayer.setVolume(0.0);
      } else {
        corePlayer.setVolume(_preMuteVolume > 1.0 ? _preMuteVolume : 80.0);
      }
      return true;
    }

    // Arrow Up / Down -> Volume +/- 5%
    if (key == LogicalKeyboardKey.arrowUp) {
      final nextVol = (corePlayer.state.volume + 5.0).clamp(0.0, 100.0);
      corePlayer.setVolume(nextVol);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      final nextVol = (corePlayer.state.volume - 5.0).clamp(0.0, 100.0);
      corePlayer.setVolume(nextVol);
      return true;
    }

    // Arrow Right / Left -> Seek +/- 5s (Shift = Next/Prev)
    if (key == LogicalKeyboardKey.arrowRight) {
      if (shift && isDown) {
        notifier.next();
      } else {
        final pos = notifier.positionNotifier.value;
        final dur = notifier.durationNotifier.value;
        final nextPos = pos + const Duration(seconds: 5);
        notifier.seek(dur > Duration.zero && nextPos > dur ? dur : nextPos);
      }
      return true;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (shift && isDown) {
        notifier.previous();
      } else {
        final pos = notifier.positionNotifier.value;
        final nextPos = pos - const Duration(seconds: 5);
        notifier.seek(nextPos < Duration.zero ? Duration.zero : nextPos);
      }
      return true;
    }

    // 1..4 -> Quick Tab Navigation (when Full Player is collapsed)
    if (isDown && _morphKey.currentState?.isExpanded != true) {
      final tabTarget = switch (key) {
        LogicalKeyboardKey.digit1 => 0,
        LogicalKeyboardKey.digit2 => 1,
        LogicalKeyboardKey.digit3 => 2,
        LogicalKeyboardKey.digit4 => 3,
        _ => -1,
      };
      if (tabTarget >= 0) {
        setState(() => _tabIndex = tabTarget);
        return true;
      }
    }

    return false;
  }
  Future<void> _addCustomFolderFlow() async {
    String? picked = await CustomFoldersStore.pickFolderNative();
    if (picked == null && mounted) {
      final ctrl = TextEditingController();
      picked = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Add Music Folder'),
          content: TextField(
            controller: ctrl,
            decoration: const InputDecoration(hintText: r'D:\Music\Albums'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('Add'),
            ),
          ],
        ),
      );
    }
    if (picked != null && picked.isNotEmpty) {
      await CustomFoldersStore.addFolder(picked);
      final updated = await CustomFoldersStore.load();
      if (mounted) setState(() => _customFolders = updated);
      await _initLibrary();
    }
  }

  Future<void> _removeCustomFolderFlow(String path) async {
    await CustomFoldersStore.removeFolder(path);
    final updated = await CustomFoldersStore.load();
    if (mounted) setState(() => _customFolders = updated);
    await _initLibrary();
  }

  Future<void> _initLibrary({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _permissionDenied = false;
      });
    }

    if (Platform.isAndroid) {
      await Permission.notification.request();
      var granted = await Permission.manageExternalStorage.isGranted;
      if (!granted) {
        granted = (await Permission.manageExternalStorage.request()).isGranted;
      }
      if (!granted) {
        final audio = await Permission.audio.request();
        final video = await Permission.videos.request();
        final storage = await Permission.storage.request();
        granted = audio.isGranted || video.isGranted || storage.isGranted;
      }
      if (!granted) {
        if (mounted) {
          setState(() {
            _loading = false;
            _permissionDenied = true;
          });
        }
        return;
      }
    }

    final customPaths = await CustomFoldersStore.load();
    if (mounted) _customFolders = customPaths;
    final rootPath = Platform.isAndroid
        ? '/storage/emulated/0'
        : Platform.environment['USERPROFILE'] ?? '.';

    final prevRoot = _breadcrumbs.isNotEmpty ? _breadcrumbs.first : null;
    late final YoinFolder root;
    if (customPaths.isNotEmpty) {
      final scanned = <YoinFolder>[];
      for (final cp in customPaths) {
        if (Directory(cp).existsSync()) {
          scanned.add(await FolderScanner.scanRootIncremental(cp, prevRoot));
        }
      }
      final total = scanned.fold<int>(0, (sum, f) => sum + f.totalTracks);
      root = YoinFolder(
        name: 'Library',
        path: rootPath,
        subfolders: scanned,
        tracks: const [],
        totalTracks: total,
      );
    } else {
      root = await FolderScanner.scanRootIncremental(rootPath, prevRoot);
    }
    await YoinDb.saveCachedLibrary(root);

    if (!mounted) return;
    ref
        .read(yoinPlayerProvider.notifier)
        .setLocalLibraryReference(root.allTracksRecursive);
    setState(() {
      if (_breadcrumbs.isEmpty) {
        _setRootWithSmartEntry(root);
      } else {
        final targetPath = _breadcrumbs.last.path;
        final trail = _findFolderTrail(root, targetPath);
        if (trail != null) {
          _breadcrumbs
            ..clear()
            ..addAll(trail);
        } else {
          _setRootWithSmartEntry(root);
        }
      }
      _loading = false;
    });
    _loadCurrentFolderProfile();
    _loadRecentTracks(root);
  }

  void _openGlobalSearch(Color accent, YoinPlayerNotifier playerNotifier) {
    final root = _breadcrumbs.isNotEmpty ? _breadcrumbs.first : null;
    Navigator.push(
      context,
      PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => GlobalSearchScreen(
          rootFolder: root,
          overrides: _overrides,
          hiddenPaths: _hiddenPaths,
          hideNoisy: _hideNoisy,
          accentColor: accent,
          onSelectTrack: (q, idx) =>
              playerNotifier.playTracks(q, startIndex: idx),
          onOpenFolder: (target) {
            if (root == null) return;
            final trail = _findFolderTrail(root, target.path);
            setState(() {
              _tabIndex = 1;
              if (trail != null) {
                _breadcrumbs
                  ..clear()
                  ..addAll(trail);
              }
            });
            _loadCurrentFolderProfile();
          },
          onSearchOnline: (query) {
            _openDiscoverPage(root, initialQuery: query);
          },
        ),
        transitionsBuilder: (_, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  }

  
  void _openTrackActionSheet(
    YoinTrack track,
    TrackOverride? ov,
    YoinFolder? currentFolder,
    YoinPlayerNotifier notifier,
    Color accent,
  ) {
    final parsed = MediaNameCleaner.parse(track.title);
    final displayTitle = ov?.customTitle ?? parsed.title;
    final isPinnedHere = _pinnedHybridTracks.any((h) => h.path == track.path);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0C0F1A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
              leading: Icon(Icons.sell_rounded, color: accent),
              title: const Text('Manage #Vibe Tags',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              onTap: () {
                Navigator.pop(ctx);
                openVibeTagSheet(context, track);
              },
            ),
            ListTile(
                leading: TrackThumbnail(track: track, size: 46, radius: 12),
                title: Text(displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text(
                  '${ov?.customArtist ?? track.artistOverride ?? parsed.artist ?? YoinTheme.cleanFolderLabel(p.basename(track.folderPath))} • ${track.extension}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Divider(height: 12),
              ListTile(
                leading: Icon(Icons.playlist_play_rounded, color: accent),
                title: const Text('Play Next'),
                onTap: () {
                  Navigator.pop(ctx);
                  notifier.playNext(track);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                        duration: const Duration(seconds: 1),
                        content: Text('Playing "$displayTitle" next')),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.add_to_queue_rounded,
                    color: Colors.white70),
                title: const Text('Add to Queue'),
                onTap: () {
                  Navigator.pop(ctx);
                  notifier.addToQueue(track);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                        duration: const Duration(seconds: 1),
                        content: Text('Added "$displayTitle" to queue')),
                  );
                },
              ),
              if (currentFolder != null)
                ListTile(
                  leading: Icon(
                    isPinnedHere
                        ? Icons.folder_off_rounded
                        : Icons.folder_special_rounded,
                    color: accent,
                  ),
                  title: Text(isPinnedHere
                      ? 'Unpin from Current Folder'
                      : 'Pin to Current Folder (Hybrid)'),
                  onTap: () async {
                    Navigator.pop(ctx);
                    if (isPinnedHere) {
                      await HybridFolderStore.removeFromFolder(
                          currentFolder.path, track.path);
                    } else {
                      await HybridFolderStore.pinTrackToFolder(
                          currentFolder.path, track);
                    }
                    await _loadCurrentFolderProfile();
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          duration: const Duration(seconds: 1),
                          content: Text(isPinnedHere
                              ? 'Removed from ${YoinTheme.cleanFolderLabel(currentFolder.name)}'
                              : 'Pinned to ${YoinTheme.cleanFolderLabel(currentFolder.name)}'),
                        ),
                      );
                    }
                  },
                ),
              ListTile(
                leading:
                    const Icon(Icons.favorite_rounded, color: Colors.pinkAccent),
                title: const Text('Toggle Favorite'),
                onTap: () async {
                  Navigator.pop(ctx);
                  final liked = await YoinDb.toggleFavorite(track);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        duration: const Duration(seconds: 1),
                        content: Text(liked
                            ? 'Added to Favorites'
                            : 'Removed from Favorites'),
                      ),
                    );
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.edit_rounded, color: Colors.white70),
                title: const Text('Edit Tag / Cover'),
                onTap: () async {
                  Navigator.pop(ctx);
                  final changed = await showModalBottomSheet<bool>(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => TagCoverEditorSheet(
                      track: track,
                      existingOverride: ov,
                    ),
                  );
                  if (changed == true) await _loadFilterAndOverrides();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _batchAutoFillFolder(YoinFolder folder) async {
    if (_batchFetching) return;
    final targets =
        folder.allTracksRecursive.where((t) => !t.isVideo).toList();
    if (targets.isEmpty) return;

    setState(() {
      _batchFetching = true;
      _cancelBatch = false;
      _batchDone = 0;
      _batchTotal = targets.length;
    });

    for (final track in targets) {
      if (_cancelBatch || !mounted) break;
      final existingArt = await ThumbnailCache.getThumbnail(
        track,
        maxSize: 220,
        autoFetchOnline: false,
      );
      if (existingArt == null) {
        await ThumbnailCache.fetchOnlineCover(track, forceRetry: false);
      }
      final existingLyrics = await LyricsEngine.loadFromSidecar(track.path);
      if (existingLyrics.isEmpty) {
        await LyricsEngine.fetchAndCacheBestLyrics(
          mediaPath: track.path,
          rawTitle: track.title,
          forceRetry: false,
        );
      }
      if (mounted) setState(() => _batchDone++);
    }

    if (mounted) {
      setState(() => _batchFetching = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'Auto-synced covers & lyrics for $_batchDone/${targets.length} tracks'),
        ),
      );
    }
  }

  Future<void> _openWifiDrop(YoinFolder folder) async {
    final receivedAny = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => WifiDropSheet(
        targetFolderName: folder.name,
        targetFolderPath: folder.path,
      ),
    );
    if (receivedAny == true) {
      _initLibrary();
    }
  }

  Widget _buildFoldersTab(
    YoinFolder? currentFolder,
    YoinPlayerState playerState,
    YoinPlayerNotifier playerNotifier,
    YoinVisualSettings visual,
    Color accent,
  ) {
    if (_loading) {
      return Center(child: CircularProgressIndicator(color: accent));
    }
    if (_permissionDenied) {
      return Center(
        child: FilledButton.icon(
          onPressed: _initLibrary,
          icon: const Icon(Icons.folder_open_rounded),
          label: const Text('Grant Folder Access'),
        ),
      );
    }
    if (currentFolder == null) {
      return const Center(child: Text('No folders found.'));
    }

    final visibleSubs =
        currentFolder.subfolders.where((f) => !_isFolderHidden(f)).toList();
    final combinedRaw = <YoinTrack>[
      ...currentFolder.tracks,
      ..._pinnedHybridTracks,
    ];
    final sortedAll = FolderSortStore.sortTracks(
      metadata: _trackMetadata,
      tracks: combinedRaw,
      mode: _sortMode,
      overrides: _overrides,
      savedAlbumOrder: _savedAlbumOrder,
      customOrder: _customTrackOrder,
    );
    final tracks = sortedAll.where((t) {
      return switch (_trackFilter) {
        'audio' => !t.isVideo,
        'video' => t.isVideo,
        'lrc' => t.lrcPath != null,
        _ => true,
      };
    }).toList();

    final resumeIdx = _currentFolderProfile.lastTrackPath != null
        ? sortedAll
            .indexWhere((t) => t.path == _currentFolderProfile.lastTrackPath)
        : -1;

    final isLeafMusicFolder = visibleSubs.isEmpty && sortedAll.isNotEmpty;
    final isTopLevelHub = visibleSubs.length >= 3 && sortedAll.isEmpty;
    final cardR = visual.cardRadius;

    return CustomScrollView(
          key: ValueKey(currentFolder.path),
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        if (_batchFetching || _resolvingAlbumOrder)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: yoinSkinSurfaceDecoration(visual: visual, accent: accent, selected: false),
                child: Row(
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: accent),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _resolvingAlbumOrder
                            ? 'Matching original album tracklist...'
                            : 'Syncing covers & lyrics ($_batchDone / $_batchTotal)...',
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (_batchFetching)
                      GestureDetector(
                        onTap: () => _cancelBatch = true,
                        child: Text('Stop',
                            style: yoinSkinTitleStyle(visual: visual, accent: accent, fontSize: 12, active: false)),
                      ),
                  ],
                ),
              ),
            ),
          ),

        // Breadcrumbs + Grid/List Toggle
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 14, 6),
            child: Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 30,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _breadcrumbs.length,
                      separatorBuilder: (_, _) => Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: Colors.white.withValues(alpha: 0.35),
                      ),
                      itemBuilder: (_, i) {
                        final isLast = i == _breadcrumbs.length - 1;
                        return GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() {
                              _breadcrumbs.removeRange(
                                  i + 1, _breadcrumbs.length);
                            });
                            _loadCurrentFolderProfile();
                          },
                          child: Center(
                            child: Text(
                              YoinTheme.cleanFolderLabel(_breadcrumbs[i].name),
                              style: TextStyle(
                                fontFamily: (visual.isHifi || visual.isMonolith)
                                    ? 'monospace'
                                    : null,
                                fontSize: 12.5,
                                fontWeight:
                                    isLast ? FontWeight.w800 : FontWeight.w500,
                                color: isLast
                                    ? Colors.white
                                    : Colors.white.withValues(alpha: 0.52),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                if (visibleSubs.isNotEmpty)
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _folderGridMode = !_folderGridMode);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 5),
                      decoration: yoinSkinSurfaceDecoration(visual: visual, accent: accent, selected: false),
                      child: Icon(
                        _folderGridMode
                            ? Icons.view_list_rounded
                            : Icons.grid_view_rounded,
                        size: 17,
                        color: Colors.white70,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),

        // Folder Hero Banner (Inside Album / Music Folder)
        if (isLeafMusicFolder)
          SliverToBoxAdapter(
            child: YoinFullBleedFolderHeader(
              folder: currentFolder,
              trackCount: tracks.length,
              visual: visual,
              accent: accent,
              coverPath: _savedAlbumOrder?.coverPath,
              artistSubtitle: _savedAlbumOrder?.artistName,
              isResolvingOrder: _resolvingAlbumOrder,
              onAutoOrder: currentFolder.tracks.isNotEmpty
                  ? () => _autoFetchAlbumOrder(currentFolder)
                  : null,
              onPlay: () {
                HapticFeedback.mediumImpact();
                playerNotifier.playTracks(tracks);
              },
              onShuffle: () {
                HapticFeedback.mediumImpact();
                final shuf = List<YoinTrack>.from(tracks)..shuffle();
                playerNotifier.playTracks(shuf);
              },
            ),
          ),

        // Jump Back In Rail
        if (isTopLevelHub && _recentTracks.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
              child: Text(
                'JUMP BACK IN',
                style: TextStyle(
                  fontFamily:
                      (visual.isHifi || visual.isMonolith) ? 'monospace' : null,
                  fontSize: 11,
                  letterSpacing: 1.4,
                  fontWeight: FontWeight.w800,
                  color: Colors.white.withValues(alpha: 0.55),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 118,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: _recentTracks.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (_, i) {
                  final t = _recentTracks[i];
                  final parsed = MediaNameCleaner.parse(t.title);
                  return GestureDetector(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      playerNotifier.playTracks(_recentTracks, startIndex: i);
                    },
                    child: SizedBox(
                      width: 86,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TrackThumbnail(
                            track: t,
                            size: 84,
                            radius: visual.isMonolith
                                ? 0
                                : (visual.isHifi ? 6 : 16),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            _overrides[t.path]?.customTitle ?? parsed.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 10)),
        ],

        // Action, Sort, Auto-Order & Filter Strip
        if (currentFolder.totalTracks > 0 &&
            (!isLeafMusicFolder || resumeIdx >= 0 || sortedAll.isNotEmpty))
          SliverToBoxAdapter(
            child: SizedBox(
              height: 38,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  if (!isLeafMusicFolder) ...[
                    GestureDetector(
                      onTap: () {
                        HapticFeedback.lightImpact();
                        playerNotifier
                            .playTracks(currentFolder.allTracksRecursive);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: visual.isHifi ? accent : Colors.white,
                          borderRadius: BorderRadius.circular(
                              visual.isMonolith ? 0 : 99),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.play_arrow_rounded,
                                size: 17, color: Colors.black),
                            SizedBox(width: 4),
                            Text('Play All',
                                style: yoinSkinTitleStyle(visual: visual, accent: accent, fontSize: 12, active: false)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () {
                        HapticFeedback.lightImpact();
                        final all = List<YoinTrack>.from(
                            currentFolder.allTracksRecursive)
                          ..shuffle();
                        playerNotifier.playTracks(all);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 13, vertical: 8),
                        decoration: yoinSkinSurfaceDecoration(visual: visual, accent: accent, selected: false),
                        child: Row(
                          children: [
                            Icon(Icons.shuffle_rounded,
                                size: 15, color: accent),
                            const SizedBox(width: 5),
                            Text('Shuffle All',
                                style: yoinSkinTitleStyle(visual: visual, accent: accent, fontSize: 12, active: false)),
                          ],
                        ),
                      ),
                    ),
                  ],

                  // Sort Picker Pill (Always visible when folder has tracks!)
                  if (sortedAll.isNotEmpty) ...[
                    if (!isLeafMusicFolder) const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        _openSortSheet(currentFolder, visual, accent);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: yoinSkinSurfaceDecoration(visual: visual, accent: accent, selected: false),
                        child: Row(
                          children: [
                            Icon(Icons.sort_rounded, size: 15, color: accent),
                            const SizedBox(width: 5),
                            Text(
                              _sortMode.shortLabel,
                              style: TextStyle(
                                fontFamily:
                                    (visual.isHifi || visual.isMonolith)
                                        ? 'monospace'
                                        : null,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: accent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                    // 1-Tap Auto-Fetch Official Album Order Pill
                    GestureDetector(
                      onTap: _resolvingAlbumOrder
                          ? null
                          : () {
                              HapticFeedback.lightImpact();
                              _autoFetchAlbumOrder(currentFolder);
                            },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: _savedAlbumOrder != null
                              ? accent.withValues(alpha: 0.2)
                              : Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(
                              visual.isMonolith ? 0 : 99),
                          border: Border.all(
                            color: _savedAlbumOrder != null
                                ? accent
                                : Colors.white.withValues(alpha: 0.16),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.auto_fix_high_rounded,
                              size: 14,
                              color: _savedAlbumOrder != null
                                  ? accent
                                  : Colors.white70,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              _savedAlbumOrder != null
                                  ? 'Album Synced ✓'
                                  : 'Auto-Order',
                              style: TextStyle(
                                fontFamily:
                                    (visual.isHifi || visual.isMonolith)
                                        ? 'monospace'
                                        : null,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: _savedAlbumOrder != null
                                    ? accent
                                    : Colors.white70,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],

                  if (resumeIdx >= 0) ...[
                    const SizedBox(width: 7),
                    GestureDetector(
                      onTap: () {
                        HapticFeedback.lightImpact();
                        playerNotifier.playTracks(
                          sortedAll,
                          startIndex: resumeIdx,
                          startPosition: Duration(
                            milliseconds: _currentFolderProfile.lastPositionMs,
                          ),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: yoinSkinSurfaceDecoration(visual: visual, accent: accent, selected: false),
                        child: Row(
                          children: [
                            Icon(Icons.history_rounded,
                                size: 15, color: accent),
                            const SizedBox(width: 4),
                            Text('Resume',
                                style: yoinSkinTitleStyle(visual: visual, accent: accent, fontSize: 11.5, active: false)),
                          ],
                        ),
                      ),
                    ),
                  ],

                  if (sortedAll.isNotEmpty) ...[
                    const SizedBox(width: 7),
                    for (final f in const [
                      ('all', 'All'),
                      ('audio', 'Audio'),
                      ('video', 'Video'),
                      ('lrc', 'Lyrics'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _trackFilter = f.$1);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: _trackFilter == f.$1
                                  ? accent.withValues(alpha: 0.22)
                                  : Colors.white.withValues(alpha: 0.07),
                              borderRadius: BorderRadius.circular(
                                  visual.isMonolith ? 0 : 99),
                              border: Border.all(
                                color: _trackFilter == f.$1
                                    ? accent.withValues(alpha: 0.65)
                                    : Colors.white.withValues(alpha: 0.12),
                              ),
                            ),
                            child: Text(
                              f.$2,
                              style: yoinSkinTitleStyle(visual: visual, accent: accent, fontSize: 11, active: false),
                            ),
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),

        const SliverToBoxAdapter(child: SizedBox(height: 12)),

        // 2-Column Mosaic Folder Grid
        if (visibleSubs.isNotEmpty && _folderGridMode) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
              child: Text(
                'FOLDERS (${visibleSubs.length})',
                style: TextStyle(
                  fontFamily:
                      (visual.isHifi || visual.isMonolith) ? 'monospace' : null,
                  fontSize: 11,
                  letterSpacing: 1.4,
                  fontWeight: FontWeight.w800,
                  color: Colors.white.withValues(alpha: 0.55),
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverGrid(
              delegate: SliverChildBuilderDelegate(
                (_, i) {
                  final sub = visibleSubs[i];
                  return _VisualFolderCard(
                    folder: sub,
                    accent: accent,
                    overrideCoverPath: _allSavedOrders[sub.path]?.coverPath,
                    radius: cardR,
                    amoled: visual.isAmoled,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _breadcrumbs.add(sub));
                      _loadCurrentFolderProfile();
                    },
                    onPlay: () {
                      HapticFeedback.lightImpact();
                      playerNotifier.playTracks(sub.allTracksRecursive);
                    },
                    onLongPress: () async {
                      await FolderBlacklistStore.hidePath(sub.path);
                      await _loadFilterAndOverrides();
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                              content: Text(
                                  'Hid "${YoinTheme.cleanFolderLabel(sub.name)}"')),
                        );
                      }
                    },
                  );
                },
                childCount: visibleSubs.length,
              ),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 235,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.94,
              ),
            ),
          ),
          if (tracks.isNotEmpty)
            const SliverToBoxAdapter(child: SizedBox(height: 18)),
        ],

        // List Mode Folders
        if (visibleSubs.isNotEmpty && !_folderGridMode)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (_, i) {
                  final sub = visibleSubs[i];
                  return _FolderTile(
                    folder: sub,
                    accent: accent,
                    overrideCoverPath: _allSavedOrders[sub.path]?.coverPath,
                    radius: visual.isMonolith ? 0 : (visual.isHifi ? 8 : 16),
                    amoled: visual.isAmoled,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _breadcrumbs.add(sub));
                      _loadCurrentFolderProfile();
                    },
                    onLongPress: () async {
                      await FolderBlacklistStore.hidePath(sub.path);
                      await _loadFilterAndOverrides();
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                              content: Text(
                                  'Hid "${YoinTheme.cleanFolderLabel(sub.name)}"')),
                        );
                      }
                    },
                  );
                },
                childCount: visibleSubs.length,
              ),
            ),
          ),

        // Tracks List (Supports Manual Drag-to-Reorder + Official Album Track Numbers)
        if (tracks.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            sliver: (_sortMode == TrackSortMode.custom && _trackFilter == 'all')
                ? SliverReorderableList(
                    itemCount: tracks.length,
                    proxyDecorator: (child, _, _) => Material(
                      color: const Color(0xFF171B2C),
                      elevation: 8,
                      borderRadius: BorderRadius.circular(14),
                      child: child,
                    ),
                    onReorderItem: (oldIdx, newIdx) async {
                      final target = newIdx.clamp(0, tracks.length - 1);
                      HapticFeedback.selectionClick();
                      final reordered = List<YoinTrack>.from(tracks);
                      final moved = reordered.removeAt(oldIdx);
                      reordered.insert(target, moved);
                      final paths = reordered.map((t) => t.path).toList();
                      setState(() => _customTrackOrder = paths);
                      await FolderSortStore.saveCustomOrder(
                          currentFolder.path, paths);
                    },
                    itemBuilder: (_, idx) {
                      final track = tracks[idx];
                      final isActive =
                          playerState.currentTrack?.path == track.path;
                      final ov = _overrides[track.path];
                      return KeyedSubtree(
                        key: ValueKey(track.path),
                        child: _TrackTile(
                          track: track,
                          overrideData: ov,
                          accent: accent,
                          radius:
                              visual.isMonolith ? 0 : (visual.isHifi ? 8 : 16),
                          isActive: isActive,
                          isPlaying: isActive && playerState.isPlaying,
                          dragIndex: idx,
                          albumCoverPath: (!track.isVideo && (_savedAlbumOrder?.trackCodes.containsKey(track.path) ?? false))
                              ? _savedAlbumOrder?.coverPath
                              : null,
                          albumArtist: (!track.isVideo &&
                                  (_savedAlbumOrder?.trackCodes.containsKey(track.path) ?? false) &&
                                  (_savedAlbumOrder?.artistName.isNotEmpty ?? false))
                              ? _savedAlbumOrder?.artistName
                              : null,
                          onTap: () {
                            HapticFeedback.lightImpact();
                            playerNotifier.playTracks(tracks, startIndex: idx);
                          },
                          onMoreTap: () {
                            HapticFeedback.selectionClick();
                            _openTrackActionSheet(
                              track,
                              ov,
                              currentFolder,
                              playerNotifier,
                              accent,
                            );
                          },
                        ),
                      );
                    },
                  )
                : SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (_, idx) {
                        final track = tracks[idx];
                        final isActive =
                            playerState.currentTrack?.path == track.path;
                        final ov = _overrides[track.path];
                        final code = _sortMode == TrackSortMode.albumOrder
                            ? FolderSortStore.effectiveTrackCode(
                                track, _savedAlbumOrder)
                            : null;
                        final trackNumLabel = code != null
                            ? SavedAlbumOrder.formatTrackCode(code)
                            : (_sortMode == TrackSortMode.albumOrder
                                ? '•'
                                : null);

                        return _TrackTile(
                          track: track,
                          overrideData: ov,
                          accent: accent,
                          radius:
                              visual.isMonolith ? 0 : (visual.isHifi ? 8 : 16),
                          isActive: isActive,
                          isPlaying: isActive && playerState.isPlaying,
                          trackNumberLabel: trackNumLabel,
                          albumCoverPath: (!track.isVideo && (_savedAlbumOrder?.trackCodes.containsKey(track.path) ?? false))
                              ? _savedAlbumOrder?.coverPath
                              : null,
                          albumArtist: (!track.isVideo &&
                                  (_savedAlbumOrder?.trackCodes.containsKey(track.path) ?? false) &&
                                  (_savedAlbumOrder?.artistName.isNotEmpty ?? false))
                              ? _savedAlbumOrder?.artistName
                              : null,
                          onTap: () {
                            HapticFeedback.lightImpact();
                            playerNotifier.playTracks(tracks, startIndex: idx);
                          },
                          onMoreTap: () {
                            HapticFeedback.selectionClick();
                            _openTrackActionSheet(
                              track,
                              ov,
                              currentFolder,
                              playerNotifier,
                              accent,
                            );
                          },
                        );
                      },
                      childCount: tracks.length,
                    ),
                  ),
          ),

        const SliverToBoxAdapter(child: SizedBox(height: 205)),
      ],
    );
  }

  void _openDiscoverPage(YoinFolder? rootFolder, {String? initialQuery}) {
    final visual = ref.read(yoinVisualSettingsProvider);
    final isMonoFont = visual.isMonolith || visual.isHifi;
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          backgroundColor: yoinSkinBaseBg(visual),
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            title: Text(
              isMonoFont ? 'DISCOVER' : 'Discover',
              style: TextStyle(
                fontFamily: isMonoFont ? 'monospace' : null,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          body: DiscoverTab(
            localTracks: rootFolder?.allTracksRecursive ?? const [],
            externalQuery: initialQuery,
            externalQueryNonce: initialQuery != null ? 1 : 0,
          ),
        ),
      ),
    );
  }

  void _openWrappedPage() {
    final visual = ref.read(yoinVisualSettingsProvider);
    final isMonoFont = visual.isMonolith || visual.isHifi;
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          backgroundColor: yoinSkinBaseBg(visual),
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            title: Text(
              isMonoFont ? 'WRAPPED' : 'Wrapped',
              style: TextStyle(
                fontFamily: isMonoFont ? 'monospace' : null,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          body: const WrappedTab(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(
      yoinDownloaderProvider.select((s) => s.completedCounter),
      (prev, next) {
        if (prev != null && next > prev) {
          final savedPath =
              ref.read(yoinDownloaderProvider).lastCompletedFilePath;
          unawaited(_onDownloadCompleted(savedPath));
        }
      },
    );
    final playerState = ref.watch(yoinPlayerProvider);
    final visual = ref.watch(yoinVisualSettingsProvider);
    final playerNotifier = ref.read(yoinPlayerProvider.notifier);
    final currentFolder = _breadcrumbs.isNotEmpty ? _breadcrumbs.last : null;
    final rootFolder = _breadcrumbs.isNotEmpty ? _breadcrumbs.first : null;
    final colors = playerState.shaderColors;
    final accent = YoinTheme.skinAccent(visual, colors);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    final isDesktopWide = MediaQuery.sizeOf(context).width >= 900;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          if (_morphKey.currentState?.isExpanded == true) {
            _morphKey.currentState?.collapse();
            return;
          }
          if (_tabIndex == 1 && _breadcrumbs.length > 1) {
            setState(() => _breadcrumbs.removeLast());
            _loadCurrentFolderProfile();
          } else if (_tabIndex != 0) {
            setState(() => _tabIndex = 0);
          } else {
            SystemNavigator.pop();
          }
        }
      },
      child: Scaffold(
        extendBody: true,
        backgroundColor:
            visual.isMonolith ? Colors.black : const Color(0xFF06070E),
        body: ValueListenableBuilder<bool>(
          valueListenable: YoinWindowController.instance.isMiniMode,
          builder: (context, isMiniMode, child) {
            if (isMiniMode) {
              return Stack(
                fit: StackFit.expand,
                children: [
                  YoinWinSystemBridge(
                    track: playerState.currentTrack,
                    artBytes: playerState.currentArtBytes,
                    isPlaying: playerState.isPlaying,
                    notifier: playerNotifier,
                  ),
                  YoinFloatingMiniDeck(
                    track: playerState.currentTrack,
                    artBytes: playerState.currentArtBytes,
                    shaderColors: colors,
                    visual: visual,
                    accent: accent,
                    isPlaying: playerState.isPlaying,
                    isFavorite: playerState.isFavorite,
                    positionListenable: playerNotifier.positionNotifier,
                    durationListenable: playerNotifier.durationNotifier,
                    volumeStream:
                        ref.read(yoinCorePlayerProvider).stream.volume,
                    initialVolume:
                        ref.read(yoinCorePlayerProvider).state.volume,
                    onVolumeChanged: (v) =>
                        ref.read(yoinCorePlayerProvider).setVolume(v),
                    onTogglePlay: playerNotifier.togglePlayPause,
                    onNext: playerNotifier.next,
                    onPrev: playerNotifier.previous,
                    onSeek: playerNotifier.seek,
                    onToggleFavorite: playerNotifier.toggleFavoriteCurrent,
                    onCycleSkin: () => ref
                        .read(yoinVisualSettingsProvider.notifier)
                        .cycleSkin(),
                    onExitMiniMode: () =>
                        YoinWindowController.instance.setMiniMode(false),
                  ),
                ],
              );
            }
            return child!;
          },
          child: Stack(
          fit: StackFit.expand,
          children: [
            // Skin-Aware Backdrop
            if (visual.isMonolith)
              const ColoredBox(color: Colors.black)
            else if (visual.isHifi)
              const ColoredBox(color: YoinTheme.hifiBg)
            else if (visual.isAmoled)
              const ColoredBox(color: YoinTheme.amoled)
            else
              FluidBackground(
                isPlaying: playerState.isPlaying,
                colorA: colors[0],
                colorB: colors[1],
                colorC: colors[2],
              ),

            YoinWinSystemBridge(
              track: playerState.currentTrack,
              artBytes: playerState.currentArtBytes,
              isPlaying: playerState.isPlaying,
              notifier: playerNotifier,
            ),

            if (isDesktopWide)
              YoinDesktopShell(
                tabIndex: _tabIndex,
                onSelectTab: (i) => setState(() => _tabIndex = i),
                visual: visual,
                accent: accent,
                shaderColors: colors,
                customFolders: _customFolders,
                onAddCustomFolder: _addCustomFolderFlow,
                onOpenSearch: () => _openGlobalSearch(accent, playerNotifier),
                currentTrack: playerState.currentTrack,
                artBytes: playerState.currentArtBytes,
                isPlaying: playerState.isPlaying,
                onTogglePlay: () => playerNotifier.togglePlayPause(),
                onNext: () => playerNotifier.next(),
                onPrev: () => playerNotifier.previous(),
                onExpandPlayer: () => _morphKey.currentState?.expand(),
                positionListenable: playerNotifier.positionNotifier,
                durationListenable: playerNotifier.durationNotifier,
                onSeek: playerNotifier.seek,
                isShuffle: playerState.isShuffle,
                repeatMode: playerState.repeatMode,
                isFavorite: playerState.isFavorite,
                onToggleShuffle: playerNotifier.toggleShuffle,
                onCycleRepeat: playerNotifier.cycleRepeat,
                onToggleFavorite: playerNotifier.toggleFavoriteCurrent,
                volumeStream: ref.read(yoinCorePlayerProvider).stream.volume,
                initialVolume: ref.read(yoinCorePlayerProvider).state.volume,
                onVolumeChanged: (v) => ref.read(yoinCorePlayerProvider).setVolume(v),
                onCycleSkin: () => ref.read(yoinVisualSettingsProvider.notifier).cycleSkin(),
                body:             SafeArea(
              bottom: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ZERO-OVERFLOW Top Bar + 1-Tap 3-Skin Switcher
                  if (_tabIndex == 1 || _tabIndex == 2) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                      child: Row(
                        children: [
                          Text(
                            visual.isCyber
                                ? (_tabIndex == 1 ? '// FOLDERS' : '// LIBRARY')
                                : (visual.isMonolith || visual.isHifi)
                                    ? (_tabIndex == 1 ? 'FOLDERS' : 'LIBRARY')
                                    : (_tabIndex == 1 ? 'Folders' : 'Library'),
                            style: yoinSkinTitleStyle(
                              visual: visual,
                              accent: accent,
                              fontSize: visual.isMonolith ? 20 : 23,
                              active: false,
                            ),
                          ),
                          const Spacer(),
                          YoinCompactIconBtn(
                            icon: Icons.search_rounded,
                            visual: visual,
                            accent: accent,
                            onTap: () =>
                                _openGlobalSearch(accent, playerNotifier),
                          ),
                        ],
                      ),
                    ),
                    if (visual.isMonolith)
                      Divider(
                        height: 1,
                        thickness: 1,
                        color: Colors.white.withValues(alpha: 0.24),
                      ),
                  ],
                  // Active Tab Content
                  Expanded(
                    child: IndexedStack(
                      index: _tabIndex,
                      children: [
                        HomeScreen(
                          folders: rootFolder?.subfolders ?? const [],
                          allTracks:
                              rootFolder?.allTracksRecursive ?? const [],
                          savedOrders: _allSavedOrders,
                          overrides: _overrides,
                          onOpenFolder: (folder) {
                            final trail = rootFolder != null
                                ? _findFolderTrail(rootFolder, folder.path)
                                : null;
                            setState(() {
                              _tabIndex = 1;
                              if (trail != null && trail.isNotEmpty) {
                                _breadcrumbs
                                  ..clear()
                                  ..addAll(trail);
                              }
                            });
                            _loadCurrentFolderProfile();
                          },
                          onOpenLibrary: () => setState(() => _tabIndex = 2),
                          customFolders: _customFolders,
                          onAddCustomFolder: _addCustomFolderFlow,
                          onRemoveCustomFolder: _removeCustomFolderFlow,
                          onOpenWrapped: _openWrappedPage,
                          onOpenDiscover: () => _openDiscoverPage(rootFolder),
                          onOpenSearch: () =>
                              _openGlobalSearch(accent, playerNotifier),
                          onOpenDriveMode: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => const DriveModeScreen(),
                            ),
                          ),
                          onExpandPlayer: () =>
                              _morphKey.currentState?.expand(),
                        ),
                        _buildFoldersTab(
                          currentFolder,
                          playerState,
                          playerNotifier,
                          visual,
                          accent,
                        ),
                        const VibeLibraryWrapper(child: LibraryTab()),
                        SettingsScreen(
                          embedded: true,
                          currentFolder: currentFolder,
          onWifiDrop: () {
            if (currentFolder != null) _openWifiDrop(currentFolder);
          },
          onBatchSync: () {
            if (currentFolder != null) _batchAutoFillFolder(currentFolder);
          },
          onAutoOrder: () {
            if (currentFolder != null) _autoFetchAlbumOrder(currentFolder);
          },
          onRescan: () => _initLibrary(silent: false),
          onDataChanged: () async {
            await _loadFilterAndOverrides();
            await _loadCurrentFolderProfile();
            await ref
                .read(yoinPlayerProvider.notifier)
                .refreshCurrentMetadata();
          },
        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
              )
            else
            SafeArea(
              bottom: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ZERO-OVERFLOW Top Bar + 1-Tap 3-Skin Switcher
                  if (_tabIndex == 1 || _tabIndex == 2) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                      child: Row(
                        children: [
                          Text(
                            visual.isCyber
                                ? (_tabIndex == 1 ? '// FOLDERS' : '// LIBRARY')
                                : (visual.isMonolith || visual.isHifi)
                                    ? (_tabIndex == 1 ? 'FOLDERS' : 'LIBRARY')
                                    : (_tabIndex == 1 ? 'Folders' : 'Library'),
                            style: yoinSkinTitleStyle(
                              visual: visual,
                              accent: accent,
                              fontSize: visual.isMonolith ? 20 : 23,
                              active: false,
                            ),
                          ),
                          const Spacer(),
                          YoinCompactIconBtn(
                            icon: Icons.search_rounded,
                            visual: visual,
                            accent: accent,
                            onTap: () =>
                                _openGlobalSearch(accent, playerNotifier),
                          ),
                        ],
                      ),
                    ),
                    if (visual.isMonolith)
                      Divider(
                        height: 1,
                        thickness: 1,
                        color: Colors.white.withValues(alpha: 0.24),
                      ),
                  ],
                  // Active Tab Content
                  Expanded(
                    child: IndexedStack(
                      index: _tabIndex,
                      children: [
                        HomeScreen(
                          folders: rootFolder?.subfolders ?? const [],
                          allTracks:
                              rootFolder?.allTracksRecursive ?? const [],
                          savedOrders: _allSavedOrders,
                          overrides: _overrides,
                          onOpenFolder: (folder) {
                            final trail = rootFolder != null
                                ? _findFolderTrail(rootFolder, folder.path)
                                : null;
                            setState(() {
                              _tabIndex = 1;
                              if (trail != null && trail.isNotEmpty) {
                                _breadcrumbs
                                  ..clear()
                                  ..addAll(trail);
                              }
                            });
                            _loadCurrentFolderProfile();
                          },
                          onOpenLibrary: () => setState(() => _tabIndex = 2),
                          customFolders: _customFolders,
                          onAddCustomFolder: _addCustomFolderFlow,
                          onRemoveCustomFolder: _removeCustomFolderFlow,
                          onOpenWrapped: _openWrappedPage,
                          onOpenDiscover: () => _openDiscoverPage(rootFolder),
                          onOpenSearch: () =>
                              _openGlobalSearch(accent, playerNotifier),
                          onOpenDriveMode: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => const DriveModeScreen(),
                            ),
                          ),
                          onExpandPlayer: () =>
                              _morphKey.currentState?.expand(),
                        ),
                        _buildFoldersTab(
                          currentFolder,
                          playerState,
                          playerNotifier,
                          visual,
                          accent,
                        ),
                        const VibeLibraryWrapper(child: LibraryTab()),
                        SettingsScreen(
                          embedded: true,
                          currentFolder: currentFolder,
          onWifiDrop: () {
            if (currentFolder != null) _openWifiDrop(currentFolder);
          },
          onBatchSync: () {
            if (currentFolder != null) _batchAutoFillFolder(currentFolder);
          },
          onAutoOrder: () {
            if (currentFolder != null) _autoFetchAlbumOrder(currentFolder);
          },
          onRescan: () => _initLibrary(silent: false),
          onDataChanged: () async {
            await _loadFilterAndOverrides();
            await _loadCurrentFolderProfile();
            await ref
                .read(yoinPlayerProvider.notifier)
                .refreshCurrentMetadata();
          },
        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Smooth Bottom Fade Scrim (Skin-Matched)
            if (!isDesktopWide)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: bottomInset +
                  (playerState.currentTrack != null
                      ? (visual.isMonolith ? 132 : 172)
                      : (visual.isMonolith ? 68 : 96)),
              child: IgnorePointer(
                child: Builder(
                  builder: (_) {
                    final scrimBase = yoinSkinBaseBg(visual);
                    return Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            scrimBase.withValues(alpha: 0.84),
                            scrimBase.withValues(alpha: 0.98),
                          ],
                          stops: const [0.0, 0.45, 1.0],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),

            // Skin-Aware Floating Capsule / Flush MONO Console Navigation Dock
            if (!isDesktopWide)
            Positioned(
            left: visual.isMonolith ? 0 : YoinDockMetrics.horizontalMargin,
            right: visual.isMonolith ? 0 : YoinDockMetrics.horizontalMargin,
            bottom: visual.isMonolith
                ? 0
                : bottomInset + YoinDockMetrics.bottomMargin,
            child: YoinUnifiedDockSurface(
              visual: visual,
              accent: accent,
              hasTrack: playerState.currentTrack != null,
              bottomSafeInset: visual.isMonolith ? bottomInset : 0.0,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (playerState.currentTrack != null) ...[
                    const SizedBox(height: YoinDockMetrics.miniPlayerHeight),
                    YoinDockProgressHairline(
                      positionListenable:
                          ref.read(yoinPlayerProvider.notifier).positionNotifier,
                      durationListenable:
                          ref.read(yoinPlayerProvider.notifier).durationNotifier,
                      visual: visual,
                      accent: accent,
                    ),
                  ],
                  YoinCompactNavStrip(
                    items: const [
                      YoinDockNavItem(
                        icon: Icons.home_outlined,
                        activeIcon: Icons.home_rounded,
                        label: 'Home',
                      ),
                      YoinDockNavItem(
                        icon: Icons.folder_outlined,
                        activeIcon: Icons.folder_rounded,
                        label: 'Folders',
                      ),
                      YoinDockNavItem(
                        icon: Icons.library_music_outlined,
                        activeIcon: Icons.library_music_rounded,
                        label: 'Library',
                      ),
                      YoinDockNavItem(
                        icon: Icons.settings_outlined,
                        activeIcon: Icons.settings_rounded,
                        label: 'Settings',
                      ),
                    ],
                    currentIndex: _tabIndex,
                    onSelect: (i) => setState(() => _tabIndex = i),
                    visual: visual,
                    accent: accent,
                  ),
                ],
              ),
            ),
          ),

          // True Physics Morphing Mini-to-Full Player (Topmost Layer)
          MorphingPlayerOverlay(
            key: _morphKey,
            bottomDockClearance: isDesktopWide
                ? -220.0
                : (bottomInset +
                    (visual.isMonolith
                        ? 0.0
                        : (YoinDockMetrics.bottomMargin + 1.0)) +
                    YoinDockMetrics.navStripHeight +
                    YoinDockMetrics.dividerHeight),
          ),
          ],
        )
        ),
      ),
    );
  }
}



class _VisualFolderCard extends ConsumerWidget {
  const _VisualFolderCard({
    required this.folder,
    required this.accent,
    required this.radius,
    required this.amoled,
    required this.onTap,
    required this.onPlay,
    required this.onLongPress,
    this.overrideCoverPath,
  });

  final YoinFolder folder;
  final Color accent;
  final double radius;
  final bool amoled;
  final VoidCallback onTap;
  final VoidCallback onPlay;
  final VoidCallback onLongPress;
  final String? overrideCoverPath;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final isMono = visual.isMonolith;
    final isHifi = visual.isHifi;
    final title = YoinTheme.cleanFolderLabel(folder.name);

    // CYBER: Cut-Corner Neon HUD Cartridge — beveled borders, top neon energy bar, magenta telemetry
    if (visual.isCyber) {
      const cyberShape = BeveledRectangleBorder(
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(14),
          bottomRight: Radius.circular(14),
        ),
        side: BorderSide(color: YoinTheme.cyberCyan, width: 1.25),
      );
      return GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          decoration: ShapeDecoration(
            color: const Color(0xFF070E1F),
            shape: cyberShape,
            shadows: [
              BoxShadow(
                color: YoinTheme.cyberMagenta.withValues(alpha: 0.24),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipPath(
            clipper: const ShapeBorderClipper(shape: cyberShape),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 2.5,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [YoinTheme.cyberCyan, YoinTheme.cyberMagenta],
                    ),
                  ),
                ),
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      FolderMosaicArt(
                        folder: folder,
                        accent: YoinTheme.cyberCyan,
                        size: 170,
                        overrideCoverPath: overrideCoverPath,
                      ),
                      Positioned(
                        top: 6,
                        left: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          color: Colors.black.withValues(alpha: 0.78),
                          child: const Text(
                            '// DIR',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 8.5,
                              fontWeight: FontWeight.w900,
                              color: YoinTheme.cyberCyan,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: 6,
                        right: 6,
                        child: GestureDetector(
                          onTap: onPlay,
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: const ShapeDecoration(
                              color: YoinTheme.cyberMagenta,
                              shape: BeveledRectangleBorder(
                                borderRadius: BorderRadius.only(
                                  topLeft: Radius.circular(7),
                                  bottomRight: Radius.circular(7),
                                ),
                              ),
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              size: 20,
                              color: Colors.black,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.fromLTRB(9, 7, 9, 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF060B18),
                    border: Border(
                      top: BorderSide(
                        color: YoinTheme.cyberCyan.withValues(alpha: 0.55),
                        width: 1.0,
                      ),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '// ${title.toUpperCase()}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.6,
                          color: YoinTheme.cyberCyan,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'TRK_${folder.totalTracks.toString().padLeft(2, '0')} · ACTIVE',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: YoinTheme.cyberMagenta.withValues(alpha: 0.90),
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

    // WARM: 1970s Walnut Vinyl LP Sleeve — double brass trim, serif cream title, brass medallion play
    if (visual.isWarm) {
      return GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF2E2218), Color(0xFF17100B)],
            ),
            border: Border.all(
              color: YoinTheme.warmBrass.withValues(alpha: 0.48),
              width: 1.1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.55),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: YoinTheme.warmBrass.withValues(alpha: 0.22),
                width: 0.8,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      FolderMosaicArt(
                        folder: folder,
                        accent: YoinTheme.warmBrass,
                        size: 170,
                        overrideCoverPath: overrideCoverPath,
                      ),
                      Positioned(
                        bottom: 7,
                        right: 7,
                        child: GestureDetector(
                          onTap: onPlay,
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: YoinTheme.warmBrass,
                              border: Border.all(
                                color: YoinTheme.warmCream,
                                width: 1.4,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.55),
                                  blurRadius: 8,
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              size: 20,
                              color: Color(0xFF1B130D),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.fromLTRB(9, 7, 9, 8),
                  color: const Color(0xFF1A120C),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'serif',
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: YoinTheme.warmCream,
                        ),
                      ),
                      const SizedBox(height: 1.5),
                      Text(
                        '${folder.totalTracks} tracks · LP',
                        style: TextStyle(
                          fontFamily: 'serif',
                          fontSize: 10.5,
                          fontStyle: FontStyle.italic,
                          color: YoinTheme.warmBrass.withValues(alpha: 0.88),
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

    // MONO: Swiss Brutalist Poster — sharp 0px frame, 1.5px white border, stark bottom label block
    if (isMono) {
      return GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          decoration: BoxDecoration(
            color: Colors.black,
            border: Border.all(color: Colors.white, width: 1.4),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    FolderMosaicArt(
                      folder: folder,
                      accent: accent,
                      size: 170,
                      overrideCoverPath: overrideCoverPath,
                    ),
                    Positioned(
                      top: 6,
                      left: 6,
                      child: Container(
                        width: 7,
                        height: 7,
                        color: YoinTheme.monoRed,
                      ),
                    ),
                    Positioned(
                      top: 6,
                      right: 6,
                      child: GestureDetector(
                        onTap: onPlay,
                        child: Container(
                          width: 30,
                          height: 30,
                          color: Colors.white,
                          child: const Icon(
                            Icons.play_arrow_rounded,
                            size: 19,
                            color: Colors.black,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(9, 7, 9, 8),
                decoration: const BoxDecoration(
                  color: Colors.black,
                  border: Border(
                    top: BorderSide(color: Colors.white, width: 1.2),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.8,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '[ ${folder.totalTracks} TRK ]',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white.withValues(alpha: 0.65),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    // HI-FI: Teenage Engineering Field Cartridge — brushed chassis, corner screws, LED header, square orange Play
    if (isHifi) {
      return GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: YoinHardwareDeckFrame(
          visual: visual,
          accent: accent,
          inset: 5,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF2B303D), Color(0xFF1A1E27)],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.22),
                width: 1.1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.50),
                  blurRadius: 12,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 5.5,
                      height: 5.5,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: accent,
                        boxShadow: [
                          BoxShadow(
                            color: accent.withValues(alpha: 0.9),
                            blurRadius: 5,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        'DECK · ${folder.totalTracks}T',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.8,
                          color: Colors.white.withValues(alpha: 0.68),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(5),
                        child: FolderMosaicArt(
                          folder: folder,
                          accent: accent,
                          size: 160,
                          overrideCoverPath: overrideCoverPath,
                        ),
                      ),
                      Positioned(
                        bottom: 6,
                        right: 6,
                        child: GestureDetector(
                          onTap: onPlay,
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: accent,
                              borderRadius: BorderRadius.circular(6),
                              boxShadow: [
                                BoxShadow(
                                  color: accent.withValues(alpha: 0.45),
                                  blurRadius: 8,
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              size: 20,
                              color: Colors.black,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 7),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF101319),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.10),
                    ),
                  ),
                  child: Text(
                    title.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.4,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // LUX: Editorial 26px floating liquid poster with glowing pill Play button
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.24),
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: accent.withValues(alpha: 0.22),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            FolderMosaicArt(
              folder: folder,
              accent: accent,
              size: 170,
              overrideCoverPath: overrideCoverPath,
            ),
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.22),
                    Color.lerp(Colors.black, accent, 0.18)!.withValues(alpha: 0.90),
                  ],
                  stops: const [0.0, 0.46, 1.0],
                ),
              ),
            ),
            Positioned(
              top: 10,
              right: 10,
              child: GestureDetector(
                onTap: onPlay,
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: accent.withValues(alpha: 0.90),
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.48),
                        blurRadius: 12,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.play_arrow_rounded,
                    size: 20,
                    color: Colors.black,
                  ),
                ),
              ),
            ),
            Positioned(
              left: 13,
              right: 13,
              bottom: 12,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.35,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '${folder.totalTracks} tracks',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FolderTile extends ConsumerWidget {
  const _FolderTile({
    required this.folder,
    required this.accent,
    required this.radius,
    required this.amoled,
    required this.onTap,
    required this.onLongPress,
    this.overrideCoverPath,
  });

  final YoinFolder folder;
  final Color accent;
  final double radius;
  final bool amoled;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final String? overrideCoverPath;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final isMono = visual.isMonolith;
    final isHifi = visual.isHifi;
    final title = YoinTheme.cleanFolderLabel(folder.name);

    return Container(
      margin: EdgeInsets.only(bottom: isMono ? 0 : 8),
      decoration: isMono
          ? BoxDecoration(
              color: Colors.black,
              border: Border(
                bottom: BorderSide(
                  color: Colors.white.withValues(alpha: 0.30),
                  width: 1.0,
                ),
              ),
            )
          : yoinSkinSurfaceDecoration(
              visual: visual,
              accent: accent,
              selected: false,
            ),
      child: ListTile(
        onTap: onTap,
        onLongPress: onLongPress,
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(isMono ? 0 : (isHifi ? 5 : 15)),
          child: SizedBox(
            width: 48,
            height: 48,
            child: FolderMosaicArt(
              folder: folder,
              accent: accent,
              size: 48,
              overrideCoverPath: overrideCoverPath,
            ),
          ),
        ),
        title: Text(
          (isMono || isHifi) ? title.toUpperCase() : title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: yoinSkinTitleStyle(
            visual: visual,
            accent: accent,
            fontSize: 13.5,
            active: false,
          ),
        ),
        subtitle: Text(
          isMono
              ? '[ ${folder.totalTracks} ITEMS${folder.subfolders.isNotEmpty ? ' // ${folder.subfolders.length} DIR' : ''} ]'
              : '${folder.totalTracks} items${folder.subfolders.isNotEmpty ? ' • ${folder.subfolders.length} folders' : ''}',
          style: TextStyle(
            fontFamily: (isMono || isHifi) ? 'monospace' : null,
            fontSize: 11,
            color: Colors.white.withValues(alpha: 0.58),
          ),
        ),
        trailing: Icon(
          isMono ? Icons.arrow_forward_sharp : Icons.chevron_right_rounded,
          size: isMono ? 17 : 22,
          color: isHifi ? accent : Colors.white.withValues(alpha: 0.55),
        ),
      ),
    );
  }
}

class _TrackTile extends ConsumerWidget {
  const _TrackTile({
    required this.track,
    this.overrideData,
    required this.accent,
    required this.radius,
    required this.isActive,
    required this.isPlaying,
    required this.onTap,
    required this.onMoreTap,
    this.trackNumberLabel,
    this.dragIndex,
    this.albumCoverPath,
    this.albumArtist,
  });

  final YoinTrack track;
  final TrackOverride? overrideData;
  final Color accent;
  final double radius;
  final bool isActive;
  final bool isPlaying;
  final VoidCallback onTap;
  final VoidCallback onMoreTap;
  final String? trackNumberLabel;
  final int? dragIndex;
  final String? albumCoverPath;
  final String? albumArtist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final isMono = visual.isMonolith;
    final isHifi = visual.isHifi;
    final parsed = MediaNameCleaner.parse(track.title);
    final title = overrideData?.customTitle ??
        (track.artistOverride != null ? track.title : parsed.title);
    final artist = overrideData?.customArtist ??
        track.artistOverride ??
        albumArtist ??
        parsed.artist;

    final isCyber = visual.isCyber;
    final isWarm = visual.isWarm;
    final artRadius = isWarm
        ? 99.0
        : (isMono ? 0.0 : (isCyber ? 2.0 : (isHifi ? 5.0 : 14.0)));
    final monoInverted = isMono && isActive;
    final subColor = monoInverted
        ? Colors.black.withValues(alpha: 0.72)
        : isWarm
            ? YoinTheme.warmBrass.withValues(alpha: 0.80)
            : isCyber
                ? YoinTheme.cyberCyan.withValues(alpha: 0.68)
                : Colors.white.withValues(alpha: 0.58);

    final Decoration rowDeco;
    if (isMono) {
      // MONO: Full architectural ledger — solid WHITE inversion on active track!
      rowDeco = BoxDecoration(
        color: isActive ? Colors.white : Colors.black,
        border: Border(
          bottom: BorderSide(
            color: isActive ? Colors.white : Colors.white.withValues(alpha: 0.22),
            width: 1.0,
          ),
        ),
      );
    } else if (isCyber) {
      // CYBER: Beveled cut-corner neon HUD strip with magenta lock-on when active
      rowDeco = ShapeDecoration(
        color: isActive ? const Color(0xFF140A26) : const Color(0xFF070E20),
        shape: BeveledRectangleBorder(
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(10),
            bottomRight: Radius.circular(10),
          ),
          side: BorderSide(
            color: isActive
                ? YoinTheme.cyberMagenta
                : YoinTheme.cyberCyan.withValues(alpha: 0.34),
            width: isActive ? 1.4 : 0.9,
          ),
        ),
        shadows: isActive
            ? [
                BoxShadow(
                  color: YoinTheme.cyberMagenta.withValues(alpha: 0.32),
                  blurRadius: 14,
                ),
              ]
            : null,
      );
    } else if (isWarm) {
      // WARM: Vinyl lounge ledger — circular disc art + brass hairline rule (no boxy cards)
      rowDeco = BoxDecoration(
        color: isActive
            ? YoinTheme.warmBrass.withValues(alpha: 0.14)
            : Colors.transparent,
        border: Border(
          bottom: BorderSide(
            color: isActive
                ? YoinTheme.warmBrass.withValues(alpha: 0.65)
                : YoinTheme.warmBrass.withValues(alpha: 0.16),
            width: isActive ? 1.1 : 0.8,
          ),
        ),
      );
    } else if (isHifi) {
      // HI-FI: Brushed metallic rack strip with glowing orange left LED rail when active
      rowDeco = BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isActive
              ? [
                  Color.lerp(const Color(0xFF2B303D), accent, 0.24)!,
                  const Color(0xFF1A1E27),
                ]
              : const [
                  Color(0xFF232732),
                  Color(0xFF1A1D25),
                ],
        ),
        border: Border.all(
          color: isActive
              ? accent.withValues(alpha: 0.85)
              : Colors.white.withValues(alpha: 0.12),
          width: isActive ? 1.2 : 0.9,
        ),
      );
    } else {
      // LUX: Airy rows over aurora; active track blooms into frosted colored glass pill
      rowDeco = isActive
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  accent.withValues(alpha: 0.30),
                  Colors.white.withValues(alpha: 0.08),
                ],
              ),
              border: Border.all(
                color: accent.withValues(alpha: 0.65),
                width: 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.26),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            )
          : BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              color: Colors.white.withValues(alpha: 0.035),
            );
    }

    return Dismissible(
      key: ValueKey('swipe_${track.path}_${trackNumberLabel ?? ''}'),
      direction: DismissDirection.horizontal,
      dismissThresholds: const {
        DismissDirection.startToEnd: 0.26,
        DismissDirection.endToStart: 0.26,
      },
      movementDuration: const Duration(milliseconds: 220),
      background: Container(
        margin: EdgeInsets.only(
          bottom: (visual.isMonolith || visual.isWarm)
              ? 0
              : (visual.isHifi || visual.isCyber ? 6 : 5),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: visual.isMonolith
              ? Colors.white
              : accent.withValues(alpha: 0.22),
          borderRadius: BorderRadius.circular(visual.isMonolith ? 0.0 : (visual.isCyber ? 4.0 : (visual.isHifi ? 8.0 : (visual.isWarm ? 12.0 : 18.0)))),
          border: Border.all(
            color: visual.isMonolith
                ? Colors.white
                : accent.withValues(alpha: 0.72),
            width: 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.queue_play_next_rounded,
              size: 20,
              color: visual.isMonolith ? Colors.black : accent,
            ),
            const SizedBox(width: 8),
            Text(
              (visual.isMonolith || visual.isCyber || visual.isHifi)
                  ? 'PLAY NEXT'
                  : 'Play Next',
              style: TextStyle(
                fontFamily: (visual.isMonolith || visual.isCyber || visual.isHifi)
                    ? 'monospace'
                    : (visual.isWarm ? 'serif' : null),
                fontSize: 11.5,
                fontWeight: FontWeight.w900,
                color: visual.isMonolith ? Colors.black : accent,
              ),
            ),
          ],
        ),
      ),
      secondaryBackground: Container(
        margin: EdgeInsets.only(
          bottom: (visual.isMonolith || visual.isWarm)
              ? 0
              : (visual.isHifi || visual.isCyber ? 6 : 5),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(
          color: (visual.isMonolith
                  ? YoinTheme.monoRed
                  : (visual.isCyber ? YoinTheme.cyberMagenta : Colors.pinkAccent))
              .withValues(alpha: visual.isMonolith ? 0.92 : 0.22),
          borderRadius: BorderRadius.circular(visual.isMonolith ? 0.0 : (visual.isCyber ? 4.0 : (visual.isHifi ? 8.0 : (visual.isWarm ? 12.0 : 18.0)))),
          border: Border.all(
            color: visual.isMonolith
                ? YoinTheme.monoRed
                : (visual.isCyber ? YoinTheme.cyberMagenta : Colors.pinkAccent)
                    .withValues(alpha: 0.72),
            width: 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              (visual.isMonolith || visual.isCyber || visual.isHifi)
                  ? 'FAVORITE'
                  : 'Favorite',
              style: TextStyle(
                fontFamily: (visual.isMonolith || visual.isCyber || visual.isHifi)
                    ? 'monospace'
                    : (visual.isWarm ? 'serif' : null),
                fontSize: 11.5,
                fontWeight: FontWeight.w900,
                color: visual.isMonolith
                    ? Colors.white
                    : (visual.isCyber
                        ? YoinTheme.cyberMagenta
                        : Colors.pinkAccent),
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              Icons.favorite_rounded,
              size: 19,
              color: visual.isMonolith
                  ? Colors.white
                  : (visual.isCyber
                      ? YoinTheme.cyberMagenta
                      : Colors.pinkAccent),
            ),
          ],
        ),
      ),
      confirmDismiss: (dir) async {
        HapticFeedback.mediumImpact();
        final messenger = ScaffoldMessenger.maybeOf(context);
        if (dir == DismissDirection.startToEnd) {
          await ref.read(yoinPlayerProvider.notifier).playNext(track);
          if (context.mounted) {
            messenger?.hideCurrentSnackBar();
            messenger?.showSnackBar(
              SnackBar(
                duration: const Duration(milliseconds: 1400),
                content: Text('Queued next: $title'),
              ),
            );
          }
        } else {
          final nowFav = await ref
              .read(yoinPlayerProvider.notifier)
              .toggleFavoriteTrack(track);
          if (context.mounted) {
            messenger?.hideCurrentSnackBar();
            messenger?.showSnackBar(
              SnackBar(
                duration: const Duration(milliseconds: 1400),
                content: Text(
                  nowFav
                      ? 'Added to Favorites: $title'
                      : 'Removed from Favorites: $title',
                ),
              ),
            );
          }
        }
        return false;
      },
      child: Container(
      margin: EdgeInsets.only(
        bottom: (isMono || isWarm) ? 0 : (isHifi || isCyber ? 6 : 5),
      ),
      decoration: rowDeco,
      child: Stack(
        children: [
          if ((isHifi || isCyber) && isActive)
            Positioned(
              left: 0,
              top: 8,
              bottom: 8,
              width: 3.5,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: isCyber ? YoinTheme.cyberCyan : accent,
                  borderRadius: isCyber
                      ? BorderRadius.zero
                      : const BorderRadius.horizontal(
                          right: Radius.circular(3),
                        ),
                  boxShadow: [
                    BoxShadow(
                      color: (isCyber ? YoinTheme.cyberCyan : accent)
                          .withValues(alpha: 0.95),
                      blurRadius: 8,
                    ),
                  ],
                ),
              ),
            ),
          ListTile(
            onTap: onTap,
            onLongPress: onMoreTap,
            contentPadding: EdgeInsets.fromLTRB(isHifi ? 10 : 8, 3, 2, 3),
            leading: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (trackNumberLabel != null)
                  Container(
                    width: 26,
                    padding: isHifi
                        ? const EdgeInsets.symmetric(vertical: 3)
                        : EdgeInsets.zero,
                    margin: const EdgeInsets.only(right: 6),
                    decoration: isHifi
                        ? BoxDecoration(
                            color: const Color(0xFF101319),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: isActive
                                  ? accent.withValues(alpha: 0.7)
                                  : Colors.white.withValues(alpha: 0.12),
                            ),
                          )
                        : null,
                    child: Text(
                      trackNumberLabel!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w900,
                        color: monoInverted
                            ? Colors.black
                            : (isActive
                                ? accent
                                : Colors.white.withValues(alpha: 0.52)),
                      ),
                    ),
                  ),
                Stack(
                  alignment: Alignment.center,
                  children: [
                    (albumCoverPath != null &&
                            File(albumCoverPath!).existsSync())
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(artRadius),
                            child: Image.file(
                              File(albumCoverPath!),
                              width: 48,
                              height: 48,
                              fit: BoxFit.cover,
                              cacheWidth: 128,
                            ),
                          )
                        : TrackThumbnail(
                            track: track,
                            size: 48,
                            radius: artRadius,
                            isActive: isActive,
                          ),
                    if (isActive)
                      IgnorePointer(
                        child: Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(artRadius),
                            border: Border.all(
                              color: isMono ? YoinTheme.monoRed : accent,
                              width: 1.8,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            title: Text(
              isMono ? title.toUpperCase() : title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: yoinSkinTitleStyle(
                visual: visual,
                accent: accent,
                fontSize: isMono ? 13 : 14,
                fontWeight: isActive ? FontWeight.w900 : FontWeight.w700,
                active: isActive,
              ),
            ),
            subtitle: Row(
              children: [
                if (monoInverted) ...[
                  Container(
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.only(right: 5),
                    color: YoinTheme.monoRed,
                  ),
                ],
                Flexible(
                  child: Text(
                    isMono
                        ? '${(artist ?? 'LOCAL').toUpperCase()} [${track.extension}]'
                        : (artist != null
                            ? '$artist • ${track.extension}'
                            : track.extension),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: (isMono || isHifi) ? 'monospace' : null,
                      fontSize: 10.5,
                      fontWeight: monoInverted ? FontWeight.w800 : FontWeight.w500,
                      color: subColor,
                    ),
                  ),
                ),
                if (track.isStream) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: monoInverted
                          ? Colors.black
                          : Colors.purpleAccent.withValues(alpha: 0.24),
                      borderRadius: BorderRadius.circular(isMono ? 0 : 4),
                    ),
                    child: const Text(
                      'HYBRID',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 8.5,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
                if (track.lrcPath != null) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: monoInverted
                          ? Colors.black
                          : accent.withValues(alpha: 0.20),
                      borderRadius: BorderRadius.circular(isMono ? 0 : 4),
                    ),
                    child: Text(
                      'LRC',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 8.5,
                        fontWeight: FontWeight.w900,
                        color: monoInverted ? Colors.white : accent,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isActive) ...[
                  LiveEqBars(
                    isPlaying: isPlaying,
                    color: monoInverted ? Colors.black : accent,
                  ),
                  const SizedBox(width: 4),
                ],
                if (dragIndex != null)
                  ReorderableDragStartListener(
                    index: dragIndex!,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 8),
                      child: Icon(
                        Icons.drag_handle_rounded,
                        size: 20,
                        color: monoInverted
                            ? Colors.black
                            : accent.withValues(alpha: 0.85),
                      ),
                    ),
                  ),
                IconButton(
                  onPressed: onMoreTap,
                  icon: Icon(
                    Icons.more_vert_rounded,
                    size: 19,
                    color: monoInverted
                        ? Colors.black
                        : Colors.white.withValues(alpha: 0.50),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
    );
  }
}