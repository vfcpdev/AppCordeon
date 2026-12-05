/// Adaptador stub para plataformas sin sistema de archivos local (Web).
({bool showDiapason1, bool showDiapason2})? loadAccordionVisibility() => null;

void saveAccordionVisibility({
  required bool showDiapason1,
  required bool showDiapason2,
}) {}

String? _sessionThemeMode;

/// Adaptador stub: recuerda el tema solo durante la sesión en memoria.
String? loadThemeMode() => _sessionThemeMode;

void saveThemeMode(String mode) {
  _sessionThemeMode = mode;
}

String? _sessionMeasuresJson;

String? loadPersistedMeasuresJson() => _sessionMeasuresJson;

void savePersistedMeasuresJson(String jsonContent) {
  _sessionMeasuresJson = jsonContent;
}
