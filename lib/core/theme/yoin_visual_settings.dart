import 'dart:async';
import 'dart:ui' show Color;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum YoinSkin {
  hifi,
  editorial,
  monolith,
  cyber,
  warm,
  phosphor,
  synthwave,
  obsidianGold,
  bloodMoon,
}

enum YoinBackdropTheme { aurora, amoled }

enum YoinArtStyle { card, vinyl }

enum YoinFontOverride { auto, sans, mono }

class YoinVisualSettings {
  const YoinVisualSettings({
    this.skin = YoinSkin.hifi,
    this.theme = YoinBackdropTheme.aurora,
    this.artStyle = YoinArtStyle.card,
    this.ringVisualizerEnabled = true,
    this.minimalMode = false,
    this.customAccentValue,
    this.fontOverride = YoinFontOverride.auto,
  });

  final YoinSkin skin;
  final YoinBackdropTheme theme;
  final YoinArtStyle artStyle;
  final bool ringVisualizerEnabled;
  final bool minimalMode;
  final int? customAccentValue;
  final YoinFontOverride fontOverride;

  bool get isMinimal => minimalMode;

  Color? get customAccent =>
      (!minimalMode && customAccentValue != null) ? Color(customAccentValue!) : null;

  bool get isCustomAccentActive => !minimalMode && customAccentValue != null;

  String? resolveFontFamily(String? skinDefault) {
    if (minimalMode) return null;
    return switch (fontOverride) {
      YoinFontOverride.mono => 'monospace',
      YoinFontOverride.sans => null,
      YoinFontOverride.auto => skinDefault,
    };
  }

  bool get isAmoled =>
      minimalMode ||
      skin == YoinSkin.monolith ||
      skin == YoinSkin.cyber ||
      skin == YoinSkin.phosphor ||
      skin == YoinSkin.synthwave ||
      skin == YoinSkin.obsidianGold ||
      skin == YoinSkin.bloodMoon ||
      theme == YoinBackdropTheme.amoled;
  bool get isVinyl => !minimalMode && artStyle == YoinArtStyle.vinyl;
  bool get isHifi => !minimalMode && skin == YoinSkin.hifi;
  bool get isEditorial => !minimalMode && skin == YoinSkin.editorial;
  bool get isMonolith => !minimalMode && skin == YoinSkin.monolith;
  bool get isCyber => !minimalMode && skin == YoinSkin.cyber;
  bool get isWarm => !minimalMode && skin == YoinSkin.warm;
  bool get isPhosphor => !minimalMode && skin == YoinSkin.phosphor;
  bool get isSynthwave => !minimalMode && skin == YoinSkin.synthwave;
  bool get isObsidianGold => !minimalMode && skin == YoinSkin.obsidianGold;
  bool get isBloodMoon => !minimalMode && skin == YoinSkin.bloodMoon;

  String get skinShortLabel => minimalMode
      ? 'SILENT'
      : switch (skin) {
          YoinSkin.hifi => 'HI-FI',
          YoinSkin.editorial => 'LUX',
          YoinSkin.monolith => 'MONO',
          YoinSkin.cyber => 'CYBER',
          YoinSkin.warm => 'WARM',
          YoinSkin.phosphor => 'CRT',
          YoinSkin.synthwave => 'SYNTH',
          YoinSkin.obsidianGold => 'GOLD',
          YoinSkin.bloodMoon => 'BLOOD',
        };

  String get skinFullName => minimalMode
      ? 'Silent Minimalist'
      : switch (skin) {
          YoinSkin.hifi => 'Hi-Fi Studio Rack',
          YoinSkin.editorial => 'Liquid Aurora Lux',
          YoinSkin.monolith => 'Brutalist OLED Mono',
          YoinSkin.cyber => 'Neon Cyberdeck',
          YoinSkin.warm => 'Vintage Walnut Vinyl',
          YoinSkin.phosphor => 'Phosphor CRT Terminal',
          YoinSkin.synthwave => 'Outrun Synthwave Grid',
          YoinSkin.obsidianGold => 'Obsidian 24K Gold',
          YoinSkin.bloodMoon => 'Blood Moon Noir',
        };

  double get cardRadius => minimalMode
      ? 8.0
      : switch (skin) {
          YoinSkin.hifi => 8.0,
          YoinSkin.editorial => 24.0,
          YoinSkin.monolith => 0.0,
          YoinSkin.cyber => 4.0,
          YoinSkin.warm => 14.0,
          YoinSkin.phosphor => 2.0,
          YoinSkin.synthwave => 10.0,
          YoinSkin.obsidianGold => 18.0,
          YoinSkin.bloodMoon => 4.0,
        };

