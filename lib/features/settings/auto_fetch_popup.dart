import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/yoin_theme.dart';
import '../../core/theme/yoin_visual_settings.dart';
import '../../engine/folder_scanner.dart';
import '../../engine/media_name_cleaner.dart';
import '../../engine/metadata_enricher.dart';
import '../../engine/yoin_db.dart';
import '../../engine/thumbnail_cache.dart';
import '../../engine/yoin_player.dart';
import '../../widgets/yoin_skin_studio.dart';
import '../lyrics/lyrics_engine.dart';

Future<void> showAutoFetchPopup(BuildContext context, WidgetRef ref) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _AutoFetchRealtimeDialog(),
  );
}

class _AutoFetchRealtimeDialog extends ConsumerStatefulWidget {
  const _AutoFetchRealtimeDialog();

  @override
  ConsumerState<_AutoFetchRealtimeDialog> createState() =>
      _AutoFetchRealtimeDialogState();
}

class _AutoFetchRealtimeDialogState
    extends ConsumerState<_AutoFetchRealtimeDialog> {
  bool _cancelled = false;
  bool _done = false;
  int _total = 0;
  int _processed = 0;
  int _coversFound = 0;
  int _lyricsFound = 0;
  int _metaFound = 0;
  int _alreadyCached = 0;
  String _currentTitle = 'Preparing tracks...';
  String _currentStep = 'Checking active queue';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _runBatch());
  }

  Future<void> _runBatch() async {
    final playerState = ref.read(yoinPlayerProvider);
    final seen = <String>{};
    final targets = <YoinTrack>[];

    void addTrack(YoinTrack? t) {
      if (t == null || t.isVideo) return;
      if (seen.add(t.path)) targets.add(t);
    }

    // Prioritize currently playing track first, then the rest of the queue
    addTrack(playerState.currentTrack);
    for (final t in playerState.queue) {
      addTrack(t);
    }

    if (!mounted) return;
    if (targets.isEmpty) {
      setState(() {
        _done = true;
        _currentTitle = 'No active tracks in queue';
        _currentStep = 'Play any folder or song first, then run Auto-Fetch.';
      });
      return;
    }

    setState(() => _total = targets.length);
    final activePath = playerState.currentTrack?.path;
    var activeUpdated = false;

    for (final track in targets) {
      if (_cancelled || !mounted) break;
      final parsed = MediaNameCleaner.parse(track.title);
      final cleanTitle =
          track.artistOverride != null ? track.title : parsed.title;

      setState(() {
        _currentTitle = cleanTitle;
        _currentStep = 'Checking cover art...';
      });

      var fetchedSomething = false;

      // 1. Cover Art check & fetch
      final existingArt = await ThumbnailCache.getThumbnail(
        track,
        autoFetchOnline: false,
      );
      if (_cancelled || !mounted) break;

      if (existingArt == null) {
        setState(() => _currentStep = 'Fetching cover online...');
        final fetchedArt = await ThumbnailCache.fetchOnlineCover(
          track,
          forceRetry: true,
        );
        if (fetchedArt != null && fetchedArt.isNotEmpty) {
          _coversFound++;
          fetchedSomething = true;
          if (track.path == activePath) activeUpdated = true;
        }
      }

      if (_cancelled || !mounted) break;

      // 2. Lyrics check & fetch
      setState(() => _currentStep = 'Checking synced lyrics...');
      final existingLyrics = await LyricsEngine.loadFromSidecar(track.path);
      if (_cancelled || !mounted) break;

      if (existingLyrics.isEmpty) {
        setState(() => _currentStep = 'Fetching synced lyrics...');
        final fetchedLyrics = await LyricsEngine.fetchAndCacheBestLyrics(
          mediaPath: track.path,
          rawTitle: track.title,
          forceRetry: true,
        );
        if (fetchedLyrics.isNotEmpty) {
          _lyricsFound++;
          fetchedSomething = true;
          if (track.path == activePath) activeUpdated = true;
        }
      }

      if (_cancelled || !mounted) break;

      // 3. Full Metadata (Release Date, Album, Genre, Track #)
      setState(() => _currentStep = 'Fetching release date & album info...');
      final existingMeta = await YoinDb.getTrackMetadata(track.path);
      if (existingMeta == null || !existingMeta.hasDetails) {
        final fetchedMeta = await MetadataEnricher.fetchAndSave(track);
        if (fetchedMeta != null && fetchedMeta.hasDetails) {
          _metaFound++;
          fetchedSomething = true;
        }
      }

      if (!fetchedSomething &&
          existingArt != null &&
          existingLyrics.isNotEmpty &&
          existingMeta != null &&
          existingMeta.hasDetails) {
        _alreadyCached++;
      }

      if (mounted) {
        setState(() => _processed++);
      }
    }

    if (activeUpdated && mounted) {
      await ref.read(yoinPlayerProvider.notifier).refreshCurrentMetadata();
    }

    if (mounted) {
      setState(() {
        _done = true;
        _currentStep = _cancelled
            ? 'Stopped at $_processed / $_total tracks.'
            : 'Completed $_processed / $_total tracks!';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final shaderColors = ref.watch(yoinPlayerProvider).shaderColors;
    final accent = YoinTheme.skinAccent(visual, shaderColors);
    final bg = yoinSkinBaseBg(visual);
    final progress = _total > 0 ? (_processed / _total).clamp(0.0, 1.0) : 0.0;
    final radius = visual.isMonolith ? 0.0 : (visual.isCyber ? 6.0 : 20.0);

    return Dialog(
      backgroundColor: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(color: accent.withValues(alpha: 0.65), width: 1.3),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  _done ? Icons.check_circle_rounded : Icons.auto_awesome_rounded,
                  color: accent,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _done ? 'Auto-Fetch Complete' : 'Auto-Fetching Live...',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                if (_total > 0)
                  Text(
                    '$_processed/$_total',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: accent,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(visual.isMonolith ? 0 : 99),
              child: LinearProgressIndicator(
                value: _total == 0 && !_done ? null : progress,
                minHeight: 6,
                backgroundColor: Colors.white.withValues(alpha: 0.12),
                valueColor: AlwaysStoppedAnimation<Color>(accent),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              _currentTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              _currentStep,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                color: Colors.white.withValues(alpha: 0.65),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                _StatPill(label: 'Covers', value: _coversFound, accent: accent),
                const SizedBox(width: 8),
                _StatPill(label: 'Lyrics', value: _lyricsFound, accent: accent),
                const SizedBox(width: 8),
                _StatPill(label: 'Info', value: _metaFound, accent: accent),
                const SizedBox(width: 8),
                _StatPill(label: 'Cached', value: _alreadyCached, accent: Colors.white54),
              ],
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: _done
                  ? FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: Colors.black,
                      ),
                      onPressed: () => Navigator.pop(context),
                      child: const Text(
                        'Done',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    )
                  : TextButton(
                      onPressed: () {
                        setState(() {
                          _cancelled = true;
                          _currentStep = 'Stopping...';
                        });
                      },
                      child: const Text(
                        'Stop',
                        style: TextStyle(
                          color: Colors.redAccent,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({
    required this.label,
    required this.value,
    required this.accent,
  });

  final String label;
  final int value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        ),
        child: Column(
          children: [
            Text(
              '$value',
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 15,
                fontWeight: FontWeight.w900,
                color: accent,
              ),
            ),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                color: Colors.white.withValues(alpha: 0.6),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
