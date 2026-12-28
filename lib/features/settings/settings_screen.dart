import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import '../../core/theme/yoin_theme.dart';
import '../../core/theme/yoin_visual_settings.dart';
import '../../engine/folder_blacklist_store.dart';
import '../../engine/folder_scanner.dart';
import '../../engine/sound_lab_store.dart';
import '../../engine/yoin_backup_manager.dart';
import '../../engine/yoin_cache_manager.dart';
import '../../engine/yoin_player.dart';
import '../../engine/yoin_shake_bridge.dart';
import '../../engine/yoin_win_system.dart';
import '../../widgets/yoin_accent_font_studio.dart';
import '../../widgets/yoin_dock_chrome.dart';
import '../../widgets/yoin_minimal_mode.dart';
import '../../widgets/yoin_skin_studio.dart';
import '../../widgets/yoin_update_card.dart';
import '../audio/sound_lab_sheet.dart';
import '../library/vibe_mixer_screen.dart';
import '../player/drive_mode_screen.dart';
import 'yoin_apex_suite_section.dart';
import 'yoin_archivist_section.dart';
import 'yoin_pro_studio_section.dart';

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

enum _SettingsSection { appearance, playback, library, system }

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  _SettingsSection _activeTab = _SettingsSection.appearance;
  bool _expandProStudio = false;
  bool _expandApexSuite = false;
  bool _expandArchivist = false;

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
      constraints: const BoxConstraints(maxWidth: 640),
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
                title: const Text(
                  'Restore from Clipboard JSON',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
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
                        title: Text(
                          bf.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${CacheBreakdown.formatBytes(bf.sizeBytes)} · ${bf.modifiedAt.toString().substring(0, 16)}',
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
                            final rep = await YoinBackupManager.restoreFromFile(
                              bf.file,
                            );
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

  Widget _sectionLabel(String text, Color accent, bool isMonoFont) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 11,
            margin: const EdgeInsets.only(right: 8),
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(1.5),
            ),
          ),
          Text(
            text,
            style: TextStyle(
              fontFamily: isMonoFont ? 'monospace' : null,
              fontSize: 10.5,
              letterSpacing: 1.4,
              fontWeight: FontWeight.w900,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }

  Widget _card({
    required YoinVisualSettings visual,
    required Color accent,
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.symmetric(
      horizontal: 16,
      vertical: 10,
    ),
  }) {
    return Container(
      padding: padding,
      decoration: yoinSkinSurfaceDecoration(
        visual: visual,
        accent: accent,
        selected: false,
      ),
      child: child,
    );
  }

  Widget _hairline() => Divider(
        height: 12,
        thickness: 1,
        color: Colors.white.withValues(alpha: 0.07),
      );

  // ===========================================================================
  // TAB 1: APPEARANCE
  // ===========================================================================
  List<Widget> _buildAppearanceTab({
    required YoinVisualSettings visual,
    required YoinVisualSettingsNotifier visNotifier,
    required YoinPlayerState playerState,
    required YoinPlayerNotifier playerNotifier,
    required Color accent,
    required bool isMonoFont,
  }) {
    return [
      _sectionLabel('DISPLAY MODE', accent, isMonoFont),
      const YoinMinimalModeCard(),

      _sectionLabel('SKIN & THEME', accent, isMonoFont),
      _card(
        visual: visual,
        accent: accent,
        padding: const EdgeInsets.all(14),
        child: YoinSkinGalleryPicker(
          visual: visual,
          accent: accent,
          onSelect: visNotifier.setSkin,
        ),
      ),

      _sectionLabel('ACCENT & TYPOGRAPHY', accent, isMonoFont),
      const YoinAccentFontStudioCard(),

      _sectionLabel('DECK & BACKDROP EFFECTS', accent, isMonoFont),
      _card(
        visual: visual,
        accent: accent,
        child: Column(
          children: [
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Spinning Vinyl Mode',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text(
                'Mini-Player & Editorial full deck vinyl disc',
              ),
              value: visual.isVinyl,
              activeThumbColor: accent,
              onChanged: (v) => visNotifier.setArtStyle(
                v ? YoinArtStyle.vinyl : YoinArtStyle.card,
              ),
            ),
            _hairline(),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Real-Time FFT Ring Visualizer',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text(
                '64-band live audio spectrum halo around artwork',
              ),
              value: visual.ringVisualizerEnabled,
              activeThumbColor: accent,
              onChanged: visNotifier.setRingVisualizer,
            ),
            _hairline(),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'AMOLED Pure Black Backdrop',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text(
                'Pitch-black OLED background when using LUX',
              ),
              value: visual.theme == YoinBackdropTheme.amoled,
              activeThumbColor: accent,
              onChanged: (v) => visNotifier.setTheme(
                v ? YoinBackdropTheme.amoled : YoinBackdropTheme.aurora,
              ),
            ),
            _hairline(),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Canvas Motion Background',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text(
                'Animated full-bleed album motion on player deck',
              ),
              value: playerState.canvasMode,
              activeThumbColor: accent,
              onChanged: (_) => playerNotifier.toggleCanvasMode(),
            ),
          ],
        ),
      ),
    ];
  }

  // ===========================================================================
  // TAB 2: PLAYBACK & AUDIO
  // ===========================================================================
  List<Widget> _buildPlaybackTab({
    required YoinVisualSettings visual,
    required YoinPlayerState playerState,
    required YoinPlayerNotifier playerNotifier,
    required Color accent,
    required bool isMonoFont,
    required double ctrlR,
  }) {
    final shakeCfg = ref.watch(shakeSettingsProvider);
    final shakeNotif = ref.read(shakeSettingsProvider.notifier);
    return [
      _sectionLabel('AUDIO ENGINE & DSP', accent, isMonoFont),
      _card(
        visual: visual,
        accent: accent,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(ctrlR),
                  border: Border.all(color: accent.withValues(alpha: 0.4)),
                ),
                child: Icon(Icons.graphic_eq_rounded, color: accent, size: 20),
              ),
              title: const Text(
                'Sound Lab (EQ, Bass, ReplayGain, Bit-Perfect)',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: Text(
                playerState.soundLab.bitPerfectMode
                    ? 'Bit-Perfect Direct Output active'
                    : (playerState.soundLab.isModified
                        ? 'Custom studio DSP active'
                        : 'Flat studio response'),
                style: TextStyle(
                  fontFamily: isMonoFont ? 'monospace' : null,
                  fontSize: 11,
                  color: Colors.white54,
                ),
              ),
              trailing: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(ctrlR),
                ),
                child: Text(
                  'OPEN',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    color: accent,
                  ),
                ),
              ),
              onTap: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                constraints: const BoxConstraints(maxWidth: 1080),
                builder: (_) => const SoundLabSheet(),
              ),
            ),
            const Divider(height: 20),
            Text(
              'DUAL-DECK CROSSFADE',
              style: TextStyle(
                fontFamily: isMonoFont ? 'monospace' : null,
                fontSize: 10,
                letterSpacing: 1.2,
                fontWeight: FontWeight.w800,
                color: Colors.white54,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final sec in const [0, 2, 4, 6])
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: sec == 6 ? 0 : 8),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            playerNotifier.setCrossfadeSeconds(sec);
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: playerState.crossfadeSeconds == sec
                                  ? accent
                                  : Colors.white.withValues(alpha: 0.06),
                              borderRadius: BorderRadius.circular(ctrlR),
                              border: Border.all(
                                color: playerState.crossfadeSeconds == sec
                                    ? accent
                                    : Colors.white.withValues(alpha: 0.08),
                              ),
                            ),
                            child: Text(
                              sec == 0 ? 'OFF' : '${sec}s',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w900,
                                color: playerState.crossfadeSeconds == sec
                                    ? Colors.black
                                    : Colors.white70,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),

      _sectionLabel('AUTOMATION & PLAYBACK', accent, isMonoFont),
      _card(
        visual: visual,
        accent: accent,
        child: Column(
          children: [
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Auto-Fetch Lyrics & Art on Play',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text(
                'Automatically caches missing .lrc lyrics & covers when playing a song',
              ),
              value: playerState.autoFetchOnlineMeta,
              activeThumbColor: accent,
              onChanged: (_) => playerNotifier.toggleAutoFetchOnlineMeta(),
            ),
            _hairline(),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Smart Radio Auto-Queue',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text(
                'Auto-queue similar tracks from your offline library',
              ),
              value: playerState.smartRadioEnabled,
              activeThumbColor: accent,
              onChanged: (_) => playerNotifier.toggleSmartRadio(),
            ),
            _hairline(),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Best Part Highlights Mode',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text(
                'Jump straight to saved A-B drops & loop highlights',
              ),
              value: playerState.highlightsMode,
              activeThumbColor: accent,
              onChanged: (_) => playerNotifier.toggleHighlightsMode(),
            ),
          ],
        ),
      ),

      _sectionLabel('DRIVE & MOTION CONTROLS', accent, isMonoFont),
      _card(
        visual: visual,
        accent: accent,
        child: Column(
          children: [
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.directions_car_filled_rounded, color: accent),
              title: const Text(
                'Open High-Contrast Drive Mode',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: const Text(
                'Giant controls, swipe gestures, keep-awake & shake-to-skip',
              ),
              trailing: TextButton(
                onPressed: () =>
                    shakeNotif.setSensitivity(shakeCfg.sensitivity.next),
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
            _hairline(),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Global Shake-to-Skip',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                'Shake phone to skip track · Sensitivity: ${shakeCfg.sensitivity.fullLabel}',
              ),
              value: shakeCfg.globalShakeEnabled,
              activeThumbColor: accent,
              onChanged: (v) => shakeNotif.setGlobalShake(v),
            ),
          ],
        ),
      ),
    ];
  }

  // ===========================================================================
  // TAB 3: LIBRARY & PRO SUITES
  // ===========================================================================
  List<Widget> _buildLibraryTab({
    required YoinVisualSettings visual,
    required YoinFolder? folder,
    required Color accent,
    required bool isMonoFont,
  }) {
    return [
      _sectionLabel('LIBRARY & FOLDER ACTIONS', accent, isMonoFont),
      _card(
        visual: visual,
        accent: accent,
        child: Column(
          children: [
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.auto_awesome_mosaic_rounded, color: accent),
              title: const Text(
                '#Vibe Mixer & Smart Mixes',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text(
                'Combine #Vibe tags (AND/OR), On Repeat & Forgotten Gems',
              ),
              trailing: const Icon(Icons.chevron_right_rounded, size: 18),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const VibeMixerScreen(),
                ),
              ),
            ),
            if (folder != null && folder.totalTracks > 0) ...[
              _hairline(),
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.auto_awesome_rounded, color: accent),
                title: const Text(
                  'Batch Scan Library Lyrics & Covers',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  'Download missing art & .lrc for "${YoinTheme.cleanFolderLabel(folder.name)}"',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.chevron_right_rounded, size: 18),
                onTap: () {
                  _safePop();
                  widget.onBatchSync();
                },
              ),
            ],
            if (folder != null && folder.tracks.isNotEmpty) ...[
              _hairline(),
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.auto_fix_high_rounded, color: accent),
                title: const Text(
                  'Auto-Order Current Album',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  YoinTheme.cleanFolderLabel(folder.name),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.chevron_right_rounded, size: 18),
                onTap: () {
                  _safePop();
                  widget.onAutoOrder();
                },
              ),
            ],
            if (folder != null) ...[
              _hairline(),
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.wifi_tethering_rounded, color: accent),
                title: const Text(
                  'Wi-Fi Folder Drop',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  'Send music folders from Windows PC over Wi-Fi',
                ),
                trailing: const Icon(Icons.chevron_right_rounded, size: 18),
                onTap: () {
                  _safePop();
                  widget.onWifiDrop();
                },
              ),
            ],
            _hairline(),
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.refresh_rounded, color: Colors.white70),
              title: const Text(
                'Rescan Local Storage',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text(
                'Refresh SQLite folder index for newly added files',
              ),
              trailing: const Icon(Icons.chevron_right_rounded, size: 18),
              onTap: () {
                _safePop();
                widget.onRescan();
              },
            ),
          ],
        ),
      ),

      _sectionLabel('FOLDER VISIBILITY & FILTERS', accent, isMonoFont),
      _card(
        visual: visual,
        accent: accent,
        child: Column(
          children: [
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Hide WhatsApp & Call Recordings',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text(
                'Keep voice notes and call recordings out of your music view',
              ),
              value: _hideNoisy,
              activeThumbColor: accent,
              onChanged: (v) async {
                await FolderBlacklistStore.setHideNoisy(v);
                await _loadBlacklist();
                await widget.onDataChanged();
              },
            ),
            if (_hiddenPaths.isNotEmpty) ...[
              _hairline(),
              ..._hiddenPaths.map(
                (hp) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.visibility_off_rounded,
                    color: Colors.amberAccent,
                    size: 18,
                  ),
                  title: Text(YoinTheme.cleanFolderLabel(p.basename(hp))),
                  trailing: TextButton(
                    onPressed: () async {
                      await FolderBlacklistStore.unhidePath(hp);
                      await _loadBlacklist();
                      await widget.onDataChanged();
                    },
                    child: Text('Restore', style: TextStyle(color: accent)),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),

      _sectionLabel('ADVANCED STUDIO SUITES', accent, isMonoFont),
      _CollapsibleSuiteCard(
        icon: Icons.tune_rounded,
        title: 'Pro Studio Suite',
        subtitle:
            'Smart playlists, duplicate scanner, M3U8, scrobbling & DLNA',
        expanded: _expandProStudio,
        visual: visual,
        accent: accent,
        onToggle: () => setState(() => _expandProStudio = !_expandProStudio),
        child: const YoinProStudioSection(),
      ),
      const SizedBox(height: 10),
      _CollapsibleSuiteCard(
        icon: Icons.bolt_rounded,
        title: 'Apex Audio Suite',
        subtitle: 'Chromecast, ReplayGain batch scanner, USB DAC & DAP lock',
        expanded: _expandApexSuite,
        visual: visual,
        accent: accent,
        onToggle: () => setState(() => _expandApexSuite = !_expandApexSuite),
        child: const YoinApexSuiteSection(),
      ),
      const SizedBox(height: 10),
      _CollapsibleSuiteCard(
        icon: Icons.inventory_2_outlined,
        title: 'Archivist Suite',
        subtitle: 'Lossless metadata verification, cuesheets & deep tagging',
        expanded: _expandArchivist,
        visual: visual,
        accent: accent,
        onToggle: () => setState(() => _expandArchivist = !_expandArchivist),
        child: const YoinArchivistSection(),
      ),
    ];
  }

  // ===========================================================================
  // TAB 4: SYSTEM, CACHE & BACKUP
  // ===========================================================================
  List<Widget> _buildSystemTab({
    required YoinVisualSettings visual,
    required Color accent,
    required bool isMonoFont,
    required double ctrlR,
  }) {
    return [
      if (YoinWinSystem.instance.isSupported) ...[
        _sectionLabel('DESKTOP, TRAY & SHORTCUTS', accent, isMonoFont),
        const YoinWindowsTrayCard(),
      ],

      _sectionLabel('STORAGE & LIVE CACHE', accent, isMonoFont),
      _card(
        visual: visual,
        accent: accent,
        padding: const EdgeInsets.all(14),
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
                      const Text(
                        'Total App Cache',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        _scanningCache
                            ? 'Scanning disk...'
                            : '${CacheBreakdown.formatBytes(_cache.totalBytes)} across ${_cache.totalFiles} files',
                        style: TextStyle(
                          fontFamily: isMonoFont ? 'monospace' : null,
                          fontSize: 11.5,
                          color: Colors.white60,
                        ),
                      ),
                    ],
                  ),
                ),
                OutlinedButton(
                  onPressed: (_clearingCache || _cache.totalFiles == 0)
                      ? null
                      : () => _clearCacheCategory(null),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: accent,
                    side: BorderSide(color: accent.withValues(alpha: 0.5)),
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
              label: 'Legacy Stream Cache',
              bytes: _cache.streamBytes,
              files: _cache.streamFiles,
              accent: accent,
              isMono: isMonoFont,
              busy: _clearingCache,
              onClear: () => _clearCacheCategory(CacheCategory.streams),
            ),
            _CacheRow(
              icon: Icons.image_rounded,
              label: 'Album Covers & Thumbnails',
              bytes: _cache.artBytes,
              files: _cache.artFiles,
              accent: accent,
              isMono: isMonoFont,
              busy: _clearingCache,
              onClear: () => _clearCacheCategory(CacheCategory.artwork),
            ),
            _CacheRow(
              icon: Icons.lyrics_rounded,
              label: 'Cached Synced Lyrics',
              bytes: _cache.lyricsBytes,
              files: _cache.lyricsFiles,
              accent: accent,
              isMono: isMonoFont,
              busy: _clearingCache,
              onClear: () => _clearCacheCategory(CacheCategory.lyrics),
            ),
          ],
        ),
      ),

      _sectionLabel('BACKUP & DATA SAFETY', accent, isMonoFont),
      _card(
        visual: visual,
        accent: accent,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Saves Playlists, Favorites, Synced Album Orders, Manual Orders, Highlights, Sound Lab EQ & Skin settings into a single JSON file.',
              style: TextStyle(
                fontSize: 12,
                color: Colors.white.withValues(alpha: 0.62),
                height: 1.35,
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
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(ctrlR),
                      ),
                    ),
                    icon: const Icon(Icons.upload_file_rounded, size: 18),
                    label: Text(
                      visual.isMonolith ? 'EXPORT' : 'Export JSON',
                      style: const TextStyle(fontWeight: FontWeight.w900),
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
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.25),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(ctrlR),
                      ),
                    ),
                    icon: const Icon(Icons.restore_rounded, size: 18),
                    label: Text(
                      visual.isMonolith ? 'RESTORE' : 'Restore',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Center(
              child: TextButton.icon(
                onPressed: _backupBusy ? null : _copyBackupJson,
                icon: Icon(Icons.copy_rounded, size: 15, color: accent),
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

      _sectionLabel('UPDATES & ABOUT', accent, isMonoFont),
      const YoinUpdateCard(),
      const SizedBox(height: 16),
      Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: Text(
            'MADE IN INDIA \u{1F1EE}\u{1F1F3}  ·  YOIN v2.0.0',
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
      const SizedBox(height: 14),
      const YoinEngineFooter(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    if (visual.minimalMode) {
      return _buildMinimalSettingsView(context, visual);
    }

    final visNotifier = ref.read(yoinVisualSettingsProvider.notifier);
    final playerState = ref.watch(yoinPlayerProvider);
    final playerNotifier = ref.read(yoinPlayerProvider.notifier);

    final accent = YoinTheme.skinAccent(visual, playerState.shaderColors);
    final isMonoFont = visual.isHifi || visual.isMonolith;
    final ctrlR = YoinTheme.controlRadius(visual);
    final bg = visual.isMonolith
        ? Colors.black
        : (visual.isHifi ? YoinTheme.hifiBg : YoinTheme.obsidian);

    final activeChildren = switch (_activeTab) {
      _SettingsSection.appearance => _buildAppearanceTab(
          visual: visual,
          visNotifier: visNotifier,
          playerState: playerState,
          playerNotifier: playerNotifier,
          accent: accent,
          isMonoFont: isMonoFont,
        ),
      _SettingsSection.playback => _buildPlaybackTab(
          visual: visual,
          playerState: playerState,
          playerNotifier: playerNotifier,
          accent: accent,
          isMonoFont: isMonoFont,
          ctrlR: ctrlR,
        ),
      _SettingsSection.library => _buildLibraryTab(
          visual: visual,
          folder: widget.currentFolder,
          accent: accent,
          isMonoFont: isMonoFont,
        ),
      _SettingsSection.system => _buildSystemTab(
          visual: visual,
          accent: accent,
          isMonoFont: isMonoFont,
          ctrlR: ctrlR,
        ),
    };

    final bottomPad = widget.embedded
        ? YoinDockMetrics.listBottomPadding(
            context,
            hasTrack: playerState.currentTrack != null,
          )
        : 40.0;

    final content = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
        child: Column(
          children: [
            // Clean Studio Top Bar
            Padding(
              padding: EdgeInsets.fromLTRB(
                widget.embedded ? 18 : 10,
                12,
                18,
                8,
              ),
              child: Row(
                children: [
                  if (!widget.embedded)
                    IconButton(
                      onPressed: _safePop,
                      icon: const Icon(
                        Icons.arrow_back_rounded,
                        color: Colors.white,
                      ),
                    ),
                  if (!widget.embedded) const SizedBox(width: 4),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        (visual.isMonolith || visual.isHifi)
                            ? 'SETTINGS'
                            : 'Settings',
                        style: TextStyle(
                          fontFamily: isMonoFont ? 'monospace' : null,
                          fontSize: visual.isMonolith ? 20 : 23,
                          fontWeight: FontWeight.w900,
                          letterSpacing: visual.isMonolith ? 0.8 : -0.4,
                        ),
                      ),
                      Text(
                        '${visual.skinFullName} · Offline Hi-Fi DAP',
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.white.withValues(alpha: 0.48),
                        ),
                      ),
                    ],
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

            // Clean 4-Category Segmented Navigation Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: visual.isMonolith
                      ? Colors.black
                      : Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(
                    visual.isMonolith ? 0 : (ctrlR + 4).clamp(8.0, 14.0),
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(
                      alpha: visual.isMonolith ? 0.28 : 0.10,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    for (final item in const [
                      (
                        _SettingsSection.appearance,
                        Icons.palette_outlined,
                        'Appearance',
                      ),
                      (
                        _SettingsSection.playback,
                        Icons.graphic_eq_rounded,
                        'Playback',
                      ),
                      (
                        _SettingsSection.library,
                        Icons.folder_outlined,
                        'Library',
                      ),
                      (
                        _SettingsSection.system,
                        Icons.tune_rounded,
                        'System',
                      ),
                    ])
                      Expanded(
                        child: _SettingsTabBtn(
                          icon: item.$2,
                          label: item.$3,
                          selected: _activeTab == item.$1,
                          accent: accent,
                          radius: visual.isMonolith ? 0 : ctrlR,
                          isMonoFont: isMonoFont,
                          onTap: () {
                            if (_activeTab == item.$1) return;
                            HapticFeedback.selectionClick();
                            setState(() => _activeTab = item.$1);
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),

            if (visual.isMonolith)
              Divider(
                height: 1,
                thickness: 1,
                color: Colors.white.withValues(alpha: 0.2),
              ),

            // Active Tab Body
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                child: ListView(
                  key: ValueKey(_activeTab),
                  padding: EdgeInsets.fromLTRB(18, 0, 18, bottomPad),
                  children: activeChildren,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    if (widget.embedded) return content;

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(child: content),
    );
  }

  Widget _buildMinimalSettingsView(
    BuildContext context,
    YoinVisualSettings visual,
  ) {
    return YoinMinimalSettingsView(
      embedded: widget.embedded,
      clearingCache: _clearingCache,
      onRescan: widget.onRescan,
      onClearCache: () => _clearCacheCategory(null),
      onExportBackup: _exportBackup,
      onRestoreBackup: () =>
          _openRestorePicker(visual, const Color(0xFFEBEBF0)),
    );
  }
}

class _SettingsTabBtn extends StatelessWidget {
  const _SettingsTabBtn({
    required this.icon,
    required this.label,
    required this.selected,
    required this.accent,
    required this.radius,
    required this.isMonoFont,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final Color accent;
  final double radius;
  final bool isMonoFont;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 460;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: EdgeInsets.symmetric(
            vertical: compact ? 8 : 9,
            horizontal: compact ? 4 : 8,
          ),
          decoration: BoxDecoration(
            color: selected ? accent : Colors.transparent,
            borderRadius: BorderRadius.circular(radius),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color: selected ? Colors.black : Colors.white60,
              ),
              if (!compact) ...[
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    isMonoFont ? label.toUpperCase() : label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: isMonoFont ? 'monospace' : null,
                      fontSize: isMonoFont ? 10.5 : 12,
                      fontWeight: FontWeight.w800,
                      color: selected ? Colors.black : Colors.white70,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CollapsibleSuiteCard extends StatelessWidget {
  const _CollapsibleSuiteCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.expanded,
    required this.visual,
    required this.accent,
    required this.onToggle,
    required this.child,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool expanded;
  final YoinVisualSettings visual;
  final Color accent;
  final VoidCallback onToggle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: yoinSkinSurfaceDecoration(
        visual: visual,
        accent: accent,
        selected: expanded,
      ),
      child: Column(
        children: [
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: InkWell(
              onTap: () {
                HapticFeedback.selectionClick();
                onToggle();
              },
              borderRadius: BorderRadius.circular(visual.cardRadius),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Icon(icon, size: 19, color: accent),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Colors.white.withValues(alpha: 0.54),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      expanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: expanded ? accent : Colors.white54,
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 200),
            crossFadeState: expanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            firstChild: const SizedBox.shrink(),
            secondChild: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: child,
            ),
          ),
        ],
      ),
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
      title: Text(
        label,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        '${CacheBreakdown.formatBytes(bytes)} · $files files',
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
