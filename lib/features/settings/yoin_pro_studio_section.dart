import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import '../../core/theme/yoin_theme.dart';
import '../../core/theme/yoin_visual_settings.dart';
import '../../engine/crash_diagnostics.dart';
import '../../engine/cross_device_sync_engine.dart';
import '../../engine/dap_mode_store.dart';
import '../../engine/dlna_cast_engine.dart';
import '../../engine/library_maintenance_engine.dart';
import '../../engine/multi_queue_store.dart';
import '../../engine/replaygain_scanner.dart';
import '../../engine/scrobble_engine.dart';
import '../../engine/smart_playlist_engine.dart';
import '../../engine/yoin_db.dart';
import '../../engine/yoin_player.dart';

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
  int _savedQueuesCount = 0;
  DapModeConfig _dap = const DapModeConfig();

  @override
  void initState() {
    super.initState();
    unawaited(_refreshStatus());
  }

  Future<void> _refreshStatus() async {
    await CrashDiagnostics.instance.init();
    final sc = await ScrobbleEngine.instance.loadConfig();
    final pending = await ScrobbleEngine.instance.getPendingQueue();
    final queues = await MultiQueueStore.loadAll();
    final dap = await DapModeStore.load();
    if (!mounted) return;
    setState(() {
      _diagEnabled = CrashDiagnostics.instance.enabled;
      _scrobbleEnabled = sc.enabled;
      _pendingScrobbles = pending.length;
      _savedQueuesCount = queues.length;
      _dap = dap;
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
    final castDev = DlnaCastEngine.instance.activeDevice;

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

              // 0. Dedicated Offline Music Phone (DAP Mode) & Home Widget Setup
              _StudioTile(
                icon: Icons.phonelink_setup_rounded,
                title: 'Dedicated Offline Phone (DAP Mode)',
                subtitle: _dap.enabled
                    ? 'ACTIVE · Offline Lock${_dap.autoResumeOnLaunch ? ' · Auto-Resume' : ''}${_dap.autoPlayOnHeadsetConnect ? ' · DAC Auto-Play' : ''}'
                    : 'Turn this phone into a pure offline Hi-Fi DAP + sync 4×4 Queue Widget',
                accent: accent,
                isMono: isMono,
                onTap: () => _openDapModeDialog(accent, isMono, ctrlR),
              ),

              // 1. Multi-Queue Manager (Up to 20 independent queues)
              _StudioTile(
                icon: Icons.queue_music_rounded,
                title: 'Multi-Queue Slots (Up to 20 Queues)',
                subtitle: _savedQueuesCount == 0
                    ? 'Save & switch between independent queues with resume positions'
                    : '$_savedQueuesCount saved queue slot(s) ready to swap',
                accent: accent,
                isMono: isMono,
                onTap: () => _openMultiQueueDialog(accent, isMono, ctrlR),
              ),

              // 2. Smart Playlists & Custom Rule Builder
              _StudioTile(
                icon: Icons.auto_awesome_rounded,
                title: 'Smart Playlists & Custom Rule Builder',
                subtitle: 'Lossless Vault, Heavy Rotation, CUE Albums + author custom rules',
                accent: accent,
                isMono: isMono,
                onTap: () => _openSmartPlaylistsDialog(accent, isMono, ctrlR),
              ),

              // 3. Library Hygiene (ReplayGain Scanner, Duplicates, M3U8, On-Disk FLAC/MP3 Batch Tagger)
              _StudioTile(
                icon: Icons.cleaning_services_rounded,
                title: 'Library Hygiene (RG Scan · Duplicates · M3U8 · Disk Tags)',
                subtitle: 'Scan & write ReplayGain 2.0, find duplicates, write FLAC/MP3 tags',
                accent: accent,
                isMono: isMono,
                onTap: () => _openLibraryMaintenanceDialog(accent, isMono, ctrlR),
              ),

              const Divider(height: 18, color: Colors.white12),

              // 4. Full DLNA / UPnP Network Audio Caster
              _StudioTile(
                icon: Icons.cast_connected_rounded,
                title: 'DLNA / UPnP Network Audio Cast',
                subtitle: castDev != null
                    ? 'Casting to ${castDev.friendlyName} (${castDev.ip})'
                    : 'Stream local FLAC/MP3 directly to LAN speakers, AVRs & TVs',
                accent: accent,
                isMono: isMono,
                onTap: () => _openDlnaCastDialog(accent, isMono, ctrlR),
              ),

              // 5. Scrobbling (ListenBrainz & Last.fm)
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

              // 6. Cross-Device LAN Sync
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

              const Divider(height: 18, color: Colors.white12),

              // 7. Diagnostics & Crash Telemetry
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

  Future<void> _openDapModeDialog(
    Color accent,
    bool isMono,
    double ctrlR,
  ) async {
    var cfg = await DapModeStore.load();
    if (!mounted) return;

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
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.phonelink_setup_rounded, color: accent, size: 18),
                      const SizedBox(width: 8),
                      const Text(
                        'DEDICATED OFFLINE DAP SETUP',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12.5,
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
                  const SizedBox(height: 6),
                  const Text(
                    'Optimized for a dedicated offline music phone: zero background network chatter, instant resume, automatic playback when plugging in IEMs/USB-DAC/BT, and a full 4×4 interactive Queue Home Widget.',
                    style: TextStyle(fontSize: 11.5, color: Colors.white60),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: () async {
                      cfg = await DapModeStore.activateDedicatedDapPreset();
                      await _refreshStatus();
                      ref.read(yoinPlayerProvider.notifier).refreshHomeWidgetNow();
                      if (ctx.mounted) setLocal(() {});
                      _toast('Dedicated Offline DAP Mode activated!');
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.black,
                    ),
                    icon: const Icon(Icons.bolt_rounded, size: 18),
                    label: const Text(
                      '1-Tap Activate Dedicated Offline DAP Setup',
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: accent,
                    title: const Text('Pure Offline Lock',
                        style: TextStyle(color: Colors.white, fontSize: 13)),
                    subtitle: const Text(
                        'Disables online cover/lyrics fetches & keeps radio 100% local',
                        style: TextStyle(color: Colors.white54, fontSize: 11)),
                    value: cfg.offlineOnly,
                    onChanged: (v) async {
                      cfg = cfg.copyWith(offlineOnly: v, enabled: v || cfg.autoResumeOnLaunch || cfg.autoPlayOnHeadsetConnect);
                      await DapModeStore.save(cfg);
                      await _refreshStatus();
                      setLocal(() {});
                    },
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: accent,
                    title: const Text('Auto-Resume on Launch',
                        style: TextStyle(color: Colors.white, fontSize: 13)),
                    subtitle: const Text(
                        'Immediately resumes your last song & timestamp on app open',
                        style: TextStyle(color: Colors.white54, fontSize: 11)),
                    value: cfg.autoResumeOnLaunch,
                    onChanged: (v) async {
                      cfg = cfg.copyWith(autoResumeOnLaunch: v, enabled: v || cfg.offlineOnly || cfg.autoPlayOnHeadsetConnect);
                      await DapModeStore.save(cfg);
                      await _refreshStatus();
                      setLocal(() {});
                    },
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: accent,
                    title: const Text('Wired / USB-DAC / Bluetooth Auto-Play',
                        style: TextStyle(color: Colors.white, fontSize: 13)),
                    subtitle: const Text(
                        'Starts playback automatically when headphones or DAC connect',
                        style: TextStyle(color: Colors.white54, fontSize: 11)),
                    value: cfg.autoPlayOnHeadsetConnect,
                    onChanged: (v) async {
                      cfg = cfg.copyWith(autoPlayOnHeadsetConnect: v, enabled: v || cfg.offlineOnly || cfg.autoResumeOnLaunch);
                      await DapModeStore.save(cfg);
                      await _refreshStatus();
                      setLocal(() {});
                    },
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: accent,
                    title: const Text('Desk Console Wake Lock (Keep Screen On)',
                        style: TextStyle(color: Colors.white, fontSize: 13)),
                    subtitle: const Text(
                        'Keeps screen awake while playing (auto-sleeps when paused)',
                        style: TextStyle(color: Colors.white54, fontSize: 11)),
                    value: cfg.keepScreenOnWhilePlaying,
                    onChanged: (v) async {
                      cfg = cfg.copyWith(keepScreenOnWhilePlaying: v);
                      await DapModeStore.save(cfg);
                      await DapModeStore.syncScreenWakeLock(
                        isPlaying: ref.read(yoinPlayerProvider).isPlaying,
                      );
                      await _refreshStatus();
                      setLocal(() {});
                    },
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () {
                      ref.read(yoinPlayerProvider.notifier).refreshHomeWidgetNow();
                      _toast('Synced live controls & queue to Android Home Widget!');
                    },
                    icon: Icon(Icons.widgets_rounded, size: 16, color: accent),
                    label: const Text('Force Sync Home Widget & Queue Now'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // MULTI-QUEUE SLOTS DIALOG (Up to 20 independent queues)
  // ---------------------------------------------------------------------------
  Future<void> _openMultiQueueDialog(
    Color accent,
    bool isMono,
    double ctrlR,
  ) async {
    final notifier = ref.read(yoinPlayerProvider.notifier);
    final nameCtrl = TextEditingController();
    var slots = await MultiQueueStore.loadAll();
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final curState = ref.read(yoinPlayerProvider);
          return Dialog(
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
                        Icon(Icons.queue_music_rounded, color: accent, size: 18),
                        const SizedBox(width: 8),
                        const Text(
                          'MULTI-QUEUE SLOTS (MAX 20)',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12.5,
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
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: nameCtrl,
                            style: const TextStyle(color: Colors.white, fontSize: 12),
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Save current queue as...',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: curState.queue.isEmpty
                              ? null
                              : () async {
                                  await MultiQueueStore.saveSlot(
                                    name: nameCtrl.text,
                                    tracks: curState.queue,
                                    currentIndex: curState.currentIndex,
                                    positionMs: notifier
                                        .positionNotifier.value.inMilliseconds,
                                  );
                                  nameCtrl.clear();
                                  slots = await MultiQueueStore.loadAll();
                                  await _refreshStatus();
                                  if (ctx.mounted) setLocal(() {});
                                },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: Colors.black,
                          ),
                          child: const Text('Save Slot',
                              style: TextStyle(fontWeight: FontWeight.w900)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: slots.isEmpty
                          ? const Center(
                              child: Padding(
                                padding: EdgeInsets.all(20),
                                child: Text(
                                  'No saved queues yet. Play an album/folder and save it as a slot to switch anytime.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      fontSize: 12, color: Colors.white54),
                                ),
                              ),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              itemCount: slots.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 6),
                              itemBuilder: (_, i) {
                                final slot = slots[i];
                                final curTrack = (slot.currentIndex >= 0 &&
                                        slot.currentIndex < slot.tracks.length)
                                    ? slot.tracks[slot.currentIndex].title
                                    : '';
                                return ListTile(
                                  dense: true,
                                  tileColor: Colors.white.withValues(alpha: 0.04),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(ctrlR),
                                  ),
                                  title: Text(
                                    slot.name,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                  subtitle: Text(
                                    '${slot.tracks.length} tracks · Track ${slot.currentIndex + 1}${curTrack.isNotEmpty ? ' ($curTrack)' : ''}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 11, color: Colors.white54),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: Icon(Icons.play_arrow_rounded,
                                            color: accent),
                                        tooltip: 'Load & Resume Queue',
                                        onPressed: () async {
                                          Navigator.of(ctx).pop();
                                          await notifier.playTracks(
                                            slot.tracks,
                                            startIndex: slot.currentIndex,
                                            startPosition: Duration(
                                                milliseconds: slot.positionMs),
                                          );
                                          _toast('Loaded queue "${slot.name}"');
                                        },
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.delete_outline,
                                            size: 18, color: Colors.redAccent),
                                        onPressed: () async {
                                          await MultiQueueStore.deleteSlot(
                                              slot.id);
                                          slots = await MultiQueueStore.loadAll();
                                          await _refreshStatus();
                                          if (ctx.mounted) setLocal(() {});
                                        },
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    nameCtrl.dispose();
  }

  // ---------------------------------------------------------------------------
  // SMART PLAYLISTS + CUSTOM RULE BUILDER
  // ---------------------------------------------------------------------------
  Future<void> _openSmartPlaylistsDialog(
    Color accent,
    bool isMono,
    double ctrlR,
  ) async {
    final notifier = ref.read(yoinPlayerProvider.notifier);
    final library = notifier.localLibrary;
    var all = await SmartPlaylistEngine.loadAll();
    if (!mounted) return;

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
            constraints: const BoxConstraints(maxWidth: 520, maxHeight: 560),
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
                      TextButton.icon(
                        onPressed: () async {
                          final created = await _openRuleBuilderDialog(
                            accent,
                            ctrlR,
                          );
                          if (created != null) {
                            all = await SmartPlaylistEngine.loadAll();
                            if (ctx.mounted) setLocal(() {});
                          }
                        },
                        icon: Icon(Icons.add_rounded, size: 16, color: accent),
                        label: Text(
                          'New Rule',
                          style: TextStyle(
                              fontWeight: FontWeight.w800, color: accent),
                        ),
                      ),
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
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!sp.isBuiltIn)
                                IconButton(
                                  icon: const Icon(Icons.delete_outline,
                                      size: 18, color: Colors.redAccent),
                                  onPressed: () async {
                                    await SmartPlaylistEngine.deleteCustom(sp.id);
                                    all = await SmartPlaylistEngine.loadAll();
                                    if (ctx.mounted) setLocal(() {});
                                  },
                                ),
                              IconButton(
                                icon:
                                    Icon(Icons.play_arrow_rounded, color: accent),
                                tooltip: 'Play Smart Playlist',
                                onPressed: () async {
                                  final matched =
                                      await SmartPlaylistEngine.evaluate(
                                    playlist: sp,
                                    library: library,
                                  );
                                  if (!ctx.mounted) return;
                                  Navigator.of(ctx).pop();
                                  if (matched.isEmpty) {
                                    _toast('No tracks match "${sp.name}" yet.');
                                  } else {
                                    await notifier.playTracks(matched,
                                        startIndex: 0);
                                    _toast(
                                        'Playing "${sp.name}" (${matched.length} tracks)');
                                  }
                                },
                              ),
                            ],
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
      ),
    );
  }

  Future<SmartPlaylist?> _openRuleBuilderDialog(
    Color accent,
    double ctrlR,
  ) async {
    final nameCtrl = TextEditingController();
    final artistCtrl = TextEditingController();
    final albumCtrl = TextEditingController();
    final folderCtrl = TextEditingController();
    final extCtrl = TextEditingController();
    final minPlaysCtrl = TextEditingController();
    var onlyLossless = false;
    var onlyFavorites = false;
    var onlySyncedLyrics = false;
    var onlyCueTracks = false;
    var sort = SmartPlaylistSort.mostPlayed;

    SmartPlaylist? created;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Dialog(
          backgroundColor: const Color(0xFF10131A),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ctrlR),
            side: BorderSide(color: accent.withValues(alpha: 0.5)),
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
                    'CREATE CUSTOM SMART PLAYLIST',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: nameCtrl,
                    style: const TextStyle(color: Colors.white, fontSize: 12.5),
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Playlist Name (e.g. FLAC Favorites)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      FilterChip(
                        label: const Text('Lossless Only'),
                        selected: onlyLossless,
                        onSelected: (v) => setLocal(() => onlyLossless = v),
                      ),
                      FilterChip(
                        label: const Text('Favorites Only'),
                        selected: onlyFavorites,
                        onSelected: (v) => setLocal(() => onlyFavorites = v),
                      ),
                      FilterChip(
                        label: const Text('Has .LRC Lyrics'),
                        selected: onlySyncedLyrics,
                        onSelected: (v) => setLocal(() => onlySyncedLyrics = v),
                      ),
                      FilterChip(
                        label: const Text('CUE Tracks'),
                        selected: onlyCueTracks,
                        onSelected: (v) => setLocal(() => onlyCueTracks = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: artistCtrl,
                          style: const TextStyle(color: Colors.white, fontSize: 12),
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'Artist contains',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: folderCtrl,
                          style: const TextStyle(color: Colors.white, fontSize: 12),
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'Folder contains',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: albumCtrl,
                          style: const TextStyle(color: Colors.white, fontSize: 12),
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'Album contains',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: extCtrl,
                          style: const TextStyle(color: Colors.white, fontSize: 12),
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'Format (FLAC/MP3)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: minPlaysCtrl,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(color: Colors.white, fontSize: 12),
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'Min Plays',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<SmartPlaylistSort>(
                          initialValue: sort,
                          dropdownColor: const Color(0xFF181C26),
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'Sort By',
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: SmartPlaylistSort.mostPlayed,
                              child: Text('Most Played',
                                  style: TextStyle(fontSize: 12)),
                            ),
                            DropdownMenuItem(
                              value: SmartPlaylistSort.recentlyAdded,
                              child: Text('Recently Added',
                                  style: TextStyle(fontSize: 12)),
                            ),
                            DropdownMenuItem(
                              value: SmartPlaylistSort.highestBitrateFormat,
                              child: Text('Highest Format',
                                  style: TextStyle(fontSize: 12)),
                            ),
                            DropdownMenuItem(
                              value: SmartPlaylistSort.titleAsc,
                              child: Text('Title A-Z',
                                  style: TextStyle(fontSize: 12)),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) setLocal(() => sort = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: const Text('Cancel'),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: () async {
                          final n = nameCtrl.text.trim();
                          if (n.isEmpty) {
                            _toast('Enter a name for the smart playlist.');
                            return;
                          }
                          final sp = SmartPlaylist(
                            id: 'sp_${DateTime.now().millisecondsSinceEpoch}',
                            name: n,
                            subtitle: 'Custom rule · ${sort.name}',
                            rule: SmartPlaylistRule(
                              onlyLossless: onlyLossless,
                              onlyFavorites: onlyFavorites,
                              onlySyncedLyrics: onlySyncedLyrics,
                              onlyCueTracks: onlyCueTracks,
                              artistContains: artistCtrl.text.trim().isEmpty
                                  ? null
                                  : artistCtrl.text.trim(),
                              albumContains: albumCtrl.text.trim().isEmpty
                                  ? null
                                  : albumCtrl.text.trim(),
                              folderContains: folderCtrl.text.trim().isEmpty
                                  ? null
                                  : folderCtrl.text.trim(),
                              extensionEquals: extCtrl.text.trim().isEmpty
                                  ? null
                                  : extCtrl.text.trim(),
                              minPlays: int.tryParse(minPlaysCtrl.text.trim()),
                              sort: sort,
                            ),
                          );
                          await SmartPlaylistEngine.saveCustom(sp);
                          created = sp;
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: Colors.black,
                        ),
                        child: const Text('Save Rule',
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
    nameCtrl.dispose();
    artistCtrl.dispose();
    albumCtrl.dispose();
    folderCtrl.dispose();
    extCtrl.dispose();
    minPlaysCtrl.dispose();
    return created;
  }

  // ---------------------------------------------------------------------------
  // LIBRARY HYGIENE: REPLAYGAIN SCANNER + DUPLICATES + M3U8 + ON-DISK TAGGER
  // ---------------------------------------------------------------------------
  Future<void> _openLibraryMaintenanceDialog(
    Color accent,
    bool isMono,
    double ctrlR,
  ) async {
    final notifier = ref.read(yoinPlayerProvider.notifier);
    final library = notifier.localLibrary;
    List<DuplicateGroup>? dupGroups;
    bool scanning = false;
    bool rgBusy = false;
    String? rgStatus;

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
            constraints: const BoxConstraints(maxWidth: 540, maxHeight: 650),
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
                        'LIBRARY HYGIENE & DISK TAGGER',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12.5,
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

                  // 1. ReplayGain 2.0 Loudness Scanner & Disk Tag Writer
                  const Text(
                    'REPLAYGAIN 2.0 SCANNER (-18 LUFS · WRITES FLAC/MP3)',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: Colors.white54,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ElevatedButton.icon(
                    onPressed: rgBusy
                        ? null
                        : () async {
                            final curQueue = ref.read(yoinPlayerProvider).queue;
                            final targets = curQueue
                                .where((t) => !t.isStream && !t.isVideo)
                                .toList();
                            if (targets.isEmpty) {
                              _toast('Play an album or folder first to scan its loudness.');
                              return;
                            }
                            setLocal(() {
                              rgBusy = true;
                              rgStatus = 'Scanning ${targets.length} tracks...';
                            });
                            final sum = await ReplayGainScanner.scanAlbumFolder(
                              targets,
                              writeToFile: true,
                              onProgress: (done, total, title) {
                                if (ctx.mounted) {
                                  setLocal(() =>
                                      rgStatus = '[$done/$total] $title');
                                }
                              },
                            );
                            if (ctx.mounted) {
                              setLocal(() {
                                rgBusy = false;
                                rgStatus = sum.scannedCount == 0
                                    ? 'Install FFmpeg in PATH for MP3/FLAC loudness scanning (WAV works built-in).'
                                    : 'Done: ${sum.scannedCount} scanned · ${sum.writtenToDiskCount} written to disk · Album Gain ${sum.albumGainDb?.toStringAsFixed(2) ?? '0.00'} dB';
                              });
                            }
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.black,
                    ),
                    icon: const Icon(Icons.graphic_eq_rounded, size: 17),
                    label: Text(
                      rgBusy
                          ? 'Scanning Loudness...'
                          : 'Scan Active Album/Queue & Write ReplayGain Tags',
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                  if (rgStatus != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      rgStatus!,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10.5,
                        color: accent,
                      ),
                    ),
                  ],

                  const Divider(height: 20, color: Colors.white12),

                  // 2. Duplicate Scanner
                  OutlinedButton.icon(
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
                    icon: Icon(Icons.find_replace_rounded,
                        size: 17, color: accent),
                    label: Text(
                      scanning
                          ? 'Scanning ${library.length} tracks...'
                          : 'Scan Library for Exact & Fuzzy Duplicates',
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

                  const Divider(height: 20, color: Colors.white12),

                  // 3. M3U8 Export / Import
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

                  const Divider(height: 20, color: Colors.white12),

                  // 4. Batch On-Disk Tag Editor (writes FLAC Vorbis & MP3 ID3v2 + DB)
                  const Text(
                    'BATCH TAG EDITOR (WRITES FLAC & MP3 TAGS ON DISK)',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10,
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
                      _toast('Wrote tags to $count tracks (DB + FLAC/MP3 disk)!');
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white12,
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Write Batch Tags to Disk & DB'),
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

  // ---------------------------------------------------------------------------
  // FULL DLNA / UPNP AUDIO CAST CONTROLLER DIALOG
  // ---------------------------------------------------------------------------
  Future<void> _openDlnaCastDialog(
    Color accent,
    bool isMono,
    double ctrlR,
  ) async {
    var scanning = true;
    List<DlnaCastDevice> devices = const [];
    String? statusMsg = 'Discovering DLNA / UPnP audio renderers on LAN...';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          if (scanning && devices.isEmpty && statusMsg!.startsWith('Discovering')) {
            unawaited(DlnaCastEngine.instance.discoverRenderers().then((found) {
              if (!ctx.mounted) return;
              setLocal(() {
                scanning = false;
                devices = found;
                statusMsg = found.isEmpty
                    ? 'No UPnP AVTransport renderers found on your Wi-Fi.'
                    : 'Tap any renderer to cast your current track:';
              });
            }));
          }

          final activeDev = DlnaCastEngine.instance.activeDevice;
          final curTrack = ref.read(yoinPlayerProvider).currentTrack;

          return Dialog(
            backgroundColor: const Color(0xFF10131A),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(ctrlR),
              side: BorderSide(color: accent.withValues(alpha: 0.45)),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480, maxHeight: 480),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.cast_connected_rounded,
                            color: accent, size: 18),
                        const SizedBox(width: 8),
                        const Text(
                          'DLNA / UPNP AUDIO CAST',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          icon: Icon(Icons.refresh_rounded,
                              size: 18, color: accent),
                          onPressed: () {
                            setLocal(() {
                              scanning = true;
                              devices = const [];
                              statusMsg =
                                  'Discovering DLNA / UPnP audio renderers on LAN...';
                            });
                          },
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded,
                              size: 18, color: Colors.white60),
                          onPressed: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                    ),
                    if (activeDev != null) ...[
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(ctrlR),
                          border: Border.all(color: accent),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'CASTING TO: ${activeDev.friendlyName}',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                                color: accent,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                OutlinedButton(
                                  onPressed: () =>
                                      DlnaCastEngine.instance.pause(),
                                  child: const Text('Pause'),
                                ),
                                const SizedBox(width: 6),
                                OutlinedButton(
                                  onPressed: () =>
                                      DlnaCastEngine.instance.resume(),
                                  child: const Text('Resume'),
                                ),
                                const SizedBox(width: 6),
                                TextButton(
                                  onPressed: () async {
                                    await DlnaCastEngine.instance.stopCasting();
                                    if (ctx.mounted) setLocal(() {});
                                    if (mounted) setState(() {});
                                  },
                                  child: const Text('Stop Cast',
                                      style: TextStyle(color: Colors.redAccent)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    Text(
                      statusMsg ?? '',
                      style:
                          const TextStyle(fontSize: 11.5, color: Colors.white60),
                    ),
                    const SizedBox(height: 8),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: devices.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (_, i) {
                          final dev = devices[i];
                          return ListTile(
                            dense: true,
                            tileColor: Colors.white.withValues(alpha: 0.04),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(ctrlR),
                            ),
                            leading: Icon(Icons.speaker_group_rounded,
                                color: accent),
                            title: Text(
                              dev.friendlyName,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                            subtitle: Text(
                              '${dev.manufacturer.isNotEmpty ? '${dev.manufacturer} · ' : ''}${dev.ip}',
                              style: const TextStyle(
                                  fontSize: 11, color: Colors.white54),
                            ),
                            trailing: Icon(Icons.cast_rounded, color: accent),
                            onTap: () async {
                              if (curTrack == null || curTrack.isStream) {
                                _toast(
                                    'Play a local audio track first to cast via DLNA.');
                                return;
                              }
                              try {
                                await ref
                                    .read(yoinPlayerProvider.notifier)
                                    .pause(userInitiated: false);
                                await DlnaCastEngine.instance.castTrack(
                                  device: dev,
                                  track: curTrack,
                                );
                                if (ctx.mounted) setLocal(() {});
                                if (mounted) setState(() {});
                                _toast(
                                    'Casting "${curTrack.title}" to ${dev.friendlyName}!');
                              } catch (e) {
                                _toast('Cast failed: $e');
                              }
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // SCROBBLER, LAN SYNC & DIAGNOSTICS DIALOGS
  // ---------------------------------------------------------------------------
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
