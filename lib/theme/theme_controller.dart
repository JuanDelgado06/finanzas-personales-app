import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_theme.dart';
import 'web_theme_color_stub.dart'
    if (dart.library.js_interop) 'web_theme_color_web.dart';

/// Guarda la preferencia de tema (sistema / claro / oscuro), activa la paleta
/// correspondiente y reconstruye toda la UI cuando cambia.
class ThemeController extends ChangeNotifier with WidgetsBindingObserver {
  ThemeController._();
  static final ThemeController instance = ThemeController._();

  static const _prefsKey = 'theme_mode';

  ThemeMode _mode = ThemeMode.dark;
  ThemeMode get mode => _mode;

  bool get isDark {
    if (_mode == ThemeMode.system) {
      return WidgetsBinding.instance.platformDispatcher.platformBrightness ==
          Brightness.dark;
    }
    return _mode == ThemeMode.dark;
  }

  /// Se llama en `main()` antes de `runApp`.
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _mode = switch (prefs.getString(_prefsKey)) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };
    WidgetsBinding.instance.addObserver(this);
    _apply();
  }

  Future<void> setMode(ThemeMode mode) async {
    if (mode == _mode) return;
    _mode = mode;
    _apply();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, mode.name);
  }

  @override
  void didChangePlatformBrightness() {
    if (_mode == ThemeMode.system) _apply();
  }

  void _apply() {
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final changed = !identical(palette, appPalette);
    setAppPalette(palette);

    SystemChrome.setSystemUIOverlayStyle(
      palette.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
    );
    setWebThemeColor(palette.barBg.withValues(alpha: 1), palette.appBg);

    notifyListeners();
    if (changed) _rebuildAll();
  }

  /// Los colores se leen de getters globales, así que hay que forzar que
  /// todos los widgets (incluidos los que no dependen de Theme) se
  /// reconstruyan. Conserva el estado de cada pantalla.
  void _rebuildAll() {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return;
    void visit(Element el) {
      el.markNeedsBuild();
      el.visitChildren(visit);
    }

    root.visitChildren(visit);
  }
}
