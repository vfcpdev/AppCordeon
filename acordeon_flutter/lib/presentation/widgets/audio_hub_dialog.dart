import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/theme/app_palette.dart';
import '../controllers/accordion_controller.dart';
import 'edit_audio_key_bpm_dialog.dart';
import 'compas_library_dialog.dart';
import 'floating_timeline_compas_widget.dart';
import 'mic_capture_dialog.dart';
import 'score_viewer_dialog.dart';
import 'tuning_picker_dialog.dart';

class AudioHubDialog extends ConsumerStatefulWidget {
  final int initialAccordion;

  const AudioHubDialog({super.key, this.initialAccordion = 1});

  static Future<void> show(BuildContext context, {int initialAccordion = 1}) {
    return showDialog<void>(
      context: context,
      builder: (_) => AudioHubDialog(initialAccordion: initialAccordion),
    );
  }

  @override
  ConsumerState<AudioHubDialog> createState() => _AudioHubDialogState();
}

class _AudioHubDialogState extends ConsumerState<AudioHubDialog> {
  late int _targetAccordion = widget.initialAccordion == 2 ? 2 : 1;
  int _selectedTab = 0;
  bool _analyzeBpm = true;
  bool _analyzeKey = true;
  bool _scanEnabled = true;
  List<File> _appPlaylist = [];
  File? _selectedBankFile;

  static const _kBankPlaylistKey = 'audio_bank_playlist_v1';

  /// Tripla de Hoare:
  /// - Precondición {P}: Al abrir el Centro de Audio, puede existir una lista explícita guardada en SharedPreferences.
  /// - Ejecución {C}: Carga solo las rutas explícitamente vinculadas (sin escanear archivos huérfanos en `audio_playlist`).
  /// - Poscondición {Q}: `_appPlaylist` refleja exactamente las pistas persistidas por el usuario.
  @override
  void initState() {
    super.initState();
    _appPlaylist = [];
    _scanEnabled = ref.read(accordionSimulatorProvider).isAutoChordScanOnLoadEnabled;
    _loadPersistedBank();
  }

