import 'dart:async';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import '../../core/theme/yoin_theme.dart';
import '../../core/theme/yoin_visual_settings.dart';
import '../../engine/folder_blacklist_store.dart';
import '../../engine/folder_scanner.dart';
import '../../engine/media_name_cleaner.dart';
import '../../engine/spotify_youtube_bridge.dart';
import '../../engine/yoin_db.dart';
import '../../widgets/track_thumbnail.dart';
import '../discover/download_folder_sheet.dart';

class _IndexedTrack {
  const _IndexedTrack({
    required this.track,
    required this.displayTitle,
    required this.displayArtist,
    required this.folderName,
    required this.normTitle,
    required this.haystack,
  });

  final YoinTrack track;
  final String displayTitle;
  final String? displayArtist;
  final String folderName;
  final String normTitle;
  final String haystack;
}

class _IndexedFolder {
  const _IndexedFolder({
    required this.folder,
    required this.normName,
    required this.haystack,
  });

  final YoinFolder folder;
  final String normName;
  final String haystack;
}

class GlobalSearchScreen extends ConsumerStatefulWidget {
  const GlobalSearchScreen({
    super.key,
    required this.rootFolder,
    required this.overrides,
    required this.hiddenPaths,
    required this.hideNoisy,
    required this.accentColor,
    required this.onSelectTrack,
    required this.onOpenFolder,
    required this.onSearchOnline,
  });

  final YoinFolder? rootFolder;
  final OverrideMap overrides;
  final Set<String> hiddenPaths;
  final bool hideNoisy;
  final Color accentColor;
  final void Function(List<YoinTrack> queue, int index) onSelectTrack;
  final void Function(YoinFolder folder) onOpenFolder;
  final void Function(String query) onSearchOnline;

