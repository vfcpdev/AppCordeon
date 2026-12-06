import 'dart:io';
import '../../domain/services/compas_xml_serializer.dart';

/// Devuelve la carpeta dedicada de la aplicación para guardar compases en XML
/// (`<APPDATA>/AppCordeon/compases_xml`) y la crea si aún no existe.
Directory? _resolveCompasDir() {
  if (Platform.environment.containsKey('FLUTTER_TEST')) return null;
  final baseDir =
      Platform.environment['APPDATA'] ??
      Platform.environment['LOCALAPPDATA'] ??
      Platform.environment['HOME'];
  if (baseDir == null || baseDir.isEmpty) return null;
  final sep = Platform.pathSeparator;
  final dir = Directory('$baseDir${sep}AppCordeon${sep}compases_xml');
  if (!dir.existsSync()) {
    dir.createSync(recursive: true);
  }
  return dir;
}

/// Ruta legible de la carpeta de compases XML de la aplicación.
String getCompasXmlFolderPath() {
  try {
    final dir = _resolveCompasDir();
    return dir?.path ?? 'AppCordeon/compases_xml';
  } catch (_) {
    return 'AppCordeon/compases_xml';
  }
}

/// Lista todos los archivos XML de compases guardados en la carpeta de la app.
List<CompasXmlRecord> listSavedCompasXml() {
  try {
    final dir = _resolveCompasDir();
    if (dir == null || !dir.existsSync()) return const [];
    final records = <CompasXmlRecord>[];
    for (final entity in dir.listSync()) {
      if (entity is! File) continue;
      final lowerPath = entity.path.toLowerCase();
      if (!lowerPath.endsWith('.json') && !lowerPath.endsWith('.xml')) continue;
      final name = entity.uri.pathSegments.isNotEmpty
          ? entity.uri.pathSegments.last
          : entity.path.split(Platform.pathSeparator).last;
      try {
        final content = entity.readAsStringSync();
        final parsed = CompasXmlSerializer.parse(content, fileName: name);
        if (parsed != null) records.add(parsed);
      } catch (_) {
        // Ignora archivos corruptos o ajenos.
      }
    }
    records.sort((a, b) => b.savedAt.compareTo(a.savedAt));
    return records;
  } catch (_) {
    return const [];
  }
}

/// Guarda un archivo XML de compases en la carpeta de la aplicación.
CompasXmlRecord? saveCompasXmlToAppFolder({
  required String audioName,
  required String version,
  required String xmlContent,
}) {
  try {
    final dir = _resolveCompasDir();
    if (dir == null) return null;
    final rawFileName = CompasXmlSerializer.buildSafeFileName(audioName, version);
    final fileName = rawFileName.replaceFirst(
      RegExp(r'\.xml$', caseSensitive: false),
      '.json',
    );
    final file = File('${dir.path}${Platform.pathSeparator}$fileName');
    file.writeAsStringSync(xmlContent);
    return CompasXmlSerializer.parse(xmlContent, fileName: fileName);
  } catch (_) {
    return null;
  }
}

/// Elimina un archivo XML guardado de la carpeta de la aplicación.
bool deleteCompasXmlFromAppFolder(String fileName) {
  try {
    final dir = _resolveCompasDir();
    if (dir == null) return false;
    final file = File('${dir.path}${Platform.pathSeparator}$fileName');
    if (file.existsSync()) {
      file.deleteSync();
      return true;
    }
    return false;
  } catch (_) {
    return false;
  }
}
