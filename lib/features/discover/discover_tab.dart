import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/yoin_theme.dart';
import '../../core/theme/yoin_visual_settings.dart';
import '../../engine/folder_scanner.dart';
import '../../engine/spotify_youtube_bridge.dart';
import '../../engine/yoin_db.dart';
import '../../engine/yoin_player.dart';
import '../../widgets/track_thumbnail.dart';
import 'download_folder_sheet.dart';

class DiscoverTab extends ConsumerStatefulWidget {
  const DiscoverTab({
    super.key,
    required this.localTracks,
    this.externalQuery,
    this.externalQueryNonce = 0,
  });

  final List<YoinTrack> localTracks;
  final String? externalQuery;
  final int externalQueryNonce;

  @override
  ConsumerState<DiscoverTab> createState() => _DiscoverTabState();
}

class _DiscoverTabState extends ConsumerState<DiscoverTab> {
  final _ctrl = TextEditingController();
  bool _busy = false;
  String? _bannerTitle;
  String? _bannerSub;
  List<YoinTrack> _results = [];

  static const _moods = [
    ('Night Drive', Icons.directions_car_rounded, Color(0xFF6366F1)),
    ('Ghazals', Icons.music_note_rounded, Color(0xFFEC4899)),
    ('Desi Hip-Hop', Icons.local_fire_department_rounded, Color(0xFFF59E0B)),
    ('Lo-Fi Focus', Icons.headphones_rounded, Color(0xFF06B6D4)),
    ('Bollywood', Icons.movie_filter_rounded, Color(0xFFA855F7)),
    ('Synthwave', Icons.nights_stay_rounded, Color(0xFF10B981)),
  ];