  @override
  ConsumerState<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _GlobalSearchScreenState extends ConsumerState<GlobalSearchScreen> {
  final _ctrl = TextEditingController();
  final _focusNode = FocusNode();

  late final List<_IndexedTrack> _tracks;
  late final List<_IndexedFolder> _folders;

  String _query = '';
  String _filter = 'all'; // all | youtube | offline | folders

  Timer? _debounce;
  bool _ytLoading = false;
  int _ytReqId = 0;
  List<YoinTrack> _ytResults = [];
  String? _ytError;

  @override
  void initState() {
    super.initState();
    _tracks = [];
    _folders = [];
    if (widget.rootFolder != null) {
      _indexFolder(widget.rootFolder!, isRoot: true);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  bool _isHidden(YoinFolder f) {
    if (widget.hiddenPaths.contains(f.path)) return true;
    if (widget.hideNoisy &&
        FolderBlacklistStore.defaultNoisyNames.contains(f.name)) {
      return true;
    }
    return false;
  }

  void _indexFolder(YoinFolder folder, {bool isRoot = false}) {
    if (!isRoot && _isHidden(folder)) return;

    if (!isRoot) {
      final normName = _norm(folder.name);
      _folders.add(_IndexedFolder(
        folder: folder,
        normName: normName,
        haystack: '$normName ${_norm(folder.path)}',
      ));
    }

    for (final t in folder.tracks) {
      final parsed = MediaNameCleaner.parse(t.title);
      final ov = widget.overrides[t.path];
      final dispTitle = ov?.customTitle ?? parsed.title;
      final dispArtist = ov?.customArtist ?? t.artistOverride ?? parsed.artist;
      final folderName = p.basename(t.folderPath);

      final normTitle = _norm(dispTitle);
      final hay = [
        normTitle,
        _norm(t.title),
        if (dispArtist != null) _norm(dispArtist),
        _norm(folderName),
        _norm(t.extension),
      ].join(' ');

      _tracks.add(_IndexedTrack(
        track: t,
        displayTitle: dispTitle,
        displayArtist: dispArtist,
        folderName: folderName,
        normTitle: normTitle,
        haystack: hay,
      ));
    }

    for (final sub in folder.subfolders) {
      _indexFolder(sub);
    }
  }

  static String _norm(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\u0900-\u097F\u0600-\u06FF]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  void _onQueryChanged(String value) {
    setState(() => _query = value);
    _debounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.length < 2) {
      setState(() {
        _ytResults = [];
        _ytLoading = false;
        _ytError = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 480), () {
      _runYouTubeSearch(trimmed);
    });
  }

  Future<void> _runYouTubeSearch(String raw) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;

    if (trimmed.contains('spotify.com/')) {
      Navigator.pop(context);
      widget.onSearchOnline(trimmed);
      return;
    }

    final reqId = ++_ytReqId;
    setState(() {
      _ytLoading = true;
      _ytError = null;
    });

    final hits = await SpotifyYouTubeBridge.searchCatalog(
      trimmed,
      const [],
      preferPureYouTube: true,
    );

    if (!mounted || reqId != _ytReqId) return;
    setState(() {
      _ytLoading = false;
      _ytResults = hits;
      if (hits.isEmpty) {
        _ytError = 'No YT Music results. Check internet connection and retry.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final accent = visual.isHifi
        ? YoinTheme.hifiOrange
        : (visual.isMonolith ? Colors.white : widget.accentColor);
    final isMonoFont = visual.isHifi || visual.isMonolith;
    final ctrlR = YoinTheme.controlRadius(visual);
    final thumbR = visual.isMonolith ? 0.0 : (visual.isHifi ? 6.0 : 12.0);
    final bg = visual.isMonolith
        ? Colors.black
        : (visual.isHifi ? YoinTheme.hifiBg : const Color(0xFF070912));

    final normQ = _norm(_query);
    final tokens = normQ.isEmpty ? const <String>[] : normQ.split(' ');
    final showOffline = _filter == 'all' || _filter == 'offline';
    final showFolders = _filter == 'all' || _filter == 'folders';
    final showYouTube = _filter == 'all' || _filter == 'youtube';

    final matchedFolders = <_IndexedFolder>[];
    if (showFolders) {
      if (tokens.isEmpty) {
        matchedFolders.addAll(_folders.take(6));
      } else {
        for (final f in _folders) {
          if (tokens.every(f.haystack.contains)) {
            matchedFolders.add(f);
          }
        }
      }
    }

    final matchedTracks = <_IndexedTrack>[];
    if (showOffline) {
      for (final t in _tracks) {
        if (tokens.isEmpty || tokens.every(t.haystack.contains)) {
          matchedTracks.add(t);
          if (tokens.isEmpty && matchedTracks.length >= 25) break;
        }
      }
      if (tokens.isNotEmpty) {
        matchedTracks.sort((a, b) {
          final aHit = a.normTitle.startsWith(normQ)
              ? 0
              : (a.normTitle.contains(normQ) ? 1 : 2);
          final bHit = b.normTitle.startsWith(normQ)
              ? 0
              : (b.normTitle.contains(normQ) ? 1 : 2);
          if (aHit != bHit) return aHit.compareTo(bHit);
          return a.displayTitle.compareTo(b.displayTitle);
        });
      }
    }

    final displayFolders = matchedFolders.take(8).toList();
    final displayOffline = matchedTracks.take(40).toList();
    final offlineQueue = displayOffline.map((e) => e.track).toList();

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Column(
          children: [
            // Search Bar Header
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 14, 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back_rounded,
                        color: Colors.white),
                  ),
                  Expanded(
                    child: Container(
                      height: 48,
                      decoration: YoinTheme.skinCard(
                        visual,
                        radiusOverride: ctrlR,
                        borderColor: accent.withValues(alpha: 0.55),
                      ),
                      child: TextField(
                        controller: _ctrl,
                        focusNode: _focusNode,
                        textInputAction: TextInputAction.search,
                        style: TextStyle(
                          fontFamily: isMonoFont ? 'monospace' : null,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                        onChanged: _onQueryChanged,
                        onSubmitted: (v) {
                          _debounce?.cancel();
                          _runYouTubeSearch(v);
                        },
                        decoration: InputDecoration(
                          hintText: 'Search YT Music, local songs, or URL...',
                          hintStyle: TextStyle(
                            fontFamily: isMonoFont ? 'monospace' : null,
                            color: Colors.white.withValues(alpha: 0.45),
                            fontSize: 13.5,
                          ),
                          prefixIcon: Icon(Icons.search_rounded,
                              color: accent, size: 20),
                          suffixIcon: _query.isNotEmpty
                              ? IconButton(
                                  onPressed: () {
                                    _ctrl.clear();
                                    _onQueryChanged('');
                                  },
                                  icon: const Icon(Icons.close_rounded,
                                      size: 18, color: Colors.white60),
                                )
                              : null,
                          border: InputBorder.none,
                          contentPadding:
                              const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Filter Pills
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                children: [
                  for (final entry in const [
                    ('all', 'All'),
                    ('youtube', 'YT Music'),
                    ('offline', 'Offline'),
                    ('folders', 'Folders'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _filter = entry.$1);
                          if (entry.$1 == 'youtube' &&
                              _query.trim().length >= 2 &&
                              _ytResults.isEmpty &&
                              !_ytLoading) {
                            _runYouTubeSearch(_query);
                          }
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: _filter == entry.$1
                                ? accent
                                : Colors.white.withValues(alpha: 0.07),
                            borderRadius: BorderRadius.circular(
                                visual.isMonolith ? 0 : (visual.isHifi ? 6 : 99)),
                            border: visual.isMonolith
                                ? Border.all(
                                    color: _filter == entry.$1
                                        ? Colors.white
                                        : Colors.white.withValues(alpha: 0.24))
                                : null,
                          ),
                          child: Text(
                            visual.isMonolith
                                ? entry.$2.toUpperCase()
                                : entry.$2,
                            style: TextStyle(
                              fontFamily: isMonoFont ? 'monospace' : null,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: _filter == entry.$1
                                  ? Colors.black
                                  : Colors.white70,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),

            if (visual.isMonolith)
              Divider(
                height: 12,
                thickness: 1,
                color: Colors.white.withValues(alpha: 0.2),
              )
            else
              const SizedBox(height: 8),

            // Unified Results List
            Expanded(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 36),
                children: [
                  // 1. LIVE YT MUSIC SECTION
                  if (showYouTube && _query.trim().length >= 2) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
                      child: Row(
                        children: [
                          Icon(Icons.play_circle_fill_rounded,
                              size: 15,
                              color: visual.isEditorial
                                  ? Colors.redAccent
                                  : accent),
                          const SizedBox(width: 6),
                          Text(
                            'YT MUSIC (${_ytResults.length})',
                            style: TextStyle(
                              fontFamily: isMonoFont ? 'monospace' : null,
                              fontSize: 11,
                              letterSpacing: 1.3,
                              fontWeight: FontWeight.w800,
                              color: Colors.white.withValues(alpha: 0.65),
                            ),
                          ),
                          const Spacer(),
                          if (_ytLoading)
                            SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: accent,
                              ),
                            )
                          else
                            GestureDetector(
                              onTap: () => _runYouTubeSearch(_query),
                              child: Text(
                                visual.isMonolith ? 'REFRESH' : 'Refresh',
                                style: TextStyle(
                                  fontFamily: isMonoFont ? 'monospace' : null,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: accent,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (_ytError != null && !_ytLoading && _ytResults.isEmpty)
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(14),
                        decoration: YoinTheme.skinCard(visual),
                        child: Text(
                          _ytError!,
                          style: TextStyle(
                              fontSize: 12,
                              color: Colors.white.withValues(alpha: 0.65)),
                        ),
                      ),
                    ..._ytResults.asMap().entries.map((entry) {
                      final idx = entry.key;
                      final track = entry.value;
                      return ListTile(
                        onTap: () {
                          HapticFeedback.lightImpact();
                          Navigator.pop(context);
                          widget.onSelectTrack(_ytResults, idx);
                        },
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        leading: TrackThumbnail(
                          track: track,
                          size: 48,
                          radius: thumbR,
                        ),
                        title: Text(
                          visual.isMonolith
                              ? track.title.toUpperCase()
                              : track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${track.artistOverride ?? 'YT Music'} • ${track.extension}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: isMonoFont ? 'monospace' : null,
                            fontSize: 11.5,
                            color: Colors.white.withValues(alpha: 0.55),
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TrackDownloadButton(
                              track: track,
                              accent: accent,
                            ),
                            const SizedBox(width: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: (visual.isEditorial
                                        ? Colors.redAccent
                                        : accent)
                                    .withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(
                                    visual.isMonolith ? 0 : 6),
                                border: visual.isMonolith
                                    ? Border.all(
                                        color: Colors.white
                                            .withValues(alpha: 0.35))
                                    : null,
                              ),
                              child: Text(
                                'YTM',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w900,
                                  color: visual.isEditorial
                                      ? Colors.redAccent
                                      : accent,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                    const SizedBox(height: 12),
                  ],

                  // 2. OFFLINE FOLDERS SECTION
                  if (displayFolders.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
                      child: Text(
                        'FOLDERS (${matchedFolders.length})',
                        style: TextStyle(
                          fontFamily: isMonoFont ? 'monospace' : null,
                          fontSize: 11,
                          letterSpacing: 1.3,
                          fontWeight: FontWeight.w800,
                          color: Colors.white.withValues(alpha: 0.5),
                        ),
                      ),
                    ),
                    ...displayFolders.map((item) {
                      final f = item.folder;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: YoinTheme.skinCard(visual),
                        child: ListTile(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            Navigator.pop(context);
                            widget.onOpenFolder(f);
                          },
                          leading: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(thumbR),
                              color: accent.withValues(alpha: 0.14),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: f.coverImagePath != null
                                ? Image.file(File(f.coverImagePath!),
                                    fit: BoxFit.cover)
                                : Icon(Icons.folder_rounded, color: accent),
                          ),
                          title: Text(
                            visual.isMonolith
                                ? YoinTheme.cleanFolderLabel(f.name)
                                    .toUpperCase()
                                : YoinTheme.cleanFolderLabel(f.name),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 14),
                          ),
                          subtitle: Text(
                            '${f.totalTracks} items',
                            style: TextStyle(
                              fontFamily: isMonoFont ? 'monospace' : null,
                              fontSize: 11.5,
                              color: Colors.white.withValues(alpha: 0.55),
                            ),
                          ),
                          trailing: const Icon(Icons.arrow_forward_ios_rounded,
                              size: 14, color: Colors.white38),
                        ),
                      );
                    }),
                    const SizedBox(height: 10),
                  ],

                  // 3. OFFLINE TRACKS SECTION
                  if (displayOffline.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
                      child: Text(
                        'OFFLINE TRACKS (${matchedTracks.length})',
                        style: TextStyle(
                          fontFamily: isMonoFont ? 'monospace' : null,
                          fontSize: 11,
                          letterSpacing: 1.3,
                          fontWeight: FontWeight.w800,
                          color: Colors.white.withValues(alpha: 0.5),
                        ),
                      ),
                    ),
                    ...displayOffline.asMap().entries.map((entry) {
                      final idx = entry.key;
                      final item = entry.value;
                      return ListTile(
                        onTap: () {
                          HapticFeedback.lightImpact();
                          Navigator.pop(context);
                          widget.onSelectTrack(offlineQueue, idx);
                        },
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        leading: TrackThumbnail(
                          track: item.track,
                          size: 46,
                          radius: thumbR,
                        ),
                        title: Text(
                          visual.isMonolith
                              ? item.displayTitle.toUpperCase()
                              : item.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${item.displayArtist ?? item.folderName} • ${item.track.extension}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: isMonoFont ? 'monospace' : null,
                            fontSize: 11.5,
                            color: Colors.white.withValues(alpha: 0.52),
                          ),
                        ),
                        trailing: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.greenAccent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(
                                visual.isMonolith ? 0 : 6),
                            border: visual.isMonolith
                                ? Border.all(
                                    color: Colors.white.withValues(alpha: 0.35))
                                : null,
                          ),
                          child: const Text(
                            'LOCAL',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 9,
                              fontWeight: FontWeight.w900,
                              color: Colors.greenAccent,
                            ),
                          ),
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}