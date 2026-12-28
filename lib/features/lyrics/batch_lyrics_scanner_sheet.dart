import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/theme/yoin_theme.dart';
import '../../core/theme/yoin_visual_settings.dart';
import '../../engine/embedded_tag_reader.dart';
import '../../engine/folder_scanner.dart';
import '../../engine/media_name_cleaner.dart';
import '../../engine/yoin_player.dart';
import 'lyrics_engine.dart';

class BatchLyricLogEntry {
  const BatchLyricLogEntry({
    required this.title,
    required this.status,
    required this.synced,
  });

  final String title;
  final String status; // 'synced' | 'plain' | 'miss'
  final bool synced;
}

/// Singleton background-capable full-library lyrics scanner.
class YoinBatchLyricsController extends ChangeNotifier {
  YoinBatchLyricsController._();
  static final YoinBatchLyricsController instance =
      YoinBatchLyricsController._();

  bool _running = false;
  bool _auditing = false;
  bool _cancelRequested = false;

  int _totalAudio = 0;
  int _alreadyCached = 0;
  int _missingTotal = 0;
  int _processed = 0;
  int _foundSynced = 0;
  int _foundPlain = 0;
  int _notFound = 0;
  String _currentTitle = '';
  String? _statusMessage;
  final List<BatchLyricLogEntry> _recentLog = <BatchLyricLogEntry>[];

  bool get isRunning => _running;
  bool get isAuditing => _auditing;
  int get totalAudio => _totalAudio;
  int get alreadyCached => _alreadyCached;
  int get missingTotal => _missingTotal;
  int get processed => _processed;
  int get foundSynced => _foundSynced;
  int get foundPlain => _foundPlain;
  int get notFound => _notFound;
  int get totalFound => _foundSynced + _foundPlain;
  String get currentTitle => _currentTitle;
  String? get statusMessage => _statusMessage;
  List<BatchLyricLogEntry> get recentLog => List.unmodifiable(_recentLog);

  double get progress {
    if (_auditing) return 0.0;
    if (_missingTotal <= 0) return _running ? 0.0 : 1.0;
    return (_processed / _missingTotal).clamp(0.0, 1.0);
  }

  void cancel() {
    if (!_running) return;
    _cancelRequested = true;
    _statusMessage = 'Stopping after active tracks...';
    notifyListeners();
  }

  Future<void> startScan(
    List<YoinTrack> allTracks, {
    YoinPlayerNotifier? playerNotifier,
    String? Function()? activeTrackPathProvider,
  }) async {
    if (_running) return;

    final audioTracks = allTracks
        .where((t) => !t.isVideo && !t.isStream)
        .toList(growable: false);

    _running = true;
    _auditing = true;
    _cancelRequested = false;
    _totalAudio = audioTracks.length;
    _alreadyCached = 0;
    _missingTotal = 0;
    _processed = 0;
    _foundSynced = 0;
    _foundPlain = 0;
    _notFound = 0;
    _currentTitle = 'Checking offline cache...';
    _statusMessage = null;
    _recentLog.clear();
    notifyListeners();

    if (audioTracks.isEmpty) {
      _auditing = false;
      _running = false;
      _statusMessage = 'No local audio tracks found to scan.';
      notifyListeners();
      return;
    }

    // Phase 1: Fast local sidecar & permanent cache audit
    final missing = <YoinTrack>[];
    var checked = 0;
    for (final track in audioTracks) {
      if (_cancelRequested) break;
      final existing = await LyricsEngine.loadFromSidecar(track.path);
      if (existing.isNotEmpty) {
        _alreadyCached++;
      } else {
        missing.add(track);
      }
      checked++;
      if (checked % 40 == 0) {
        _currentTitle = 'Auditing library ($checked / $_totalAudio)...';
        notifyListeners();
        await Future<void>.delayed(Duration.zero);
      }
    }

    _auditing = false;
    _missingTotal = missing.length;
    if (_cancelRequested) {
      _running = false;
      _statusMessage = 'Scan cancelled.';
      notifyListeners();
      return;
    }

    if (missing.isEmpty) {
      _running = false;
      _currentTitle = '';
      _statusMessage = 'All $_totalAudio tracks already have cached lyrics!';
      notifyListeners();
      return;
    }

    _currentTitle = 'Fetching $_missingTotal missing lyrics...';
    notifyListeners();

    // Phase 2: Polite 2-worker concurrent fetch pool
    var cursor = 0;
    Future<void> worker() async {
      while (!_cancelRequested) {
        if (cursor >= missing.length) break;
        final track = missing[cursor++];

        final liveTags = File(track.path).existsSync()
            ? EmbeddedTagReader.readSync(track.path)
            : EmbeddedAudioTags.empty;
        final artist = track.artistOverride ?? liveTags.bestArtist;
        final cleanTitle = (liveTags.title != null && liveTags.title!.isNotEmpty)
            ? MediaNameCleaner.parse(liveTags.title!).title
            : MediaNameCleaner.parse(
                track.title,
                knownArtist: track.artistOverride,
              ).title;
        final queryName = (artist != null && artist.isNotEmpty)
            ? '$artist - $cleanTitle'
            : cleanTitle;

        _currentTitle = cleanTitle;
        notifyListeners();

        try {
          final fetched = await LyricsEngine.fetchAndCacheBestLyrics(
            mediaPath: track.path,
            rawTitle: queryName,
            forceRetry: false,
          );

          if (fetched.isNotEmpty) {
            if (fetched.isSynced) {
              _foundSynced++;
              await LyricsEngine.saveCustomLrc(
                mediaPath: track.path,
                isStream: false,
                lines: fetched.lines,
              );
              if (activeTrackPathProvider?.call() == track.path) {
                unawaited(playerNotifier?.saveSyncedLyrics(fetched.lines));
              }
            } else {
              _foundPlain++;
            }
            _pushLog(
              BatchLyricLogEntry(
                title: cleanTitle,
                status: fetched.isSynced ? 'synced' : 'plain',
                synced: fetched.isSynced,
              ),
            );
          } else {
            _notFound++;
            _pushLog(
              BatchLyricLogEntry(
                title: cleanTitle,
                status: 'miss',
                synced: false,
              ),
            );
          }
        } catch (_) {
          _notFound++;
        }

        _processed++;
        notifyListeners();

        // Small breather keeps API friendly & UI silky
        if (!_cancelRequested) {
          await Future<void>.delayed(const Duration(milliseconds: 160));
        }
      }
    }

    await Future.wait([worker(), worker()]);

    _running = false;
    _currentTitle = '';
    _statusMessage = _cancelRequested
        ? 'Stopped at $_processed / $_missingTotal · Saved $totalFound lyrics'
        : 'Finished! Saved $totalFound new lyrics ($_foundSynced synced, $_foundPlain plain)';
    _cancelRequested = false;
    notifyListeners();
  }

