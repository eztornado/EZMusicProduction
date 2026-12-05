// Shared visual language for the desktop app.
//
// The companion remote app (EZMusicProductionRemote) already speaks a darker,
// calmer version of the DAW palette: near-black lanes, one accent, track
// colour only on content, rounded tiles and decibel-scaled controls. These
// tokens bring that language to the desktop window without changing its
// layout (toolbar / arrangement / lower zone / transport).

import 'dart:math' as math;

import 'package:flutter/material.dart';

/// User-selectable application palettes. The id is persisted in
/// `ui_settings.json`; the default is [red].
enum AppThemeId { red, blue, black, white }

/// One complete colour set for the desktop shell and its controls.
///
/// Keeping every surface, border, text and accent together means a theme can
/// never leave a hard-coded blue control behind. Custom painters read the
/// active palette through [AppColors], so they follow the theme too.
class AppPalette {
  const AppPalette({
    required this.id,
    required this.brightness,
    required this.bgDeep,
    required this.bgPanel,
    required this.surface,
    required this.surfaceAlt,
    required this.surfaceHigh,
    required this.border,
    required this.borderStrong,
    required this.text,
    required this.textDim,
    required this.textFaint,
    required this.accent,
    required this.accentSoft,
    required this.onAccent,
    required this.record,
    required this.success,
    required this.warning,
    required this.danger,
  });

  final AppThemeId id;
  final Brightness brightness;

  // Surfaces, from deepest to highest.
  final Color bgDeep;
  final Color bgPanel;
  final Color surface;
  final Color surfaceAlt;
  final Color surfaceHigh;

  final Color border;
  final Color borderStrong;

  final Color text;
  final Color textDim;
  final Color textFaint;

  final Color accent;
  final Color accentSoft;

  /// Text/icon colour drawn on top of [accent].
  final Color onAccent;

  final Color record;
  final Color success;
  final Color warning;
  final Color danger;

  bool get isLight => brightness == Brightness.light;
}

abstract final class AppPalettes {
  static const red = AppPalette(
    id: AppThemeId.red,
    brightness: Brightness.dark,
    bgDeep: Color(0xFF17090B),
    bgPanel: Color(0xFF1F0D10),
    surface: Color(0xFF281115),
    surfaceAlt: Color(0xFF32161B),
    surfaceHigh: Color(0xFF3D1C22),
    border: Color(0xFF4A242A),
    borderStrong: Color(0xFF5F2F36),
    text: Color(0xFFF7EEEE),
    textDim: Color(0xFFC7A9AC),
    textFaint: Color(0xFF8F6E72),
    accent: Color(0xFFFF7A7A),
    accentSoft: Color(0xFF4A1D22),
    onAccent: Color(0xFF1A0507),
    record: Color(0xFFFF453A),
    success: Color(0xFF3DD68C),
    warning: Color(0xFFF5A524),
    danger: Color(0xFFE5484D),
  );

  /// The original blue interface, kept for users who prefer it.
  static const blue = AppPalette(
    id: AppThemeId.blue,
    brightness: Brightness.dark,
    bgDeep: Color(0xFF0F1115),
    bgPanel: Color(0xFF14161B),
    surface: Color(0xFF1A1D24),
    surfaceAlt: Color(0xFF20242C),
    surfaceHigh: Color(0xFF262B34),
    border: Color(0xFF2A2F38),
    borderStrong: Color(0xFF3A404C),
    text: Color(0xFFF0F2F6),
    textDim: Color(0xFFA1A8B5),
    textFaint: Color(0xFF6B7382),
    accent: Color(0xFF4D9DF7),
    accentSoft: Color(0xFF1E3655),
    onAccent: Color(0xFF0F1115),
    record: Color(0xFFFF453A),
    success: Color(0xFF3DD68C),
    warning: Color(0xFFF5A524),
    danger: Color(0xFFE5484D),
  );

  static const black = AppPalette(
    id: AppThemeId.black,
    brightness: Brightness.dark,
    bgDeep: Color(0xFF050505),
    bgPanel: Color(0xFF0B0B0C),
    surface: Color(0xFF121214),
    surfaceAlt: Color(0xFF19191C),
    surfaceHigh: Color(0xFF232327),
    border: Color(0xFF2E2E33),
    borderStrong: Color(0xFF414148),
    text: Color(0xFFF2F2F4),
    textDim: Color(0xFFA6A6AE),
    textFaint: Color(0xFF6F6F78),
    accent: Color(0xFFA8AFBB),
    accentSoft: Color(0xFF2A2D33),
    onAccent: Color(0xFF0A0A0A),
    record: Color(0xFFFF453A),
    success: Color(0xFF3DD68C),
    warning: Color(0xFFF5A524),
    danger: Color(0xFFE5484D),
  );

