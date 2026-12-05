/// Adaptador stub para plataformas sin sistema de archivos local (Web).
({bool showDiapason1, bool showDiapason2})? loadAccordionVisibility() => null;

void saveAccordionVisibility({
  required bool showDiapason1,
  required bool showDiapason2,
}) {}

String? _sessionMeasuresJson;

String? loadPersistedMeasuresJson() => _sessionMeasuresJson;

void savePersistedMeasuresJson(String jsonContent) {
  _sessionMeasuresJson = jsonContent;
}