  void _pushLog(BatchLyricLogEntry entry) {
    _recentLog.insert(0, entry);
    if (_recentLog.length > 8) {
      _recentLog.removeLast();
    }
  }
}

/// Opens the full-library lyrics scanner modal (dialog on desktop, sheet on mobile).
Future<void> showBatchLyricsScannerSheet(
  BuildContext context,
  WidgetRef ref, {
  required List<YoinTrack> allTracks,
  bool autoStart = true,
}) async {
  final ctrl = YoinBatchLyricsController.instance;
  if (autoStart && !ctrl.isRunning) {
    final notifier = ref.read(yoinPlayerProvider.notifier);
    unawaited(
      ctrl.startScan(
        allTracks,
        playerNotifier: notifier,
        activeTrackPathProvider: () =>
            ref.read(yoinPlayerProvider).currentTrack?.path,
      ),
    );
  }

  final isDesktop = MediaQuery.sizeOf(context).width >= 740;
  if (isDesktop) {
    await showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: _BatchLyricsScannerBody(
            allTracks: allTracks,
            isDialog: true,
          ),
        ),
      ),
    );
  } else {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _BatchLyricsScannerBody(
        allTracks: allTracks,
        isDialog: false,
      ),
    );
  }
}

class _BatchLyricsScannerBody extends ConsumerWidget {
  const _BatchLyricsScannerBody({
    required this.allTracks,
    required this.isDialog,
  });

  final List<YoinTrack> allTracks;
  final bool isDialog;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final playerState = ref.watch(yoinPlayerProvider);
    final accent = YoinTheme.skinAccent(visual, playerState.shaderColors);
    final isMono = visual.isMonolith;
    final isMonoFont = isMono || visual.isHifi || visual.isCyber;
    final radius = isMono ? 0.0 : (isDialog ? 18.0 : 24.0);
    final ctrl = YoinBatchLyricsController.instance;

