// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

enum V2ThemeModeSetting { system, dark, light }

/// Персистентное хранение выбранной темы мобильного интерфейса (без правки Isar-схемы).
class V2ThemeService extends ChangeNotifier {
  V2ThemeService._();

  static final V2ThemeService instance = V2ThemeService._();

  V2ThemeModeSetting _mode = V2ThemeModeSetting.dark;
  String? _androidSupportDir;

  V2ThemeModeSetting get mode => _mode;

  static Directory? Function()? dirOverrideForTest;

  File get _file {
    final override = dirOverrideForTest?.call();
    if (override != null) {
      return File('${override.path}${Platform.pathSeparator}theme_mode');
    }
    if (Platform.isAndroid && _androidSupportDir != null) {
      return File(
        '$_androidSupportDir${Platform.pathSeparator}csqttr'
        '${Platform.pathSeparator}theme_mode',
      );
    }
    final base = Platform.isLinux
        ? (Platform.environment['XDG_DATA_HOME'] ??
              '${Platform.environment['HOME']}/.local/share')
        : (Platform.environment['APPDATA'] ?? Directory.systemTemp.path);
    return File(
      '$base${Platform.pathSeparator}csqttr'
      '${Platform.pathSeparator}theme_mode',
    );
  }

  Future<void> init() async {
    if (Platform.isAndroid && _androidSupportDir == null) {
      try {
        _androidSupportDir = (await getApplicationSupportDirectory()).path;
      } catch (_) {}
    }
    try {
      final raw = (await _file.readAsString()).trim();
      switch (raw) {
        case 'system':
          _mode = V2ThemeModeSetting.system;
        case 'light':
          _mode = V2ThemeModeSetting.light;
        case 'dark':
          _mode = V2ThemeModeSetting.dark;
      }
    } catch (_) {}
  }

  Future<void> setMode(V2ThemeModeSetting next) async {
    if (_mode == next) return;
    _mode = next;
    try {
      final file = _file;
      await file.parent.create(recursive: true);
      await file.writeAsString(next.name, flush: true);
    } catch (_) {}
    notifyListeners();
  }

  bool isDarkFor(BuildContext context) {
    switch (_mode) {
      case V2ThemeModeSetting.light:
        return false;
      case V2ThemeModeSetting.dark:
        return true;
      case V2ThemeModeSetting.system:
        return MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    }
  }
}

@immutable
class V2ColorScheme {
  const V2ColorScheme({
    required this.background,
    required this.surface,
    required this.surfaceElevated,
    required this.field,
    required this.outline,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.flower,
    required this.contrast,
    required this.onContrast,
    required this.hero,
    required this.onHero,
    required this.heroRow,
    required this.navSelected,
    required this.bottomSurface,
    required this.terminal,
    required this.terminalText,
    required this.terminalMuted,
    required this.success,
    required this.warning,
    required this.error,
    required this.version,
  });

  final Color background;
  final Color surface;
  final Color surfaceElevated;
  final Color field;
  final Color outline;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color accent;
  final Color onAccent;
  final Color accentSoft;
  final Color flower;
  final Color contrast;
  final Color onContrast;
  final Color hero;
  final Color onHero;
  final Color heroRow;
  final Color navSelected;
  final Color bottomSurface;
  final Color terminal;
  final Color terminalText;
  final Color terminalMuted;
  final Color success;
  final Color warning;
  final Color error;
  final Color version;

  /// Точная палитра `V2FocsqColors` из Kotlin `V2Colors.kt`.
  static const V2ColorScheme dark = V2ColorScheme(
    background: Color(0xFF0A0A0A),
    surface: Color(0xFF1C1C1C),
    surfaceElevated: Color(0xFF222222),
    field: Color(0xFF2B2C31),
    outline: Color(0xFF262626),
    textPrimary: Color(0xFFF2F2F2),
    textSecondary: Color(0xFF9A9DA3),
    textMuted: Color(0xFF666666),
    accent: Color(0xFFF2F2F2),
    onAccent: Color(0xFF0A0A0A),
    accentSoft: Color(0xFF252525),
    flower: Color(0xFF555555),
    contrast: Color(0xFFD9D9D9),
    onContrast: Color(0xFF0A0A0A),
    hero: Color(0xFF1C1C1C),
    onHero: Color(0xFFF2F2F2),
    heroRow: Color(0xFF2B2C31),
    navSelected: Color(0xFF2B2C31),
    bottomSurface: Color(0xFF1C1C1C),
    terminal: Color(0xFF09090D),
    terminalText: Color(0xFFF2F2F2),
    terminalMuted: Color(0xFF666666),
    success: Color(0xFF4CC38A),
    warning: Color(0xFFF2B84B),
    error: Color(0xFFE5484D),
    version: Color(0xFF9A9DA3),
  );

