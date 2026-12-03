import '../../domain/services/compas_xml_serializer.dart';

final Map<String, String> _memoryXmlStore = <String, String>{};

/// Ruta descriptiva en entornos sin sistema de archivos local (Web / tests).
String getCompasXmlFolderPath() => 'AppCordeon/compases_xml (sesión local)';

/// Lista los compases XML guardados en la sesión actual.
List<CompasXmlRecord> listSavedCompasXml() {
  final records = <CompasXmlRecord>[];
  for (final entry in _memoryXmlStore.entries) {
    final parsed = CompasXmlSerializer.parse(entry.value, fileName: entry.key);
    if (parsed != null) records.add(parsed);
  }
  records.sort((a, b) => b.savedAt.compareTo(a.savedAt));
  return records;
}

/// Guarda un archivo XML en memoria para Web / tests.
CompasXmlRecord? saveCompasXmlToAppFolder({
  required String audioName,
  required String version,
  required String xmlContent,
}) {
  final fileName = CompasXmlSerializer.buildSafeFileName(audioName, version);
  _memoryXmlStore[fileName] = xmlContent;
  return CompasXmlSerializer.parse(xmlContent, fileName: fileName);
}

/// Elimina un archivo XML de la sesión actual.
bool deleteCompasXmlFromAppFolder(String fileName) {
  return _memoryXmlStore.remove(fileName) != null;
}
