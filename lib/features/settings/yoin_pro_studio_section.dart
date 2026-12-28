import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import '../../core/theme/yoin_theme.dart';
import '../../core/theme/yoin_visual_settings.dart';
import '../../engine/crash_diagnostics.dart';
import '../../engine/cross_device_sync_engine.dart';
import '../../engine/dlna_discovery_engine.dart';
import '../../engine/library_maintenance_engine.dart';
import '../../engine/scrobble_engine.dart';
import '../../engine/smart_playlist_engine.dart';
import '../../engine/yoin_db.dart';
import '../../engine/yoin_player.dart';

/// Unified Sprint 2 + 3 + 4 Control Center embedded inside Settings:
/// - Smart Playlists, Duplicate Scanner, M3U8 Import/Export, Batch Tagging
/// - ListenBrainz / Last.fm Scrobbler + Offline Retry Queue
/// - PC <-> Android LAN State Sync & DLNA Renderer Discovery
/// - Opt-In Crash & Audio Device Diagnostics
class YoinProStudioSection extends ConsumerStatefulWidget {
  const YoinProStudioSection({super.key});

  @override
  ConsumerState<YoinProStudioSection> createState() =>
      _YoinProStudioSectionState();
}

class _YoinProStudioSectionState extends ConsumerState<YoinProStudioSection> {
  bool _diagEnabled = true;
  bool _scrobbleEnabled = false;
  int _pendingScrobbles = 0;
  bool _dlnaScanning = false;
  List<DlnaRendererDevice> _dlnaDevices = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_refreshStatus());
  }

  Future<void> _refreshStatus() async {
    await CrashDiagnostics.instance.init();
    final sc = await ScrobbleEngine.instance.loadConfig();
    final pending = await ScrobbleEngine.instance.getPendingQueue();
    if (!mounted) return;
    setState(() {
      _diagEnabled = CrashDiagnostics.instance.enabled;
      _scrobbleEnabled = sc.enabled;
      _pendingScrobbles = pending.length;
    });
  }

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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(isMono ? 0 : 18),
            border: Border.all(
              color: isMono
                  ? Colors.white.withValues(alpha: 0.28)
                  : accent.withValues(alpha: 0.28),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.auto_awesome_mosaic_rounded,
                      size: 18, color: accent),
                  const SizedBox(width: 8),
                  Text(
                    isMono
                        ? 'AUDIOPHILE TOOLKIT & ECOSYSTEM'
                        : 'Audiophile Toolkit & Ecosystem',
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
              const SizedBox(height: 12),

              // 1. Smart Playlists & Library Maintenance
              _StudioTile(
                icon: Icons.auto_awesome_rounded,
                title: 'Smart Playlists & Rules',
                subtitle: 'Lossless Vault, Heavy Rotation, CUE Albums & custom rules',
                accent: accent,
                isMono: isMono,
                onTap: () => _openSmartPlaylistsDialog(accent, isMono, ctrlR),
              ),
              _StudioTile(
                icon: Icons.cleaning_services_rounded,
                title: 'Library Hygiene (Duplicates · M3U8 · Batch Tags)',
                subtitle: 'Find exact/fuzzy duplicates, export/import .m3u8, batch tag',
                accent: accent,
                isMono: isMono,
                onTap: () => _openLibraryMaintenanceDialog(accent, isMono, ctrlR),
              ),

              const Divider(height: 18, color: Colors.white12),

              // 2. Scrobbling (ListenBrainz & Last.fm)
              _StudioTile(
                icon: Icons.rss_feed_rounded,
                title: 'Last.fm & ListenBrainz Scrobbler',
                subtitle: _scrobbleEnabled
                    ? 'Active · $_pendingScrobbles queued offline'
                    : 'Off · Tap to add ListenBrainz token or Last.fm keys',
                accent: accent,
                isMono: isMono,
                onTap: () => _openScrobblerDialog(accent, isMono, ctrlR),
              ),

              // 3. Cross-Device LAN Sync
              _StudioTile(
                icon: Icons.sync_alt_rounded,
                title: 'PC ↔ Android LAN State Sync',
                subtitle: CrossDeviceSyncEngine.instance.isHosting
                    ? 'Hosting on ${CrossDeviceSyncEngine.instance.hostUrl} · PIN ${CrossDeviceSyncEngine.instance.hostPin}'
                    : 'Sync play counts, favorites, playlists & tags over local Wi-Fi',
                accent: accent,
                isMono: isMono,
                onTap: () => _openLanSyncDialog(accent, isMono, ctrlR),
              ),

              // 4. DLNA / UPnP Network Renderer Discovery
              _StudioTile(
                icon: Icons.cast_rounded,
                title: 'DLNA / UPnP Network Renderers',
                subtitle: _dlnaScanning
                    ? 'Scanning local network via SSDP...'
                    : (_dlnaDevices.isEmpty
                        ? 'Tap to scan LAN speakers, AVR receivers & smart TVs'
                        : '${_dlnaDevices.length} renderer(s) discovered on LAN'),
                accent: accent,
                isMono: isMono,
                onTap: () async {
                  setState(() => _dlnaScanning = true);
                  final found = await DlnaDiscoveryEngine.discover();
                  if (!mounted) return;
                  setState(() {
                    _dlnaScanning = false;
                    _dlnaDevices = found;
                  });
                  _toast(found.isEmpty
                      ? 'No UPnP/DLNA renderers responded on LAN.'
                      : 'Found ${found.length}: ${found.map((d) => d.name).join(', ')}');
                },
              ),

              const Divider(height: 18, color: Colors.white12),

              // 5. Diagnostics & Crash Telemetry
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                activeThumbColor: accent,
                title: const Text(
                  'Local Diagnostics & Device Resilience Log',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                subtitle: const Text(
                  'Records local mpv/DAC errors for troubleshooting (never leaves device)',
                  style: TextStyle(fontSize: 11, color: Colors.white54),
                ),
                value: _diagEnabled,
                onChanged: (v) async {
                  await CrashDiagnostics.instance.setEnabled(v);
                  if (mounted) setState(() => _diagEnabled = v);
                },
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => _openDiagnosticsDialog(accent, isMono, ctrlR),
                  icon: Icon(Icons.bug_report_outlined, size: 15, color: accent),
                  label: Text(
                    'View / Copy Diagnostic Log',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: accent,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _openSmartPlaylistsDialog(
    Color accent,
    bool isMono,
    double ctrlR,
  ) async {
    final notifier = ref.read(yoinPlayerProvider.notifier);
    final library = notifier.localLibrary;
    final all = await SmartPlaylistEngine.loadAll();
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF10131A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ctrlR),
          side: BorderSide(color: accent.withValues(alpha: 0.45)),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500, maxHeight: 540),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.auto_awesome_rounded, color: accent, size: 18),
                    const SizedBox(width: 8),
                    const Text(
                      'SMART PLAYLISTS',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close_rounded,
                          size: 18, color: Colors.white60),
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
                Text(
                  'Evaluated dynamically against ${library.length} indexed local tracks',
                  style: const TextStyle(fontSize: 11, color: Colors.white54),
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: all.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final sp = all[i];
                      return ListTile(
                        dense: true,
                        tileColor: Colors.white.withValues(alpha: 0.04),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(ctrlR),
                          side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.10),
                          ),
                        ),
                        title: Text(
                          sp.name,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        subtitle: Text(
                          sp.subtitle,
                          style: const TextStyle(
                              fontSize: 11, color: Colors.white54),
                        ),
                        trailing: IconButton(
                          icon: Icon(Icons.play_arrow_rounded, color: accent),
                          tooltip: 'Play Smart Playlist',
                          onPressed: () async {
                            final matched = await SmartPlaylistEngine.evaluate(
                              playlist: sp,
                              library: library,
                            );
                            if (!ctx.mounted) return;
                            Navigator.of(ctx).pop();
                            if (matched.isEmpty) {
                              _toast('No tracks match "${sp.name}" yet.');
                            } else {
                              await notifier.playTracks(matched, startIndex: 0);
                              _toast(
                                  'Playing "${sp.name}" (${matched.length} tracks)');
                            }
                          },
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openLibraryMaintenanceDialog(
    Color accent,
    bool isMono,
    double ctrlR,
  ) async {
    final notifier = ref.read(yoinPlayerProvider.notifier);
    final library = notifier.localLibrary;
    List<DuplicateGroup>? dupGroups;
    bool scanning = false;

    final artistCtrl = TextEditingController();
    final albumCtrl = TextEditingController();
    final genreCtrl = TextEditingController();
    final folderFilterCtrl = TextEditingController();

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
            constraints: const BoxConstraints(maxWidth: 540, maxHeight: 620),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.cleaning_services_rounded,
                          color: accent, size: 18),
                      const SizedBox(width: 8),
                      const Text(
                        'LIBRARY HYGIENE TOOLKIT',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.close_rounded,
                            size: 18, color: Colors.white60),
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Duplicate Scanner
                  ElevatedButton.icon(
                    onPressed: scanning
                        ? null
                        : () async {
                            setLocal(() => scanning = true);
                            final res = await LibraryMaintenanceEngine
                                .findDuplicates(library);
                            if (ctx.mounted) {
                              setLocal(() {
                                scanning = false;
                                dupGroups = res;
                              });
                            }
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.black,
                    ),
                    icon: const Icon(Icons.find_replace_rounded, size: 17),
                    label: Text(
                      scanning
                          ? 'Scanning ${library.length} tracks...'
                          : 'Scan Library for Exact & Fuzzy Duplicates',
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                  if (dupGroups != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      dupGroups!.isEmpty
                          ? 'Clean library — zero duplicates found!'
                          : 'Found ${dupGroups!.length} duplicate group(s):',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: dupGroups!.isEmpty ? Colors.greenAccent : accent,
                      ),
                    ),
                    const SizedBox(height: 6),
                    for (final g in dupGroups!.take(8))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          '• ${g.label} (${g.tracks.length}x: ${g.tracks.map((t) => '${t.extension}@${p.basename(t.folderPath)}').join(', ')})',
                          style: const TextStyle(
                              fontSize: 11, color: Colors.white70),
                        ),
                      ),
                  ],

                  const Divider(height: 22, color: Colors.white12),

                  // M3U8 Export / Import
                  const Text(
                    'M3U8 PLAYLIST BRIDGE',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white54,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final queue = ref.read(yoinPlayerProvider).queue;
                            final src = queue.isNotEmpty
                                ? queue
                                : await YoinDb.getFavorites();
                            if (src.isEmpty) {
                              _toast('Play a queue or favorite tracks first.');
                              return;
                            }
                            final m3u = LibraryMaintenanceEngine.exportToM3u8(
                              playlistName: 'Yoin Export',
                              tracks: src,
                            );
                            await Clipboard.setData(ClipboardData(text: m3u));
                            _toast(
                                'Copied .m3u8 (${src.length} tracks) to clipboard!');
                          },
                          icon: Icon(Icons.copy_rounded, size: 15, color: accent),
                          label: const Text('Copy Queue .M3U8'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final clip =
                                await Clipboard.getData('text/plain');
                            final raw = clip?.text ?? '';
                            final imported =
                                LibraryMaintenanceEngine.importFromM3u8(
                              content: raw,
                            );
                            if (imported.isEmpty) {
                              _toast(
                                  'Clipboard has no valid local paths from an .m3u8 playlist.');
                              return;
                            }
                            await YoinDb.savePlaylist(
                              'Imported M3U8 (${imported.length})',
                              imported,
                            );
                            _toast(
                                'Imported ${imported.length} tracks into Playlists!');
                          },
                          icon: Icon(Icons.paste_rounded,
                              size: 15, color: accent),
                          label: const Text('Import .M3U8'),
                        ),
                      ),
                    ],
                  ),

                  const Divider(height: 22, color: Colors.white12),

                  // Batch Tag Editor
                  const Text(
                    'BATCH TAG EDITOR (BY FOLDER FILTER)',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white54,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: folderFilterCtrl,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Folder name contains (required)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: artistCtrl,
                          style:
                              const TextStyle(color: Colors.white, fontSize: 12),
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'Set Artist',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: albumCtrl,
                          style:
                              const TextStyle(color: Colors.white, fontSize: 12),
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'Set Album',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: genreCtrl,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Set Genre (optional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  ElevatedButton(
                    onPressed: () async {
                      final f = folderFilterCtrl.text.trim().toLowerCase();
                      if (f.isEmpty) {
                        _toast('Enter a folder name filter first.');
                        return;
                      }
                      final targets = library
                          .where((t) =>
                              p.basename(t.folderPath).toLowerCase().contains(f))
                          .toList();
                      if (targets.isEmpty) {
                        _toast('No tracks found in folders matching "$f".');
                        return;
                      }
                      final count = await LibraryMaintenanceEngine.applyBatchTags(
                        tracks: targets,
                        artist: artistCtrl.text,
                        album: albumCtrl.text,
                        genre: genreCtrl.text,
                      );
                      _toast('Updated tags for $count tracks!');
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white12,
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Apply Batch Tags'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    artistCtrl.dispose();
    albumCtrl.dispose();
    genreCtrl.dispose();
    folderFilterCtrl.dispose();
  }

  Future<void> _openScrobblerDialog(
    Color accent,
    bool isMono,
    double ctrlR,
  ) async {
    final cfg = await ScrobbleEngine.instance.loadConfig();
    if (!mounted) return;
    var enabled = cfg.enabled;
    final lbCtrl = TextEditingController(text: cfg.listenBrainzToken);
    final lfmKeyCtrl = TextEditingController(text: cfg.lastFmApiKey);
    final lfmSecCtrl = TextEditingController(text: cfg.lastFmApiSecret);
    final lfmSkCtrl = TextEditingController(text: cfg.lastFmSessionKey);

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
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'SCROBBLE ENGINE (LISTENBRAINZ & LAST.FM)',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: accent,
                    title: const Text('Enable Scrobbling (with offline queue)',
                        style: TextStyle(color: Colors.white, fontSize: 13)),
                    value: enabled,
                    onChanged: (v) => setLocal(() => enabled = v),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: lbCtrl,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'ListenBrainz User Token',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: lfmKeyCtrl,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Last.fm API Key (optional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: lfmSecCtrl,
                    obscureText: true,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Last.fm API Secret',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: lfmSkCtrl,
                    obscureText: true,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Last.fm Session Key (sk)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () async {
                          final sent = await ScrobbleEngine.instance.flushQueue();
                          await _refreshStatus();
                          _toast('Flushed $sent queued scrobble(s).');
                        },
                        child: Text('Flush Queue ($_pendingScrobbles)',
                            style: TextStyle(color: accent)),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: () async {
                          await ScrobbleEngine.instance.saveConfig(
                            ScrobbleConfig(
                              enabled: enabled,
                              listenBrainzToken: lbCtrl.text.trim(),
                              lastFmApiKey: lfmKeyCtrl.text.trim(),
                              lastFmApiSecret: lfmSecCtrl.text.trim(),
                              lastFmSessionKey: lfmSkCtrl.text.trim(),
                            ),
                          );
                          await _refreshStatus();
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          _toast('Scrobbler settings saved.');
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: Colors.black,
                        ),
                        child: const Text('Save',
                            style: TextStyle(fontWeight: FontWeight.w900)),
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
    lbCtrl.dispose();
    lfmKeyCtrl.dispose();
    lfmSecCtrl.dispose();
    lfmSkCtrl.dispose();
  }

  Future<void> _openLanSyncDialog(
    Color accent,
    bool isMono,
    double ctrlR,
  ) async {
    final notifier = ref.read(yoinPlayerProvider.notifier);
    final urlCtrl = TextEditingController(text: 'http://192.168.1.');
    final pinCtrl = TextEditingController();
    bool busy = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final eng = CrossDeviceSyncEngine.instance;
          return Dialog(
            backgroundColor: const Color(0xFF10131A),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(ctrlR),
              side: BorderSide(color: accent.withValues(alpha: 0.45)),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'PC ↔ ANDROID LAN STATE SYNC',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Start Host on one device (PC or Android), then enter the URL + 6-digit PIN on the other device over the same Wi-Fi.',
                      style: TextStyle(fontSize: 11.5, color: Colors.white60),
                    ),
                    const SizedBox(height: 12),
                    if (eng.isHosting)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(ctrlR),
                          border: Border.all(color: accent),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'HOST ACTIVE: ${eng.hostUrl}',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                                color: accent,
                              ),
                            ),
                            Text(
                              'PAIRING PIN: ${eng.hostPin}',
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 6),
                            TextButton(
                              onPressed: () async {
                                await eng.stopHostServer();
                                setLocal(() {});
                                if (mounted) setState(() {});
                              },
                              child: const Text('Stop Host Server',
                                  style: TextStyle(color: Colors.redAccent)),
                            ),
                          ],
                        ),
                      )
                    else
                      ElevatedButton.icon(
                        onPressed: () async {
                          try {
                            await eng.startHostServer(
                              getLocalLibrary: () => notifier.localLibrary,
                            );
                            setLocal(() {});
                            if (mounted) setState(() {});
                          } catch (e) {
                            _toast('Failed to start sync host: $e');
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: Colors.black,
                        ),
                        icon: const Icon(Icons.wifi_tethering_rounded, size: 17),
                        label: const Text('Start LAN Sync Host on This Device',
                            style: TextStyle(fontWeight: FontWeight.w900)),
                      ),
                    const Divider(height: 22, color: Colors.white12),
                    TextField(
                      controller: urlCtrl,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: const InputDecoration(
                        isDense: true,
                        labelText: 'Peer URL (e.g. http://192.168.1.42:8765)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: pinCtrl,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: const InputDecoration(
                        isDense: true,
                        labelText: '6-Digit Pairing PIN',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    ElevatedButton.icon(
                      onPressed: busy
                          ? null
                          : () async {
                              setLocal(() => busy = true);
                              try {
                                final res = await eng.syncWithHost(
                                  hostUrl: urlCtrl.text,
                                  pin: pinCtrl.text,
                                  localLibrary: notifier.localLibrary,
                                );
                                if (ctx.mounted) Navigator.of(ctx).pop();
                                _toast('Sync complete: ${res.summaryText}');
                              } catch (e) {
                                _toast('Sync failed: $e');
                              } finally {
                                if (ctx.mounted) setLocal(() => busy = false);
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white12,
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.sync_rounded, size: 17),
                      label: Text(busy ? 'Syncing...' : 'Two-Way Sync Now'),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    urlCtrl.dispose();
    pinCtrl.dispose();
  }

  Future<void> _openDiagnosticsDialog(
    Color accent,
    bool isMono,
    double ctrlR,
  ) async {
    final logs = await CrashDiagnostics.instance.readRecentLogs();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF10131A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ctrlR),
          side: BorderSide(color: accent.withValues(alpha: 0.45)),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 500),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'LOCAL DIAGNOSTIC LOG',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        logs,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 10,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () async {
                        await CrashDiagnostics.instance.clearLogs();
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        _toast('Diagnostic log cleared.');
                      },
                      child: const Text('Clear',
                          style: TextStyle(color: Colors.redAccent)),
                    ),
                    TextButton(
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: logs));
                        _toast('Copied diagnostics to clipboard.');
                      },
                      child: Text('Copy Log', style: TextStyle(color: accent)),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text('Close'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StudioTile extends StatelessWidget {
  const _StudioTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.isMono,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;
  final bool isMono;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, size: 19, color: accent),
      title: Text(
        title,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          fontFamily: isMono ? 'monospace' : null,
          fontSize: 11,
          color: Colors.white54,
        ),
      ),
      trailing: const Icon(Icons.chevron_right_rounded,
          size: 18, color: Colors.white38),
      onTap: onTap,
    );
  }
}
