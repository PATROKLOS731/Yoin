import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../core/theme/yoin_theme.dart';
import '../../core/theme/yoin_visual_settings.dart';
import '../../engine/folder_scanner.dart';
import '../../engine/yoin_downloader.dart';
import '../../engine/yoin_player.dart';

/// Shows the 3-Skin download folder picker (or immediately downloads if 1-Tap Default is enabled).
Future<void> triggerYoinDownload({
  required BuildContext context,
  required WidgetRef ref,
  required List<YoinTrack> tracks,
  bool forcePicker = false,
}) async {
  final streamTracks = tracks.where((t) => t.isStream).toList();
  if (streamTracks.isEmpty) return;

  final dlState = ref.read(yoinDownloaderProvider);
  final dlNotifier = ref.read(yoinDownloaderProvider.notifier);

  if (!forcePicker &&
      dlState.oneTapDefault &&
      dlState.defaultFolderPath.isNotEmpty) {
    HapticFeedback.lightImpact();
    if (streamTracks.length == 1) {
      await dlNotifier.enqueue(
        streamTracks.first,
        targetFolderPath: dlState.defaultFolderPath,
      );
    } else {
      await dlNotifier.enqueueBatch(
        streamTracks,
        targetFolderPath: dlState.defaultFolderPath,
      );
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(
            streamTracks.length == 1
                ? 'Downloading "${streamTracks.first.title}" → ${p.basename(dlState.defaultFolderPath)}'
                : 'Downloading ${streamTracks.length} tracks → ${p.basename(dlState.defaultFolderPath)}',
          ),
        ),
      );
    }
    return;
  }

  final chosen = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => DownloadFolderSheet(trackCount: streamTracks.length),
  );

  if (chosen == null || chosen.isEmpty) return;
  if (streamTracks.length == 1) {
    await dlNotifier.enqueue(streamTracks.first, targetFolderPath: chosen);
  } else {
    await dlNotifier.enqueueBatch(streamTracks, targetFolderPath: chosen);
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        content: Text(
          streamTracks.length == 1
              ? 'Downloading "${streamTracks.first.title}" → ${p.basename(chosen)}'
              : 'Queued ${streamTracks.length} tracks → ${p.basename(chosen)}',
        ),
      ),
    );
  }
}

class DownloadFolderSheet extends ConsumerStatefulWidget {
  const DownloadFolderSheet({super.key, required this.trackCount});
  final int trackCount;

  @override
  ConsumerState<DownloadFolderSheet> createState() =>
      _DownloadFolderSheetState();
}

class _DownloadFolderSheetState extends ConsumerState<DownloadFolderSheet> {
  List<String> _folders = [];
  bool _loading = true;
  bool _rememberDefault = false;

  @override
  void initState() {
    super.initState();
    _rememberDefault = ref.read(yoinDownloaderProvider).oneTapDefault;
    _scanMusicFolders();
  }

  Future<void> _scanMusicFolders() async {
    final dirs = <String>[];
    final seen = <String>{};
    void addPath(String path) {
      final norm = p.normalize(path);
      if (seen.add(norm)) dirs.add(norm);
    }

    if (Platform.isAndroid) {
      addPath('/storage/emulated/0/Music/Yoin Downloads');
      final musicRoot = Directory('/storage/emulated/0/Music');
      if (musicRoot.existsSync()) {
        try {
          final subs = musicRoot
              .listSync(followLinks: false)
              .whereType<Directory>()
              .where((d) => !p.basename(d.path).startsWith('.'))
              .toList()
            ..sort((a, b) => p
                .basename(a.path)
                .toLowerCase()
                .compareTo(p.basename(b.path).toLowerCase()));
          for (final d in subs) {
            addPath(d.path);
          }
        } catch (_) {}
      }
      addPath('/storage/emulated/0/Download');
    } else {
      final docs = await getApplicationDocumentsDirectory();
      addPath(p.join(docs.path, 'Yoin Downloads'));
    }

    if (mounted) {
      setState(() {
        _folders = dirs;
        _loading = false;
      });
    }
  }

