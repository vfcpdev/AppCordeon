import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'file_storage_interface.dart';

FileStorageService getFileStorageService() => FileStorageStub();

class FileStorageStub implements FileStorageService {
  @override
  Future<void> saveFile({required String fileName, required String content}) async {
    try {
      final bytes = utf8.encode(content);
      final lower = fileName.toLowerCase();
      final isMusicXml = lower.endsWith('.musicxml') || lower.endsWith('.xml');
      final dialogTitle = isMusicXml
          ? 'Guardar partitura en MusicXML'
          : 'Guardar compases en JSON';

      final outputUri = await FilePicker.saveFile(
        dialogTitle: dialogTitle,
        fileName: fileName,
        bytes: bytes,
      );

      if (outputUri != null && outputUri.scheme == 'file') {
        final outFile = File.fromUri(outputUri);
        if (!await outFile.exists() || await outFile.length() == 0) {
          await outFile.writeAsBytes(bytes, flush: true);
        }
      }
    } catch (_) {
      // Ignorar si el usuario cancela o no está soportado en la plataforma actual
    }
  }

  @override
  Future<String?> pickTextFile({List<String>? allowedExtensions}) async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: allowedExtensions ?? ['json'],
      );
      if (file == null) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;
      return utf8.decode(bytes);
    } catch (_) {
      return null;
    }
  }
}
