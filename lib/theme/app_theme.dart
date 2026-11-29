import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Paleta de colores de la app. Hay una oscura y una clara; la activa la
/// decide [ThemeController] (ver theme_controller.dart).
class AppPalette {
  final Brightness brightness;
  final Color appBg;
  final Color surface;
  final Color surfaceSoft;
  final Color surfaceHover;
  final Color line;
  final Color lineSoft;
  final Color textMain;
  final Color textSoft;
  final Color accent;
  final Color danger;
  final Color success;
  final Color warning;
  final Color saving;

  /// Fondo de AppBar y barra de navegación inferior.
  final Color barBg;

  /// Color base para brillos/velos sutiles sobre superficies (se usa con
  /// alpha bajo): blanco en oscuro, negro en claro.
  final Color overlay;

  /// Sombras de tarjetas.
  final Color shadow;

  /// Degradado de las tarjetas grandes (resumen / balance).
  final List<Color> heroGradient;

  /// Degradado de [cardDecoration].
  final List<Color> cardGradient;

  const AppPalette({
    required this.brightness,
    required this.appBg,
    required this.surface,
    required this.surfaceSoft,
    required this.surfaceHover,
    required this.line,
    required this.lineSoft,
    required this.textMain,
    required this.textSoft,
    required this.accent,
    required this.danger,
    required this.success,
    required this.warning,
    required this.saving,
    required this.barBg,
    required this.overlay,
    required this.shadow,
    required this.heroGradient,
    required this.cardGradient,
  });

  bool get isDark => brightness == Brightness.dark;

  static const AppPalette dark = AppPalette(
    brightness: Brightness.dark,
    appBg: Color(0xFF080808),
    surface: Color(0xFF111111),
    surfaceSoft: Color(0xFF181818),
    surfaceHover: Color(0xFF202020),
    line: Color(0x1AFFFFFF),
    lineSoft: Color(0x0FFFFFFF),
    textMain: Color(0xFFE6EDF7),
    textSoft: Color(0xFFA8B5C4),
    accent: Color(0xFF00D37F),
    danger: Color(0xFFFF4D6A),
    success: Color(0xFF00D37F),
    warning: Color(0xFFA78BFA),
    saving: Color(0xFF38BDF8),
    barBg: Color(0xFA050910),
    overlay: Color(0xFFFFFFFF),
    shadow: Color(0xFF000000),
    heroGradient: [Color(0xFF111111), Color(0xFF0A1220), Color(0xFF090F1A)],
    cardGradient: [Color(0xF010192B), Color(0xF0090E1A)],
  );

  static const AppPalette light = AppPalette(
    brightness: Brightness.light,
    appBg: Color(0xFFF4F6F9),
    surface: Color(0xFFFFFFFF),
    surfaceSoft: Color(0xFFF0F2F5),
    surfaceHover: Color(0xFFE7EAEF),
    line: Color(0x1F0B1220),
    lineSoft: Color(0x140B1220),
    textMain: Color(0xFF111827),
    textSoft: Color(0xFF5B6675),
    accent: Color(0xFF00A86B),
    danger: Color(0xFFE11D48),
    success: Color(0xFF00A86B),
    warning: Color(0xFF7C3AED),
    saving: Color(0xFF0284C7),
    barBg: Color(0xF7FFFFFF),
    overlay: Color(0xFF0B1220),
    shadow: Color(0x660B1220),
    heroGradient: [Color(0xFFFFFFFF), Color(0xFFF5F8FC), Color(0xFFEEF3F9)],
    cardGradient: [Color(0xFFFFFFFF), Color(0xFFF7F9FC)],
  );
}

AppPalette _palette = AppPalette.dark;

/// Paleta activa.
AppPalette get appPalette => _palette;

/// Solo debe llamarlo [ThemeController].
void setAppPalette(AppPalette p) => _palette = p;

// Accesos cortos usados por toda la UI. Son getters (no const) para que
// cambien con el tema activo.
Color get kAppBg => _palette.appBg;
Color get kSurface => _palette.surface;
Color get kSurfaceSoft => _palette.surfaceSoft;
Color get kSurfaceHover => _palette.surfaceHover;
Color get kLine => _palette.line;
Color get kLineSoft => _palette.lineSoft;
Color get kTextMain => _palette.textMain;
Color get kTextSoft => _palette.textSoft;
Color get kAccent => _palette.accent;
Color get kDanger => _palette.danger;
Color get kSuccess => _palette.success;
Color get kWarning => _palette.warning;
Color get kSaving => _palette.saving;
Color get kBarBg => _palette.barBg;
Color get kOverlay => _palette.overlay;
Color get kShadow => _palette.shadow;

ThemeData buildAppTheme() {
  final p = _palette;
  final scheme = p.isDark
      ? ColorScheme.dark(primary: p.accent, surface: p.surface, error: p.danger)
      : ColorScheme.light(
          primary: p.accent,
          surface: p.surface,
          error: p.danger,
          onSurface: p.textMain,
        );
  return ThemeData(
    useMaterial3: true,
    brightness: p.brightness,
    scaffoldBackgroundColor: p.appBg,
    colorScheme: scheme,
    appBarTheme: AppBarTheme(
      backgroundColor: p.barBg,
      foregroundColor: p.textMain,
      surfaceTintColor: Colors.transparent,
      systemOverlayStyle: p.isDark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
    ),
    textTheme: TextTheme(
      bodyMedium: TextStyle(color: p.textMain, fontFamily: 'Inter'),
      bodySmall: TextStyle(color: p.textSoft, fontFamily: 'Inter'),
      titleMedium: TextStyle(color: p.textMain, fontWeight: FontWeight.w600, fontFamily: 'Inter'),
      titleLarge: TextStyle(color: p.textMain, fontWeight: FontWeight.w700, fontFamily: 'Inter'),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.overlay.withValues(alpha: p.isDark ? 0.05 : 0.04),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: p.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: p.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: p.accent, width: 1.5),
      ),
      hintStyle: TextStyle(color: p.textSoft),
    ),
    bottomNavigationBarTheme: BottomNavigationBarThemeData(
      backgroundColor: p.barBg,
      selectedItemColor: p.textMain,
      unselectedItemColor: p.textSoft,
      type: BottomNavigationBarType.fixed,
    ),
    cardTheme: CardThemeData(
      color: p.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: p.lineSoft),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: p.surface),
    dialogTheme: DialogThemeData(backgroundColor: p.surface),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: p.accent,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
      ),
    ),
  );
}

// Shared card decoration
BoxDecoration cardDecoration({Color? borderColor}) => BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: _palette.cardGradient,
      ),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: borderColor ?? kLineSoft),
    );

// Currency formatter
String formatCurrency(double value) {
  if (value.abs() >= 1000000) {
    return '\$${(value / 1000000).toStringAsFixed(1)}M';
  }
  if (value.abs() >= 1000) {
    return '\$${(value / 1000).toStringAsFixed(0)}K';
  }
  return '\$${value.toStringAsFixed(0)}';
}

String formatCurrencyFull(double value) {
  final abs = value.abs();
  final formatted = abs.toStringAsFixed(0).replaceAllMapped(
        RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
        (m) => '${m[1]}.',
      );
  return value < 0 ? '-\$$formatted' : '\$$formatted';
}
