import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/theme/yoin_theme.dart';
import '../../core/theme/yoin_visual_settings.dart';
import '../../engine/acoustic_analyzer.dart';
import '../../engine/android_usb_dac.dart';
import '../../engine/chromecast_engine.dart';
import '../../engine/dap_mode_store.dart';
import '../../engine/soak_self_test.dart';
import '../../engine/web_remote_server.dart';
import '../../engine/yoin_db.dart';
import '../../engine/yoin_player.dart';

class YoinApexSuiteSection extends ConsumerStatefulWidget {
  const YoinApexSuiteSection({super.key});

  @override
  ConsumerState<YoinApexSuiteSection> createState() =>
      _YoinApexSuiteSectionState();
}

class _YoinApexSuiteSectionState extends ConsumerState<YoinApexSuiteSection> {
  bool _volSkipEnabled = false;
  int _analyzedTracksCount = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final dap = await DapModeStore.load();
    final ac = await YoinDb.getAllTrackAcoustics();
    if (!mounted) return;
    setState(() {
      _volSkipEnabled = dap.volumeKeySkip;
      _analyzedTracksCount = ac.length;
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

    final castDev = ChromecastEngine.instance.activeDevice;
    final webRemote = YoinWebRemoteServer.instance;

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
                  : accent.withValues(alpha: 0.35),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.workspace_premium_rounded,
                      size: 18, color: accent),
                  const SizedBox(width: 8),
                  Text(
                    isMono ? 'APEX HI-FI ENGINE (v1.5)' : 'Apex Hi-Fi Suite (v1.5)',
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

              if (Platform.isAndroid)
                _ApexTile(
                  icon: Icons.usb_rounded,
                  title: 'Android USB-C DAC & Bit-Perfect Lock',
                  subtitle:
                      'Inspect connected DAC sample rates & engage Android 14+ Bit-Perfect mixer',
                  accent: accent,
                  isMono: isMono,
                  onTap: () => _openUsbDacDialog(accent, ctrlR),
                ),

              _ApexTile(
                icon: Icons.cast_for_education_rounded,
                title: 'Chromecast / Google TV / Nest Cast',
                subtitle: castDev != null
                    ? 'Casting to ${castDev.name} (${castDev.host})'
                    : 'Discover & stream local audio directly to Google Cast devices',
                accent: accent,
                isMono: isMono,
                onTap: () => _openChromecastDialog(accent, ctrlR),
              ),

              _ApexTile(
                icon: Icons.devices_other_rounded,
                title: 'LAN Web Remote & Browser Receiver',
                subtitle: webRemote.isRunning
                    ? 'LIVE at ${webRemote.url} (open in any browser on Wi-Fi)'
                    : 'Control Yoin or stream music from any browser on your Wi-Fi',
                accent: accent,
                isMono: isMono,
                onTap: () => _toggleWebRemote(),
              ),

              _ApexTile(
                icon: Icons.waves_rounded,
                title: 'Offline DR Meter & Sonic Flow Auto-DJ',
                subtitle: _analyzedTracksCount == 0
                    ? 'Analyze album DR / LUFS / BPM offline & launch smooth mood transitions'
                    : '$_analyzedTracksCount track(s) acoustically mapped · Tap for DR & Sonic Flow',
                accent: accent,
                isMono: isMono,
                onTap: () => _openSonicFlowDialog(accent, ctrlR),
              ),

              if (Platform.isAndroid)
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: accent,
                  title: const Text(
                    'Pocket DAP: Double-Press Volume to Skip',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  subtitle: const Text(
                    'Double-tap Vol+ (Next) or Vol− (Prev) like a physical Walkman DAP',
                    style: TextStyle(fontSize: 11, color: Colors.white54),
                  ),
                  value: _volSkipEnabled,
                  onChanged: (v) async {
                    final cur = await DapModeStore.load();
                    await DapModeStore.save(cur.copyWith(volumeKeySkip: v));
                    await _refresh();
                  },
                ),

              const Divider(height: 16, color: Colors.white12),

              _ApexTile(
                icon: Icons.verified_user_rounded,
                title: 'Run Automated Engine Self-Test & Soak Check',
                subtitle:
                    'Verify SQLite WAL, MP3 Disk Tag Writer, AutoEQ, CUE Parser & DAC stack',
                accent: accent,
                isMono: isMono,
                onTap: () => _openSelfTestDialog(accent, ctrlR),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _toggleWebRemote() async {
    final srv = YoinWebRemoteServer.instance;
    if (srv.isRunning) {
      await srv.stop();
      if (mounted) setState(() {});
      _toast('LAN Web Remote stopped.');
      return;
    }

    final notifier = ref.read(yoinPlayerProvider.notifier);
    try {
      final url = await srv.start(
        getSnapshot: () {
          final st = ref.read(yoinPlayerProvider);
          final t = st.currentTrack;
          return WebRemoteSnapshot(
            title: st.activeOverride?.customTitle ?? t?.title ?? 'Not Playing',
            artist: st.activeOverride?.customArtist ??
                t?.artistOverride ??
                'Yoin',
            telemetry: st.audioTelemetry.compactBadge,
            isPlaying: st.isPlaying,
            isFavorite: st.isFavorite,
            isShuffle: st.isShuffle,
            repeatMode: st.repeatMode.name,
            positionMs: notifier.positionNotifier.value.inMilliseconds,
            durationMs: notifier.durationNotifier.value.inMilliseconds,
            currentIndex: st.currentIndex,
            queue: st.queue,
            artBytes: st.currentArtBytes,
            activeFilePath:
                (t != null && !t.isStream) ? t.playbackPath : null,
          );
        },
        onCommand: (action, idx) async {
          switch (action) {
            case 'playPause':
              await notifier.togglePlayPause();
            case 'next':
              await notifier.next();
            case 'prev':
              await notifier.previous();
            case 'shuffle':
              await notifier.toggleShuffle();
            case 'repeat':
              await notifier.cycleRepeat();
            case 'fav':
              await notifier.toggleFavoriteCurrent();
            case 'jump':
              if (idx != null) await notifier.jumpToQueueIndex(idx);
          }
        },
      );
      await Clipboard.setData(ClipboardData(text: url));
      if (mounted) setState(() {});
      _toast('Web Deck LIVE at $url (copied to clipboard!)');
    } catch (e) {
      _toast('Failed to start Web Remote: $e');
    }
  }

  Future<void> _openUsbDacDialog(Color accent, double ctrlR) async {
    final outputs = await AndroidUsbDacEngine.inspectOutputs();
    if (!mounted) return;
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
            constraints: const BoxConstraints(maxWidth: 500, maxHeight: 500),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.usb_rounded, color: accent, size: 18),
                      const SizedBox(width: 8),
                      const Text(
                        'ANDROID USB-C DAC & MIXER',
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
                        child: ElevatedButton(
                          onPressed: () async {
                            final curRate = ref
                                    .read(yoinPlayerProvider)
                                    .audioTelemetry
                                    .sampleRate ??
                                0;
                            final res =
                                await AndroidUsbDacEngine.setBitPerfectUsbDac(
                              enable: true,
                              sampleRate: curRate,
                            );
                            if (ctx.mounted) {
                              setLocal(() => statusMsg = res.message);
                            }
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: Colors.black,
                          ),
                          child: const Text('Engage Bit-Perfect USB',
                              style: TextStyle(fontWeight: FontWeight.w900)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () async {
                          final res =
                              await AndroidUsbDacEngine.setBitPerfectUsbDac(
                            enable: false,
                          );
                          if (ctx.mounted) {
                            setLocal(() => statusMsg = res.message);
                          }
                        },
                        child: const Text('Release'),
                      ),
                    ],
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
                  const SizedBox(height: 10),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: outputs.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (_, i) {
                        final o = outputs[i];
                        return ListTile(
                          dense: true,
                          tileColor: Colors.white.withValues(alpha: 0.04),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(ctrlR),
                          ),
                          leading: Icon(
                            o.isUsbDac
                                ? Icons.usb_rounded
                                : (o.isBluetooth
                                    ? Icons.bluetooth_audio_rounded
                                    : Icons.speaker_rounded),
                            color: o.isUsbDac ? accent : Colors.white70,
                          ),
                          title: Text(
                            o.name,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          subtitle: Text(
                            o.summaryLine,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 10,
                              color: Colors.white54,
                            ),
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

  Future<void> _openChromecastDialog(Color accent, double ctrlR) async {
    var scanning = true;
    List<ChromecastDevice> devices = const [];
    String statusMsg = 'Scanning LAN mDNS (_googlecast._tcp) for Cast devices...';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          if (scanning && devices.isEmpty && statusMsg.startsWith('Scanning')) {
            unawaited(ChromecastEngine.instance.discover().then((found) {
              if (!ctx.mounted) return;
              setLocal(() {
                scanning = false;
                devices = found;
                statusMsg = found.isEmpty
                    ? 'No Chromecast / Google TV / Nest devices responded on Wi-Fi.'
                    : 'Tap a Cast device to stream your active local track:';
              });
            }));
          }

          final active = ChromecastEngine.instance.activeDevice;
          final curTrack = ref.read(yoinPlayerProvider).currentTrack;

          return Dialog(
            backgroundColor: const Color(0xFF10131A),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(ctrlR),
              side: BorderSide(color: accent.withValues(alpha: 0.45)),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480, maxHeight: 460),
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
                          'GOOGLE CAST / CHROMECAST',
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
                    if (active != null) ...[
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(ctrlR),
                          border: Border.all(color: accent),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'CASTING: ${active.name}',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w900,
                                  color: accent,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () =>
                                  ChromecastEngine.instance.pause(),
                              child: const Text('Pause'),
                            ),
                            TextButton(
                              onPressed: () =>
                                  ChromecastEngine.instance.resume(),
                              child: const Text('Play'),
                            ),
                            TextButton(
                              onPressed: () async {
                                await ChromecastEngine.instance.disconnect();
                                if (ctx.mounted) setLocal(() {});
                                if (mounted) setState(() {});
                              },
                              child: const Text('Stop',
                                  style: TextStyle(color: Colors.redAccent)),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    Text(statusMsg,
                        style: const TextStyle(
                            fontSize: 11.5, color: Colors.white60)),
                    const SizedBox(height: 8),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: devices.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (_, i) {
                          final d = devices[i];
                          return ListTile(
                            dense: true,
                            tileColor: Colors.white.withValues(alpha: 0.04),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(ctrlR),
                            ),
                            leading: Icon(Icons.tv_rounded, color: accent),
                            title: Text(
                              d.name,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                            subtitle: Text(
                              '${d.model} · ${d.host}',
                              style: const TextStyle(
                                  fontSize: 11, color: Colors.white54),
                            ),
                            onTap: () async {
                              if (curTrack == null || curTrack.isStream) {
                                _toast('Play a local audio track first.');
                                return;
                              }
                              try {
                                await ref
                                    .read(yoinPlayerProvider.notifier)
                                    .pause(userInitiated: false);
                                await ChromecastEngine.instance.castTrack(
                                  device: d,
                                  track: curTrack,
                                );
                                if (ctx.mounted) setLocal(() {});
                                if (mounted) setState(() {});
                                _toast(
                                    'Casting "${curTrack.title}" to ${d.name}!');
                              } catch (e) {
                                _toast('Chromecast error: $e');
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

  Future<void> _openSonicFlowDialog(Color accent, double ctrlR) async {
    final notifier = ref.read(yoinPlayerProvider.notifier);
    final st = ref.read(yoinPlayerProvider);
    var busy = false;
    String? progressMsg;
    var acousticsMap = await YoinDb.getAllTrackAcoustics();
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final cur = st.currentTrack;
          final curA = cur != null ? acousticsMap[cur.path] : null;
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
                        Icon(Icons.waves_rounded, color: accent, size: 18),
                        const SizedBox(width: 8),
                        const Text(
                          'OFFLINE DR METER & SONIC FLOW',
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
                    if (cur != null && curA != null) ...[
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(ctrlR),
                          border: Border.all(color: accent),
                        ),
                        child: Text(
                          'NOW: ${cur.title}\n${curA.qualityLabel} · ${curA.integratedLufs.toStringAsFixed(1)} LUFS · ~${curA.bpm.round()} BPM',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: accent,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    ElevatedButton.icon(
                      onPressed: busy
                          ? null
                          : () async {
                              final targets = st.queue
                                  .where((t) => !t.isStream && !t.isVideo)
                                  .take(30)
                                  .toList();
                              if (targets.isEmpty) {
                                _toast('Play an album/folder first to analyze.');
                                return;
                              }
                              setLocal(() {
                                busy = true;
                                progressMsg =
                                    'Analyzing ${targets.length} tracks offline...';
                              });
                              for (var i = 0; i < targets.length; i++) {
                                if (ctx.mounted) {
                                  setLocal(() => progressMsg =
                                      '[${i + 1}/${targets.length}] ${targets[i].title}');
                                }
                                await AcousticAnalyzer.analyzeTrack(targets[i]);
                              }
                              acousticsMap = await YoinDb.getAllTrackAcoustics();
                              await _refresh();
                              if (ctx.mounted) {
                                setLocal(() {
                                  busy = false;
                                  progressMsg =
                                      'Done! ${acousticsMap.length} tracks mapped in SQLite.';
                                });
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: Colors.black,
                      ),
                      icon: const Icon(Icons.analytics_rounded, size: 17),
                      label: Text(
                        busy
                            ? 'Analyzing Acoustics...'
                            : 'Analyze Active Queue (DR Score · LUFS · BPM)',
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: cur == null
                          ? null
                          : () async {
                              final flow =
                                  await AcousticAnalyzer.buildSonicFlowQueue(
                                seed: cur,
                                pool: notifier.localLibrary,
                                limit: 40,
                              );
                              if (!ctx.mounted) return;
                              Navigator.of(ctx).pop();
                              await notifier.playTracks(flow, startIndex: 0);
                              _toast(
                                  'Started Sonic Flow (${flow.length} smoothly matched tracks)!');
                            },
                      icon: Icon(Icons.auto_graph_rounded,
                          size: 17, color: accent),
                      label: const Text(
                          'Launch Offline Sonic Flow Mix From Current Track'),
                    ),
                    if (progressMsg != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        progressMsg!,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 10.5,
                          color: accent,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openSelfTestDialog(Color accent, double ctrlR) async {
    final checks = await YoinSoakSelfTest.runAll();
    if (!mounted) return;
    final allPass = checks.every((c) => c.passed);

    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF10131A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ctrlR),
          side: BorderSide(color: accent.withValues(alpha: 0.45)),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520, maxHeight: 480),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      allPass
                          ? Icons.verified_rounded
                          : Icons.warning_amber_rounded,
                      color: allPass ? Colors.greenAccent : Colors.orangeAccent,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      allPass
                          ? 'SOAK SELF-TEST: ALL PASSED'
                          : 'SOAK SELF-TEST RESULTS',
                      style: const TextStyle(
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
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: checks.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (_, i) {
                      final c = checks[i];
                      return ListTile(
                        dense: true,
                        tileColor: Colors.white.withValues(alpha: 0.04),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(ctrlR),
                        ),
                        leading: Icon(
                          c.passed
                              ? Icons.check_circle_rounded
                              : Icons.error_rounded,
                          color: c.passed
                              ? Colors.greenAccent
                              : Colors.redAccent,
                          size: 19,
                        ),
                        title: Text(
                          c.name,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        subtitle: Text(
                          c.detail,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 10,
                            color: Colors.white60,
                          ),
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
}

class _ApexTile extends StatelessWidget {
  const _ApexTile({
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
