import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../core/theme/yoin_theme.dart';
import '../core/theme/yoin_visual_settings.dart';
import 'yoin_skin_studio.dart';

class YoinDockMetrics {
  const YoinDockMetrics._();

  static const double horizontalMargin = 12.0;
  static const double bottomMargin = 10.0;
  static const double miniPlayerHeight = 58.0;
  static const double navStripHeight = 52.0;
  static const double dividerHeight = 1.5;

  static double totalHeight({required bool hasTrack}) => hasTrack
      ? miniPlayerHeight + dividerHeight + navStripHeight
      : navStripHeight;

  static double miniPlayerBottom(BuildContext context) =>
      MediaQuery.paddingOf(context).bottom +
      bottomMargin +
      navStripHeight +
      dividerHeight;

  static double listBottomPadding(
    BuildContext context, {
    required bool hasTrack,
  }) =>
      MediaQuery.paddingOf(context).bottom +
      bottomMargin +
      totalHeight(hasTrack: hasTrack) +
      20.0;

  static double outerRadius(YoinVisualSettings visual) {
    return switch (visual.skin) {
      YoinSkin.monolith => 0.0,
      YoinSkin.cyber => 4.0,
      YoinSkin.phosphor => 3.0,
      YoinSkin.synthwave => 12.0,
      YoinSkin.obsidianGold => 20.0,
      YoinSkin.bloodMoon => 8.0,
      YoinSkin.hifi => 10.0,
      YoinSkin.warm => 16.0,
      YoinSkin.editorial => 28.0,
    };
  }
}

class YoinUnifiedDockSurface extends StatelessWidget {
  const YoinUnifiedDockSurface({
    super.key,
    required this.visual,
    required this.accent,
    required this.hasTrack,
    this.bottomSafeInset = 0.0,
    this.child,
  });

  final YoinVisualSettings visual;
  final Color accent;
  final bool hasTrack;
  final double bottomSafeInset;
  final Widget? child;

