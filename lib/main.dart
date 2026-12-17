import 'dart:io';
import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'core/shaders/fluid_background.dart';
import 'core/theme/appearance_sheet.dart';
import 'core/theme/yoin_theme.dart';
import 'core/theme/yoin_visual_settings.dart';
import 'engine/album_order_resolver.dart';
import 'engine/folder_blacklist_store.dart';
import 'engine/folder_profile_store.dart';
import 'engine/folder_scanner.dart';
import 'engine/folder_sort_store.dart';
import 'engine/hybrid_folder_store.dart';
import 'engine/media_name_cleaner.dart';
import 'engine/thumbnail_cache.dart';
import 'engine/yoin_audio_handler.dart';
import 'engine/yoin_db.dart';
import 'engine/yoin_downloader.dart';
import 'engine/yoin_player.dart';
import 'features/audio/sound_lab_sheet.dart';
import 'features/discover/discover_tab.dart';
import 'features/library/library_tab.dart';
import 'features/library/tag_cover_editor_sheet.dart';
import 'features/lyrics/lyrics_engine.dart';
import 'features/player/morphing_player_overlay.dart';
import 'features/search/global_search_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/wifi_drop/wifi_drop_sheet.dart';
import 'features/wrapped/wrapped_tab.dart';
import 'widgets/folder_mosaic_art.dart';
import 'widgets/live_eq_bars.dart';
import 'widgets/track_thumbnail.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
      home: const YoinHomeScreen(),
    );
  }
}

class YoinHomeScreen extends ConsumerStatefulWidget {
  const YoinHomeScreen({super.key});

  @override
  ConsumerState<YoinHomeScreen> createState() => _YoinHomeScreenState();
}

class _YoinHomeScreenState extends ConsumerState<YoinHomeScreen> {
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
  SavedAlbumOrder? _savedAlbumOrder;
  OrderMap _allSavedOrders = {};
  List<String> _customTrackOrder = const [];
  bool _resolvingAlbumOrder = false;

  String? _discoverQuery;
  int _discoverNonce = 0;

  Set<String> _hiddenPaths = {};
  bool _hideNoisy = false;
  OverrideMap _overrides = {};
  List<YoinTrack> _recentTracks = [];
  List<YoinTrack> _pinnedHybridTracks = [];

  bool _batchFetching = false;
  bool _cancelBatch = false;
  int _batchDone = 0;
  int _batchTotal = 0;

  @override
  void initState() {
    super.initState();
    _bootInstantLibrary();
  }

  Future<void> _loadFilterAndOverrides() async {
    final hidden = await FolderBlacklistStore.getHiddenPaths();
    final noisy = await FolderBlacklistStore.isHideNoisyEnabled();
    final ov = await YoinDb.getAllOverrides();
    final orders = await FolderSortStore.getAllSavedOrders();
    if (mounted) {
      setState(() {
        _hiddenPaths = hidden;
        _hideNoisy = noisy;
        _overrides = ov;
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
              'No online album match found — sorted by filename track numbers.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _resolvingAlbumOrder = false);
    }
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
        child: Padding(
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

    final rootPath = Platform.isAndroid
        ? '/storage/emulated/0'
        : Platform.environment['USERPROFILE'] ?? '.';
    final root = await FolderScanner.scanRoot(rootPath);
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
              _tabIndex = 0;
              if (trail != null) {
                _breadcrumbs
                  ..clear()
                  ..addAll(trail);
              }
            });
            _loadCurrentFolderProfile();
          },
          onSearchOnline: (query) {
            setState(() {
              _discoverQuery = query;
              _discoverNonce++;
              _tabIndex = 1;
            });
          },
        ),
        transitionsBuilder: (_, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  }