  @override
  void didUpdateWidget(covariant DiscoverTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.externalQueryNonce != oldWidget.externalQueryNonce &&
        widget.externalQuery != null &&
        widget.externalQuery!.trim().isNotEmpty) {
      _ctrl.text = widget.externalQuery!;
      _submit();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _pasteClipboardAndGo() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Clipboard is empty')),
        );
      }
      return;
    }
    _ctrl.text = text;
    await _submit();
  }

  Future<void> _submit([String? overrideQuery]) async {
    final input = (overrideQuery ?? _ctrl.text).trim();
    if (input.isEmpty) return;
    if (overrideQuery != null) _ctrl.text = overrideQuery;

    setState(() {
      _busy = true;
      _bannerTitle = null;
      _bannerSub = null;
    });

    if (input.contains('spotify.com/')) {
      final imported = await SpotifyYouTubeBridge.importSpotifyUrl(
        input,
        widget.localTracks,
      );
      if (!mounted) return;
      if (imported == null) {
        setState(() {
          _busy = false;
          _bannerTitle = 'Could not read Spotify link';
          _bannerSub = 'Make sure the playlist/album/track is public.';
          _results = [];
        });
      } else {
        setState(() {
          _busy = false;
          _bannerTitle = imported.name;
          _bannerSub =
              '${imported.tracks.length} tracks • ${imported.localMatches} offline, rest stream via YT Music';
          _results = imported.tracks;
        });
      }
      return;
    }

    final found = await SpotifyYouTubeBridge.searchCatalog(
      input,
      widget.localTracks,
      preferPureYouTube: false,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _bannerTitle = 'Results for "$input"';
      _bannerSub = '${found.length} tracks • Tap download icon to save offline';
      _results = found;
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(yoinPlayerProvider);
    final visual = ref.watch(yoinVisualSettingsProvider);
    final playerNotifier = ref.read(yoinPlayerProvider.notifier);
    final activePath = state.currentTrack?.path;
    final accent = YoinTheme.skinAccent(visual, state.shaderColors);
    final ctrlR = YoinTheme.controlRadius(visual);
    final isMonoFont = visual.isHifi || visual.isMonolith;
    final hasStreams = _results.any((t) => t.isStream);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Search + Paste Bar
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  height: 48,
                  decoration: YoinTheme.skinCard(
                    visual,
                    radiusOverride: ctrlR,
                    borderColor: visual.isMonolith
                        ? Colors.white.withValues(alpha: 0.32)
                        : Colors.white.withValues(alpha: 0.16),
                  ),
                  child: TextField(
                    controller: _ctrl,
                    onSubmitted: (_) => _submit(),
                    style: TextStyle(
                      fontFamily: isMonoFont ? 'monospace' : null,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Search YT Music or paste Spotify / YTM link...',
                      hintStyle: TextStyle(
                        fontFamily: isMonoFont ? 'monospace' : null,
                        color: Colors.white.withValues(alpha: 0.45),
                        fontSize: 12.5,
                      ),
                      prefixIcon: Icon(Icons.travel_explore_rounded,
                          color: accent, size: 20),
                      suffixIcon: IconButton(
                        tooltip: 'Paste Link',
                        onPressed: _pasteClipboardAndGo,
                        icon: const Icon(Icons.content_paste_rounded,
                            size: 18, color: Colors.white60),
                      ),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 48,
                child: FilledButton(
                  onPressed: _busy ? null : () => _submit(),
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(ctrlR),
                    ),
                  ),
                  child: Text(
                    visual.isMonolith ? 'GO' : 'Go',
                    style: TextStyle(
                      fontFamily: isMonoFont ? 'monospace' : null,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        // Results Summary Banner (with Batch Download All!)
        if (_bannerTitle != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: YoinTheme.skinCard(
                visual,
                borderColor: accent.withValues(alpha: 0.42),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          visual.isMonolith
                              ? _bannerTitle!.toUpperCase()
                              : _bannerTitle!,
                          style: TextStyle(
                            fontFamily: visual.isMonolith ? 'monospace' : null,
                            fontWeight: FontWeight.w800,
                            fontSize: 14.5,
                          ),
                        ),
                        if (_bannerSub != null) ...[
                          const SizedBox(height: 3),
                          Text(
                            _bannerSub!,
                            style: TextStyle(
                              fontFamily: isMonoFont ? 'monospace' : null,
                              fontSize: 11,
                              color: Colors.white.withValues(alpha: 0.65),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (hasStreams)
                    IconButton(
                      tooltip: 'Download All Offline',
                      onPressed: () => triggerYoinDownload(
                        context: context,
                        ref: ref,
                        tracks: _results,
                        forcePicker: true,
                      ),
                      icon: Icon(Icons.download_for_offline_rounded,
                          color: accent),
                    ),
                  if (_results.isNotEmpty)
                    IconButton(
                      tooltip: 'Save Playlist',
                      onPressed: () async {
                        await YoinDb.savePlaylist(_bannerTitle!, _results);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                                content:
                                    Text('Saved "$_bannerTitle" to Library!')),
                          );
                        }
                      },
                      icon: Icon(Icons.bookmark_add_rounded, color: accent),
                    ),
                  if (_results.isNotEmpty)
                    IconButton(
                      tooltip: 'Play All',
                      onPressed: () => playerNotifier.playTracks(_results),
                      icon: Icon(Icons.play_circle_fill_rounded,
                          color: visual.isHifi ? accent : Colors.white,
                          size: 32),
                    ),
                ],
              ),
            ),
          ),

        // Main Discover Body
        Expanded(
          child: _busy
              ? Center(child: CircularProgressIndicator(color: accent))
              : _results.isEmpty
                  ? ListView(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 185),
                      children: [
                        Container(
                          padding: const EdgeInsets.all(18),
                          decoration: visual.isEditorial
                              ? BoxDecoration(
                                  borderRadius:
                                      BorderRadius.circular(visual.cardRadius),
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      const Color(0xFF1DB954)
                                          .withValues(alpha: 0.28),
                                      const Color(0xFF101424)
                                          .withValues(alpha: 0.9),
                                    ],
                                  ),
                                  border: Border.all(
                                      color: const Color(0xFF1DB954)
                                          .withValues(alpha: 0.4)),
                                )
                              : YoinTheme.skinCard(
                                  visual,
                                  borderColor: visual.isHifi
                                      ? accent.withValues(alpha: 0.5)
                                      : Colors.white.withValues(alpha: 0.3),
                                ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'SPOTIFY → YOIN BRIDGE',
                                      style: TextStyle(
                                        fontFamily:
                                            isMonoFont ? 'monospace' : null,
                                        fontSize: 10,
                                        letterSpacing: 1.4,
                                        fontWeight: FontWeight.w800,
                                        color: visual.isEditorial
                                            ? const Color(0xFF4ADE80)
                                            : accent,
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      visual.isMonolith
                                          ? 'IMPORT & DOWNLOAD PLAYLIST'
                                          : 'Import & Download Any Playlist',
                                      style: const TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Matches local files first, streams via YT Music, or downloads straight to any folder with synced lyrics.',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color:
                                            Colors.white.withValues(alpha: 0.7),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              FilledButton.tonalIcon(
                                onPressed: _pasteClipboardAndGo,
                                icon: const Icon(Icons.content_paste_rounded,
                                    size: 16),
                                label:
                                    Text(visual.isMonolith ? 'PASTE' : 'Paste'),
                                style: FilledButton.styleFrom(
                                  backgroundColor: visual.isEditorial
                                      ? const Color(0xFF1DB954)
                                      : accent,
                                  foregroundColor: Colors.black,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(ctrlR),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          'QUICK VIBES',
                          style: TextStyle(
                            fontFamily: isMonoFont ? 'monospace' : null,
                            fontSize: 11,
                            letterSpacing: 1.4,
                            fontWeight: FontWeight.w800,
                            color: Colors.white.withValues(alpha: 0.55),
                          ),
                        ),
                        const SizedBox(height: 10),
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: _moods.length,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                            childAspectRatio: 2.35,
                          ),
                          itemBuilder: (_, i) {
                            final m = _moods[i];
                            final tileColor =
                                visual.isEditorial ? m.$3 : accent;
                            return GestureDetector(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                _submit(m.$1);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 12),
                                decoration: visual.isEditorial
                                    ? BoxDecoration(
                                        borderRadius: BorderRadius.circular(18),
                                        gradient: LinearGradient(
                                          colors: [
                                            m.$3.withValues(alpha: 0.34),
                                            const Color(0xFF0E1220)
                                                .withValues(alpha: 0.88),
                                          ],
                                        ),
                                        border: Border.all(
                                            color:
                                                m.$3.withValues(alpha: 0.42)),
                                      )
                                    : YoinTheme.skinCard(
                                        visual,
                                        borderColor: visual.isMonolith
                                            ? Colors.white
                                                .withValues(alpha: 0.24)
                                            : Colors.white
                                                .withValues(alpha: 0.14),
                                      ),
                                child: Row(
                                  children: [
                                    Icon(m.$2, color: tileColor, size: 20),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        visual.isMonolith
                                            ? m.$1.toUpperCase()
                                            : m.$1,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily:
                                              isMonoFont ? 'monospace' : null,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 185),
                      itemCount: _results.length,
                      itemBuilder: (_, i) {
                        final track = _results[i];
                        final isActive = track.path == activePath;
                        final thumbR = visual.isMonolith
                            ? 0.0
                            : (visual.isHifi ? 6.0 : 12.0);
                        return Container(
                          margin: const EdgeInsets.only(bottom: 4),
                          decoration: isActive
                              ? YoinTheme.skinCard(
                                  visual,
                                  tint: accent.withValues(alpha: 0.14),
                                  borderColor: accent.withValues(alpha: 0.55),
                                )
                              : null,
                          child: ListTile(
                            onTap: () {
                              HapticFeedback.lightImpact();
                              playerNotifier.playTracks(_results,
                                  startIndex: i);
                            },
                            leading: TrackThumbnail(
                              track: track,
                              size: 46,
                              radius: thumbR,
                              isActive: isActive,
                            ),
                            title: Text(
                              visual.isMonolith
                                  ? track.title.toUpperCase()
                                  : track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: isActive
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: isActive ? accent : Colors.white,
                              ),
                            ),
                            subtitle: Text(
                              track.artistOverride ?? track.extension,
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
                                if (track.isStream) ...[
                                  TrackDownloadButton(
                                    track: track,
                                    accent: accent,
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 7, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: track.isStream
                                        ? accent.withValues(alpha: 0.16)
                                        : Colors.greenAccent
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
                                    track.isStream ? 'YTM' : 'LOCAL',
                                    style: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 9,
                                      fontWeight: FontWeight.w900,
                                      color: track.isStream
                                          ? accent
                                          : Colors.greenAccent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}