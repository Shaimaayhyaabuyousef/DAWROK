import 'dart:ui' show PlatformDispatcher, Brightness;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Light, dark or system appearance, chosen in Settings and kept on the phone.
///
/// Screens keep their design colours from the light mode. In dark mode those
/// colours are mapped through [fg], [bg] and [bd] according to how they are
/// used: text and icons become light, surfaces become dark navy, and the
/// brand blue, green and red keep their meaning.
class AppTheme {
  AppTheme._();

  static const _key = 'dawrok_theme';

  /// 'system', 'light' or 'dark'.
  static final mode = ValueNotifier<String>('system');

  /// Whether screens are currently drawn dark. Updated by [resolve].
  static bool dark = false;

  /// While true every colour stays light (for example while an image of the
  /// ticket is being drawn for the gallery).
  static bool forceLight = false;

  static bool get isDark => dark && !forceLight;

  /// Goes up by one each time [dark] changes, so the app can rebuild.
  static final revision = ValueNotifier<int>(0);

  static _BrightnessWatcher? _watcher;

  /// Follows the phone's light/dark setting while the mode is 'system'.
  static void watchSystem() {
    if (_watcher != null) return;
    _watcher = _BrightnessWatcher();
    WidgetsBinding.instance.addObserver(_watcher!);
  }

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getString(_key);
      if (v == 'light' || v == 'dark' || v == 'system') mode.value = v!;
    } catch (_) {}
    resolve();
  }

  static Future<void> set(String v) async {
    if (v != 'light' && v != 'dark' && v != 'system') return;
    mode.value = v;
    resolve();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, v);
    } catch (_) {}
  }

  /// Works out [dark] from the chosen mode and the phone's setting.
  static bool resolve() {
    final m = mode.value;
    final was = dark;
    dark = m == 'dark' ||
        (m == 'system' &&
            PlatformDispatcher.instance.platformBrightness == Brightness.dark);
    if (was != dark) revision.value++;
    return dark;
  }

  // ---- dark palette anchors ----
  static const page = Color(0xFF0E1829);
  static const surface = Color(0xFF15233A);
  static const raised = Color(0xFF1B2C47);
  static const line = Color(0xFF2A3D5C);
  static const text = Color(0xFFE6EEF8);
  static const muted = Color(0xFF9DB0C9);
  static const blue = Color(0xFF42A5F5);
}

class _BrightnessWatcher with WidgetsBindingObserver {
  @override
  void didChangePlatformBrightness() => AppTheme.resolve();
}

HSLColor _hsl(Color c) => HSLColor.fromColor(c);

/// The general light-to-dark mapping by lightness.
Color _auto(Color c) {
  if (c.a == 0) return c;
  final h = _hsl(c);
  final l = h.lightness, s = h.saturation;
  double nl, ns = s, hue = h.hue;
  if (l >= 0.93) {
    // White and near-white surfaces: dark navy, slightly lighter for tints.
    nl = 0.115 + (1 - l) * 0.9;
    if (s < 0.12) {
      hue = 216;
      ns = 0.45;
    } else {
      ns = (s * 0.55).clamp(0.3, 0.6);
    }
  } else if (l >= 0.75) {
    // Light tints, chips and borders.
    nl = 0.17 + (0.93 - l) * 0.55;
    ns = s < 0.12 ? 0.35 : (s * 0.6).clamp(0.3, 0.7);
    if (s < 0.12) hue = 216;
  } else if (l <= 0.45) {
    // Dark text: light text.
    nl = 0.93 - l * 0.5;
    ns = s * 0.75;
  } else if (s < 0.3) {
    // Muted grey text.
    nl = 0.56 + (l - 0.45) * 0.55;
  } else {
    // Brand colours: keep, never too dark.
    nl = l < 0.52 ? 0.52 : l;
  }
  return HSLColor.fromAHSL(h.alpha, hue, ns.clamp(0.0, 1.0), nl.clamp(0.0, 1.0))
      .toColor();
}

/// A colour used for text, icons or a tint on top of something.
Color fg(Color c) {
  if (!AppTheme.isDark) return c;
  final l = _hsl(c).lightness;
  if (l >= 0.93) return c; // white text on a coloured button stays white
  return _auto(c);
}

/// A colour used for a surface: page, card, field, chip or button.
Color bg(Color c) {
  if (!AppTheme.isDark) return c;
  final h = _hsl(c);
  if (h.lightness < 0.45 && h.saturation > 0.25) {
    // Coloured buttons and badges keep their colour under white text.
    return h.lightness < 0.22
        ? AppTheme.raised.withValues(alpha: c.a)
        : c;
  }
  if (h.lightness < 0.3) return AppTheme.raised.withValues(alpha: c.a);
  return _auto(c);
}

/// A colour used for a border or divider.
Color bd(Color c) {
  if (!AppTheme.isDark) return c;
  final h = _hsl(c);
  if (h.lightness >= 0.75) {
    return h.saturation > 0.5
        ? HSLColor.fromAHSL(h.alpha, h.hue, 0.45, 0.32).toColor()
        : AppTheme.line.withValues(alpha: c.a);
  }
  return _auto(c);
}

/// A colour whose role is not known: follows the general mapping.
Color ac(Color c) => AppTheme.isDark ? _auto(c) : c;

ThemeData appThemeData() {
  final d = AppTheme.isDark;
  final base = ThemeData(
    useMaterial3: true,
    fontFamily: 'Inter',
    // Arabic letters are not in Inter; they use IBM Plex Sans Arabic,
    // while digits and Latin text keep the Inter design.
    fontFamilyFallback: const ['IBMPlexSansArabic'],
    brightness: d ? Brightness.dark : Brightness.light,
    scaffoldBackgroundColor: d ? AppTheme.page : Colors.white,
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFF2196F3),
      brightness: d ? Brightness.dark : Brightness.light,
      primary: d ? AppTheme.blue : const Color(0xFF2196F3),
      surface: d ? AppTheme.surface : Colors.white,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: d ? AppTheme.surface : Colors.white,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: d ? AppTheme.surface : Colors.white,
    ),
  );
  return base;
}
