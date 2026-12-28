import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../core/theme/yoin_theme.dart';
import '../../core/theme/yoin_visual_settings.dart';
import '../../engine/archivist_engine.dart';
import '../../engine/yoin_player.dart';

class YoinArchivistSection extends ConsumerStatefulWidget {
  const YoinArchivistSection({super.key});

  @override
  ConsumerState<YoinArchivistSection> createState() =>
      _YoinArchivistSectionState();
}

class _YoinArchivistSectionState extends ConsumerState<YoinArchivistSection> {
  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final playerState = ref.watch(yoinPlayerProvider);
    final visual = ref.watch(yoinVisualSettingsProvider);
    final accent = YoinTheme.skinAccent(visual, playerState.shaderColors);
    final isMono = visual.isMonolith;
    final ctrlR = isMono ? 0.0 : 12.0;
    final isDesktop =
        Platform.isWindows || Platform.isLinux || Platform.isMacOS;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(isMono ? 0 : 18),
            border: Border.all(
              color: isMono
                  ? Colors.white.withValues(alpha: 0.28)
                  : accent.withValues(alpha: 0.30),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.album_rounded, size: 18, color: accent),
                  const SizedBox(width: 8),
                  Text(
                    isMono ? 'ARCHIVIST LAB (v2.0)' : 'Archivist Lab (v2.0)',
                    style: TextStyle(
                      fontFamily: isMono ? 'monospace' : null,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w900,
                      letterSpacing: isMono ? 1.0 : 0.2,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading:
                    Icon(Icons.auto_fix_high_rounded, size: 19, color: accent),
                title: const Text(
                  'MusicBrainz Batch Auto-Tagger (Writes to Disk)',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                subtitle: const Text(
                  'Matches official title, artist, album & year for active queue into FLAC/MP3',
                  style: TextStyle(fontSize: 11, color: Colors.white54),
                ),
                trailing: const Icon(Icons.chevron_right_rounded,
                    size: 18, color: Colors.white38),
                onTap: () => _openMusicBrainzDialog(accent, ctrlR),
              ),

              if (isDesktop) ...[
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.transform_rounded, size: 19, color: accent),
                  title: const Text(
                    'Batch Audio Converter / Transcoder',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  subtitle: const Text(
                    'Convert active queue (FLAC/WAV/DSF) → Opus 192k, MP3 320k, M4A, or FLAC 16-bit',
                    style: TextStyle(fontSize: 11, color: Colors.white54),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded,
                      size: 18, color: Colors.white38),
                  onTap: () => _openConverterDialog(accent, ctrlR),
                ),
                if (Platform.isWindows)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.disc_full_rounded, size: 19, color: accent),
                    title: const Text(
                      'Windows Audio CD Ripper (FLAC / MP3)',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    subtitle: const Text(
                      'Detect optical drive & rip Audio CDs directly into your library',
                      style: TextStyle(fontSize: 11, color: Colors.white54),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded,
                        size: 18, color: Colors.white38),
                    onTap: () => _openCdRipperDialog(accent, ctrlR),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _openMusicBrainzDialog(Color accent, double ctrlR) async {
    final queue = ref
        .read(yoinPlayerProvider)
        .queue
        .where((t) => !t.isStream && !t.isVideo)
        .take(25)
        .toList();
    if (queue.isEmpty) {
      _toast('Play an album or folder first to auto-tag with MusicBrainz.');
      return;
    }

    var busy = false;
    String status = 'Ready to match ${queue.length} queued track(s) via MusicBrainz.';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Dialog(
          backgroundColor: const Color(0xFF10131A),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ctrlR),
            side: BorderSide(color: accent.withValues(alpha: 0.45)),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'MUSICBRAINZ BATCH AUTO-TAGGER',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(status,
                      style: const TextStyle(
                          fontSize: 11.5, color: Colors.white70)),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: busy ? null : () => Navigator.of(ctx).pop(),
                        child: const Text('Close'),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: busy
                            ? null
                            : () async {
                                setLocal(() => busy = true);
                                final count =
                                    await ArchivistEngine.autoTagWithMusicBrainz(
                                  queue,
                                  onProgress: (done, total, title) {
                                    if (ctx.mounted) {
                                      setLocal(() => status =
                                          '[$done/$total] Looking up: $title');
                                    }
                                  },
                                );
                                if (ctx.mounted) {
                                  setLocal(() {
                                    busy = false;
                                    status =
                                        'Matched & wrote official tags for $count/${queue.length} tracks!';
                                  });
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: Colors.black,
                        ),
                        child: Text(
                          busy ? 'Matching...' : 'Auto-Tag Queue',
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openConverterDialog(Color accent, double ctrlR) async {
    final queue = ref
        .read(yoinPlayerProvider)
        .queue
        .where((t) => !t.isStream && !t.isVideo)
        .toList();
    if (queue.isEmpty) {
      _toast('Play an album or folder first to batch convert its tracks.');
      return;
    }

    final docsDir = await getApplicationDocumentsDirectory();
    if (!mounted) return;
    final outCtrl = TextEditingController(
      text: p.join(docsDir.path, 'Yoin_Converted'),
    );
    var fmt = TranscodeFormat.opus192;
    var busy = false;
    String? statusMsg;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Dialog(
          backgroundColor: const Color(0xFF10131A),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ctrlR),
            side: BorderSide(color: accent.withValues(alpha: 0.45)),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 490),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'BATCH AUDIO CONVERTER (FFMPEG)',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Target: ${queue.length} local tracks in active queue (preserves metadata)',
                    style: const TextStyle(fontSize: 11, color: Colors.white60),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<TranscodeFormat>(
                    initialValue: fmt,
                    dropdownColor: const Color(0xFF181C26),
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Output Format',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: TranscodeFormat.opus192,
                        child: Text('Opus 192 kbps (Best for phone storage)'),
                      ),
                      DropdownMenuItem(
                        value: TranscodeFormat.mp3320,
                        child: Text('MP3 320 kbps CBR (Universal)'),
                      ),
                      DropdownMenuItem(
                        value: TranscodeFormat.m4a256,
                        child: Text('AAC / M4A 256 kbps'),
                      ),
                      DropdownMenuItem(
                        value: TranscodeFormat.flac16,
                        child: Text('FLAC 16-bit Lossless'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) setLocal(() => fmt = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: outCtrl,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Output Folder Path',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (statusMsg != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      statusMsg!,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10.5,
                        color: accent,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: busy ? null : () => Navigator.of(ctx).pop(),
                        child: const Text('Close'),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: busy
                            ? null
                            : () async {
                                final hasFf =
                                    await ArchivistEngine.isFfmpegAvailable();
                                if (!hasFf) {
                                  if (ctx.mounted) {
                                    setLocal(() => statusMsg =
                                        'FFmpeg not found in PATH. Install FFmpeg to use batch conversion.');
                                  }
                                  return;
                                }
                                setLocal(() => busy = true);
                                final res = await ArchivistEngine.convertTracks(
                                  tracks: queue,
                                  format: fmt,
                                  outputDir: outCtrl.text.trim(),
                                  onProgress: (done, total, title) {
                                    if (ctx.mounted) {
                                      setLocal(() => statusMsg =
                                          '[$done/$total] Converting: $title');
                                    }
                                  },
                                );
                                if (ctx.mounted) {
                                  setLocal(() {
                                    busy = false;
                                    statusMsg =
                                        'Converted ${res.converted} tracks (${res.failed} failed) → ${res.outputDir}';
                                  });
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: Colors.black,
                        ),
                        child: Text(
                          busy ? 'Converting...' : 'Start Batch Convert',
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    outCtrl.dispose();
  }

  Future<void> _openCdRipperDialog(Color accent, double ctrlR) async {
    final drives = await ArchivistEngine.detectWindowsCdDrives();
    final docsDir = await getApplicationDocumentsDirectory();
    if (!mounted) return;
    final outCtrl =
        TextEditingController(text: p.join(docsDir.path, 'Yoin_CD_Rips'));
    var selectedDrive = drives.isNotEmpty ? drives.first : 'D:';
    var flac = true;
    var busy = false;
    String status = drives.isEmpty
        ? 'No optical CD drive detected. Insert an Audio CD or enter drive letter.'
        : 'Detected optical drive(s): ${drives.join(', ')}';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Dialog(
          backgroundColor: const Color(0xFF10131A),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ctrlR),
            side: BorderSide(color: accent.withValues(alpha: 0.45)),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'WINDOWS AUDIO CD RIPPER',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(status,
                      style: const TextStyle(
                          fontSize: 11.5, color: Colors.white70)),
                  const SizedBox(height: 10),
                  TextField(
                    controller: outCtrl,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Output Folder',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: accent,
                    title: const Text('Rip as Lossless FLAC (off = MP3 320k)',
                        style: TextStyle(color: Colors.white, fontSize: 12.5)),
                    value: flac,
                    onChanged: (v) => setLocal(() => flac = v),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: busy ? null : () => Navigator.of(ctx).pop(),
                        child: const Text('Close'),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: busy
                            ? null
                            : () async {
                                setLocal(() {
                                  busy = true;
                                  status = 'Ripping from $selectedDrive...';
                                });
                                final msg =
                                    await ArchivistEngine.ripWindowsAudioCd(
                                  driveLetter: selectedDrive,
                                  outputDir: outCtrl.text.trim(),
                                  flac: flac,
                                );
                                if (ctx.mounted) {
                                  setLocal(() {
                                    busy = false;
                                    status = msg;
                                  });
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: Colors.black,
                        ),
                        child: Text(
                          busy ? 'Ripping...' : 'Rip Audio CD ($selectedDrive)',
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    outCtrl.dispose();
  }
}