  static const white = AppPalette(
    id: AppThemeId.white,
    brightness: Brightness.light,
    bgDeep: Color(0xFFF3F4F6),
    bgPanel: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFECEEF1),
    surfaceHigh: Color(0xFFE2E5EA),
    border: Color(0xFFD4D8DF),
    borderStrong: Color(0xFFB9C0CA),
    text: Color(0xFF1A1D23),
    textDim: Color(0xFF5C6470),
    textFaint: Color(0xFF8A919D),
    accent: Color(0xFF6B7280),
    accentSoft: Color(0xFFE5E7EB),
    onAccent: Color(0xFFFFFFFF),
    record: Color(0xFFD92D20),
    success: Color(0xFF1F8A5B),
    warning: Color(0xFFB26A00),
    danger: Color(0xFFC62828),
  );

  static AppPalette forId(AppThemeId id) => switch (id) {
    AppThemeId.red => red,
    AppThemeId.blue => blue,
    AppThemeId.black => black,
    AppThemeId.white => white,
  };
}

/// Active palette. The values are mutable by design: custom painters and
/// const-free widgets throughout the shell read them directly, and changing
/// the theme rebuilds the MaterialApp from the root.
abstract final class AppColors {
  static AppPalette _palette = AppPalettes.red;

  static AppPalette get palette => _palette;

  static void apply(AppPalette palette) {
    _palette = palette;
  }

  static bool get isLight => _palette.isLight;
  static Brightness get brightness => _palette.brightness;

  // Surfaces, from deepest to highest.
  static Color get bgDeep => _palette.bgDeep;
  static Color get bgPanel => _palette.bgPanel;
  static Color get surface => _palette.surface;
  static Color get surfaceAlt => _palette.surfaceAlt;
  static Color get surfaceHigh => _palette.surfaceHigh;

  static Color get border => _palette.border;
  static Color get borderStrong => _palette.borderStrong;

  static Color get text => _palette.text;
  static Color get textDim => _palette.textDim;
  static Color get textFaint => _palette.textFaint;

  static Color get accent => _palette.accent;
  static Color get accentSoft => _palette.accentSoft;
  static Color get onAccent => _palette.onAccent;
  static Color get record => _palette.record;
  static Color get success => _palette.success;
  static Color get warning => _palette.warning;
  static Color get danger => _palette.danger;
}

/// Alpha-blends [tint] over [base]; handy for selected rows and cards.
Color blend(Color base, Color tint, double alpha) =>
    Color.alphaBlend(tint.withValues(alpha: alpha), base);

/// Linear gain → decibel readout used by faders and the mixer.
String formatDb(double linear, {String minusInf = '-inf'}) {
  if (linear <= 0.0008) return minusInf;
  final db = 20 * math.log(linear) / math.ln10;
  final rounded = db.abs() < 0.05 ? 0.0 : db;
  return '${rounded.toStringAsFixed(1)} dB';
}

/// Compact pan readout: C, L32, R64.
String formatPan(double pan) {
  final value = pan.clamp(-1.0, 1.0).toDouble();
  if (value.abs() < 0.01) return 'C';
  final amount = (value.abs() * 100).round();
  return value < 0 ? 'L$amount' : 'R$amount';
}

/// Gain → 0..1 fader position on a decibel scale (unity sits high, like a
/// real console). -60 dB is the bottom of the travel.
double gainToFader(double gain, {double minDb = -60, double maxDb = 6}) {
  if (gain <= 0 || !gain.isFinite) return 0;
  final db = 20 * math.log(gain) / math.ln10;
  return ((db - minDb) / (maxDb - minDb)).clamp(0.0, 1.0);
}

double faderToGain(double position, {double minDb = -60, double maxDb = 6}) {
  final clamped = position.clamp(0.0, 1.0);
  if (clamped <= 0) return 0;
  final db = minDb + (maxDb - minDb) * clamped;
  return math.pow(10, db / 20).toDouble();
}

/// Peak level → 0..1 meter height, also on a decibel scale.
double meterToFader(double peak) => gainToFader(peak, minDb: -60, maxDb: 0);

BoxDecoration panelDecoration({
  Color? color,
  Color? borderColor,
  double radius = 10,
}) {
  return BoxDecoration(
    color: color ?? AppColors.surface,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: borderColor ?? AppColors.border),
  );
}
