import 'auto_fetch_popup.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import '../../core/theme/yoin_theme.dart';
import '../../widgets/yoin_dock_chrome.dart';
import '../../widgets/yoin_skin_studio.dart';
import '../../core/theme/yoin_visual_settings.dart';
import '../../engine/folder_blacklist_store.dart';
import '../../engine/folder_scanner.dart';
import '../../engine/sound_lab_store.dart';
import '../../engine/yoin_backup_manager.dart';
import '../../engine/yoin_cache_manager.dart';
import '../../engine/yoin_player.dart';
import '../audio/sound_lab_sheet.dart';
import '../../engine/yoin_shake_bridge.dart';
import '../library/vibe_mixer_screen.dart';
import '../player/drive_mode_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({
    super.key,
    this.currentFolder,
    required this.onWifiDrop,
    required this.onBatchSync,
    required this.onAutoOrder,
    required this.onRescan,
    required this.onDataChanged,
    this.embedded = false,
  });

  final YoinFolder? currentFolder;
  final VoidCallback onWifiDrop;
  final VoidCallback onBatchSync;
  final VoidCallback onAutoOrder;
  final VoidCallback onRescan;
  final Future<void> Function() onDataChanged;
  final bool embedded;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  CacheBreakdown _cache = const CacheBreakdown();
  bool _scanningCache = true;
  bool _clearingCache = false;
  bool _backupBusy = false;

  Set<String> _hiddenPaths = {};
  bool _hideNoisy = false;

  void _safePop() {
    if (Navigator.canPop(context)) Navigator.pop(context);
  }

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    await Future.wait([
      _refreshCache(),
      _loadBlacklist(),
    ]);
  }

  Future<void> _refreshCache() async {
    if (mounted) setState(() => _scanningCache = true);
    final res = await YoinCacheManager.scan();
    if (mounted) {
      setState(() {
        _cache = res;
        _scanningCache = false;
      });
    }
  }

  Future<void> _loadBlacklist() async {
    final hidden = await FolderBlacklistStore.getHiddenPaths();
    final noisy = await FolderBlacklistStore.isHideNoisyEnabled();
    if (mounted) {
      setState(() {
        _hiddenPaths = hidden;
        _hideNoisy = noisy;
      });
    }
  }

  Future<void> _clearCacheCategory(CacheCategory? cat) async {
    if (_clearingCache) return;
    HapticFeedback.mediumImpact();
    setState(() => _clearingCache = true);
    final count = cat == null
        ? await YoinCacheManager.clearAll()
        : await YoinCacheManager.clearCategory(cat);
    await _refreshCache();
    if (!mounted) return;
    setState(() => _clearingCache = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Cleared $count cached files')),
    );
  }

  Future<void> _exportBackup() async {
    if (_backupBusy) return;
    HapticFeedback.mediumImpact();
    setState(() => _backupBusy = true);
    try {
      final file = await YoinBackupManager.exportToFile();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 3),
          content: Text('Backup saved: ${p.basename(file.path)}'),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Backup failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _copyBackupJson() async {
    if (_backupBusy) return;
    HapticFeedback.selectionClick();
    setState(() => _backupBusy = true);
    try {
      final json = await YoinBackupManager.buildBackupJson();
      await Clipboard.setData(ClipboardData(text: json));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Yoin backup JSON copied to clipboard')),
        );
      }
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _applyPostRestoreRefresh(BackupRestoreReport rep) async {
    // Re-sync live visual & audio providers from restored SharedPreferences
    try {
      await ref.read(yoinVisualSettingsProvider.notifier).reload();
      final lab = await SoundLabStore.load();
      await ref.read(yoinPlayerProvider.notifier).updateSoundLab(lab);
    } catch (_) {}

    await _loadBlacklist();
    await widget.onDataChanged();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 3),
          content: Text(
            'Restored ${rep.prefsRestored} settings, ${rep.favoritesAdded} favorites & ${rep.playlistsRestored} playlists',
          ),
        ),
      );
    }
  }

  Future<void> _openRestorePicker(
    YoinVisualSettings visual,
    Color accent,
  ) async {
    final files = await YoinBackupManager.listSavedBackups();
    if (!mounted) return;
    final isMono = visual.isHifi || visual.isMonolith;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: yoinSkinBaseBg(visual),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(visual.isMonolith ? 0 : 24),
        ),
        side: visual.isMonolith
            ? BorderSide(color: Colors.white.withValues(alpha: 0.25))
            : BorderSide.none,
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                visual.isMonolith ? 'RESTORE BACKUP' : 'Restore Backup',
                style: TextStyle(
                  fontFamily: isMono ? 'monospace' : null,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 10),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.content_paste_go_rounded, color: accent),
                title: const Text('Restore from Clipboard JSON',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Paste a previously copied Yoin backup'),
                onTap: () async {
                  Navigator.pop(ctx);
                  final clip = await Clipboard.getData(Clipboard.kTextPlain);
                  final text = clip?.text?.trim() ?? '';
                  if (text.isEmpty) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Clipboard is empty')),
                      );
                    }
                    return;
                  }
                  setState(() => _backupBusy = true);
                  try {
                    final rep =
                        await YoinBackupManager.restoreFromJsonString(text);
                    await _applyPostRestoreRefresh(rep);
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Invalid backup JSON: $e')),
                      );
                    }
                  } finally {
                    if (mounted) setState(() => _backupBusy = false);
                  }
                },
              ),
              if (files.isNotEmpty) ...[
                const Divider(),
                Text(
                  'SAVED IN DOWNLOADS (${files.length})',
                  style: TextStyle(
                    fontFamily: isMono ? 'monospace' : null,
                    fontSize: 10.5,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w800,
                    color: Colors.white54,
                  ),
                ),
                const SizedBox(height: 6),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: files.length,
                    itemBuilder: (_, i) {
                      final bf = files[i];
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading:
                            Icon(Icons.description_rounded, color: accent),
                        title: Text(bf.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                          '${CacheBreakdown.formatBytes(bf.sizeBytes)} • ${bf.modifiedAt.toString().substring(0, 16)}',
                          style: TextStyle(
                            fontFamily: isMono ? 'monospace' : null,
                            fontSize: 11,
                            color: Colors.white54,
                          ),
                        ),
                        onTap: () async {
                          Navigator.pop(ctx);
                          setState(() => _backupBusy = true);
                          try {
                            final rep =
                                await YoinBackupManager.restoreFromFile(bf.file);
                            await _applyPostRestoreRefresh(rep);
                          } catch (e) {
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Restore failed: $e')),
                              );
                            }
                          } finally {
                            if (mounted) setState(() => _backupBusy = false);
                          }
                        },
                      );
                    },
                  ),
                ),
              ] else
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'No Yoin_Backup_*.json files found in Downloads yet.',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.55),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final visNotifier = ref.read(yoinVisualSettingsProvider.notifier);
    final playerState = ref.watch(yoinPlayerProvider);
    final playerNotifier = ref.read(yoinPlayerProvider.notifier);
    final shakeCfg = ref.watch(shakeSettingsProvider);
    final shakeNotif = ref.read(shakeSettingsProvider.notifier);

    final accent = YoinTheme.skinAccent(visual, playerState.shaderColors);
    final isMonoFont = visual.isHifi || visual.isMonolith;
    final ctrlR = YoinTheme.controlRadius(visual);
    final bg = visual.isMonolith
        ? Colors.black
        : (visual.isHifi ? YoinTheme.hifiBg : YoinTheme.obsidian);

    Widget sectionHeader(String label) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: isMonoFont ? 'monospace' : null,
              fontSize: 11,
              letterSpacing: 1.5,
              fontWeight: FontWeight.w900,
              color: accent,
            ),
          ),
        );

    final folder = widget.currentFolder;

    final content = Column(
          children: [
            // Top Header
            Padding(
              padding: EdgeInsets.fromLTRB(widget.embedded ? 16 : 10, 10, 16, 10),
              child: Row(
                children: [
                  if (!widget.embedded)
                    IconButton(
                      onPressed: () => _safePop(),
                    icon: const Icon(Icons.arrow_back_rounded,
                        color: Colors.white),
                  ),
                  if (!widget.embedded) const SizedBox(width: 4),
                  Text(
                    (visual.isMonolith || visual.isHifi) ? 'SETTINGS' : 'Settings',
                    style: TextStyle(
                      fontFamily: isMonoFont ? 'monospace' : null,
                      fontSize: visual.isMonolith ? 20 : 23,
                      fontWeight: FontWeight.w900,
                      letterSpacing: visual.isMonolith ? 0.8 : -0.4,
                    ),
                  ),
                  const Spacer(),
                  YoinSkinModeSwitcher(
                    visual: visual,
                    accent: accent,
                    onCycle: visNotifier.cycleSkin,
                  ),
                ],
              ),
            ),
            if (visual.isMonolith)
              Divider(
                height: 1,
                thickness: 1,
                color: Colors.white.withValues(alpha: 0.2),
              ),

            // Scrollable Settings Body
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, 4, 16, widget.embedded ? YoinDockMetrics.listBottomPadding(context, hasTrack: playerState.currentTrack != null) : 40),
                children: [
                  // 1. APPEARANCE & SKIN ENGINE
                  sectionHeader('SKIN ENGINE & VISUALS'),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: yoinSkinSurfaceDecoration(visual: visual, accent: accent, selected: false),
                    child: Column(
                      children: [
                        YoinSkinGalleryPicker(
                        visual: visual,
                        accent: accent,
                        onSelect: visNotifier.setSkin,
                      ),
                        const SizedBox(height: 8),
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Spinning Vinyl Mode',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: const Text(
                              'Mini-Player & Editorial full deck vinyl disc'),
                          value: visual.isVinyl,
                          activeThumbColor: accent,
                          onChanged: (v) => visNotifier.setArtStyle(
                            v ? YoinArtStyle.vinyl : YoinArtStyle.card,
                          ),
                        ),
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Real-Time FFT Ring Visualizer',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: const Text(
                              '64-band native Android audio output spectrum'),
                          value: visual.ringVisualizerEnabled,
                          activeThumbColor: accent,
                          onChanged: visNotifier.setRingVisualizer,
                        ),
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('AMOLED Pure Black Backdrop',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: const Text(
                              'Pitch-black OLED background when using LUX'),
                          value: visual.theme == YoinBackdropTheme.amoled,
                          activeThumbColor: accent,
                          onChanged: (v) => visNotifier.setTheme(
                            v ? YoinBackdropTheme.amoled : YoinBackdropTheme.aurora,
                          ),
                        ),
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Canvas Motion Background',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: const Text(
                              'Animated full-bleed album motion on player deck'),
                          value: playerState.canvasMode,
                          activeThumbColor: accent,
                          onChanged: (_) => playerNotifier.toggleCanvasMode(),
                        ),
                      ],
                    ),
                  ),

                  // 2. AUDIO & PLAYBACK ENGINE
                  sectionHeader('AUDIO & PLAYBACK'),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: yoinSkinSurfaceDecoration(visual: visual, accent: accent, selected: false),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.graphic_eq_rounded, color: accent),
                          title: const Text('Sound Lab (EQ, Bass, FX, Norm)',
                              style: TextStyle(fontWeight: FontWeight.w800)),
                          subtitle: Text(
                            playerState.soundLab.isModified
                                ? 'Custom DSP active'
                                : 'Flat studio response',
                            style: TextStyle(
                              fontFamily: isMonoFont ? 'monospace' : null,
                              fontSize: 11,
                              color: Colors.white54,
                            ),
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => showModalBottomSheet<void>(
                            context: context,
                            isScrollControlled: true,
                            backgroundColor: Colors.transparent,
                            constraints: const BoxConstraints(maxWidth: 1080),
                            builder: (_) => const SoundLabSheet(),
                          ),
                        ),
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Best Part / Highlights Mode',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: const Text(
                              'Auto-loop saved track highlights during playback'),
                          value: playerState.highlightsMode,
                          activeThumbColor: accent,
                          onChanged: (_) => playerNotifier.toggleHighlightsMode(),
                        ),
                        const Divider(height: 16),
                        Text(
                          'DUAL-DECK CROSSFADE',
                          style: TextStyle(
                            fontFamily: isMonoFont ? 'monospace' : null,
                            fontSize: 10.5,
                            letterSpacing: 1.1,
                            fontWeight: FontWeight.w800,
                            color: Colors.white60,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            for (final sec in const [0, 2, 4, 6])
                              Expanded(
                                child: Padding(
                                  padding: EdgeInsets.only(
                                      right: sec == 6 ? 0 : 8),
                                  child: GestureDetector(
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      playerNotifier.setCrossfadeSeconds(sec);
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 9),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color:
                                            playerState.crossfadeSeconds == sec
                                                ? accent
                                                : Colors.white
                                                    .withValues(alpha: 0.06),
                                        borderRadius:
                                            BorderRadius.circular(ctrlR),
                                      ),
                                      child: Text(
                                        sec == 0 ? 'OFF' : '${sec}s',
                                        style: TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w900,
                                          color: playerState.crossfadeSeconds ==
                                                  sec
                                              ? Colors.black
                                              : Colors.white70,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Smart Radio Auto-Queue',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: const Text(
                              'Offline library stays 100% local; YT Music only in Discover'),
                          value: playerState.smartRadioEnabled,
                          activeThumbColor: accent,
                          onChanged: (_) => playerNotifier.toggleSmartRadio(),
                        ),
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Auto-Fetch Covers & Lyrics Online',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: const Text(
                              'Off by default so offline playback uses zero network data'),
                          value: playerState.autoFetchOnlineMeta,
                          activeThumbColor: accent,
                          onChanged: (enabled) async {
                            await playerNotifier.toggleAutoFetchOnlineMeta();
                            if (enabled && context.mounted) {
                              await showAutoFetchPopup(context, ref);
                            }
                          },
                        ),
                        if (playerState.autoFetchOnlineMeta)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: OutlinedButton.icon(
                                onPressed: () => showAutoFetchPopup(context, ref),
                                icon: Icon(Icons.auto_awesome_rounded,
                                    size: 16, color: accent),
                                label: Text(
                                  'Run Live Fetch Now',
                                  style: TextStyle(
                                    color: accent,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Global Shake-to-Skip',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text(
                              'Shake phone to skip track • Sensitivity: ${shakeCfg.sensitivity.fullLabel}'),
                          value: shakeCfg.globalShakeEnabled,
                          activeThumbColor: accent,
                          onChanged: (v) => shakeNotif.setGlobalShake(v),
                        ),
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.directions_car_filled_rounded,
                              color: accent),
                          title: const Text('Open High-Contrast Drive Mode',
                              style: TextStyle(fontWeight: FontWeight.w800)),
                          subtitle: const Text(
                              'Giant controls, swipe gestures, keep-awake & shake-to-skip'),
                          trailing: TextButton(
                            onPressed: () => shakeNotif
                                .setSensitivity(shakeCfg.sensitivity.next),
                            child: Text(
                              shakeCfg.sensitivity.shortLabel,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontWeight: FontWeight.w900,
                                color: accent,
                              ),
                            ),
                          ),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => const DriveModeScreen(),
                            ),
                          ),
                        ),
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Best Part Highlights Mode',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: const Text(
                              'Jump straight to saved A-B drops across tracks'),
                          value: playerState.highlightsMode,
                          activeThumbColor: accent,
                          onChanged: (_) =>
                              playerNotifier.toggleHighlightsMode(),
                        ),
                      ],
                    ),
                  ),

                  // 3. FOLDER TOOLS & BLACKLIST
                  sectionHeader('LIBRARY & FOLDER TOOLS'),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 6),
                    decoration: yoinSkinSurfaceDecoration(visual: visual, accent: accent, selected: false),
                    child: Column(
                      children: [
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.auto_awesome_mosaic_rounded,
                              color: accent),
                          title: const Text('#Vibe Mixer & Smart Mixes',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: const Text(
                              'Combine #Vibe tags (AND/OR), On Repeat & Forgotten Gems'),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => const VibeMixerScreen(),
                            ),
                          ),
                        ),
                        if (folder != null && folder.tracks.isNotEmpty)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.auto_fix_high_rounded,
                                color: accent),
                            title: const Text('Auto-Order Current Album',
                                style: TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text(
                              YoinTheme.cleanFolderLabel(folder.name),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () {
                              _safePop();
                              widget.onAutoOrder();
                            },
                          ),
                        if (folder != null)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.wifi_tethering_rounded,
                                color: accent),
                            title: const Text('Wi-Fi Folder Drop',
                                style: TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: const Text(
                                'Send folders from Windows PC over Wi-Fi'),
                            onTap: () {
                              _safePop();
                              widget.onWifiDrop();
                            },
                          ),
                        if (folder != null && folder.totalTracks > 0)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.auto_awesome_rounded,
                                color: accent),
                            title: const Text('Auto-Sync Covers & Lyrics',
                                style: TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text(
                                'Batch download art & .lrc for "${YoinTheme.cleanFolderLabel(folder.name)}"'),
                            onTap: () {
                              _safePop();
                              widget.onBatchSync();
                            },
                          ),
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.refresh_rounded,
                              color: Colors.white70),
                          title: const Text('Rescan Device Storage',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: const Text(
                              'Refresh SQLite folder index for new files'),
                          onTap: () {
                            _safePop();
                            widget.onRescan();
                          },
                        ),
                        const Divider(height: 8),
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                              'Hide WhatsApp & Call Recordings',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          value: _hideNoisy,
                          activeThumbColor: accent,
                          onChanged: (v) async {
                            await FolderBlacklistStore.setHideNoisy(v);
                            await _loadBlacklist();
                            await widget.onDataChanged();
                          },
                        ),
                        if (_hiddenPaths.isNotEmpty) ...[
                          const Divider(height: 8),
                          ..._hiddenPaths.map((hp) => ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(
                                    Icons.visibility_off_rounded,
                                    color: Colors.amberAccent,
                                    size: 18),
                                title: Text(
                                    YoinTheme.cleanFolderLabel(p.basename(hp))),
                                trailing: TextButton(
                                  onPressed: () async {
                                    await FolderBlacklistStore.unhidePath(hp);
                                    await _loadBlacklist();
                                    await widget.onDataChanged();
                                  },
                                  child: Text('Restore',
                                      style: TextStyle(color: accent)),
                                ),
                              )),
                        ],
                      ],
                    ),
                  ),

                  // 4. LIVE CACHE MANAGER
                  sectionHeader('LIVE CACHE MANAGER'),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: yoinSkinSurfaceDecoration(visual: visual, accent: accent, selected: false),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Icon(Icons.storage_rounded, color: accent),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('Total App Cache',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800)),
                                  Text(
                                    _scanningCache
                                        ? 'Scanning disk...'
                                        : '${CacheBreakdown.formatBytes(_cache.totalBytes)} across ${_cache.totalFiles} files',
                                    style: TextStyle(
                                      fontFamily:
                                          isMonoFont ? 'monospace' : null,
                                      fontSize: 11.5,
                                      color: Colors.white60,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            OutlinedButton(
                              onPressed: (_clearingCache ||
                                      _cache.totalFiles == 0)
                                  ? null
                                  : () => _clearCacheCategory(null),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: accent,
                                side: BorderSide(
                                    color: accent.withValues(alpha: 0.5)),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(ctrlR),
                                ),
                              ),
                              child: const Text('Clear All'),
                            ),
                          ],
                        ),
                        const Divider(height: 18),
                        _CacheRow(
                          icon: Icons.cloud_done_rounded,
                          label: 'YT Music Stream Cache',
                          bytes: _cache.streamBytes,
                          files: _cache.streamFiles,
                          accent: accent,
                          isMono: isMonoFont,
                          busy: _clearingCache,
                          onClear: () =>
                              _clearCacheCategory(CacheCategory.streams),
                        ),
                        _CacheRow(
                          icon: Icons.image_rounded,
                          label: 'Album Covers & Thumbnails',
                          bytes: _cache.artBytes,
                          files: _cache.artFiles,
                          accent: accent,
                          isMono: isMonoFont,
                          busy: _clearingCache,
                          onClear: () =>
                              _clearCacheCategory(CacheCategory.artwork),
                        ),
                        _CacheRow(
                          icon: Icons.lyrics_rounded,
                          label: 'Cached Synced Lyrics',
                          bytes: _cache.lyricsBytes,
                          files: _cache.lyricsFiles,
                          accent: accent,
                          isMono: isMonoFont,
                          busy: _clearingCache,
                          onClear: () =>
                              _clearCacheCategory(CacheCategory.lyrics),
                        ),
                      ],
                    ),
                  ),

                  // 5. 1-TAP BACKUP & RESTORE
                  sectionHeader('BACKUP & DATA SAFETY'),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: yoinSkinSurfaceDecoration(visual: visual, accent: accent, selected: false),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Saves Playlists, Favorites, Synced Album Orders, Manual Orders, Highlights, Hybrid Pins, Sound Lab EQ & Skin settings into a single JSON file.',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.white.withValues(alpha: 0.65),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: _backupBusy ? null : _exportBackup,
                                style: FilledButton.styleFrom(
                                  backgroundColor: accent,
                                  foregroundColor: Colors.black,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(ctrlR),
                                  ),
                                ),
                                icon: const Icon(Icons.upload_file_rounded,
                                    size: 18),
                                label: Text(
                                  visual.isMonolith ? 'EXPORT' : 'Export JSON',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w900),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _backupBusy
                                    ? null
                                    : () => _openRestorePicker(visual, accent),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  side: BorderSide(
                                    color: Colors.white.withValues(alpha: 0.25),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(ctrlR),
                                  ),
                                ),
                                icon: const Icon(Icons.restore_rounded,
                                    size: 18),
                                label: Text(
                                  visual.isMonolith ? 'RESTORE' : 'Restore',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Center(
                          child: TextButton.icon(
                            onPressed: _backupBusy ? null : _copyBackupJson,
                            icon: Icon(Icons.copy_rounded,
                                size: 15, color: accent),
                            label: Text(
                              'Copy Backup JSON to Clipboard',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: accent,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 18),
                  Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                      ),
                      child: Text(
                        'MADE IN INDIA \u{1F1EE}\u{1F1F3}  •  YOIN v1.0.0',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                          color: Colors.white.withValues(alpha: 0.62),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Center(
                    child: Text(
                      'YOIN 余韻 · ANDROID FLAGSHIP ENGINE',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10,
                        letterSpacing: 1.6,
                        color: Colors.white.withValues(alpha: 0.35),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );

    if (widget.embedded) return content;

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(child: content),
    );
  }
}

class _CacheRow extends StatelessWidget {
  const _CacheRow({
    required this.icon,
    required this.label,
    required this.bytes,
    required this.files,
    required this.accent,
    required this.isMono,
    required this.busy,
    required this.onClear,
  });

  final IconData icon;
  final String label;
  final int bytes;
  final int files;
  final Color accent;
  final bool isMono;
  final bool busy;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, size: 19, color: Colors.white70),
      title: Text(label,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      subtitle: Text(
        '${CacheBreakdown.formatBytes(bytes)} • $files files',
        style: TextStyle(
          fontFamily: isMono ? 'monospace' : null,
          fontSize: 11,
          color: Colors.white54,
        ),
      ),
      trailing: TextButton(
        onPressed: (busy || files == 0) ? null : onClear,
        child: Text(
          'Clear',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: files == 0 ? Colors.white24 : accent,
          ),
        ),
      ),
    );
  }
}