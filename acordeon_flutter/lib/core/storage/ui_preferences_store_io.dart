import 'dart:convert';
import 'dart:io';

File? _prefsFile() {
  if (Platform.environment.containsKey('FLUTTER_TEST')) return null;
  final baseDir =
      Platform.environment['APPDATA'] ??
      Platform.environment['LOCALAPPDATA'] ??
      Platform.environment['HOME'];
  if (baseDir == null || baseDir.isEmpty) return null;
  final sep = Platform.pathSeparator;
  return File('$baseDir${sep}AppCordeon${sep}ui_prefs.json');
}

/// Carga la visibilidad persistida de los acordeones A1 y A2.
({bool showDiapason1, bool showDiapason2})? loadAccordionVisibility() {
  try {
    final file = _prefsFile();
    if (file == null || !file.existsSync()) return null;
    final raw = file.readAsStringSync();
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return null;
    final a1 = decoded['showDiapason1'];
    final a2 = decoded['showDiapason2'];
    return (
      showDiapason1: a1 is bool ? a1 : true,
      showDiapason2: a2 is bool ? a2 : true,
    );
  } catch (_) {
    return null;
  }
}

/// Guarda en disco qué acordeones (A1 y/o A2) están visibles.
///
/// Preserva el resto de claves de preferencias (por ejemplo `themeMode`).
void saveAccordionVisibility({
  required bool showDiapason1,
  required bool showDiapason2,
}) {
  try {
    final file = _prefsFile();
    if (file == null) return;
    final prefs = _readPrefsMap(file);
    prefs['showDiapason1'] = showDiapason1;
    prefs['showDiapason2'] = showDiapason2;
    _writePrefsMap(file, prefs);
  } catch (_) {
    // Ignorar errores de E/S en entornos restringidos.
  }
}

/// Carga el modo de tema persistido (`light` | `dark` | `system`).
String? loadThemeMode() {
  try {
    final file = _prefsFile();
    if (file == null || !file.existsSync()) return null;
    final value = _readPrefsMap(file)['themeMode'];
    return value is String ? value : null;
  } catch (_) {
    return null;
  }
}

/// Guarda el modo de tema elegido por el usuario.
void saveThemeMode(String mode) {
  try {
    final file = _prefsFile();
    if (file == null) return;
    final prefs = _readPrefsMap(file);
    prefs['themeMode'] = mode;
    _writePrefsMap(file, prefs);
  } catch (_) {
    // Ignorar errores de E/S en entornos restringidos.
  }
}

Map<String, dynamic> _readPrefsMap(File file) {
  if (!file.existsSync()) return <String, dynamic>{};
  final raw = file.readAsStringSync();
  if (raw.trim().isEmpty) return <String, dynamic>{};
  final decoded = jsonDecode(raw);
  return decoded is Map<String, dynamic>
      ? Map<String, dynamic>.from(decoded)
      : <String, dynamic>{};
}

void _writePrefsMap(File file, Map<String, dynamic> prefs) {
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(jsonEncode(prefs));
}

File? _measuresFile() {
  if (Platform.environment.containsKey('FLUTTER_TEST')) return null;
  final baseDir =
      Platform.environment['APPDATA'] ??
      Platform.environment['LOCALAPPDATA'] ??
      Platform.environment['HOME'];
  if (baseDir == null || baseDir.isEmpty) return null;
  final sep = Platform.pathSeparator;
  return File('$baseDir${sep}AppCordeon${sep}persisted_measures.json');
}

/// Carga los compases persistidos de la última sesión.
String? loadPersistedMeasuresJson() {
  try {
    final file = _measuresFile();
    if (file == null || !file.existsSync()) return null;
    final raw = file.readAsStringSync();
    return raw.trim().isEmpty ? null : raw;
  } catch (_) {
    return null;
  }
}

/// Guarda en disco el JSON de compases y acordes actuales.
void savePersistedMeasuresJson(String jsonContent) {
  try {
    final file = _measuresFile();
    if (file == null) return;
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(jsonContent);
  } catch (_) {
    // Ignorar errores de E/S en entornos restringidos.
  }
}