  /// Точная светлая палитра `V2FocsqLightColors` из Kotlin `V2Colors.kt`.
  static const V2ColorScheme light = V2ColorScheme(
    background: Color(0xFFF2F2F2),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFE6E6E6),
    field: Color(0xFFEDEDED),
    outline: Color(0xFFD9D9D9),
    textPrimary: Color(0xFF0A0A0A),
    textSecondary: Color(0xFF555555),
    textMuted: Color(0xFF9A9DA3),
    accent: Color(0xFF1C1C1C),
    onAccent: Color(0xFFF2F2F2),
    accentSoft: Color(0xFFE6E6E6),
    flower: Color(0xFF555555),
    contrast: Color(0xFF1C1C1C),
    onContrast: Color(0xFFF2F2F2),
    hero: Color(0xFFE6E6E6),
    onHero: Color(0xFF0A0A0A),
    heroRow: Color(0xFFD9D9D9),
    navSelected: Color(0xFFE0E0E0),
    bottomSurface: Color(0xFFFFFFFF),
    terminal: Color(0xFF09090D),
    terminalText: Color(0xFFF2F2F2),
    terminalMuted: Color(0xFF9A9DA3),
    success: Color(0xFF1F8A5B),
    warning: Color(0xFFB7791F),
    error: Color(0xFFC4323A),
    version: Color(0xFF555555),
  );
}

class V2ThemeScope extends InheritedWidget {
  const V2ThemeScope({
    super.key,
    required this.colors,
    required this.isDark,
    required super.child,
  });

  final V2ColorScheme colors;
  final bool isDark;

  static V2ColorScheme of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<V2ThemeScope>();
    return scope?.colors ?? V2ColorScheme.dark;
  }

  static bool isDarkOf(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<V2ThemeScope>();
    return scope?.isDark ?? true;
  }

  @override
  bool updateShouldNotify(V2ThemeScope oldWidget) =>
      colors != oldWidget.colors || isDark != oldWidget.isDark;
}

/// Статические константы `V2FocsqColors` из Kotlin `V2Colors.kt`.
class V2Colors {
  V2Colors._();

  static const Color background = Color(0xFF0A0A0A);
  static const Color surface = Color(0xFF1C1C1C);
  static const Color surfaceElevated = Color(0xFF222222);
  static const Color field = Color(0xFF2B2C31);
  static const Color outline = Color(0xFF262626);
  static const Color divider = Color(0xFF262626);

  static const Color textPrimary = Color(0xFFF2F2F2);
  static const Color textSecondary = Color(0xFF9A9DA3);
  static const Color textMuted = Color(0xFF666666);

  static const Color accent = Color(0xFFF2F2F2);
  static const Color onAccent = Color(0xFF0A0A0A);
  static const Color accentSoft = Color(0xFF252525);

  static const Color flower = Color(0xFF555555);
  static const Color contrast = Color(0xFFD9D9D9);
  static const Color onContrast = Color(0xFF0A0A0A);

  static const Color navSelected = Color(0xFF2B2C31);
  static const Color bottomSurface = Color(0xFF1C1C1C);
  static const Color terminal = Color(0xFF09090D);
  static const Color terminalText = Color(0xFFF2F2F2);
  static const Color terminalMuted = Color(0xFF666666);

  static const Color success = Color(0xFF4CC38A);
  static const Color warning = Color(0xFFF2B84B);
  static const Color error = Color(0xFFE5484D);
  static const Color dangerAction = Color(0xFF76252C);

  static const Color inkDark = Color(0xFF131317);
  static const Color inkDarkElevated = Color(0xFF1E1E24);
  static const Color onInkDark = Color(0xFFF3F3F7);
  static const Color onInkDarkSubtle = Color(0x1AFFFFFF);

  static const Color tagErrorBg = Color(0xFF281213);
  static const Color tagErrorText = Color(0xFFE56B6B);
  static const Color tagSuccessBg = Color(0xFF111F19);
  static const Color tagSuccessText = Color(0xFF5BC97A);
  static const Color tagInfoBg = Color(0xFF222226);
  static const Color tagInfoText = Color(0xFFD9D9D9);
  static const Color tagWarningBg = Color(0xFF241D10);
  static const Color tagWarningText = Color(0xFFF0B45C);
  static const Color tagCountBg = Color(0xFF26262B);
  static const Color tagCountText = Color(0xFFF2F2F2);
}

class V2Fonts {
  V2Fonts._();

  static const String display = 'Nunito';
  static const String body = 'Nunito';
  static const String version = 'TTTravelsNext';
  static const String accent = 'Syne';
  static const String unbounded = 'Unbounded';
  static const String mono = 'monospace';
}

class V2Sizes {
  V2Sizes._();

  static const double screenPadding = 16;
  static const double topBarHeight = 64;
  static const double bottomBarHeight = 60;
  static const double bottomBarMargin = 12;
  static const double rowHeight = 56;
  static const double fieldHeight = 54;
  static const double controlHeight = 48;
  static const double circleButton = 44;
  static const double circleButtonIcon = 22;
  static const double iconSmall = 16;
  static const double iconMedium = 20;
  static const double iconLarge = 24;
  static const double avatar = 42;
  static const double connectButton = 188;
  static const double versionBadge = 108;
  static const double contentMaxWidth = 640;
}

class V2Spacing {
  V2Spacing._();

  static const double xxs = 4;
  static const double xs = 6;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;
}

class V2Radii {
  V2Radii._();

  static const double field = 14;
  static const double row = 14;
  static const double card = 16;
  static const double hero = 16;
  static const double button = 14;
  static const double dialog = 22;
  static const double sheet = 24;
  static const double terminal = 26;
  static const double pill = 999;
}
