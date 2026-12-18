import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/yoin_theme.dart';
import '../../core/theme/yoin_visual_settings.dart';
import '../../engine/folder_scanner.dart';
import '../../engine/media_name_cleaner.dart';
import '../../engine/vibe_tag_store.dart';
import '../../engine/yoin_player.dart';
import '../../widgets/track_thumbnail.dart';

Future<void> openVibeTagSheet(BuildContext context, YoinTrack track) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => VibeTagSheet(track: track),
  );
}

class VibeTagIconButton extends ConsumerWidget {
  const VibeTagIconButton({
    super.key,
    required this.track,
    required this.accent,
    this.iconSize = 21,
  });

  final YoinTrack track;
  final Color accent;
  final double iconSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(
      vibeTagProvider.select((s) => s.tagsFor(track.path).length),
    );
    return IconButton(
      tooltip: '#Vibe Tags',
      onPressed: () {
        HapticFeedback.selectionClick();
        openVibeTagSheet(context, track);
      },
      icon: Badge(
        isLabelVisible: count > 0,
        backgroundColor: accent,
        textColor: Colors.black,
        label: Text(
          '$count',
          style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w900),
        ),
        child: Icon(
          count > 0 ? Icons.sell_rounded : Icons.sell_outlined,
          size: iconSize,
          color: count > 0 ? accent : Colors.white70,
        ),
      ),
    );
  }
}

class VibeTagSheet extends ConsumerStatefulWidget {
  const VibeTagSheet({super.key, required this.track});
  final YoinTrack track;

  @override
  ConsumerState<VibeTagSheet> createState() => _VibeTagSheetState();
}

class _VibeTagSheetState extends ConsumerState<VibeTagSheet> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submitCustom() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty) return;
    HapticFeedback.mediumImpact();
    final added = await ref
        .read(vibeTagProvider.notifier)
        .createCustomTag(text, attachTo: widget.track);
    if (added != null) {
      _ctrl.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final playerState = ref.watch(yoinPlayerProvider);
    final tagState = ref.watch(vibeTagProvider);
    final notifier = ref.read(vibeTagProvider.notifier);

    final accent = YoinTheme.skinAccent(visual, playerState.shaderColors);
    final isMonoFont = visual.isHifi || visual.isMonolith;
    final ctrlR = YoinTheme.controlRadius(visual);
    final bg = visual.isMonolith
        ? Colors.black
        : (visual.isHifi ? YoinTheme.hifiBg : const Color(0xFF0C0F1A));

    final parsed = MediaNameCleaner.parse(widget.track.title);
    final displayTitle = widget.track.artistOverride != null
        ? widget.track.title
        : parsed.title;
    final displayArtist =
        widget.track.artistOverride ?? parsed.artist ?? widget.track.extension;
    final activeTags = tagState.tagsFor(widget.track.path);
    final allTags = tagState.allAvailableTags;

    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.viewInsetsOf(context).bottom +
            MediaQuery.paddingOf(context).bottom +
            20,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(visual.isMonolith ? 0 : 26),
        ),
        border: Border(
          top: BorderSide(
            color: visual.isMonolith
                ? Colors.white.withValues(alpha: 0.3)
                : Colors.white.withValues(alpha: 0.14),
          ),
        ),
      ),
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
              TrackThumbnail(
                track: widget.track,
                size: 46,
                radius: visual.isMonolith ? 0 : (visual.isHifi ? 6 : 12),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      visual.isMonolith
                          ? displayTitle.toUpperCase()
                          : displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: isMonoFont ? 'monospace' : null,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      '$displayArtist • ${activeTags.length} #Vibe ${activeTags.length == 1 ? 'tag' : 'tags'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: isMonoFont ? 'monospace' : null,
                        fontSize: 11,
                        color: Colors.white.withValues(alpha: 0.58),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Create Custom #Vibe Tag Row
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _ctrl,
                  onSubmitted: (_) => _submitCustom(),
                  style: TextStyle(
                    fontFamily: isMonoFont ? 'monospace' : null,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Create custom tag (e.g. Monsoon, 2AM)...',
                    hintStyle: TextStyle(
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.42),
                    ),
                    prefixIcon: Icon(Icons.tag_rounded, size: 17, color: accent),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.07),
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(ctrlR),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _submitCustom,
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(ctrlR),
                  ),
                ),
                child: const Text('Add',
                    style: TextStyle(fontWeight: FontWeight.w900)),
              ),
            ],
          ),

          const SizedBox(height: 14),
          Text(
            'TAP TO ASSIGN • LONG-PRESS CUSTOM TAG TO DELETE',
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 9.5,
              letterSpacing: 1.1,
              color: Colors.white.withValues(alpha: 0.48),
            ),
          ),
          const SizedBox(height: 10),

          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: allTags.map((tag) {
              final selected = activeTags.contains(tag);
              final isCustom = !VibeTagState.presetTags.contains(tag);
              final total = tagState.countForTag(tag);
              return GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  notifier.toggleTag(widget.track, tag);
                },
                onLongPress: isCustom
                    ? () async {
                        HapticFeedback.heavyImpact();
                        await notifier.deleteTagEverywhere(tag);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Deleted tag $tag')),
                          );
                        }
                      }
                    : null,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                  decoration: BoxDecoration(
                    color: selected
                        ? accent
                        : Colors.white.withValues(alpha: 0.07),
                    borderRadius: BorderRadius.circular(ctrlR),
                    border: Border.all(
                      color: selected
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
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: selected ? Colors.black : Colors.white,
                        ),
                      ),
                      if (total > 0) ...[
                        const SizedBox(width: 5),
                        Text(
                          '$total',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            color: selected
                                ? Colors.black.withValues(alpha: 0.65)
                                : Colors.white54,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}