  YoinVisualSettings copyWith({
    YoinSkin? skin,
    YoinBackdropTheme? theme,
    YoinArtStyle? artStyle,
    bool? ringVisualizerEnabled,
    bool? minimalMode,
    int? customAccentValue,
    bool clearCustomAccent = false,
    YoinFontOverride? fontOverride,
  }) {
    return YoinVisualSettings(
      skin: skin ?? this.skin,
      theme: theme ?? this.theme,
      artStyle: artStyle ?? this.artStyle,
      ringVisualizerEnabled:
          ringVisualizerEnabled ?? this.ringVisualizerEnabled,
      minimalMode: minimalMode ?? this.minimalMode,
      customAccentValue: clearCustomAccent
          ? null
          : (customAccentValue ?? this.customAccentValue),
      fontOverride: fontOverride ?? this.fontOverride,
    );
  }
}

class YoinVisualSettingsNotifier extends Notifier<YoinVisualSettings> {
  static const _kSkin = 'yoin_skin_v1';
  static const _kTheme = 'yoin_visual_theme_v1';
  static const _kArt = 'yoin_visual_art_v1';
  static const _kVis = 'yoin_visual_ring_v1';
  static const _kMinimal = 'yoin_minimal_mode_v1';
  static const _kCustomAccent = 'yoin_custom_accent_v1';
  static const _kFontOverride = 'yoin_font_override_v1';

  @override
  YoinVisualSettings build() {
    unawaited(_load());
    return const YoinVisualSettings();
  }

  Future<void> reload() => _load();

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final skinName = prefs.getString(_kSkin);
      final themeName = prefs.getString(_kTheme);
      final artName = prefs.getString(_kArt);
      final vis = prefs.getBool(_kVis) ?? true;
      final minimal = prefs.getBool(_kMinimal) ?? false;
      final customAcc = prefs.getInt(_kCustomAccent);
      final fontName = prefs.getString(_kFontOverride);
      final parsedSkin = switch (skinName) {
        'editorial' => YoinSkin.editorial,
        'monolith' => YoinSkin.monolith,
        'cyber' => YoinSkin.cyber,
        'warm' => YoinSkin.warm,
        'phosphor' => YoinSkin.phosphor,
        'synthwave' => YoinSkin.synthwave,
        'obsidianGold' => YoinSkin.obsidianGold,
        'bloodMoon' => YoinSkin.bloodMoon,
        _ => YoinSkin.hifi,
      };
      final parsedFont = switch (fontName) {
        'sans' => YoinFontOverride.sans,
        'mono' => YoinFontOverride.mono,
        _ => YoinFontOverride.auto,
      };
      state = YoinVisualSettings(
        skin: parsedSkin,
        theme: themeName == 'amoled'
            ? YoinBackdropTheme.amoled
            : YoinBackdropTheme.aurora,
        artStyle: artName == 'vinyl' ? YoinArtStyle.vinyl : YoinArtStyle.card,
        ringVisualizerEnabled: vis,
        minimalMode: minimal,
        customAccentValue: customAcc,
        fontOverride: parsedFont,
      );
    } catch (_) {}
  }

  Future<void> setMinimalMode(bool enabled) async {
    state = state.copyWith(minimalMode: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kMinimal, enabled);
  }

  Future<void> toggleMinimalMode() => setMinimalMode(!state.minimalMode);

  Future<void> setCustomAccent(Color? color) async {
    if (color == null) {
      state = state.copyWith(clearCustomAccent: true);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kCustomAccent);
      return;
    }
    final argb = color.toARGB32();
    state = state.copyWith(customAccentValue: argb);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kCustomAccent, argb);
  }

  Future<void> setFontOverride(YoinFontOverride mode) async {
    state = state.copyWith(fontOverride: mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kFontOverride, mode.name);
  }

  Future<void> setSkin(YoinSkin skin) async {
    state = state.copyWith(skin: skin);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSkin, skin.name);
  }

  Future<void> cycleSkin() {
    const order = YoinSkin.values;
    final next = order[(order.indexOf(state.skin) + 1) % order.length];
    return setSkin(next);
  }

  Future<void> setTheme(YoinBackdropTheme theme) async {
    state = state.copyWith(theme: theme);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kTheme,
      theme == YoinBackdropTheme.amoled ? 'amoled' : 'aurora',
    );
  }

  Future<void> setArtStyle(YoinArtStyle style) async {
    state = state.copyWith(artStyle: style);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kArt,
      style == YoinArtStyle.vinyl ? 'vinyl' : 'card',
    );
  }

  Future<void> setRingVisualizer(bool enabled) async {
    state = state.copyWith(ringVisualizerEnabled: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kVis, enabled);
  }
}

final yoinVisualSettingsProvider =
    NotifierProvider<YoinVisualSettingsNotifier, YoinVisualSettings>(
  YoinVisualSettingsNotifier.new,
);
