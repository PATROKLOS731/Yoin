import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../core/theme/yoin_visual_settings.dart';
import 'yoin_tactile_chrome.dart';

/// Lightweight native Win32 window bridge (no external packages required).
class YoinWindowController {
  YoinWindowController._();
  static final YoinWindowController instance = YoinWindowController._();

  static const _channel = MethodChannel('yoin/window');
  final ValueNotifier<bool> isMaximized = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isMiniMode = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isAlwaysOnTop = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isFullscreen = ValueNotifier<bool>(false);
  bool _initialized = false;

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  void init() {
    if (_initialized || !isSupported) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'maximizedChanged' && call.arguments is bool) {
        isMaximized.value = call.arguments as bool;
      }
    });
    _channel.invokeMethod<bool>('isMaximized').then((v) {
      if (v != null) isMaximized.value = v;
    }).catchError((_) {});
  }

  Future<void> startDrag() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('startDrag');
    } catch (_) {}
  }

  Future<void> minimize() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('minimize');
    } catch (_) {}
  }

  Future<void> toggleMaximize() async {
    if (!isSupported) return;
    try {
      final maxed = await _channel.invokeMethod<bool>('toggleMaximize');
      if (maxed != null) isMaximized.value = maxed;
    } catch (_) {}
  }

  Future<void> close() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('close');
    } catch (_) {}
  }

  Future<void> setMiniMode(bool enabled) async {
    if (!isSupported) return;
    try {
      final active = await _channel.invokeMethod<bool>('setMiniMode', enabled);
      final next = active ?? enabled;
      isMiniMode.value = next;
      isAlwaysOnTop.value = next;
    } catch (_) {}
  }

  Future<void> toggleMiniMode() => setMiniMode(!isMiniMode.value);

  Future<void> setAlwaysOnTop(bool enabled) async {
    if (!isSupported) return;
    try {
      final pinned =
          await _channel.invokeMethod<bool>('setAlwaysOnTop', enabled);
      isAlwaysOnTop.value = pinned ?? enabled;
    } catch (_) {}
  }

  Future<void> toggleAlwaysOnTop() => setAlwaysOnTop(!isAlwaysOnTop.value);

  Future<void> setFullscreen(bool enabled) async {
    if (!isSupported) return;
    try {
      final active =
          await _channel.invokeMethod<bool>('setFullscreen', enabled);
      final next = active ?? enabled;
      isFullscreen.value = next;
      if (next && isMiniMode.value) {
        isMiniMode.value = false;
        isAlwaysOnTop.value = false;
      }
    } catch (_) {}
  }

  Future<bool> toggleFullscreen() async {
    if (!isSupported) return false;
    try {
      final active = await _channel.invokeMethod<bool>('toggleFullscreen');
      final next = active ?? !isFullscreen.value;
      isFullscreen.value = next;
      if (next && isMiniMode.value) {
        isMiniMode.value = false;
        isAlwaysOnTop.value = false;
      }
      return next;
    } catch (_) {
      return isFullscreen.value;
    }
  }

}

/// Native drag-to-move & double-click-to-maximize region for frameless windows.
class YoinWindowDragArea extends StatelessWidget {
  const YoinWindowDragArea({super.key, this.child, this.height});
  final Widget? child;
  final double? height;

  @override
  Widget build(BuildContext context) {
    if (!YoinWindowController.instance.isSupported) {
      return child ?? const SizedBox.shrink();
    }
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (_) => YoinWindowController.instance.startDrag(),
      onDoubleTap: () => YoinWindowController.instance.toggleMaximize(),
      child: SizedBox(
        height: height,
        child: child,
      ),
    );
  }
}

/// Tactile, theme-matched Minimize / Maximize / Close caption controls.
class YoinWindowControlButtons extends StatefulWidget {
  const YoinWindowControlButtons({
    super.key,
    required this.spec,
    this.compact = false,
  });

  final YoinHardwareSpec spec;
  final bool compact;

  @override
  State<YoinWindowControlButtons> createState() =>
      _YoinWindowControlButtonsState();
}

class _YoinWindowControlButtonsState extends State<YoinWindowControlButtons> {
  @override
  void initState() {
    super.initState();
    YoinWindowController.instance.init();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = YoinWindowController.instance;
    if (!ctrl.isSupported) return const SizedBox.shrink();

    final h = widget.compact ? 32.0 : 36.0;
    final w = widget.compact ? 38.0 : 44.0;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _WinCaptionButton(
          width: w,
          height: h,
          tooltip: 'Floating Mini-Deck (Always on Top)',
          icon: Icons.picture_in_picture_alt_rounded,
          iconSize: 14,
          spec: widget.spec,
          onTap: ctrl.toggleMiniMode,
        ),
        _WinCaptionButton(
          width: w,
          height: h,
          tooltip: 'Minimize',
          icon: Icons.remove_rounded,
          iconSize: 15,
          spec: widget.spec,
          onTap: ctrl.minimize,
        ),
        ValueListenableBuilder<bool>(
          valueListenable: ctrl.isMaximized,
          builder: (_, isMax, _) => _WinCaptionButton(
            width: w,
            height: h,
            tooltip: isMax ? 'Restore' : 'Maximize',
            icon: isMax ? Icons.filter_none_rounded : Icons.crop_square_rounded,
            iconSize: isMax ? 12 : 14,
            spec: widget.spec,
            onTap: ctrl.toggleMaximize,
          ),
        ),
        _WinCaptionButton(
          width: w,
          height: h,
          tooltip: 'Close',
          icon: Icons.close_rounded,
          iconSize: 15,
          spec: widget.spec,
          isClose: true,
          onTap: ctrl.close,
        ),
      ],
    );
  }
}

