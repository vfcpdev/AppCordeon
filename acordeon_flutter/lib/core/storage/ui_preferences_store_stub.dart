import 'package:web/web.dart' as web;

/// Adaptador stub para plataformas sin sistema de archivos local (Web).
/// Persiste el tema en `localStorage` para sobrevivir a recargas.
({bool showDiapason1, bool showDiapason2})? loadAccordionVisibility() => null;

void saveAccordionVisibility({
  required bool showDiapason1,
  required bool showDiapason2,
}) {}

const String _themeStorageKey = 'appcordeon_theme_mode';

String? loadThemeMode() {
  try {
    return web.window.localStorage.getItem(_themeStorageKey);
  } catch (_) {
    return null;
  }
}

void saveThemeMode(String mode) {
  try {
    web.window.localStorage.setItem(_themeStorageKey, mode);
  } catch (_) {
    // Ignorar errores de almacenamiento (modo privado, cuota, etc.).
  }
}

String? _sessionMeasuresJson;

String? loadPersistedMeasuresJson() => _sessionMeasuresJson;

void savePersistedMeasuresJson(String jsonContent) {
  _sessionMeasuresJson = jsonContent;
}