  BoxDecoration _buildSkinDecoration(BorderRadius br) {
    switch (visual.skin) {
      case YoinSkin.obsidianGold:
        return BoxDecoration(
          borderRadius: br,
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xF214110A), Color(0xF8080705)],
          ),
          border: Border.all(
            color: const Color(0xFFD4AF37).withValues(alpha: 0.62),
            width: 1.15,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFD4AF37).withValues(alpha: 0.22),
              blurRadius: 24,
              offset: const Offset(0, 6),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.72),
              blurRadius: 22,
              offset: const Offset(0, 10),
            ),
          ],
        );
      case YoinSkin.phosphor:
        return BoxDecoration(
          borderRadius: br,
          gradient: const LinearGradient(
            colors: [Color(0xF5031207), Color(0xF8010703)],
          ),
          border: Border.all(
            color: YoinTheme.phosphorGreen.withValues(alpha: 0.65),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: YoinTheme.phosphorGreen.withValues(alpha: 0.22),
              blurRadius: 18,
            ),
          ],
        );
      case YoinSkin.bloodMoon:
        return BoxDecoration(
          borderRadius: br,
          gradient: const LinearGradient(
            colors: [Color(0xF5190509), Color(0xF8090204)],
          ),
          border: Border.all(
            color: const Color(0xFFE11D48).withValues(alpha: 0.65),
            width: 1.15,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFE11D48).withValues(alpha: 0.26),
              blurRadius: 22,
            ),
          ],
        );
      case YoinSkin.synthwave:
        return BoxDecoration(
          borderRadius: br,
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xF4180730), Color(0xF80B0318)],
          ),
          border: Border.all(
            color: const Color(0xFFFF3CAC).withValues(alpha: 0.68),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFFF3CAC).withValues(alpha: 0.28),
              blurRadius: 24,
            ),
          ],
        );
      case YoinSkin.cyber:
        return BoxDecoration(
          borderRadius: br,
          gradient: const LinearGradient(
            colors: [Color(0xF5081124), Color(0xF804070E)],
          ),
          border: Border.all(
            color: YoinTheme.cyberCyan.withValues(alpha: 0.65),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: YoinTheme.cyberMagenta.withValues(alpha: 0.30),
              blurRadius: 20,
            ),
          ],
        );
      case YoinSkin.warm:
        return BoxDecoration(
          borderRadius: br,
          gradient: const LinearGradient(
            colors: [Color(0xF52C2017), Color(0xF8160F0B)],
          ),
          border: Border.all(
            color: YoinTheme.warmBrass.withValues(alpha: 0.55),
            width: 1.1,
          ),
        );
      case YoinSkin.monolith:
        return const BoxDecoration(
          color: Colors.black,
          borderRadius: BorderRadius.zero,
          border: Border(
            top: BorderSide(color: Colors.white, width: 1.5),
          ),
        );
      case YoinSkin.hifi:
        return BoxDecoration(
          borderRadius: br,
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xF22B303D), Color(0xF6181B24)],
          ),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.22),
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.65),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        );
      case YoinSkin.editorial:
        return BoxDecoration(
          borderRadius: br,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(const Color(0xFF1A2036), accent, 0.24)!
                  .withValues(alpha: 0.76),
              const Color(0xFF0A0D18).withValues(alpha: 0.84),
            ],
          ),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.26),
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: accent.withValues(alpha: 0.26),
              blurRadius: 28,
              offset: const Offset(0, 6),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.52),
              blurRadius: 20,
              offset: const Offset(0, 12),
            ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final radius = YoinDockMetrics.outerRadius(visual);
    final br = BorderRadius.circular(radius);
    final targetH = YoinDockMetrics.totalHeight(hasTrack: hasTrack);
    final deco = _buildSkinDecoration(br);

    return RepaintBoundary(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        height: targetH + (visual.isMonolith ? 1.5 : 2.0) + bottomSafeInset,
        decoration: deco,
        child: ClipRRect(
          borderRadius: br,
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(
              sigmaX: visual.isMonolith ? 0 : (visual.isHifi ? 12 : 28),
              sigmaY: visual.isMonolith ? 0 : (visual.isHifi ? 12 : 28),
            ),
            child: YoinHardwareDeckFrame(
              visual: visual,
              accent: accent,
              inset: 4.5,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (!visual.isMonolith)
                    Positioned(
                      top: 0,
                      left: radius * 0.5,
                      right: radius * 0.5,
                      height: 1.2,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Colors.transparent,
                              (visual.skin == YoinSkin.obsidianGold
                                      ? const Color(0xFFD4AF37)
                                      : Colors.white)
                                  .withValues(
                                alpha: visual.isHifi ? 0.30 : 0.45,
                              ),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (child != null)
                    Padding(
                      padding: EdgeInsets.only(bottom: bottomSafeInset),
                      child: OverflowBox(
                        minHeight: 0,
                        maxHeight: double.infinity,
                        alignment: Alignment.bottomCenter,
                        child: child!,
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
}

class YoinDockProgressHairline extends StatelessWidget {
  const YoinDockProgressHairline({
    super.key,
    required this.positionListenable,
    required this.durationListenable,
    required this.visual,
    required this.accent,
  });

  final ValueListenable<Duration> positionListenable;
  final ValueListenable<Duration> durationListenable;
  final YoinVisualSettings visual;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final inset = visual.isMonolith ? 0.0 : (visual.isHifi ? 8.0 : 16.0);
    final barColor = visual.isMonolith ? YoinTheme.monoRed : accent;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: inset),
      child: SizedBox(
        height: YoinDockMetrics.dividerHeight,
        child: ValueListenableBuilder<Duration>(
          valueListenable: durationListenable,
          builder: (_, dur, _) => ValueListenableBuilder<Duration>(
            valueListenable: positionListenable,
            builder: (_, pos, _) {
              final maxMs = dur.inMilliseconds > 0 ? dur.inMilliseconds : 1;
              final frac = (pos.inMilliseconds / maxMs).clamp(0.0, 1.0);
              return Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(
                    color: Colors.white.withValues(
                      alpha: visual.isMonolith ? 0.32 : 0.14,
                    ),
                  ),
                  FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: frac,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: visual.isCyber ? null : barColor,
                        gradient: visual.isCyber
                            ? const LinearGradient(
                                colors: [
                                  YoinTheme.cyberCyan,
                                  YoinTheme.cyberMagenta,
                                ],
                              )
                            : null,
                        boxShadow: visual.isMonolith
                            ? null
                            : [
                                BoxShadow(
                                  color: (visual.isCyber
                                          ? YoinTheme.cyberMagenta
                                          : barColor)
                                      .withValues(alpha: 0.85),
                                  blurRadius: 9,
                                ),
                              ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class YoinDockNavItem {
  const YoinDockNavItem({
    required this.icon,
    required this.label,
    this.activeIcon,
  });

  final IconData icon;
  final IconData? activeIcon;
  final String label;
}

class YoinCompactNavStrip extends StatelessWidget {
  const YoinCompactNavStrip({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onSelect,
    required this.visual,
    required this.accent,
  });

  final List<YoinDockNavItem> items;
  final int currentIndex;
  final ValueChanged<int> onSelect;
  final YoinVisualSettings visual;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final isMono = visual.isMonolith;
    final isHifi = visual.isHifi;
    final isCyber = visual.isCyber;
    final isWarm = visual.isWarm;
    final itemR = switch (visual.skin) {
      YoinSkin.monolith => 0.0,
      YoinSkin.cyber => 3.0,
      YoinSkin.phosphor => 2.0,
      YoinSkin.synthwave => 8.0,
      YoinSkin.obsidianGold => 12.0,
      YoinSkin.bloodMoon => 5.0,
      YoinSkin.hifi => 6.0,
      YoinSkin.warm => 12.0,
      YoinSkin.editorial => 22.0,
    };

    return SizedBox(
      height: YoinDockMetrics.navStripHeight,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: isMono ? 0 : 7,
          vertical: isMono ? 0 : 5,
        ),
        child: Row(
          children: List.generate(items.length, (i) {
            final item = items[i];
            final active = i == currentIndex;
            final fg = isMono
                ? (active ? Colors.black : Colors.white.withValues(alpha: 0.78))
                : isCyber
                    ? (active
                        ? YoinTheme.cyberCyan
                        : YoinTheme.cyberCyan.withValues(alpha: 0.48))
                    : isWarm
                        ? (active
                            ? YoinTheme.warmBrass
                            : YoinTheme.warmCream.withValues(alpha: 0.55))
                        : (active
                            ? (visual.skin == YoinSkin.editorial
                                ? Colors.white
                                : accent)
                            : Colors.white.withValues(alpha: 0.56));

            return Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onSelect(i);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  margin: EdgeInsets.symmetric(horizontal: isMono ? 0 : 3),
                  decoration: isMono
                      ? BoxDecoration(
                          color: active ? Colors.white : Colors.black,
                          border: Border(
                            right: i < items.length - 1
                                ? BorderSide(
                                    color: Colors.white.withValues(alpha: 0.35),
                                    width: 1.0,
                                  )
                                : BorderSide.none,
                          ),
                        )
                      : BoxDecoration(
                          color: active
                              ? (isCyber
                                  ? YoinTheme.cyberMagenta
                                      .withValues(alpha: 0.20)
                                  : isWarm
                                      ? YoinTheme.warmBrass
                                          .withValues(alpha: 0.18)
                                      : isHifi
                                          ? const Color(0xFF11141B)
                                          : accent.withValues(alpha: 0.22))
                              : (isHifi
                                  ? Colors.white.withValues(alpha: 0.03)
                                  : Colors.transparent),
                          borderRadius: BorderRadius.circular(itemR),
                          border: active
                              ? Border.all(
                                  color: isCyber
                                      ? YoinTheme.cyberCyan
                                      : isWarm
                                          ? YoinTheme.warmBrass
                                              .withValues(alpha: 0.78)
                                          : accent.withValues(alpha: 0.68),
                                  width: isCyber ? 1.2 : 1.0,
                                )
                              : (isHifi
                                  ? Border.all(
                                      color:
                                          Colors.white.withValues(alpha: 0.08),
                                      width: 0.8,
                                    )
                                  : null),
                        ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            active ? (item.activeIcon ?? item.icon) : item.icon,
                            size: isMono ? 17 : 19,
                            color: fg,
                          ),
                          if (isMono && active) ...[
                            const SizedBox(width: 4),
                            Container(
                              width: 5,
                              height: 5,
                              color: YoinTheme.monoRed,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 1.5),
                      Text(
                        (isMono || isHifi || isCyber)
                            ? item.label.toUpperCase()
                            : item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily:
                              (isMono || isHifi || isCyber) ? 'monospace' : null,
                          fontSize: isMono ? 8.8 : 9.2,
                          letterSpacing: isMono ? 0.9 : (isHifi ? 0.4 : 0.1),
                          fontWeight: active ? FontWeight.w900 : FontWeight.w700,
                          color: fg,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}

class YoinCompactIconBtn extends StatelessWidget {
  const YoinCompactIconBtn({
    super.key,
    required this.icon,
    required this.visual,
    required this.accent,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final YoinVisualSettings visual;
  final Color accent;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final isMono = visual.isMonolith;
    final r = isMono ? 0.0 : (visual.isHifi ? 7.0 : 99.0);
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: isMono
              ? (highlighted ? Colors.white : Colors.black)
              : (highlighted
                  ? accent.withValues(alpha: 0.22)
                  : (visual.isHifi
                      ? const Color(0xFF262B36)
                      : Colors.white.withValues(alpha: 0.10))),
          borderRadius: BorderRadius.circular(r),
          border: Border.all(
            color: highlighted
                ? (isMono ? Colors.white : accent.withValues(alpha: 0.72))
                : Colors.white.withValues(alpha: isMono ? 0.50 : 0.18),
          ),
        ),
        child: Icon(
          icon,
          size: 17.5,
          color: isMono
              ? (highlighted ? Colors.black : Colors.white)
              : (highlighted ? accent : Colors.white.withValues(alpha: 0.92)),
        ),
      ),
    );
  }
}

class YoinCompactFilterPill extends StatelessWidget {
  const YoinCompactFilterPill({
    super.key,
    required this.label,
    required this.visual,
    required this.accent,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final YoinVisualSettings visual;
  final Color accent;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final isMono = visual.isMonolith;
    final isHifi = visual.isHifi;
    final r = isMono ? 0.0 : (isHifi ? 6.0 : 99.0);
    final fg = selected
        ? (isMono ? Colors.black : (isHifi ? accent : Colors.white))
        : Colors.white.withValues(alpha: 0.78);

    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: 30,
        padding: EdgeInsets.symmetric(horizontal: icon != null ? 9 : 11),
        decoration: BoxDecoration(
          color: selected
              ? (isMono
                  ? Colors.white
                  : (isHifi
                      ? const Color(0xFF12151C)
                      : accent.withValues(alpha: 0.28)))
              : (isMono
                  ? Colors.black
                  : (isHifi
                      ? const Color(0xFF252A35)
                      : Colors.white.withValues(alpha: 0.08))),
          borderRadius: BorderRadius.circular(r),
          border: Border.all(
            color: selected
                ? (isMono ? Colors.white : accent.withValues(alpha: 0.78))
                : Colors.white.withValues(alpha: isMono ? 0.42 : 0.16),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 13.5, color: fg),
              const SizedBox(width: 4.5),
            ],
            Text(
              (isMono || isHifi) ? label.toUpperCase() : label,
              style: TextStyle(
                fontFamily: (isMono || isHifi) ? 'monospace' : null,
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class YoinMiniPlayBtn extends StatelessWidget {
  const YoinMiniPlayBtn({
    super.key,
    required this.isPlaying,
    required this.visual,
    required this.accent,
    required this.onTap,
  });

  final bool isPlaying;
  final YoinVisualSettings visual;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isMono = visual.isMonolith;
    final isHifi = visual.isHifi;
    final r = isMono ? 0.0 : (isHifi ? 7.0 : 99.0);
    final bg = isMono ? Colors.white : accent;

    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(r),
          boxShadow: isMono
              ? null
              : [
                  BoxShadow(
                    color: bg.withValues(alpha: 0.42),
                    blurRadius: 12,
                    offset: const Offset(0, 3),
                  ),
                ],
        ),
        child: Icon(
          isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
          color: Colors.black,
          size: 21,
        ),
      ),
    );
  }
}

EdgeInsets yoinDockPadding(BuildContext context) => EdgeInsets.fromLTRB(
      YoinDockMetrics.horizontalMargin,
      0,
      YoinDockMetrics.horizontalMargin,
      MediaQuery.paddingOf(context).bottom + YoinDockMetrics.bottomMargin,
    );

Color yoinDockBgTint(YoinVisualSettings visual) =>
    visual.isMonolith ? Colors.black : YoinTheme.obsidian;
