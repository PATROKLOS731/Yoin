import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../core/theme/yoin_theme.dart';
import '../core/theme/yoin_visual_settings.dart';
import '../engine/yoin_player.dart';
import '../engine/yoin_updater.dart';
import '../engine/yoin_win_system.dart';
import 'yoin_tactile_chrome.dart';

class YoinUpdateCard extends ConsumerStatefulWidget {
  const YoinUpdateCard({super.key});

  @override
  ConsumerState<YoinUpdateCard> createState() => _YoinUpdateCardState();
}

class _YoinUpdateCardState extends ConsumerState<YoinUpdateCard> {
  static const _androidSysUi = MethodChannel('dev.yoin/system_ui');

  bool _checking = false;
  bool _applying = false;
  double _progress = 0.0;
  YoinUpdateInfo? _info;
  String? _statusMsg;

  Future<void> _check() async {
    if (_checking || _applying) return;
    setState(() {
      _checking = true;
      _statusMsg = null;
    });

    final result = await YoinUpdater.checkLatest();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _info = result;
      if (result == null) {
        _statusMsg = 'Could not reach GitHub Releases. Check connection.';
      } else if (!result.hasUpdate) {
        _statusMsg =
            'You are on the latest release (v${result.currentVersion}).';
      }
    });
  }

  Future<void> _runWindowsAutoUpdate({
    required String url,
    required bool isUpdateOnly,
  }) async {
    if (_applying) return;
    setState(() {
      _applying = true;
      _progress = 0.02;
      _statusMsg = isUpdateOnly
          ? 'Starting fast in-place update...'
          : 'Starting complete ZIP install...';
    });

    final err = await YoinUpdater.downloadAndApplyWindowsUpdate(
      url: url,
      isUpdateOnly: isUpdateOnly,
      onProgress: (p, msg) {
        if (!mounted) return;
        setState(() {
          _progress = p;
          _statusMsg = msg;
        });
      },
    );

    if (!mounted) return;
    setState(() {
      _applying = false;
      if (err != null) _statusMsg = err;
    });
  }

  Future<void> _openDownload(String url) async {
    var opened = false;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
      opened = await YoinWinSystem.instance.openExternalUrl(url);
    } else if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        opened = (await _androidSysUi.invokeMethod<bool>(
              'openUrl',
              <String, Object>{'url': url},
            )) ??
            false;
      } catch (_) {}
    }

    if (!opened && mounted) {
      await Clipboard.setData(ClipboardData(text: url));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Download link copied to clipboard.'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final shaderColors = ref.watch(
      yoinPlayerProvider.select((s) => s.shaderColors),
    );
    final accent = YoinTheme.skinAccent(visual, shaderColors);
    final spec = YoinHardwareSpec.of(visual, accent, shaderColors);
    final isMono = spec.skin == YoinSkin.monolith;
    final isWin = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
    final platformTag = isWin ? 'WINDOWS x64' : 'ANDROID ARM64';

    final info = _info;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isWin)
          Container(
            margin: const EdgeInsets.only(top: 16),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: isMono ? 0.0 : 0.04),
              borderRadius: BorderRadius.circular(spec.controlRadius),
              border: Border.all(
                color: spec.borderColor.withValues(alpha: 0.45),
              ),
            ),
            child: ValueListenableBuilder<bool>(
              valueListenable: YoinWinSystem.instance.closeToTray,
              builder: (_, hideToTray, _) => Row(
                children: [
                  Icon(Icons.dock_rounded, size: 18, color: spec.accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          spec.uppercaseHeaders
                              ? 'MINIMIZE TO TRAY ON CLOSE'
                              : 'Minimize to Tray on Close',
                          style: TextStyle(
                            fontFamily: spec.fontFamily,
                            fontSize: 13.0,
                            fontWeight: FontWeight.w800,
                            color: spec.textPrimary,
                          ),
                        ),
                        Text(
                          hideToTray
                              ? 'Clicking X keeps music playing in the system tray'
                              : 'Clicking X exits Yoin completely',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 10.0,
                            color: spec.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: hideToTray,
                    activeTrackColor: spec.accent.withValues(alpha: 0.42),
                    thumbColor: WidgetStateProperty.resolveWith(
                      (states) => states.contains(WidgetState.selected)
                          ? spec.accent
                          : Colors.white70,
                    ),
                    onChanged: (val) {
                      YoinWinSystem.instance.setCloseToTray(val);
                    },
                  ),
                ],
              ),
            ),
          ),

        // Software Update Card (Dual Windows Options: Fast Update-Only vs Complete ZIP)
        Container(
          margin: const EdgeInsets.only(top: 14),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: isMono ? 0.0 : 0.04),
            borderRadius: BorderRadius.circular(spec.controlRadius),
            border: Border.all(
              color: (info?.hasUpdate == true)
                  ? spec.accent.withValues(alpha: 0.78)
                  : spec.borderColor.withValues(alpha: 0.45),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.system_update_alt_rounded,
                      size: 18, color: spec.accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          spec.uppercaseHeaders
                              ? 'SOFTWARE UPDATES'
                              : 'Software Updates',
                          style: TextStyle(
                            fontFamily: spec.fontFamily,
                            fontSize: 13.0,
                            fontWeight: FontWeight.w800,
                            color: spec.textPrimary,
                          ),
                        ),
                        Text(
                          'v${YoinUpdater.currentVersion} · $platformTag',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 10.0,
                            color: spec.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton(
                    onPressed: (_checking || _applying) ? null : _check,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: spec.accent,
                      side: BorderSide(
                        color: spec.accent.withValues(alpha: 0.65),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(spec.controlRadius),
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                    child: Text(
                      _checking ? 'Checking...' : 'Check',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),

              if (_applying) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: _progress.clamp(0.0, 1.0),
                  backgroundColor: Colors.white12,
                  color: spec.accent,
                  minHeight: 5,
                ),
              ],

              if (_statusMsg != null) ...[
                const SizedBox(height: 8),
                Text(
                  _statusMsg!,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10.5,
                    color: _applying ? spec.accent : spec.textMuted,
                  ),
                ),
              ],

              if (info != null && info.hasUpdate) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: spec.accent.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(spec.controlRadius),
                    border: Border.all(
                      color: spec.accent.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'NEW RELEASE: ${info.releaseTitle}',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11.0,
                          fontWeight: FontWeight.w900,
                          color: spec.accent,
                        ),
                      ),
                      if (info.notes.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          info.notes,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.0,
                            color: spec.textPrimary.withValues(alpha: 0.80),
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      if (isWin) ...[
                        // Option 1: Fast Update-Only In-Place Patch
                        FilledButton.icon(
                          onPressed: _applying
                              ? null
                              : () {
                                  final targetUrl = info.winUpdateZipUrl ??
                                      info.winFullZipUrl ??
                                      info.winSetupExeUrl;
                                  if (targetUrl != null) {
                                    _runWindowsAutoUpdate(
                                      url: targetUrl,
                                      isUpdateOnly: info.hasWinUpdateZip,
                                    );
                                  } else {
                                    _openDownload(info.releaseUrl);
                                  }
                                },
                          style: FilledButton.styleFrom(
                            backgroundColor: spec.accent,
                            foregroundColor: Colors.black,
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(spec.controlRadius),
                            ),
                          ),
                          icon: const Icon(Icons.bolt_rounded, size: 17),
                          label: Text(
                            info.hasWinUpdateZip
                                ? 'Update Current Install Only${info.winUpdateZipSize != null ? ' (${YoinUpdateInfo.formatSize(info.winUpdateZipSize)})' : ''}'
                                : 'Auto-Update Current Install',
                            style: const TextStyle(
                              fontSize: 12.0,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        // Option 2: Complete Full ZIP (Auto-Install or Browser Download)
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _applying
                                    ? null
                                    : () {
                                        final fullUrl = info.winFullZipUrl ??
                                            info.winSetupExeUrl ??
                                            info.releaseUrl;
                                        if (info.hasWinFullZip ||
                                            info.hasWinSetupExe) {
                                          _runWindowsAutoUpdate(
                                            url: fullUrl,
                                            isUpdateOnly: false,
                                          );
                                        } else {
                                          _openDownload(fullUrl);
                                        }
                                      },
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: spec.textPrimary,
                                  side: BorderSide(
                                    color: Colors.white.withValues(alpha: 0.25),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(
                                        spec.controlRadius),
                                  ),
                                ),
                                icon: const Icon(
                                    Icons.folder_zip_outlined,
                                    size: 16),
                                label: Text(
                                  'Complete ZIP${info.winFullZipSize != null ? ' (${YoinUpdateInfo.formatSize(info.winFullZipSize)})' : ''}',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              tooltip: 'Open GitHub Release in Browser',
                              onPressed: _applying
                                  ? null
                                  : () => _openDownload(
                                        info.winFullZipUrl ?? info.releaseUrl,
                                      ),
                              icon: Icon(
                                Icons.open_in_new_rounded,
                                size: 18,
                                color: spec.accent,
                              ),
                            ),
                          ],
                        ),
                      ] else
                        FilledButton.icon(
                          onPressed: () => _openDownload(
                            info.androidApkUrl ?? info.releaseUrl,
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: spec.accent,
                            foregroundColor: Colors.black,
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(spec.controlRadius),
                            ),
                          ),
                          icon: const Icon(Icons.download_rounded, size: 17),
                          label: Text(
                            'Download APK v${info.latestVersion}${info.androidApkSize != null ? ' (${YoinUpdateInfo.formatSize(info.androidApkSize)})' : ''}',
                            style: const TextStyle(
                              fontSize: 12.0,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class YoinEngineFooter extends StatelessWidget {
  const YoinEngineFooter({super.key});

  @override
  Widget build(BuildContext context) {
    final isWin = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
    final label = isWin
        ? 'YOIN Σ╜ÖΘƒ╗ ┬╖ WINDOWS STUDIO ENGINE v${YoinUpdater.currentVersion}'
        : 'YOIN Σ╜ÖΘƒ╗ ┬╖ ANDROID FLAGSHIP ENGINE v${YoinUpdater.currentVersion}';

    return Center(
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 10,
          letterSpacing: 1.6,
          color: Colors.white.withValues(alpha: 0.35),
        ),
      ),
    );
  }
}