  void _openToolsMenu(YoinFolder? currentFolder, Color accent) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(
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
                decoration: YoinTheme.skinCard(
                  visual,
                  borderColor: accent.withValues(alpha: 0.45),
                ),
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
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: accent)),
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
                      decoration: YoinTheme.glassCard(
                        radius: visual.isMonolith ? 0 : 10,
                        amoled: visual.isAmoled,
                      ),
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
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: YoinTheme.skinCard(
                  visual,
                  tint: accent.withValues(alpha: 0.14),
                  borderColor: Colors.white.withValues(
                      alpha: visual.isMonolith ? 0.28 : 0.14),
                ),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(
                          visual.isMonolith ? 0 : (visual.isHifi ? 6 : 18)),
                      child: SizedBox(
                        width: 92,
                        height: 92,
                        child: FolderMosaicArt(
                          folder: currentFolder,
                          accent: accent,
                          size: 92,
                          overrideCoverPath: _savedAlbumOrder?.coverPath,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            visual.isMonolith
                                ? (_savedAlbumOrder?.albumTitle ??
                                        YoinTheme.cleanFolderLabel(
                                            currentFolder.name))
                                    .toUpperCase()
                                : (_savedAlbumOrder?.albumTitle ??
                                    YoinTheme.cleanFolderLabel(
                                        currentFolder.name)),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w900,
                              height: 1.15,
                              letterSpacing: -0.4,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${sortedAll.length} tracks${_savedAlbumOrder != null ? ' • ${_savedAlbumOrder!.artistName.isNotEmpty ? _savedAlbumOrder!.artistName : 'Album Ordered'}' : (_pinnedHybridTracks.isNotEmpty ? ' • ${_pinnedHybridTracks.length} hybrid' : '')}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: (visual.isHifi || visual.isMonolith)
                                  ? 'monospace'
                                  : null,
                              fontSize: 11,
                              color: Colors.white.withValues(alpha: 0.62),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              GestureDetector(
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  playerNotifier.playTracks(sortedAll);
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 7),
                                  decoration: BoxDecoration(
                                    color:
                                        visual.isHifi ? accent : Colors.white,
                                    borderRadius: BorderRadius.circular(
                                        visual.isMonolith ? 0 : 99),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.play_arrow_rounded,
                                          size: 16, color: Colors.black),
                                      SizedBox(width: 3),
                                      Text('Play',
                                          style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w900,
                                              color: Colors.black)),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              GestureDetector(
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  final shuffled =
                                      List<YoinTrack>.from(sortedAll)
                                        ..shuffle();
                                  playerNotifier.playTracks(shuffled);
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 7),
                                  decoration: YoinTheme.skinCard(
                                    visual,
                                    radiusOverride:
                                        visual.isMonolith ? 0 : 99,
                                    borderColor: accent.withValues(alpha: 0.45),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.shuffle_rounded,
                                          size: 14, color: accent),
                                      const SizedBox(width: 4),
                                      Text('Shuffle',
                                          style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w800,
                                              color: accent)),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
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
                        child: const Row(
                          children: [
                            Icon(Icons.play_arrow_rounded,
                                size: 17, color: Colors.black),
                            SizedBox(width: 4),
                            Text('Play All',
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.black)),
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
                        decoration: YoinTheme.skinCard(
                          visual,
                          radiusOverride: visual.isMonolith ? 0 : 99,
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.shuffle_rounded,
                                size: 15, color: accent),
                            const SizedBox(width: 5),
                            const Text('Shuffle All',
                                style: TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w800)),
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
                        decoration: YoinTheme.skinCard(
                          visual,
                          radiusOverride: visual.isMonolith ? 0 : 99,
                          borderColor: accent.withValues(alpha: 0.55),
                        ),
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
                        decoration: YoinTheme.skinCard(
                          visual,
                          radiusOverride: visual.isMonolith ? 0 : 99,
                          borderColor: accent.withValues(alpha: 0.5),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.history_rounded,
                                size: 15, color: accent),
                            const SizedBox(width: 4),
                            Text('Resume',
                                style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: accent)),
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
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: _trackFilter == f.$1
                                    ? accent
                                    : Colors.white70,
                              ),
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
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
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
                          albumCoverPath: !track.isVideo ? _savedAlbumOrder?.coverPath : null,
                          albumArtist: (!track.isVideo && (_savedAlbumOrder?.artistName.isNotEmpty ?? false)) ? _savedAlbumOrder?.artistName : null,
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
                          albumCoverPath: !track.isVideo ? _savedAlbumOrder?.coverPath : null,
                          albumArtist: (!track.isVideo && (_savedAlbumOrder?.artistName.isNotEmpty ?? false)) ? _savedAlbumOrder?.artistName : null,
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

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(
      yoinDownloaderProvider.select((s) => s.completedCounter),
      (prev, next) {
        if (prev != null && next > prev) {
          _initLibrary(silent: true);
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

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          if (_morphKey.currentState?.isExpanded == true) {
            _morphKey.currentState?.collapse();
            return;
          }
          if (_tabIndex != 0) {
            setState(() => _tabIndex = 0);
          } else if (_breadcrumbs.length > 1) {
            setState(() => _breadcrumbs.removeLast());
            _loadCurrentFolderProfile();
          } else {
            SystemNavigator.pop();
          }
        }
      },
      child: Scaffold(
        extendBody: true,
        backgroundColor:
            visual.isMonolith ? Colors.black : const Color(0xFF06070E),
        body: Stack(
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

            SafeArea(
              bottom: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ZERO-OVERFLOW Top Bar + 1-Tap 3-Skin Switcher
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 8, 12, 6),
                    child: Row(
                      children: [
                        const Text(
                          'Yoin',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.8,
                          ),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: () {
                            HapticFeedback.mediumImpact();
                            ref
                                .read(yoinVisualSettingsProvider.notifier)
                                .cycleSkin();
                          },
                          onLongPress: () => showModalBottomSheet<void>(
                            context: context,
                            backgroundColor: Colors.transparent,
                            builder: (_) =>
                                AppearanceSheet(accentColor: accent),
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(
                                  visual.isMonolith ? 0 : 6),
                              border: Border.all(
                                  color: accent.withValues(alpha: 0.6)),
                            ),
                            child: Text(
                              visual.skinShortLabel,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                color: accent,
                              ),
                            ),
                          ),
                        ),
                        const Spacer(),
                        GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            _openGlobalSearch(accent, playerNotifier);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 11, vertical: 7),
                            decoration: YoinTheme.glassCard(
                              radius: visual.isMonolith ? 0 : 99,
                              amoled: visual.isAmoled,
                              borderColor: Colors.white.withValues(alpha: 0.16),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.search_rounded,
                                    size: 16, color: accent),
                                const SizedBox(width: 5),
                                Text(
                                  'Search',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white.withValues(alpha: 0.82),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 7),
                        _TopGlassIcon(
                          icon: Icons.graphic_eq_rounded,
                          active: playerState.soundLab.isModified,
                          accent: accent,
                          radius: visual.isMonolith ? 0 : 18,
                          amoled: visual.isAmoled,
                          onTap: () => showModalBottomSheet<void>(
                            context: context,
                            isScrollControlled: true,
                            backgroundColor: Colors.transparent,
                            builder: (_) => const SoundLabSheet(),
                          ),
                        ),
                        const SizedBox(width: 6),
                        _TopGlassIcon(
                          icon: Icons.tune_rounded,
                          active: _batchFetching ||
                              _hiddenPaths.isNotEmpty ||
                              _hideNoisy,
                          accent: accent,
                          radius: visual.isMonolith ? 0 : 18,
                          amoled: visual.isAmoled,
                          onTap: () => _openToolsMenu(currentFolder, accent),
                        ),
                      ],
                    ),
                  ),

                  if (visual.isMonolith)
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: Colors.white.withValues(alpha: 0.18),
                    ),

                  // Active Tab Content
                  Expanded(
                    child: IndexedStack(
                      index: _tabIndex,
                      children: [
                        _buildFoldersTab(
                          currentFolder,
                          playerState,
                          playerNotifier,
                          visual,
                          accent,
                        ),
                        DiscoverTab(
                          localTracks:
                              rootFolder?.allTracksRecursive ?? const [],
                          externalQuery: _discoverQuery,
                          externalQueryNonce: _discoverNonce,
                        ),
                        const LibraryTab(),
                        const WrappedTab(),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Smooth Bottom Fade Scrim
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height:
                  bottomInset + (playerState.currentTrack != null ? 185 : 96),
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        visual.isAmoled
                            ? const Color(0xCC000000)
                            : const Color(0xCC060810),
                        visual.isAmoled
                            ? Colors.black
                            : const Color(0xFA060810),
                      ],
                      stops: const [0.0, 0.42, 1.0],
                    ),
                  ),
                ),
              ),
            ),

            // Skin-Aware Floating Capsule Navigation Dock
            Positioned(
              left: visual.isMonolith ? 0 : 16,
              right: visual.isMonolith ? 0 : 16,
              bottom: bottomInset + (visual.isMonolith ? 0 : 10),
              child: Container(
                height: 58,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: YoinTheme.glassCard(
                  radius: visual.isMonolith ? 0 : (visual.isHifi ? 12 : 28),
                  tint: const Color(0xFF101424),
                  borderColor: Colors.white.withValues(
                      alpha: visual.isMonolith ? 0.26 : 0.14),
                  elevated: !visual.isMonolith,
                  solid: true,
                  amoled: visual.isAmoled,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    for (final item in const [
                      (0, Icons.folder_rounded, 'Folders'),
                      (1, Icons.travel_explore_rounded, 'Discover'),
                      (2, Icons.library_music_rounded, 'Library'),
                      (3, Icons.auto_graph_rounded, 'Wrapped'),
                    ])
                      _FloatingDockItem(
                        icon: item.$2,
                        label: item.$3,
                        selected: _tabIndex == item.$1,
                        accent: accent,
                        radius: visual.isMonolith ? 0 : 20,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _tabIndex = item.$1);
                        },
                      ),
                  ],
                ),
              ),
            ),

            // True Physics Morphing Mini-to-Full Player (Topmost Layer)
            MorphingPlayerOverlay(
              key: _morphKey,
              bottomDockClearance:
                  bottomInset + (visual.isMonolith ? 62 : 76),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopGlassIcon extends StatelessWidget {
  const _TopGlassIcon({
    required this.icon,
    required this.active,
    required this.accent,
    required this.radius,
    required this.amoled,
    required this.onTap,
  });

  final IconData icon;
  final bool active;
  final Color accent;
  final double radius;
  final bool amoled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: YoinTheme.glassCard(
          radius: radius,
          amoled: amoled,
          borderColor: active
              ? accent.withValues(alpha: 0.55)
              : Colors.white.withValues(alpha: 0.14),
        ),
        child: Icon(
          icon,
          size: 18,
          color: active ? accent : Colors.white.withValues(alpha: 0.8),
        ),
      ),
    );
  }
}

