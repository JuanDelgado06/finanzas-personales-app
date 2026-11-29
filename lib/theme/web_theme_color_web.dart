import 'dart:js_interop';
import 'dart:ui';

@JS('setAppThemeColor')
external void _setAppThemeColor(JSString bar, JSString background);

String _hex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// Actualiza `<meta name="theme-color">` y el fondo de la página para que la
/// barra de estado del navegador / PWA coincida con el tema de la app.
/// La función JS está definida en web/index.html.
void setWebThemeColor(Color bar, Color background) {
  try {
    _setAppThemeColor(_hex(bar).toJS, _hex(background).toJS);
  } catch (_) {
    // index.html sin la función: no es crítico.
  }
}
