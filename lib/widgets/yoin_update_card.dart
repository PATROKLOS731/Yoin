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
  YoinUpdateInfo? _info;
  String? _statusMsg;

  Future<void> _check() async {
    if (_checking) return;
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
        _statusMsg = 'You are on the latest release (v${result.currentVersion}).';
      }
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

        Container(
          margin: const EdgeInsets.only(top: 14),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: isMono ? 0.0 : 0.04),
            borderRadius: BorderRadius.circular(spec.controlRadius),
            border: Border.all(
              color: (info != null && info.hasUpdate)
                  ? spec.accent.withValues(alpha: 0.78)
                  : spec.borderColor.withValues(alpha: 0.45),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.system_update_alt_rounded,
                    size: 18,
                    color: spec.accent,
                  ),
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
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: spec.textPrimary,
                          ),
                        ),
                        Text(
                          'v${YoinUpdater.currentVersion} • $platformTag • GitHub Releases',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 10.0,
                            color: spec.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: _checking ? null : _check,
                    child: _checking
                        ? SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: spec.accent,
                            ),
                          )
                        : Text(
                            'CHECK',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              color: spec.accent,
                            ),
                          ),
                  ),
                ],
              ),
              if (_statusMsg != null) ...[
                const SizedBox(height: 8),
                Text(
                  _statusMsg!,
                  style: TextStyle(
                    fontFamily: spec.fontFamily,
                    fontSize: 11.5,
                    color: info == null ? Colors.orangeAccent : spec.accent,
                  ),
                ),
              ],
              if (info != null && info.hasUpdate) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: spec.accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(spec.controlRadius),
                    border:
                        Border.all(color: spec.accent.withValues(alpha: 0.42)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'NEW VERSION: ${info.releaseTitle} (v${info.latestVersion})',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                          color: spec.accent,
                        ),
                      ),
                      if (info.notes.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          info.notes.length > 220
                              ? '${info.notes.substring(0, 220)}...'
                              : info.notes,
                          style: TextStyle(
                            fontFamily: spec.fontFamily,
                            fontSize: 11.0,
                            color: spec.textPrimary.withValues(alpha: 0.80),
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          ElevatedButton.icon(
                            onPressed: () => _openDownload(
                              info.downloadUrl ?? info.releaseUrl,
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor:
                                  isMono ? Colors.white : spec.accent,
                              foregroundColor: Colors.black,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                            ),
                            icon: const Icon(Icons.download_rounded, size: 16),
                            label: const Text(
                              'Download Update',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: () => _openDownload(info.releaseUrl),
                            child: Text(
                              'Release Notes',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: spec.textMuted,
                              ),
                            ),
                          ),
                        ],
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
        ? 'YOIN 余韻 · WINDOWS STUDIO ENGINE v${YoinUpdater.currentVersion}'
        : 'YOIN 余韻 · ANDROID FLAGSHIP ENGINE v${YoinUpdater.currentVersion}';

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