class _WinCaptionButton extends StatefulWidget {
  const _WinCaptionButton({
    required this.width,
    required this.height,
    required this.tooltip,
    required this.icon,
    required this.iconSize,
    required this.spec,
    required this.onTap,
    this.isClose = false,
  });

  final double width;
  final double height;
  final String tooltip;
  final IconData icon;
  final double iconSize;
  final YoinHardwareSpec spec;
  final VoidCallback onTap;
  final bool isClose;

  @override
  State<_WinCaptionButton> createState() => _WinCaptionButtonState();
}

class _WinCaptionButtonState extends State<_WinCaptionButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.spec;
    final bg = _hover
        ? (widget.isClose
            ? const Color(0xFFE81123)
            : s.accent.withValues(alpha: 0.18))
        : Colors.transparent;
    final fg = _hover
        ? (widget.isClose ? Colors.white : s.accent)
        : s.textPrimary.withValues(alpha: 0.72);

    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            width: widget.width,
            height: widget.height,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(
                s.skin == YoinSkin.monolith ? 0 : 4,
              ),
            ),
            child: Icon(widget.icon, size: widget.iconSize, color: fg),
          ),
        ),
      ),
    );
  }
}

/// Full-width theme-matched frameless titlebar for YoinDesktopShell.
class YoinWindowTitlebar extends StatefulWidget {
  const YoinWindowTitlebar({
    super.key,
    required this.spec,
    this.trackTitle,
    this.isPlaying = false,
  });

  final YoinHardwareSpec spec;
  final String? trackTitle;
  final bool isPlaying;

  @override
  State<YoinWindowTitlebar> createState() => _YoinWindowTitlebarState();
}

class _YoinWindowTitlebarState extends State<YoinWindowTitlebar> {
  @override
  void initState() {
    super.initState();
    YoinWindowController.instance.init();
  }

  @override
  Widget build(BuildContext context) {
    if (!YoinWindowController.instance.isSupported) {
      return const SizedBox.shrink();
    }
    final s = widget.spec;
    final isMono = s.skin == YoinSkin.monolith;

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: isMono ? 0 : 26,
          sigmaY: isMono ? 0 : 26,
        ),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          height: 36,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [
                s.surfaceTop.withValues(alpha: isMono ? 1.0 : 0.90),
                s.surfaceBottom.withValues(alpha: isMono ? 1.0 : 0.88),
              ],
            ),
            border: Border(
              bottom: BorderSide(
                color: s.borderColor.withValues(alpha: 0.55),
                width: 1.0,
              ),
            ),
          ),
          child: Row(
            children: [
              // Left + Center: Full native drag & double-click maximize strip
              Expanded(
                child: YoinWindowDragArea(
                  height: 36,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      children: [
                        Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(
                              isMono ? 0 : 4,
                            ),
                            color: isMono ? Colors.white : s.accent,
                          ),
                          child: Icon(
                            Icons.graphic_eq_rounded,
                            size: 12,
                            color: (s.skin == YoinSkin.bloodMoon ||
                                    s.skin == YoinSkin.synthwave)
                                ? Colors.white
                                : Colors.black,
                          ),
                        ),
                        const SizedBox(width: 9),
                        Text(
                          'YOIN',
                          style: TextStyle(
                            fontFamily: s.titleFontFamily ?? 'monospace',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.8,
                            color: s.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          width: 1,
                          height: 12,
                          color: s.borderColor.withValues(alpha: 0.6),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          s.stageLabel,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.1,
                            color: s.accent.withValues(alpha: 0.88),
                          ),
                        ),
                        const Spacer(),
                        if (widget.trackTitle != null)
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.34),
                                borderRadius: BorderRadius.circular(
                                  isMono ? 0 : 99,
                                ),
                                border: Border.all(
                                  color: s.borderColor.withValues(alpha: 0.40),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      shape: isMono
                                          ? BoxShape.rectangle
                                          : BoxShape.circle,
                                      color: widget.isPlaying
                                          ? s.accent
                                          : s.textMuted,
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  Flexible(
                                    child: Text(
                                      widget.trackTitle!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: s.fontFamily,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: s.textPrimary.withValues(alpha: 0.86),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        const Spacer(),
                      ],
                    ),
                  ),
                ),
              ),
              // Right: Tactile Window Controls
              YoinWindowControlButtons(spec: s),
            ],
          ),
        ),
      ),
    );
  }
}