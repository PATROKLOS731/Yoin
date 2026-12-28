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
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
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
                builder: (_) => const ArtistsHubScreen(),
              ),
            ),
          ),
          const SizedBox(width: 6),
          hubTile(
            icon: Icons.album_rounded,
            label: 'Albums',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => const AlbumsHubScreen(),
              ),
            ),
          ),
          const SizedBox(width: 6),
          hubTile(
            icon: Icons.history_rounded,
            label: 'History',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => const PlayHistoryScreen(),
              ),
            ),
          ),
          const SizedBox(width: 6),
          hubTile(
            icon: Icons.tag_rounded,
            label: '#Vibe',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => const VibeMixerScreen(),
              ),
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
                builder: (_) => const DriveModeScreen(),
              ),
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
      constraints: const BoxConstraints(maxWidth: 760),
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
              padding: const EdgeInsets.fromLTRB(18, 16, 14, 10),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: (visual.isEditorial ? deck.tint : accent)
                          .withValues(alpha: 0.16),
                      borderRadius:
                          BorderRadius.circular(visual.isMonolith ? 0 : 10),
                    ),
                    child: Icon(
                      deck.icon,
                      color: visual.isEditorial ? deck.tint : accent,
                    ),
                  ),
                  const SizedBox(width: 12),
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
                            fontSize: 11.5,
                            color: Colors.white54,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (deck.tracks.isNotEmpty) ...[
                    IconButton(
                      tooltip: 'Shuffle Mix',
                      onPressed: () {
                        Navigator.pop(ctx);
                        final shuf = List<YoinTrack>.from(deck.tracks)
                          ..shuffle();
                        notifier.playTracks(shuf);
                      },
                      icon: const Icon(Icons.shuffle_rounded,
                          color: Colors.white70),
                    ),
                    const SizedBox(width: 4),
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
                      label: const Text(
                        'Play',
                        style: TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: deck.tracks.isEmpty
                  ? const Center(
                      child: Text(
                        'No tracks in this Smart Mix yet.',
                        style: TextStyle(color: Colors.white54),
                      ),
                    )
                  : ListView.builder(
                      controller: scrollCtrl,
                      itemCount: deck.tracks.length,
                      itemBuilder: (_, i) {
                        final t = deck.tracks[i];
                        final parsed = MediaNameCleaner.parse(
                          t.title,
                          knownArtist: t.artistOverride,
                        );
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
        title: const Text(
          'Save #Vibe Mix as Playlist',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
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
    final isMono = visual.isMonolith;
    final isMonoFont = visual.isHifi || isMono;
    final ctrlR = YoinTheme.controlRadius(visual);
    final bg = isMono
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
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1260),
            child: Column(
              children: [
                // Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 18, 10),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(
                          Icons.arrow_back_rounded,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isMono ? '#VIBE & SMART MIXES' : '#Vibe Mixer',
                            style: TextStyle(
                              fontFamily: isMonoFont ? 'monospace' : null,
                              fontSize: 21,
                              fontWeight: FontWeight.w900,
                              letterSpacing: isMono ? 0.8 : -0.4,
                            ),
                          ),
                          Text(
                            'Offline Smart Decks & Multi-Tag Mood Combiner',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Colors.white.withValues(alpha: 0.50),
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      if (_selectedTags.isNotEmpty)
                        TextButton(
                          onPressed: () => setState(_selectedTags.clear),
                          child: Text(
                            'Clear Tags',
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
                    padding: const EdgeInsets.fromLTRB(18, 6, 18, 40),
                    children: [
                      // 1. AUTO-GENERATED SMART MIXES (Album-Art Mosaic Cards)
                      Row(
                        children: [
                          Container(
                            width: 3,
                            height: 13,
                            margin: const EdgeInsets.only(right: 8),
                            color: accent,
                          ),
                          Text(
                            'SMART MIXES',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              letterSpacing: 1.5,
                              fontWeight: FontWeight.w900,
                              color: accent,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      if (_loadingDecks)
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: CircularProgressIndicator(color: accent),
                          ),
                        )
                      else
                        LayoutBuilder(
                          builder: (_, box) {
                            final w = box.maxWidth;
                            final cols = w >= 1060
                                ? 4
                                : (w >= 680 ? 3 : (w >= 420 ? 2 : 1));
                            final cardH = w >= 680 ? 186.0 : 156.0;
                            return GridView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: _decks.length,
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: cols,
                                mainAxisSpacing: 14,
                                crossAxisSpacing: 14,
                                mainAxisExtent: cardH,
                              ),
                              itemBuilder: (_, i) {
                                final deck = _decks[i];
                                final cardAccent =
                                    visual.isEditorial ? deck.tint : accent;
                                return _SmartMixCard(
                                  deck: deck,
                                  visual: visual,
                                  accent: cardAccent,
                                  isMonoFont: isMonoFont,
                                  onOpen: () {
                                    HapticFeedback.selectionClick();
                                    _openSmartDeckSheet(deck, visual, accent);
                                  },
                                  onPlay: () {
                                    if (deck.tracks.isEmpty) return;
                                    HapticFeedback.mediumImpact();
                                    playerNotifier.playTracks(deck.tracks);
                                  },
                                );
                              },
                            );
                          },
                        ),

                      const SizedBox(height: 28),

                      // 2. #VIBE MULTI-TAG COMBINER (AND / OR)
                      Row(
                        children: [
                          Container(
                            width: 3,
                            height: 13,
                            margin: const EdgeInsets.only(right: 8),
                            color: accent,
                          ),
                          Text(
                            '#VIBE TAG COMBINER',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              letterSpacing: 1.5,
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
                                for (final opt in const [
                                  (false, 'OR'),
                                  (true, 'AND')
                                ])
                                  MouseRegion(
                                    cursor: SystemMouseCursors.click,
                                    child: GestureDetector(
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        setState(() => _matchAll = opt.$1);
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: _matchAll == opt.$1
                                              ? accent
                                              : Colors.transparent,
                                          borderRadius:
                                              BorderRadius.circular(ctrlR),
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
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: allTags.map((tag) {
                          final active = _selectedTags.contains(tag);
                          final count = tagState.countForTag(tag);
                          return MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: GestureDetector(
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
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: active
                                      ? accent
                                      : Colors.white.withValues(alpha: 0.06),
                                  borderRadius: BorderRadius.circular(ctrlR),
                                  border: Border.all(
                                    color: active
                                        ? accent
                                        : Colors.white.withValues(alpha: 0.14),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      isMono ? tag.toUpperCase() : tag,
                                      style: TextStyle(
                                        fontFamily:
                                            isMonoFont ? 'monospace' : null,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                        color: active
                                            ? Colors.black
                                            : Colors.white,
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
                                            ? Colors.black
                                                .withValues(alpha: 0.65)
                                            : Colors.white54,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),

                      const SizedBox(height: 16),

                      // 3. LIVE MIX RESULTS
                      if (_selectedTags.isEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 18,
                          ),
                          decoration: YoinTheme.skinCard(visual),
                          child: Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(
                                    isMono ? 0 : 10,
                                  ),
                                ),
                                child: Icon(
                                  Icons.sell_outlined,
                                  size: 20,
                                  color: accent,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Select one or more #Vibe tags above',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      'Tag tracks from the Full Player or 3-dot menu, then combine tags with OR / AND to spin up instant offline mixes.',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Colors.white
                                            .withValues(alpha: 0.56),
                                      ),
                                    ),
                                  ],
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
                                        fontWeight: FontWeight.w900,
                                      ),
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
                                  icon: Icon(
                                    Icons.playlist_add_check_rounded,
                                    color: accent,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Shuffle Mix',
                                  onPressed: () {
                                    HapticFeedback.mediumImpact();
                                    final shuf = List<YoinTrack>.from(matched)
                                      ..shuffle();
                                    playerNotifier.playTracks(shuf);
                                  },
                                  icon: const Icon(
                                    Icons.shuffle_rounded,
                                    color: Colors.white,
                                  ),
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
                                      borderRadius:
                                          BorderRadius.circular(ctrlR),
                                    ),
                                  ),
                                  child: const Text(
                                    'Play',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w900),
                                  ),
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
                            final parsed = MediaNameCleaner.parse(
                              t.title,
                              knownArtist: t.artistOverride,
                            );
                            final isActive =
                                playerState.currentTrack?.path == t.path;
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 2,
                              ),
                              onTap: () {
                                HapticFeedback.lightImpact();
                                playerNotifier.playTracks(
                                  matched,
                                  startIndex: i,
                                );
                              },
                              leading: TrackThumbnail(
                                track: t,
                                size: 46,
                                radius: isMono ? 0 : 8,
                                isActive: isActive,
                              ),
                              title: Text(
                                t.artistOverride != null
                                    ? t.title
                                    : parsed.title,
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
        ),
      ),
    );
  }
}

class _SmartMixCard extends StatefulWidget {
  const _SmartMixCard({
    required this.deck,
    required this.visual,
    required this.accent,
    required this.isMonoFont,
    required this.onOpen,
    required this.onPlay,
  });

  final SmartMixDeck deck;
  final YoinVisualSettings visual;
  final Color accent;
  final bool isMonoFont;
  final VoidCallback onOpen;
  final VoidCallback onPlay;

  @override
  State<_SmartMixCard> createState() => _SmartMixCardState();
}

class _SmartMixCardState extends State<_SmartMixCard> {
  bool _hovered = false;

  String _previewNames() {
    if (widget.deck.tracks.isEmpty) return 'Tap to explore mix';
    final names = widget.deck.tracks.take(3).map((t) {
      final p = MediaNameCleaner.parse(t.title, knownArtist: t.artistOverride);
      return t.artistOverride != null ? t.title : p.title;
    }).toList();
    return names.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final isMono = widget.visual.isMonolith;
    final radius = isMono ? 0.0 : widget.visual.cardRadius.clamp(10.0, 18.0);
    final tracks = widget.deck.tracks;
    final accent = widget.accent;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onOpen,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: isMono ? Colors.black : const Color(0xFF0E131E),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(
              color: _hovered
                  ? accent.withValues(alpha: 0.85)
                  : accent.withValues(alpha: isMono ? 0.35 : 0.28),
              width: _hovered ? 1.4 : 1.0,
            ),
            boxShadow: [
              if (_hovered && !isMono)
                BoxShadow(
                  color: accent.withValues(alpha: 0.18),
                  blurRadius: 22,
                  offset: const Offset(0, 8),
                ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Subtle right-anchored album-art mosaic backdrop
              if (tracks.isNotEmpty && !isMono)
                Positioned(
                  right: -6,
                  top: -6,
                  bottom: -6,
                  width: 156,
                  child: Opacity(
                    opacity: _hovered ? 0.42 : 0.30,
                    child: _MixArtMosaic(tracks: tracks),
                  ),
                ),

              // Directional dark scrim + subtle accent ambient wash
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: isMono
                          ? const [Colors.black, Colors.black]
                          : [
                              const Color(0xF20C101A),
                              const Color(0xD80D121E),
                              accent.withValues(alpha: 0.16),
                            ],
                      stops: const [0.0, 0.52, 1.0],
                    ),
                  ),
                ),
              ),

              // Foreground Card Content
              Padding(
                padding: const EdgeInsets.all(15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Top Row: Icon Badge + Track Count + Play Button
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.16),
                            borderRadius:
                                BorderRadius.circular(isMono ? 0 : 9),
                            border: Border.all(
                              color: accent.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Icon(
                            widget.deck.icon,
                            color: accent,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.42),
                            borderRadius:
                                BorderRadius.circular(isMono ? 0 : 6),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.12),
                            ),
                          ),
                          child: Text(
                            '${tracks.length} TRACKS',
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 9.2,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                              color: Colors.white70,
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (tracks.isNotEmpty)
                          GestureDetector(
                            onTap: widget.onPlay,
                            child: AnimatedScale(
                              scale: _hovered ? 1.08 : 1.0,
                              duration: const Duration(milliseconds: 160),
                              child: Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: accent,
                                  shape: isMono
                                      ? BoxShape.rectangle
                                      : BoxShape.circle,
                                  boxShadow: !isMono
                                      ? [
                                          BoxShadow(
                                            color:
                                                accent.withValues(alpha: 0.40),
                                            blurRadius: 12,
                                          ),
                                        ]
                                      : null,
                                ),
                                child: const Icon(
                                  Icons.play_arrow_rounded,
                                  color: Colors.black,
                                  size: 20,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),

                    const Spacer(),

                    // Title + Subtitle + Track Preview
                    Text(
                      isMono
                          ? widget.deck.title.toUpperCase()
                          : widget.deck.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: widget.isMonoFont ? 'monospace' : null,
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        letterSpacing: isMono ? 0.6 : -0.2,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      widget.deck.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: widget.isMonoFont ? 'monospace' : null,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: accent.withValues(alpha: 0.88),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      _previewNames(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: Colors.white.withValues(alpha: 0.52),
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

class _MixArtMosaic extends StatelessWidget {
  const _MixArtMosaic({required this.tracks});
  final List<YoinTrack> tracks;

  @override
  Widget build(BuildContext context) {
    if (tracks.length < 4) {
      return TrackThumbnail(track: tracks.first, size: 160, radius: 0);
    }
    return Column(
      children: [
        Expanded(
          child: Row(
            children: [
              Expanded(
                child: TrackThumbnail(track: tracks[0], size: 80, radius: 0),
              ),
              const SizedBox(width: 2),
              Expanded(
                child: TrackThumbnail(track: tracks[1], size: 80, radius: 0),
              ),
            ],
          ),
        ),
        const SizedBox(height: 2),
        Expanded(
          child: Row(
            children: [
              Expanded(
                child: TrackThumbnail(track: tracks[2], size: 80, radius: 0),
              ),
              const SizedBox(width: 2),
              Expanded(
                child: TrackThumbnail(track: tracks[3], size: 80, radius: 0),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