  Future<void> _createNewFolder() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dCtx) => AlertDialog(
        backgroundColor: const Color(0xFF0E1220),
        title: const Text('New Music Folder',
            style: TextStyle(fontWeight: FontWeight.w800)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'e.g. Late Night DHH'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dCtx, ctrl.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    final clean = name.replaceAll(RegExp(r'[<>:"/\\|?*]+'), ' ').trim();
    if (clean.isEmpty) return;

    final base = Platform.isAndroid
        ? '/storage/emulated/0/Music'
        : (await getApplicationDocumentsDirectory()).path;
    final full = p.join(base, clean);
    try {
      Directory(full).createSync(recursive: true);
    } catch (_) {}
    await _selectFolder(full);
  }

  Future<void> _selectFolder(String folderPath) async {
    HapticFeedback.mediumImpact();
    await ref.read(yoinDownloaderProvider.notifier).setDefaultFolder(
          folderPath,
          oneTap: _rememberDefault,
        );
    if (mounted) Navigator.pop(context, folderPath);
  }

  @override
  Widget build(BuildContext context) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final playerState = ref.watch(yoinPlayerProvider);
    final dlState = ref.watch(yoinDownloaderProvider);
    final accent = YoinTheme.skinAccent(visual, playerState.shaderColors);
    final isMonoFont = visual.isHifi || visual.isMonolith;
    final ctrlR = YoinTheme.controlRadius(visual);
    final bg = visual.isMonolith
        ? Colors.black
        : (visual.isHifi ? YoinTheme.hifiBg : const Color(0xFF0C0F1A));

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.72,
      ),
      padding: EdgeInsets.fromLTRB(
        18,
        14,
        18,
        MediaQuery.paddingOf(context).bottom + 18,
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
              Icon(Icons.download_for_offline_rounded, color: accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      visual.isMonolith
                          ? 'SAVE OFFLINE (${widget.trackCount})'
                          : 'Save Offline (${widget.trackCount} ${widget.trackCount == 1 ? 'track' : 'tracks'})',
                      style: TextStyle(
                        fontFamily: isMonoFont ? 'monospace' : null,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      'Saves .m4a audio + synced .lrc directly to folder',
                      style: TextStyle(
                        fontFamily: isMonoFont ? 'monospace' : null,
                        fontSize: 10.5,
                        color: Colors.white.withValues(alpha: 0.55),
                      ),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: _createNewFolder,
                icon: Icon(Icons.create_new_folder_rounded,
                    size: 17, color: accent),
                label: Text(
                  'New',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('Remember as 1-Tap Default Folder',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            subtitle: const Text(
                'Long-press any download button later to switch folders',
                style: TextStyle(fontSize: 11, color: Colors.white54)),
            value: _rememberDefault,
            activeThumbColor: accent,
            onChanged: (v) => setState(() => _rememberDefault = v),
          ),
          const Divider(height: 12),
          if (_loading)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator(color: accent)),
            )
          else
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _folders.length,
                itemBuilder: (_, i) {
                  final path = _folders[i];
                  final name = YoinTheme.cleanFolderLabel(p.basename(path));
                  final isDefault = path == dlState.defaultFolderPath;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    decoration: YoinTheme.skinCard(
                      visual,
                      radiusOverride: ctrlR,
                      borderColor: isDefault
                          ? accent.withValues(alpha: 0.6)
                          : Colors.white.withValues(alpha: 0.1),
                    ),
                    child: ListTile(
                      dense: true,
                      onTap: () => _selectFolder(path),
                      leading: Icon(
                        i == 0
                            ? Icons.downloading_rounded
                            : Icons.folder_rounded,
                        color: isDefault ? accent : Colors.white70,
                        size: 21,
                      ),
                      title: Text(
                        visual.isMonolith ? name.toUpperCase() : name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: isDefault ? accent : Colors.white,
                        ),
                      ),
                      subtitle: Text(
                        path.replaceFirst('/storage/emulated/0/', 'Storage/'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: isMonoFont ? 'monospace' : null,
                          fontSize: 10.5,
                          color: Colors.white.withValues(alpha: 0.48),
                        ),
                      ),
                      trailing: Icon(Icons.arrow_forward_rounded,
                          size: 16, color: accent),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// Reusable compact download / progress / done button for Discover, Search, and Full Player.
class TrackDownloadButton extends ConsumerWidget {
  const TrackDownloadButton({
    super.key,
    required this.track,
    required this.accent,
    this.iconSize = 20,
  });

  final YoinTrack track;
  final Color accent;
  final double iconSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!track.isStream) return const SizedBox.shrink();
    final entry = ref.watch(
      yoinDownloaderProvider.select((s) => s.entryFor(track.path)),
    );

    if (entry != null && entry.isActive) {
      return SizedBox(
        width: 34,
        height: 34,
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              value: entry.status == DownloadStatus.downloading
                  ? entry.progress
                  : null,
              strokeWidth: 2.3,
              color: accent,
            ),
          ),
        ),
      );
    }

    if (entry != null && entry.status == DownloadStatus.done) {
      return SizedBox(
        width: 34,
        height: 34,
        child: Icon(
          Icons.download_done_rounded,
          size: iconSize,
          color: Colors.greenAccent,
        ),
      );
    }

    return GestureDetector(
      onTap: () => triggerYoinDownload(
        context: context,
        ref: ref,
        tracks: [track],
      ),
      onLongPress: () => triggerYoinDownload(
        context: context,
        ref: ref,
        tracks: [track],
        forcePicker: true,
      ),
      child: SizedBox(
        width: 34,
        height: 34,
        child: Icon(
          entry?.status == DownloadStatus.failed
              ? Icons.error_outline_rounded
              : Icons.download_rounded,
          size: iconSize,
          color: entry?.status == DownloadStatus.failed
              ? Colors.redAccent
              : Colors.white70,
        ),
      ),
    );
  }
}