    return ListenableBuilder(
      listenable: ctrl,
      builder: (context, _) {
        final pct = (ctrl.progress * 100).round();
        return Container(
          padding: EdgeInsets.fromLTRB(
            20,
            18,
            20,
            isDialog ? 20 : MediaQuery.paddingOf(context).bottom + 18,
          ),
          decoration: BoxDecoration(
            color: isMono ? Colors.black : const Color(0xFF0C0F18),
            borderRadius: isDialog
                ? BorderRadius.circular(radius)
                : BorderRadius.vertical(top: Radius.circular(radius)),
            border: Border.all(
              color: accent.withValues(alpha: isMono ? 0.45 : 0.35),
              width: 1.1,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0xCC000000),
                blurRadius: 32,
                offset: Offset(0, 14),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(isMono ? 0 : 10),
                      border: Border.all(color: accent.withValues(alpha: 0.45)),
                    ),
                    child: Icon(Icons.lyrics_rounded, color: accent, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isMono
                              ? 'LIBRARY LYRICS SCANNER'
                              : 'Scan All Library Lyrics',
                          style: TextStyle(
                            fontFamily: isMonoFont ? 'monospace' : null,
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Fetches & saves permanent offline .lrc files across your library',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Colors.white.withValues(alpha: 0.56),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: ctrl.isRunning ? 'Run in Background' : 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, color: Colors.white70),
                  ),
                ],
              ),

              const SizedBox(height: 16),

              // Progress Bar & Status
              Row(
                children: [
                  Expanded(
                    child: Text(
                      ctrl.isRunning
                          ? (ctrl.currentTitle.isEmpty
                              ? 'Preparing...'
                              : ctrl.currentTitle)
                          : (ctrl.statusMessage ?? 'Ready to scan library'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: isMonoFont ? 'monospace' : null,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Colors.white.withValues(alpha: 0.90),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    ctrl.isAuditing
                        ? 'AUDITING'
                        : (ctrl.missingTotal > 0
                            ? '${ctrl.processed}/${ctrl.missingTotal} ($pct%)'
                            : '100%'),
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      color: accent,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(isMono ? 0 : 99),
                child: LinearProgressIndicator(
                  minHeight: 6,
                  value: ctrl.isAuditing ? null : ctrl.progress,
                  backgroundColor: Colors.white.withValues(alpha: 0.10),
                  valueColor: AlwaysStoppedAnimation<Color>(accent),
                ),
              ),

              const SizedBox(height: 14),

              // Stat Chips
              Row(
                children: [
                  _ScanStatTile(
                    label: 'CACHED',
                    value: '${ctrl.alreadyCached}',
                    color: Colors.white70,
                    isMono: isMono,
                  ),
                  const SizedBox(width: 8),
                  _ScanStatTile(
                    label: 'SYNCED',
                    value: '${ctrl.foundSynced}',
                    color: const Color(0xFF34D399),
                    isMono: isMono,
                  ),
                  const SizedBox(width: 8),
                  _ScanStatTile(
                    label: 'PLAIN',
                    value: '${ctrl.foundPlain}',
                    color: const Color(0xFF38BDF8),
                    isMono: isMono,
                  ),
                  const SizedBox(width: 8),
                  _ScanStatTile(
                    label: 'MISSED',
                    value: '${ctrl.notFound}',
                    color: Colors.white38,
                    isMono: isMono,
                  ),
                ],
              ),

              if (ctrl.recentLog.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  constraints: const BoxConstraints(maxHeight: 156),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(isMono ? 0 : 10),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: ctrl.recentLog.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 5),
                    itemBuilder: (_, i) {
                      final e = ctrl.recentLog[i];
                      final badgeColor = e.status == 'synced'
                          ? const Color(0xFF34D399)
                          : (e.status == 'plain'
                              ? const Color(0xFF38BDF8)
                              : Colors.white38);
                      return Row(
                        children: [
                          Icon(
                            e.status == 'miss'
                                ? Icons.remove_circle_outline_rounded
                                : Icons.check_circle_rounded,
                            size: 13,
                            color: badgeColor,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              e.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: Colors.white.withValues(alpha: 0.84),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            e.status.toUpperCase(),
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: badgeColor,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],

              const SizedBox(height: 16),

              // Footer Buttons
              Row(
                children: [
                  if (ctrl.isRunning) ...[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          HapticFeedback.mediumImpact();
                          ctrl.cancel();
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFFF5A6E),
                          side: const BorderSide(color: Color(0x88FF5A6E)),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              YoinTheme.controlRadius(visual),
                            ),
                          ),
                        ),
                        icon: const Icon(Icons.stop_rounded, size: 18),
                        label: const Text(
                          'Stop Scan',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => Navigator.pop(context),
                        style: FilledButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              YoinTheme.controlRadius(visual),
                            ),
                          ),
                        ),
                        icon: const Icon(Icons.minimize_rounded, size: 18),
                        label: const Text(
                          'Run in Background',
                          style: TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                    ),
                  ] else ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(context),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white70,
                          side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.2),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              YoinTheme.controlRadius(visual),
                            ),
                          ),
                        ),
                        child: const Text(
                          'Close',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () {
                          HapticFeedback.mediumImpact();
                          final notifier = ref.read(yoinPlayerProvider.notifier);
                          unawaited(
                            ctrl.startScan(
                              allTracks,
                              playerNotifier: notifier,
                              activeTrackPathProvider: () => ref
                                  .read(yoinPlayerProvider)
                                  .currentTrack
                                  ?.path,
                            ),
                          );
                        },
                        style: FilledButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              YoinTheme.controlRadius(visual),
                            ),
                          ),
                        ),
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text(
                          'Scan Again',
                          style: TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ScanStatTile extends StatelessWidget {
  const _ScanStatTile({
    required this.label,
    required this.value,
    required this.color,
    required this.isMono,
  });

  final String label;
  final String value;
  final Color color;
  final bool isMono;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.045),
          borderRadius: BorderRadius.circular(isMono ? 0 : 8),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 15,
                fontWeight: FontWeight.w900,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 8.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
                color: Colors.white54,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