class _FloatingDockItem extends StatelessWidget {
  const _FloatingDockItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.accent,
    required this.radius,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final Color accent;
  final double radius;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.symmetric(
          horizontal: selected ? 14 : 12,
          vertical: 8,
        ),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.18) : Colors.transparent,
          borderRadius: BorderRadius.circular(radius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 21,
              color: selected ? accent : Colors.white.withValues(alpha: 0.52),
            ),
            if (selected) ...[
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: accent,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _VisualFolderCard extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        decoration: YoinTheme.glassCard(
          radius: radius,
          elevated: !amoled,
          amoled: amoled,
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            FolderMosaicArt(folder: folder, accent: accent, size: 170, overrideCoverPath: overrideCoverPath),
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.05),
                    Colors.black.withValues(alpha: 0.28),
                    Colors.black.withValues(alpha: 0.92),
                  ],
                  stops: const [0.0, 0.48, 1.0],
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: GestureDetector(
                onTap: onPlay,
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black.withValues(alpha: 0.62),
                    border: Border.all(
                        color: Colors.white.withValues(alpha: 0.28)),
                  ),
                  child: const Icon(Icons.play_arrow_rounded,
                      size: 19, color: Colors.white),
                ),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 11,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    YoinTheme.cleanFolderLabel(folder.name),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.2,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${folder.totalTracks} tracks',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: accent,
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

