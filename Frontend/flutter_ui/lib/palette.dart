import 'package:flutter/material.dart';

class CsqttColors {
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

  const CsqttColors({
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

  static CsqttColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  static const dark = CsqttColors(
    background: Color(0xFF0A0A0A),
    surface: Color(0xFF1C1C1C),
    surfaceElevated: Color(0xFF222222),
    field: Color(0xFF2B2C31),
    outline: Color(0xFF262626),
    textPrimary: Color(0xFFF2F2F2),
    textSecondary: Color(0xFF9A9DA3),
    textMuted: Color(0xFF666666),
    accent: Color(0xFF5B9DF7),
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

  static const light = CsqttColors(
    background: Color(0xFFF2F2F2),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFE6E6E6),
    field: Color(0xFFEDEDED),
    outline: Color(0xFFD9D9D9),
    textPrimary: Color(0xFF0A0A0A),
    textSecondary: Color(0xFF555555),
    textMuted: Color(0xFF9A9DA3),
    accent: Color(0xFF5B9DF7),
    onAccent: Color(0xFF0A0A0A),
    accentSoft: Color(0xFFE3EEFC),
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
