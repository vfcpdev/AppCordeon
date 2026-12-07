import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/theme/app_palette.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/di/providers.dart';
import '../../core/storage/compas_xml_store.dart';
import '../../domain/services/compas_xml_serializer.dart';
import '../controllers/accordion_controller.dart';
import 'score_viewer_dialog.dart';

/// Modal de gestión de compases abierto desde el botón de engranaje en Compás.
///
/// Permite:
/// 1. Guardar los compases actuales en formato XML en la carpeta de la aplicación
///    (`AppCordeon/compases_xml`) indicando el nombre del audio y la versión.
/// 2. Ver la lista de compases guardados, cargar cualquiera, abrir la partitura
///    vinculada al audio (`ScoreViewerDialog`) o eliminarlo.
/// 3. Importar un archivo externo `.xml` o `.json`.
class CompasLibraryDialog extends ConsumerStatefulWidget {
  const CompasLibraryDialog({super.key});

  @override
  ConsumerState<CompasLibraryDialog> createState() =>
      _CompasLibraryDialogState();
}

class _CompasLibraryDialogState extends ConsumerState<CompasLibraryDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _versionController;
  List<CompasXmlRecord> _items = const [];
  String _folderPath = '';
  String? _defaultFolderPath;
  String? _selectedFileName;
  double? _saveProgress;
  static const _kDefaultFolderKey = 'compas_default_folder_v1';

  Future<void> _pickDefaultFolder() async {
    final selected = await FilePicker.getDirectoryPath(
      dialogTitle: 'Seleccionar carpeta predeterminada de compases',
    );
    if (selected == null || selected.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kDefaultFolderKey, selected);
    if (!mounted) return;
    setState(() {
      _defaultFolderPath = selected;
      _folderPath = selected;
    });
    _setStatus('Carpeta predeterminada actualizada.');
  }
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    final state = ref.read(accordionSimulatorProvider);
    final rawAudio = state.loadedAudioFileName ?? '';
    final defaultName = rawAudio.isNotEmpty
        ? rawAudio.replaceFirst(RegExp(r'\.[^.]+$'), '')
        : 'Mi Compás';
    _nameController = TextEditingController(text: defaultName);
    _versionController = TextEditingController(text: 'v1');
    _refreshList();
    _loadDefaultFolder();
  }

  Future<void> _loadDefaultFolder() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_kDefaultFolderKey);
    if (saved != null && saved.isNotEmpty && mounted) {
      setState(() {
        _defaultFolderPath = saved;
        _folderPath = saved;
      });
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _versionController.dispose();
    super.dispose();
  }

  void _refreshList() {
    setState(() {
      _folderPath = getCompasXmlFolderPath();
      _items = listSavedCompasXml();
    });
  }

  void _setStatus(String msg, {bool isError = false}) {
    setState(() {
      _statusMessage = msg;
      _statusIsError = isError;
    });
  }

  Future<void> _handleSaveXml() async {
    if (_saveProgress != null) return;
    final state = ref.read(accordionSimulatorProvider);
    final hasRecordedChords = state.measures.any(
      (m) => m.beats.any((b) => b.chord.trim().isNotEmpty),
    );
    if (!hasRecordedChords) {
      _setStatus(
        'No hay compases con acordes registrados para guardar.',
        isError: true,
      );
      return;
    }

    final audioName = _nameController.text.trim();
    final version = _versionController.text.trim().isEmpty
        ? 'v1'
        : _versionController.text.trim();

    if (audioName.isEmpty) {
      _setStatus('Escribe un nombre para el audio / compás.', isError: true);
      return;
    }

    setState(() => _saveProgress = 0.15);
    await Future<void>.delayed(Duration.zero);

    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final xml = notifier.exportMeasuresToXml(
      audioName: audioName,
      version: version,
    );
    if (!mounted) return;
    setState(() => _saveProgress = 0.55);
    await Future<void>.delayed(Duration.zero);

    final saved = saveCompasXmlToAppFolder(
      audioName: audioName,
      version: version,
      xmlContent: xml,
    );
    if (!mounted) return;
    setState(() => _saveProgress = 0.85);
    await Future<void>.delayed(Duration.zero);

    if (saved != null) {
      _refreshList();
      if (!mounted) return;
      setState(() => _saveProgress = 1.0);
      await Future<void>.delayed(const Duration(milliseconds: 180));
      if (!mounted) return;
      setState(() => _saveProgress = null);
      _setStatus('Guardado "${saved.audioName}" (${saved.version}) en JSON.');
    } else {
      setState(() => _saveProgress = null);
      _setStatus('No se pudo guardar el archivo en disco.', isError: true);
    }
  }

  Future<void> _handleImportExternal() async {
    final storage = ref.read(fileStorageProvider);
    final content = await storage.pickTextFile(
      allowedExtensions: ['xml', 'json'],
    );
    if (!mounted || content == null || content.trim().isEmpty) return;

    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final trimmed = content.trimLeft();

    if (trimmed.startsWith('<')) {
      final parsed = notifier.loadMeasuresFromXml(content);
      if (parsed != null) {
        _setStatus(
          'Compases cargados desde XML: "${parsed.audioName}" (${parsed.version}).',
        );
      } else {
        _setStatus('El archivo XML no tiene un formato válido de compases.', isError: true);
      }
      return;
    }

    final ok = notifier.loadMeasuresFromJson(content);
    if (ok) {
      _setStatus('Compases restaurados exitosamente desde JSON.');
    } else {
      _setStatus('Error al importar: archivo JSON no válido.', isError: true);
    }
  }

  void _handleLoadItem(CompasXmlRecord item) {
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    notifier.deleteAllGridChords();
    final loaded = notifier.loadMeasuresFromXml(
      item.rawXml,
      fileName: item.fileName,
    );
    if (loaded != null) {
      _setStatus('Cargado "${item.audioName}" (${item.version}) en Compás.');
    } else {
      _setStatus('No se pudo cargar el archivo seleccionado.', isError: true);
    }
  }

  Future<void> _handleOpenScore(CompasXmlRecord item) async {
    final state = ref.read(accordionSimulatorProvider);
    final hasEmbedded =
        item.embeddedScoreXml != null && item.embeddedScoreXml!.trim().isNotEmpty;
    if (!hasEmbedded && state.audioReport == null) {
      _setStatus(
        'No hay partitura incrustada ni audio analizado cargado para "${item.audioName}".',
        isError: true,
      );
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (_) => ScoreViewerDialog(
        initialXml: hasEmbedded ? item.embeddedScoreXml : null,
      ),
    );
  }

  void _handleDeleteItem(CompasXmlRecord item) {
    final ok = deleteCompasXmlFromAppFolder(item.fileName);
    if (ok) {
      _refreshList();
      _setStatus('Eliminado "${item.audioName}" (${item.version}).');
    } else {
      _setStatus('No se pudo eliminar el archivo.', isError: true);
    }
  }

  String _formatDate(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = dt.year;
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$d/$m/$y $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(accordionSimulatorProvider);
    final linkedAudio = state.loadedAudioFileName;
    final hasRecordedChords = state.measures.any(
      (m) => m.beats.any((b) => b.chord.trim().isNotEmpty),
    );

    return Dialog(
      backgroundColor: context.palette.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 620),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Cabecera del modal
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: context.palette.tintBlue,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const FaIcon(
                      FontAwesomeIcons.gear,
                      size: 14,
                      color: Color(0xFF0284C7),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Guardar e Importar Compases (JSON)',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                            color: context.palette.textPrimary,
                          ),
                        ),
                        Text(
                          'Guarda versiones vinculadas al audio y abre su partitura',
                          style: TextStyle(
                            fontSize: 11,
                            color: context.palette.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: FaIcon(
                      FontAwesomeIcons.xmark,
                      size: 15,
                      color: context.palette.textMuted,
                    ),
                    tooltip: 'Cerrar',
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Ruta de carpeta XML de la app
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: context.palette.surfaceMuted,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: context.palette.borderSubtle),
                ),
                child: Row(
                  children: [
                    const FaIcon(
                      FontAwesomeIcons.folderOpen,
                      size: 11,
                      color: Color(0xFF0284C7),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _defaultFolderPath ?? _folderPath,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          fontFamily: 'monospace',
                          color: context.palette.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: _pickDefaultFolder,
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        child: Text(
                          _defaultFolderPath != null
                              ? 'Predeterminada'
                              : 'Cambiar carpeta',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Sección 1: Guardar en carpeta XML
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: context.palette.tintBlue,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: context.palette.tintBlueBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        FaIcon(
                          FontAwesomeIcons.floppyDisk,
                          size: 12,
                          color: context.palette.tintBlueText,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Guardar compases actuales',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: context.palette.tintBlueText,
                          ),
                        ),
                        const Spacer(),
                        if (linkedAudio != null && linkedAudio.isNotEmpty)
                          Flexible(
                            child: Text(
                              'Audio: $linkedAudio',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF0284C7),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            key: const ValueKey('compas_save_audio_name_field'),
                            controller: _nameController,
                            style: const TextStyle(fontSize: 12),
                            decoration: InputDecoration(
                              labelText: 'Nombre del audio / compás',
                              isDense: true,
                              filled: true,
                              fillColor: context.palette.surface,
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 9,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 1,
                          child: TextField(
                            key: const ValueKey('compas_save_version_field'),
                            controller: _versionController,
                            style: const TextStyle(fontSize: 12),
                            decoration: InputDecoration(
                              labelText: 'Versión',
                              hintText: 'v1',
                              isDense: true,
                              filled: true,
                              fillColor: context.palette.surface,
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 9,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Tooltip(
                          message: hasRecordedChords
                              ? 'Guardar compases en la carpeta XML de la app'
                              : 'Registra al menos un acorde en el grid de compases para guardar',
                          child: ElevatedButton.icon(
                            key: const ValueKey('compas_save_xml_confirm_btn'),
                            onPressed: (hasRecordedChords && _saveProgress == null)
                                ? _handleSaveXml
                                : null,
                            icon: const FaIcon(
                              FontAwesomeIcons.floppyDisk,
                              size: 12,
                            ),
                            label: const Text(
                              'Guardar',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0284C7),
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: context.palette.border,
                              disabledForegroundColor: context.palette.textMuted,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 11,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (_saveProgress != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: _saveProgress,
                          minHeight: 5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${(_saveProgress! * 100).round()}%',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: context.palette.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 10),

              // Sección 2: Barra de Importar + Título de Lista
              Row(
                children: [
                  Text(
                    'Compases guardados (${_items.length})',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: context.palette.textSecondary,
                    ),
                  ),
                  const Spacer(),
                  OutlinedButton.icon(
                    key: const ValueKey('compas_import_external_btn'),
                    onPressed: _handleImportExternal,
                    icon: const FaIcon(
                      FontAwesomeIcons.fileImport,
                      size: 11.5,
                    ),
                    label: const Text(
                      'Importar archivo (.xml / .json)',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF059669),
                      side: const BorderSide(color: Color(0xFF6EE7B7)),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Lista de items guardados
              Expanded(
                child: _items.isEmpty
                    ? Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: context.palette.surfaceMuted,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: context.palette.borderSubtle),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FaIcon(
                              FontAwesomeIcons.fileCode,
                              size: 24,
                              color: context.palette.textFaint,
                            ),
                            SizedBox(height: 8),
                            Text(
                              'Aún no hay compases XML guardados.',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: context.palette.textMuted,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Usa el formulario superior para guardar tu primera versión.',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: context.palette.textFaint,
                              ),
                            ),
                          ],
                        ),
                      )
                    : ListView.separated(
                        itemCount: _items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (context, idx) {
                          final item = _items[idx];
                          final hasScore =
                              (item.embeddedScoreXml != null &&
                                  item.embeddedScoreXml!.trim().isNotEmpty) ||
                              state.audioReport != null;
                          return Container(
                            key: ValueKey('saved_compas_item_${item.fileName}'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: _selectedFileName == item.fileName
                                  ? Theme.of(
                                      context,
                                    ).colorScheme.primary.withValues(alpha: 0.12)
                                  : context.palette.surfaceMuted,
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(
                                color: _selectedFileName == item.fileName
                                    ? Theme.of(context).colorScheme.primary
                                    : context.palette.border,
                                width: _selectedFileName == item.fileName
                                    ? 1.4
                                    : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(6),
                                    onTap: () {
                                      setState(() {
                                        _selectedFileName = item.fileName;
                                        _nameController.text = item.audioName;
                                        _versionController.text = item.version;
                                      });
                                    },
                                    child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              item.audioName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w800,
                                                color: context.palette.textPrimary,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 1.5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: context.palette.tintBlue,
                                              borderRadius:
                                                  BorderRadius.circular(5),
                                              border: Border.all(
                                                color: context.palette.tintBlueBorder,
                                              ),
                                            ),
                                            child: Text(
                                              item.version,
                                              style: TextStyle(
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w800,
                                                color: context.palette.tintBlueText,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '${item.measureCount} compases · ${item.chordCount} acordes · ${item.bpm.round()} BPM · ${_formatDate(item.savedAt)}',
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: context.palette.textMuted,
                                        ),
                                      ),
                                      if (item.linkedAudioFile.isNotEmpty)
                                        Text(
                                          'Vinculado a: ${item.linkedAudioFile}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFF059669),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                ),
                                const SizedBox(width: 6),
                                Tooltip(
                                  message: 'Cargar en Compás',
                                  child: IconButton(
                                    onPressed: () => _handleLoadItem(item),
                                    icon: const FaIcon(
                                      FontAwesomeIcons.fileImport,
                                      size: 13,
                                      color: Color(0xFF059669),
                                    ),
                                    constraints: const BoxConstraints(
                                      minWidth: 32,
                                      minHeight: 32,
                                    ),
                                    padding: EdgeInsets.zero,
                                  ),
                                ),
                                Tooltip(
                                  message: hasScore
                                      ? 'Ver partitura vinculada'
                                      : 'Sin partitura disponible (analiza el audio primero)',
                                  child: IconButton(
                                    onPressed: () => _handleOpenScore(item),
                                    icon: FaIcon(
                                      FontAwesomeIcons.music,
                                      size: 13,
                                      color: hasScore
                                          ? const Color(0xFF7C3AED)
                                          : context.palette.border,
                                    ),
                                    constraints: const BoxConstraints(
                                      minWidth: 32,
                                      minHeight: 32,
                                    ),
                                    padding: EdgeInsets.zero,
                                  ),
                                ),
                                Tooltip(
                                  message: 'Eliminar archivo XML',
                                  child: IconButton(
                                    onPressed: () => _handleDeleteItem(item),
                                    icon: const FaIcon(
                                      FontAwesomeIcons.trashCan,
                                      size: 13,
                                      color: Color(0xFFDC2626),
                                    ),
                                    constraints: const BoxConstraints(
                                      minWidth: 32,
                                      minHeight: 32,
                                    ),
                                    padding: EdgeInsets.zero,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),

              if (_statusMessage != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: _statusIsError
                        ? context.palette.tintRed
                        : context.palette.tintGreen,
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(
                      color: _statusIsError
                          ? context.palette.tintRedBorder
                          : context.palette.tintGreenBorder,
                    ),
                  ),
                  child: Text(
                    _statusMessage!,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: _statusIsError
                          ? context.palette.tintRedText
                          : context.palette.tintGreenText,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}