class _FolderTile extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: YoinTheme.glassCard(radius: radius, amoled: amoled),
      child: ListTile(
        onTap: onTap,
        onLongPress: onLongPress,
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(radius * 0.75),
          child: SizedBox(
            width: 48,
            height: 48,
            child: FolderMosaicArt(folder: folder, accent: accent, size: 48, overrideCoverPath: overrideCoverPath),
          ),
        ),
        title: Text(YoinTheme.cleanFolderLabel(folder.name),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
          '${folder.totalTracks} items${folder.subfolders.isNotEmpty ? ' • ${folder.subfolders.length} folders' : ''}',
          style: TextStyle(
              fontSize: 12, color: Colors.white.withValues(alpha: 0.55)),
        ),
        trailing: Icon(Icons.chevron_right_rounded,
            color: Colors.white.withValues(alpha: 0.45)),
      ),
    );
  }
}

class _TrackTile extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final parsed = MediaNameCleaner.parse(track.title);
    final title = overrideData?.customTitle ??
        (track.artistOverride != null ? track.title : parsed.title);
    final artist =
        overrideData?.customArtist ?? track.artistOverride ?? albumArtist ?? parsed.artist;

    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: isActive
          ? YoinTheme.glassCard(
              radius: radius,
              tint: accent.withValues(alpha: 0.16),
              borderColor: accent.withValues(alpha: 0.45),
            )
          : null,
      child: ListTile(
        onTap: onTap,
        onLongPress: onMoreTap,
        contentPadding: const EdgeInsets.fromLTRB(8, 3, 2, 3),
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
        leading: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (trackNumberLabel != null)
              SizedBox(
                width: 26,
                child: Text(
                  trackNumberLabel!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: isActive
                        ? accent
                        : Colors.white.withValues(alpha: 0.48),
                  ),
                ),
              ),
            (albumCoverPath != null && File(albumCoverPath!).existsSync())
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(radius * 0.78),
                    child: Image.file(
                      File(albumCoverPath!),
                      width: 46,
                      height: 46,
                      fit: BoxFit.cover,
                      cacheWidth: 128,
                    ),
                  )
                : TrackThumbnail(
                    track: track,
                    size: 46,
                    radius: radius * 0.78,
                    isActive: isActive,
                  ),
          ],
        ),
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 14,
            fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
            color: isActive ? accent : Colors.white,
          ),
        ),
        subtitle: Row(
          children: [
            Flexible(
              child: Text(
                artist != null
                    ? '$artist • ${track.extension}'
                    : track.extension,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 11, color: Colors.white.withValues(alpha: 0.54)),
              ),
            ),
            if (track.isStream) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: Colors.purpleAccent.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text(
                  'HYBRID',
                  style: TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.purpleAccent,
                  ),
                ),
              ),
            ],
            if (track.lrcPath != null) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'LRC',
                  style: TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800,
                    color: accent,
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
              LiveEqBars(isPlaying: isPlaying, color: accent),
              const SizedBox(width: 4),
            ],
            if (dragIndex != null)
              ReorderableDragStartListener(
                index: dragIndex!,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                  child: Icon(Icons.drag_handle_rounded,
                      size: 20, color: accent.withValues(alpha: 0.85)),
                ),
              ),
            IconButton(
              onPressed: onMoreTap,
              icon: Icon(Icons.more_vert_rounded,
                  size: 19, color: Colors.white.withValues(alpha: 0.45)),
            ),
          ],
        ),
      ),
    );
  }
}