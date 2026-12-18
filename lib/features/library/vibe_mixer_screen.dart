import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/yoin_theme.dart';
import '../../core/theme/yoin_visual_settings.dart';
import '../../engine/folder_scanner.dart';
import '../../engine/media_name_cleaner.dart';
import '../../engine/smart_mix_engine.dart';
import '../../engine/vibe_tag_store.dart';
import '../../engine/yoin_db.dart';
import '../../engine/yoin_player.dart';
import '../../widgets/track_thumbnail.dart';
import '../player/drive_mode_screen.dart';
import 'library_hubs_screen.dart';
import 'vibe_tag_sheet.dart';

/// Wraps LibraryTab cleanly without touching its internal layout.
class VibeLibraryWrapper extends StatelessWidget {
  const VibeLibraryWrapper({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const _VibeLibraryTopBanner(),
        Expanded(child: child),
      ],
    );
  }
}

class _VibeLibraryTopBanner extends ConsumerWidget {
  const _VibeLibraryTopBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final playerState = ref.watch(yoinPlayerProvider);
    final accent = YoinTheme.skinAccent(visual, playerState.shaderColors);
    final isMonoFont = visual.isHifi || visual.isMonolith;
    final ctrlR = YoinTheme.controlRadius(visual);

    Widget hubTile({
      required IconData icon,
      required String label,
      required VoidCallback onTap,
      bool highlight = false,
    }) {
      return Expanded(
        child: GestureDetector(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            decoration: YoinTheme.skinCard(
              visual,
              radiusOverride: ctrlR,
              borderColor: highlight
                  ? accent.withValues(alpha: 0.7)
                  : Colors.white.withValues(alpha: 0.14),
              tint: highlight
                  ? accent.withValues(alpha: visual.isMonolith ? 0.12 : 0.16)
                  : null,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: accent, size: 19),
                const SizedBox(height: 4),
                Text(
                  visual.isMonolith ? label.toUpperCase() : label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: isMonoFont ? 'monospace' : null,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
      child: Row(
        children: [
          hubTile(
            icon: Icons.person_rounded,
            label: 'Artists',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                  builder: (_) => const ArtistsHubScreen()),
            ),
          ),
          const SizedBox(width: 6),
          hubTile(
            icon: Icons.album_rounded,
            label: 'Albums',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                  builder: (_) => const AlbumsHubScreen()),
            ),
          ),
          const SizedBox(width: 6),
          hubTile(
            icon: Icons.history_rounded,
            label: 'History',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                  builder: (_) => const PlayHistoryScreen()),
            ),
          ),
          const SizedBox(width: 6),
          hubTile(
            icon: Icons.tag_rounded,
            label: '#Vibe',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                  builder: (_) => const VibeMixerScreen()),
            ),
          ),
          const SizedBox(width: 6),
          hubTile(
            icon: Icons.directions_car_filled_rounded,
            label: 'Drive',
            highlight: true,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                  builder: (_) => const DriveModeScreen()),
            ),
          ),
        ],
      ),
    );
  }
}
class VibeMixerScreen extends ConsumerStatefulWidget {
  const VibeMixerScreen({super.key});

  @override
  ConsumerState<VibeMixerScreen> createState() => _VibeMixerScreenState();
}

class _VibeMixerScreenState extends ConsumerState<VibeMixerScreen> {
  final Set<String> _selectedTags = {};
  bool _matchAll = false; // false = OR, true = AND
  List<SmartMixDeck> _decks = const [];
  bool _loadingDecks = true;

  @override
  void initState() {
    super.initState();
    _loadSmartDecks();
  }

  Future<void> _loadSmartDecks() async {
    final local = ref.read(yoinPlayerProvider.notifier).localLibrary;
    final favs = await YoinDb.getFavorites();
    final tagState = ref.read(vibeTagProvider);
    final decks = await SmartMixEngine.buildDecks(
      localLibrary: local,
      favorites: favs,
      tagState: tagState,
    );
    if (mounted) {
      setState(() {
        _decks = decks;
        _loadingDecks = false;
      });
    }
  }