  Future<void> _loadPersistedBank() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final paths = prefs.getStringList(_kBankPlaylistKey) ?? const [];
      final files = paths.map((p) => File(p)).where((f) => f.existsSync()).toList();
      if (mounted) setState(() => _appPlaylist = files);
    } catch (_) {}
  }

  Future<void> _savePersistedBank() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _kBankPlaylistKey,
        _appPlaylist.map((f) => f.path).toList(),
      );
    } catch (_) {}
  }

  void _loadBytesForTargetAccordion(
    AccordionSimulatorNotifier notifier,
    dynamic bytes,
    String fileName,
  ) {
    if (_targetAccordion == 2) {
      notifier.loadAudioBytes2(bytes, fileName);
    } else {
      notifier.loadAudioBytes(bytes, fileName);
    }
  }

  Directory _playlistDir() {
    final dir = Directory(
      '${Directory.current.path}${Platform.pathSeparator}audio_playlist',
    );
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final state = ref.watch(accordionSimulatorProvider);
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final hasAudio = state.loadedAudioFileName != null;

    return Dialog(
      backgroundColor: palette.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1066, maxHeight: 824),
        child: DefaultTabController(
          length: 3,
          child: Column(
            children: [
              // Barra principal con título y botón Analizar
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
                decoration: BoxDecoration(
                  color: palette.surfaceMuted,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(14),
                  ),
                  border: Border(bottom: BorderSide(color: palette.borderSubtle)),
                ),
                child: Row(
                  children: [
                    FaIcon(
                      FontAwesomeIcons.music,
                      size: 15,
                      color: palette.tintBlueText,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Row(
                        children: [
                          Text(
                            'Centro de Audio',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w900,
                              color: palette.textPrimary,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              color: palette.surfaceSunken,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: palette.borderSubtle),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (final acc in const [1, 2])
                                  InkWell(
                                    key: ValueKey('audio_hub_tab_$acc'),
                                    onTap: () => setState(
                                      () => _targetAccordion = acc,
                                    ),
                                    borderRadius: BorderRadius.circular(6),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _targetAccordion == acc
                                            ? (acc == 1
                                                ? const Color(0xFF0284C7)
                                                : const Color(0xFF0D9488))
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        'Acordeón $acc',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: _targetAccordion == acc
                                              ? Colors.white
                                              : palette.textSecondary,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: FaIcon(
                        FontAwesomeIcons.xmark,
                        size: 14,
                        color: palette.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              // Barra de opciones: Subir Audio y Micrófono a la izquierda; BPM, Tono y Analizar a la derecha
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: palette.surfaceSunken,
                  border: Border(bottom: BorderSide(color: palette.borderSubtle)),
                ),
                child: Row(
                  children: [
                    _HubOptionSquareBtn(
                      icon: FontAwesomeIcons.cloudArrowUp,
                      title: 'Subir',
                      subtitle: '',
                      active: _selectedTab == 0,
                      activeBg: palette.tintBlue,
                      activeBorder: const Color(0xFF0284C7),
                      activeText: palette.tintBlueText,
                      onTap: () => setState(() => _selectedTab = 0),
                    ),
                    const SizedBox(width: 8),
                    _HubOptionSquareBtn(
                      icon: FontAwesomeIcons.microphone,
                      title: 'Mic',
                      subtitle: '',
                      active: _selectedTab == 1,
                      activeBg: palette.tintBlue,
                      activeBorder: const Color(0xFF0284C7),
                      activeText: palette.tintBlueText,
                      onTap: () => setState(() => _selectedTab = 1),
                    ),
                    const SizedBox(width: 8),
                    _HubOptionSquareBtn(
                      icon: FontAwesomeIcons.chartLine,
                      title: 'Análisis',
                      subtitle: '',
                      active: _selectedTab == 2,
                      activeBg: palette.tintBlue,
                      activeBorder: const Color(0xFF0284C7),
                      activeText: palette.tintBlueText,
                      onTap: () => setState(() => _selectedTab = 2),
                    ),
                    const Spacer(),
                    _HubOptionSquareBtn(
                      icon: FontAwesomeIcons.eye,
                      title: 'Partitura',
                      subtitle: '',
                      active: hasAudio,
                      activeBg: palette.tintBlue,
                      activeBorder: const Color(0xFF0284C7),
                      activeText: palette.tintBlueText,
                      onTap: hasAudio
                          ? () => showDialog<void>(
                                context: context,
                                builder: (_) => const ScoreViewerDialog(),
                              )
                          : null,
                    ),
                    const SizedBox(width: 8),
                    _HubOptionSquareBtn(
                      icon: FontAwesomeIcons.floppyDisk,
                      title: 'Guardar',
                      subtitle: '',
                      active: hasAudio,
                      activeBg: palette.tintPurple,
                      activeBorder: const Color(0xFF9333EA),
                      activeText: palette.tintPurpleText,
                      onTap: hasAudio
                          ? () => showDialog<void>(
                                context: context,
                                builder: (_) => const CompasLibraryDialog(),
                              )
                          : null,
                    ),
                    const SizedBox(width: 8),
                    _HubOptionSquareBtn(
                      icon: FontAwesomeIcons.gaugeHigh,
                      title: 'BPM',
                      subtitle: '',
                      active: _analyzeBpm,
                      activeBg: palette.tintBlue,
                      activeBorder: const Color(0xFF0284C7),
                      activeText: palette.tintBlueText,
                      onTap: () => setState(() => _analyzeBpm = !_analyzeBpm),
                    ),
                    const SizedBox(width: 8),
                    _HubOptionSquareBtn(
                      icon: FontAwesomeIcons.music,
                      title: 'Tono',
                      subtitle: '',
                      active: _analyzeKey,
                      activeBg: palette.tintGreen,
                      activeBorder: const Color(0xFF16A34A),
                      activeText: palette.tintGreenText,
                      onTap: () => setState(() => _analyzeKey = !_analyzeKey),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Columna izquierda: Banco de Pistas (arriba, con scroll) + Cards apilados (debajo)
                      SizedBox(
                        width: 260,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: palette.surfaceMuted,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: palette.borderSubtle),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Banco de Pistas (${_appPlaylist.length})',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                        color: palette.textPrimary,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Agregar pista al banco',
                                    onPressed: () async {
                                      final picked = await FilePicker.pickFiles(
                                        type: FileType.custom,
                                        allowedExtensions: const ['mp3', 'wav'],
                                      );
                                      final path = picked.isNotEmpty
                                          ? picked.first.path
                                          : null;
                                      if (path == null) return;
                                      final src = File(path);
                                      if (!src.existsSync()) return;
                                      final dest = File(
                                        '${_playlistDir().path}${Platform.pathSeparator}${src.uri.pathSegments.last}',
                                      );
                                      await src.copy(dest.path);
                                      final bytes = await dest.readAsBytes();
                                      if (_targetAccordion == 1) {
                                        notifier.deleteAllGridChords();
                                        notifier.clearAudioReport();
                                        notifier.activeSavedAnalysisId = null;
                                      }
                                      _loadBytesForTargetAccordion(
                                        notifier,
                                        bytes,
                                        dest.uri.pathSegments.last,
                                      );
                                      setState(() {
                                        _selectedBankFile = dest;
                                        if (!_appPlaylist.any(
                                          (e) => e.path == dest.path,
                                        )) {
                                          _appPlaylist.insert(0, dest);
                                        }
                                      });
                                      _savePersistedBank();
                                    },
                                    icon: const FaIcon(
                                      FontAwesomeIcons.plus,
                                      size: 12,
                                    ),
                                  ),
                                  if (_selectedBankFile != null || hasAudio)
                                    IconButton(
                                      tooltip: 'Quitar pista seleccionada',
                                      onPressed: () {
                                        notifier.clearAudioReport();
                                        setState(() => _selectedBankFile = null);
                                      },
                                      icon: const FaIcon(
                                        FontAwesomeIcons.minus,
                                        size: 12,
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Expanded(
                                child: _appPlaylist.isEmpty
                                    ? Center(
                                        child: Text(
                                          'Sin pistas.\nUsa "+" para agregar MP3 o WAV.',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: palette.textMuted,
                                          ),
                                        ),
                                      )
                                    : ListView.separated(
                                        itemCount: _appPlaylist.length,
                                        separatorBuilder: (_, _) =>
                                            const SizedBox(height: 5),
                                        itemBuilder: (_, idx) {
                                          final f = _appPlaylist[idx];
                                          final name = f.uri.pathSegments.last;
                                          final isSel =
                                              _selectedBankFile?.path == f.path;
                                          final isAnalyzed =
                                              state.audioReport != null &&
                                                  state.loadedAudioFileName ==
                                                      name;
                                          return InkWell(
                                            onTap: () async {
                                              setState(
                                                () => _selectedBankFile = f,
                                              );
                                              final bytes =
                                                  await f.readAsBytes();
                                              _loadBytesForTargetAccordion(
                                                notifier,
                                                bytes,
                                                name,
                                              );
                                            },
                                            borderRadius:
                                                BorderRadius.circular(7),
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 7,
                                              ),
                                              decoration: BoxDecoration(
                                                color: isSel
                                                    ? palette.tintBlue
                                                    : palette.surface,
                                                borderRadius:
                                                    BorderRadius.circular(7),
                                                border: Border.all(
                                                  color: isSel
                                                      ? const Color(0xFF0284C7)
                                                      : palette.borderSubtle,
                                                ),
                                              ),
                                              child: Row(
                                                children: [
                                                  FaIcon(
                                                    name.toLowerCase().startsWith('mic_')
                                                        ? FontAwesomeIcons.microphone
                                                        : FontAwesomeIcons.music,
                                                    size: 11,
                                                    color: palette.tintBlueText,
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Expanded(
                                                    child: Text(
                                                      name,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight: isSel
                                                            ? FontWeight.w800
                                                            : FontWeight.w600,
                                                        color:
                                                            palette.textPrimary,
                                                      ),
                                                    ),
                                                  ),
                                                  if (!isAnalyzed)
                                                    InkWell(
                                                      onTap: () async {
                                                        setState(() {
                                                          _selectedBankFile = f;
                                                          _selectedTab = 2;
                                                        });
                                                        final bytes = await f
                                                            .readAsBytes();
                                                        _loadBytesForTargetAccordion(
                                                          notifier,
                                                          bytes,
                                                          name,
                                                        );
                                                        await notifier
                                                            .analyzeLoadedAudio(
                                                          analyzeBpm:
                                                              _analyzeBpm,
                                                          analyzeChords:
                                                              _analyzeKey,
                                                        );
                                                      },
                                                      child: Text(
                                                        'Sin analizar',
                                                        style: TextStyle(
                                                          fontSize: 9.5,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: palette
                                                              .tintBlueText,
                                                        ),
                                                      ),
                                                    ),
                                                  const SizedBox(width: 6),
                                                  Tooltip(
                                                    message: 'Quitar de la lista',
                                                    child: InkWell(
                                                      onTap: () {
                                                        if (state.loadedAudioFileName ==
                                                                name ||
                                                            _selectedBankFile
                                                                    ?.path ==
                                                                f.path) {
                                                          notifier
                                                              .clearAudioReport();
                                                        }
                                                        setState(() {
                                                          _appPlaylist.removeAt(
                                                            idx,
                                                          );
                                                          if (_selectedBankFile
                                                                  ?.path ==
                                                              f.path) {
                                                            _selectedBankFile =
                                                                null;
                                                          }
                                                        });
                                                        _savePersistedBank();
                                                      },
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            4,
                                                          ),
                                                      child: Padding(
                                                        padding:
                                                            const EdgeInsets.all(
                                                              4,
                                                            ),
                                                        child: FaIcon(
                                                          FontAwesomeIcons
                                                              .trash,
                                                          size: 10.5,
                                                          color: palette
                                                              .tintRedText,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (state.audioReport != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: palette.surfaceMuted,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: palette.borderSubtle),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'TONALIDAD DETECTADA',
                                      style: TextStyle(
                                        fontSize: 8.5,
                                        fontWeight: FontWeight.w800,
                                        color: palette.tintBlueText,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'BPM: ${state.audioReport!.bpm.round()} · Tonalidad: ${state.audioReport!.mainKey.keyNameLat}',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w900,
                                        color: palette.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Cambiar tono y BPM del audio',
                                onPressed: state.audioReport == null
                                    ? null
                                    : () => showDialog(
                                          context: context,
                                          builder: (_) => EditAudioKeyBpmDialog(
                                            report: state.audioReport!,
                                          ),
                                        ),
                                icon: FaIcon(
                                  FontAwesomeIcons.pen,
                                  size: 11,
                                  color: palette.tintBlueText,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: palette.tintAmber,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: const Color(0xFFD97706),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Afinación Recomendada',
                                      style: TextStyle(
                                        fontSize: 8.5,
                                        fontWeight: FontWeight.w800,
                                        color: palette.tintAmberText,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      state.tuning1.name,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w900,
                                        color: palette.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Cambiar afinación de acordeón',
                                onPressed: () => showTuningPickerDialog(
                                  context: context,
                                  currentTuning: state.tuning1,
                                  onTuningChanged: (t) {
                                    if (t != null) notifier.setTuning1(t);
                                  },
                                ),
                                icon: FaIcon(
                                  FontAwesomeIcons.pen,
                                  size: 11,
                                  color: palette.tintAmberText,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                      const SizedBox(width: 12),
                      // Área derecha según pestaña seleccionada
                      Expanded(
                        child: _selectedTab == 0
                            ? Center(
                                child: Text(
                                  _selectedBankFile != null
                                      ? 'Pista seleccionada:\n${_selectedBankFile!.uri.pathSegments.last}'
                                      : 'Selecciona o agrega una pista en el Banco de Pistas.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: palette.textSecondary,
                                  ),
                                ),
                              )
                            : (_selectedTab == 1
                                ? const MicCaptureDialog(embedded: true)
                                : Stack(
                                    children: [
                                    const FloatingTimelineCompasWidget(
                                      isEmbedded: true,
                                    ),
                                      Positioned(
                                        top: 6,
                                        left: 165,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            _HubOptionSquareBtn(
                                              key: const ValueKey(
                                                'analysis_reanalyze_btn',
                                              ),
                                              icon: FontAwesomeIcons.arrowsRotate,
                                              title: 'Escanear',
                                              subtitle: '',
                                              active: _scanEnabled,
                                              activeBg: const Color(0xFF0284C7),
                                              activeBorder:
                                                  const Color(0xFF0284C7),
                                              activeText: palette.onSolidAccent,
                                              onTap: () {
                                                final next = !_scanEnabled;
                                                setState(() => _scanEnabled = next);
                                                // Sincroniza el estado global de auto-detección al cargar.
                                                if (next != state.isAutoChordScanOnLoadEnabled) {
                                                  notifier.toggleAutoChordScanOnLoad();
                                                }
                                              },
                                            ),
                                            const SizedBox(width: 6),
                                            _HubOptionSquareBtn(
                                              key: const ValueKey(
                                                'analysis_open_audio_btn',
                                              ),
                                              icon: FontAwesomeIcons.folderOpen,
                                              title: 'Abrir',
                                              subtitle: '',
                                              active: true,
                                              activeBg: palette.tintGreen,
                                              activeBorder:
                                                  const Color(0xFF16A34A),
                                              activeText: palette.tintGreenText,
                                              onTap: () async {
                                                if (_selectedBankFile != null) {
                                                  final bytes =
                                                      await _selectedBankFile!
                                                          .readAsBytes();
                                                  _loadBytesForTargetAccordion(
                                                    notifier,
                                                    bytes,
                                                    _selectedBankFile!
                                                        .uri
                                                        .pathSegments
                                                        .last,
                                                  );
                                                }
                                                if (_scanEnabled) {
                                                  await notifier
                                                      .analyzeLoadedAudio(
                                                    analyzeBpm: _analyzeBpm,
                                                    analyzeChords: _analyzeKey,
                                                  );
                                                }
                                                if (context.mounted) {
                                                  Navigator.of(context).pop();
                                                }
                                              },
                                            ),
                                            if (state.audioReport != null) ...[
                                              const SizedBox(width: 6),
                                              _HubOptionSquareBtn(
                                                key: const ValueKey(
                                                  'analysis_load_to_grid_btn',
                                                ),
                                                icon:
                                                    FontAwesomeIcons.tableCells,
                                                title: 'Cargar',
                                                subtitle: '',
                                                active: true,
                                                activeBg:
                                                    const Color(0xFF16A34A),
                                                activeBorder:
                                                    const Color(0xFF16A34A),
                                                activeText:
                                                    palette.onSolidAccent,
                                                onTap: () {
                                                  notifier.applyChordsToMeasures(
                                                    state.audioReport!.chords,
                                                  );
                                                  Navigator.of(context).pop();
                                                },
                                              ),
                                              const SizedBox(width: 6),
                                              _HubOptionSquareBtn(
                                                key: const ValueKey(
                                                  'analysis_save_changes_btn',
                                                ),
                                                icon:
                                                    FontAwesomeIcons.floppyDisk,
                                                title: 'Guardar',
                                                subtitle: 'Cambios',
                                                active: true,
                                                activeBg: palette.tintPurple,
                                                activeBorder:
                                                    const Color(0xFF9333EA),
                                                activeText:
                                                    palette.tintPurpleText,
                                                onTap: () async {
                                                  final report =
                                                      state.audioReport!;
                                                  final name =
                                                      _selectedBankFile?.uri
                                                              .pathSegments
                                                              .last ??
                                                          state
                                                              .loadedAudioFileName ??
                                                          'pista';
                                                  final out = File(
                                                    '${_playlistDir().path}${Platform.pathSeparator}$name.analysis.json',
                                                  );
                                                  await out.writeAsString(
                                                    jsonEncode({
                                                      'fileName': name,
                                                      'bpm': report.bpm,
                                                      'key': report
                                                          .mainKey.keyNameLat,
                                                      'chordsCount':
                                                          report.chords.length,
                                                    }),
                                                  );
                                                  if (context.mounted) {
                                                    ScaffoldMessenger.of(
                                                      context,
                                                    ).showSnackBar(
                                                      const SnackBar(
                                                        content: Text(
                                                          'Cambios del análisis guardados.',
                                                        ),
                                                      ),
                                                    );
                                                  }
                                                },
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ],
                                  )),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HubOptionSquareBtn extends StatelessWidget {
  final FaIconData icon;
  final String title;
  final String subtitle;
  final bool active;
  final Color activeBg;
  final Color activeBorder;
  final Color activeText;
  final VoidCallback? onTap;

  const _HubOptionSquareBtn({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.active,
    required this.activeBg,
    required this.activeBorder,
    required this.activeText,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 64,
        height: 62,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        decoration: BoxDecoration(
          color: active ? activeBg : palette.surfaceMuted,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? activeBorder : palette.border,
            width: 1.2,
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FaIcon(
                icon,
                size: 14,
                color: active ? activeText : palette.textMuted,
              ),
              const SizedBox(height: 3),
              Text(
                title,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w900,
                  color: active ? activeText : palette.textSecondary,
                ),
              ),
              if (subtitle.isNotEmpty)
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w700,
                    color: active ? activeText.withValues(alpha: 0.9) : palette.textMuted,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