  void _openSmartDeckSheet(
    SmartMixDeck deck,
    YoinVisualSettings visual,
    Color accent,
  ) {
    final notifier = ref.read(yoinPlayerProvider.notifier);
    final isMonoFont = visual.isHifi || visual.isMonolith;
    final bg = visual.isMonolith
        ? Colors.black
        : (visual.isHifi ? YoinTheme.hifiBg : const Color(0xFF0C0F1A));

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(visual.isMonolith ? 0 : 24),
        ),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.72,
        maxChildSize: 0.94,
        minChildSize: 0.45,
        expand: false,
        builder: (_, scrollCtrl) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 12, 10),
              child: Row(
                children: [
                  Icon(deck.icon,
                      color: visual.isEditorial ? deck.tint : accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          visual.isMonolith
                              ? deck.title.toUpperCase()
                              : deck.title,
                          style: TextStyle(
                            fontFamily: isMonoFont ? 'monospace' : null,
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          deck.subtitle,
                          style: TextStyle(
                            fontFamily: isMonoFont ? 'monospace' : null,
                            fontSize: 11,
                            color: Colors.white54,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (deck.tracks.isNotEmpty)
                    FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        notifier.playTracks(deck.tracks);
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: Colors.black,
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 18),
                      label: const Text('Play',
                          style: TextStyle(fontWeight: FontWeight.w900)),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: deck.tracks.isEmpty
                  ? const Center(
                      child: Text('No tracks in this Smart Mix yet.',
                          style: TextStyle(color: Colors.white54)),
                    )
                  : ListView.builder(
                      controller: scrollCtrl,
                      itemCount: deck.tracks.length,
                      itemBuilder: (_, i) {
                        final t = deck.tracks[i];
                        final parsed = MediaNameCleaner.parse(t.title);
                        return ListTile(
                          onTap: () {
                            HapticFeedback.lightImpact();
                            Navigator.pop(ctx);
                            notifier.playTracks(deck.tracks, startIndex: i);
                          },
                          leading: TrackThumbnail(
                            track: t,
                            size: 44,
                            radius: visual.isMonolith ? 0 : 8,
                          ),
                          title: Text(
                            t.artistOverride != null ? t.title : parsed.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            t.artistOverride ?? parsed.artist ?? t.extension,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: isMonoFont ? 'monospace' : null,
                              fontSize: 11,
                              color: Colors.white54,
                            ),
                          ),
                          trailing: VibeTagIconButton(
                            track: t,
                            accent: accent,
                            iconSize: 19,
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveMixAsPlaylist(List<YoinTrack> tracks) async {
    if (tracks.isEmpty) return;
    final defaultName = _selectedTags.join(' ');
    final ctrl = TextEditingController(text: defaultName);
    final name = await showDialog<String>(
      context: context,
      builder: (dCtx) => AlertDialog(
        backgroundColor: const Color(0xFF0E1220),
        title: const Text('Save #Vibe Mix as Playlist',
            style: TextStyle(fontWeight: FontWeight.w800)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Playlist name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dCtx, ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) {
      await YoinDb.savePlaylist(name, tracks);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Saved "$name" (${tracks.length} tracks) to Library'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final playerState = ref.watch(yoinPlayerProvider);
    final playerNotifier = ref.read(yoinPlayerProvider.notifier);
    final tagState = ref.watch(vibeTagProvider);

    final accent = YoinTheme.skinAccent(visual, playerState.shaderColors);
    final isMonoFont = visual.isHifi || visual.isMonolith;
    final ctrlR = YoinTheme.controlRadius(visual);
    final bg = visual.isMonolith
        ? Colors.black
        : (visual.isHifi ? YoinTheme.hifiBg : YoinTheme.obsidian);

    final allTags = tagState.allAvailableTags;
    final matched = tagState.filterTracks(
      selectedTags: _selectedTags,
      matchAll: _matchAll,
      localLibrary: playerNotifier.localLibrary,
    );

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 16, 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back_rounded,
                        color: Colors.white),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    visual.isMonolith ? '#VIBE & SMART MIXES' : '#Vibe Mixer',
                    style: TextStyle(
                      fontFamily: isMonoFont ? 'monospace' : null,
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                      letterSpacing: visual.isMonolith ? 0.8 : -0.4,
                    ),
                  ),
                  const Spacer(),
                  if (_selectedTags.isNotEmpty)
                    TextButton(
                      onPressed: () => setState(_selectedTags.clear),
                      child: Text(
                        'Clear',
                        style: TextStyle(
                          fontFamily: isMonoFont ? 'monospace' : null,
                          fontWeight: FontWeight.w800,
                          color: accent,
                        ),
                      ),
                    ),
                ],
              ),
            ),

            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 36),
                children: [
                  // 1. AUTO-GENERATED SMART MIXES
                  Text(
                    'SMART MIXES',
                    style: TextStyle(
                      fontFamily: isMonoFont ? 'monospace' : null,
                      fontSize: 11,
                      letterSpacing: 1.4,
                      fontWeight: FontWeight.w900,
                      color: accent,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (_loadingDecks)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: CircularProgressIndicator(color: accent),
                      ),
                    )
                  else
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: _decks.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 1.75,
                      ),
                      itemBuilder: (_, i) {
                        final deck = _decks[i];
                        final cardAccent =
                            visual.isEditorial ? deck.tint : accent;
                        return GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            _openSmartDeckSheet(deck, visual, accent);
                          },
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: YoinTheme.skinCard(
                              visual,
                              borderColor: cardAccent.withValues(alpha: 0.45),
                              tint: cardAccent.withValues(
                                  alpha: visual.isEditorial ? 0.14 : 0.06),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Icon(deck.icon,
                                        color: cardAccent, size: 22),
                                    if (deck.tracks.isNotEmpty)
                                      GestureDetector(
                                        onTap: () {
                                          HapticFeedback.mediumImpact();
                                          playerNotifier.playTracks(deck.tracks);
                                        },
                                        child: Icon(
                                          Icons.play_circle_fill_rounded,
                                          color: cardAccent,
                                          size: 26,
                                        ),
                                      ),
                                  ],
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      visual.isMonolith
                                          ? deck.title.toUpperCase()
                                          : deck.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily:
                                            isMonoFont ? 'monospace' : null,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    Text(
                                      deck.subtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily:
                                            isMonoFont ? 'monospace' : null,
                                        fontSize: 10,
                                        color: Colors.white60,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),

                  const SizedBox(height: 22),

                  // 2. #VIBE MULTI-TAG COMBINER (AND / OR)
                  Row(
                    children: [
                      Text(
                        '#VIBE TAG COMBINER',
                        style: TextStyle(
                          fontFamily: isMonoFont ? 'monospace' : null,
                          fontSize: 11,
                          letterSpacing: 1.4,
                          fontWeight: FontWeight.w900,
                          color: accent,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(ctrlR),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final opt in const [(false, 'OR'), (true, 'AND')])
                              GestureDetector(
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() => _matchAll = opt.$1);
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: _matchAll == opt.$1
                                        ? accent
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(ctrlR),
                                  ),
                                  child: Text(
                                    opt.$2,
                                    style: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 10,
                                      fontWeight: FontWeight.w900,
                                      color: _matchAll == opt.$1
                                          ? Colors.black
                                          : Colors.white70,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: allTags.map((tag) {
                      final active = _selectedTags.contains(tag);
                      final count = tagState.countForTag(tag);
                      return GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            if (active) {
                              _selectedTags.remove(tag);
                            } else {
                              _selectedTags.add(tag);
                            }
                          });
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: active
                                ? accent
                                : Colors.white.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(ctrlR),
                            border: Border.all(
                              color: active
                                  ? accent
                                  : Colors.white.withValues(alpha: 0.16),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                visual.isMonolith ? tag.toUpperCase() : tag,
                                style: TextStyle(
                                  fontFamily: isMonoFont ? 'monospace' : null,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: active ? Colors.black : Colors.white,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '$count',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w900,
                                  color: active
                                      ? Colors.black.withValues(alpha: 0.65)
                                      : Colors.white54,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),

                  const SizedBox(height: 16),

                  // 3. LIVE MIX RESULTS
                  if (_selectedTags.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: YoinTheme.skinCard(visual),
                      child: Column(
                        children: [
                          Icon(Icons.sell_outlined,
                              size: 32, color: accent.withValues(alpha: 0.7)),
                          const SizedBox(height: 8),
                          const Text(
                            'Select one or more #Vibe tags above',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Tag any track from the Full Player or 3-dot menu, then combine tags with OR / AND to launch instant mixes.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.white.withValues(alpha: 0.58),
                            ),
                          ),
                        ],
                      ),
                    )
                  else ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: YoinTheme.skinCard(
                        visual,
                        borderColor: accent.withValues(alpha: 0.45),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${matched.length} ${matched.length == 1 ? 'track' : 'tracks'} matched',
                                  style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w900),
                                ),
                                Text(
                                  _selectedTags
                                      .join(_matchAll ? ' + ' : ' / '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 10.5,
                                    color: accent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (matched.isNotEmpty) ...[
                            IconButton(
                              tooltip: 'Save Mix as Playlist',
                              onPressed: () => _saveMixAsPlaylist(matched),
                              icon: Icon(Icons.playlist_add_check_rounded,
                                  color: accent),
                            ),
                            IconButton(
                              tooltip: 'Shuffle Mix',
                              onPressed: () {
                                HapticFeedback.mediumImpact();
                                final shuf = List<YoinTrack>.from(matched)
                                  ..shuffle();
                                playerNotifier.playTracks(shuf);
                              },
                              icon: const Icon(Icons.shuffle_rounded,
                                  color: Colors.white),
                            ),
                            FilledButton(
                              onPressed: () {
                                HapticFeedback.mediumImpact();
                                playerNotifier.playTracks(matched);
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: accent,
                                foregroundColor: Colors.black,
                                visualDensity: VisualDensity.compact,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(ctrlR),
                                ),
                              ),
                              child: const Text('Play',
                                  style:
                                      TextStyle(fontWeight: FontWeight.w900)),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (matched.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: Text(
                            _matchAll
                                ? 'No tracks have ALL selected tags — try switching to OR.'
                                : 'No tracks tagged here yet.',
                            style: const TextStyle(color: Colors.white54),
                          ),
                        ),
                      )
                    else
                      ...List.generate(matched.length, (i) {
                        final t = matched[i];
                        final parsed = MediaNameCleaner.parse(t.title);
                        final isActive =
                            playerState.currentTrack?.path == t.path;
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 2),
                          onTap: () {
                            HapticFeedback.lightImpact();
                            playerNotifier.playTracks(matched, startIndex: i);
                          },
                          leading: TrackThumbnail(
                            track: t,
                            size: 46,
                            radius: visual.isMonolith ? 0 : 8,
                            isActive: isActive,
                          ),
                          title: Text(
                            t.artistOverride != null ? t.title : parsed.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: isActive ? accent : Colors.white,
                            ),
                          ),
                          subtitle: Text(
                            tagState.tagsFor(t.path).join('  '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 10.5,
                              color: accent.withValues(alpha: 0.85),
                            ),
                          ),
                          trailing: VibeTagIconButton(
                            track: t,
                            accent: accent,
                            iconSize: 19,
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