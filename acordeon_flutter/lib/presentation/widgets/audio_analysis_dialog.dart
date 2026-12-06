import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'tuning_picker_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../domain/models/audio_analysis_models.dart';
import '../controllers/accordion_controller.dart';
import 'compas_library_dialog.dart';
import 'floating_timeline_compas_widget.dart';
import 'edit_audio_key_bpm_dialog.dart';
import 'score_viewer_dialog.dart';

class AudioAnalysisDialog extends ConsumerStatefulWidget {
  final AudioAnalysisReport? report;
  final String fileName;

  final bool embedded;

  const AudioAnalysisDialog({
    super.key,
    this.report,
    required this.fileName,
    this.embedded = false,
  });

  @override
  ConsumerState<AudioAnalysisDialog> createState() =>
      _AudioAnalysisDialogState();
}

class _AudioAnalysisDialogState extends ConsumerState<AudioAnalysisDialog> {
  int minConfPercent = 0;
  bool _analyzeBpm = true;
  bool _analyzeChords = true;
  late List<DetectedChordSegment> editableChords;
  final List<List<DetectedChordSegment>> undoStack = [];
  final List<List<DetectedChordSegment>> redoStack = [];
  final Set<int> selectedIndices = <int>{};

  @override
  void initState() {
    super.initState();
    editableChords = List<DetectedChordSegment>.of(
      widget.report?.chords ?? const [],
    );
  }

  Future<void> _runSelectedAnalysis() async {
    if (!_analyzeBpm && !_analyzeChords) return;
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final result = await notifier.analyzeLoadedAudio(
      analyzeBpm: _analyzeBpm,
      analyzeChords: _analyzeChords,
    );
    if (!mounted) return;
    final updated = ref.read(accordionSimulatorProvider).audioReport;
    if (updated != null && _analyzeChords) {
      setState(() {
        editableChords = List<DetectedChordSegment>.of(updated.chords);
        undoStack.clear();
        redoStack.clear();
        selectedIndices.clear();
      });
    }
    final label = _analyzeBpm && _analyzeChords
        ? 'BPM y Acordes'
        : (_analyzeBpm ? 'BPM' : 'Acordes');
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            result is AudioLoadFailure
                ? result.message
                : 'Análisis de $label completado.',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final fileName = widget.fileName;
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final isAnalyzing = ref.watch(
      accordionSimulatorProvider.select((s) => s.isAnalyzingAudio),
    );
    final currentReport = ref.watch(
      accordionSimulatorProvider.select((s) => s.audioReport),
    ) ?? report;
    final filteredChords = editableChords
        .where((c) => (c.confidence * 100) >= minConfPercent)
        .toList();
    void setInnerState(VoidCallback fn) => setState(fn);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      elevation: 12,
      child: Container(
        width: 640,
        constraints: const BoxConstraints(maxHeight: 700),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: context.palette.surface,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Cabecera del Análisis
            // Tarjetas principales de Tonalidad y Afinación (ocultas cuando está embebido)
            if (!widget.embedded)
              Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.asset(
                          'assets/accordion_icon.jpg',
                          width: 36,
                          height: 36,
                          fit: BoxFit.cover,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              fileName,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                                color: context.palette.textPrimary,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  currentReport != null
                                      ? 'Duración: ${currentReport.duration}s  •  Tempo: ${currentReport.effectiveBpm.toStringAsFixed(2)} BPM'
                                      : 'Selecciona qué analizar (BPM, Acordes o ambos)',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: context.palette.textMuted),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (!widget.embedded)
                  IconButton(
                    icon: Icon(Icons.close, size: 20, color: context.palette.textMuted),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
              ],
            ),
            Divider(height: 18, color: context.palette.borderSubtle),

            if (currentReport == null) ...[
              if (!widget.embedded)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: context.palette.surfaceMuted,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: context.palette.borderSubtle),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      _AnalysisSquareActionBtn(
                        btnKey: const ValueKey('analysis_opt_bpm'),
                      icon: FontAwesomeIcons.gaugeHigh,
                      label: 'BPM',
                      sublabel: _analyzeBpm ? 'Activo' : 'Off',
                      backgroundColor: _analyzeBpm
                          ? context.palette.tintBlue
                          : context.palette.surface,
                      borderColor: _analyzeBpm
                          ? const Color(0xFF3B82F6)
                          : context.palette.border,
                      foregroundColor: _analyzeBpm
                          ? context.palette.tintBlueText
                          : context.palette.textMuted,
                      tooltip: 'Incluir detección de BPM en el análisis',
                      onTap: isAnalyzing
                          ? null
                          : () => setState(() => _analyzeBpm = !_analyzeBpm),
                    ),
                    const SizedBox(width: 8),
                    _AnalysisSquareActionBtn(
                      btnKey: const ValueKey('analysis_opt_chords'),
                      icon: FontAwesomeIcons.music,
                      label: 'Tono',
                      sublabel: _analyzeChords ? 'Activo' : 'Off',
                      backgroundColor: _analyzeChords
                          ? context.palette.tintGreen
                          : context.palette.surface,
                      borderColor: _analyzeChords
                          ? const Color(0xFF22C55E)
                          : context.palette.border,
                      foregroundColor: _analyzeChords
                          ? context.palette.tintGreenText
                          : context.palette.textMuted,
                      tooltip: 'Incluir detección de tono y acordes',
                      onTap: isAnalyzing
                          ? null
                          : () => setState(
                              () => _analyzeChords = !_analyzeChords,
                            ),
                    ),
                    const SizedBox(width: 8),
                    _AnalysisSquareActionBtn(
                      btnKey: const ValueKey('run_selected_analysis_btn'),
                      icon: FontAwesomeIcons.wandMagicSparkles,
                      label: isAnalyzing ? 'Rust...' : 'Analizar',
                      sublabel: isAnalyzing ? 'Proceso' : 'Ejecutar',
                      backgroundColor:
                          (!isAnalyzing && (_analyzeBpm || _analyzeChords))
                          ? const Color(0xFF0284C7)
                          : context.palette.border,
                      borderColor:
                          (!isAnalyzing && (_analyzeBpm || _analyzeChords))
                          ? const Color(0xFF0369A1)
                          : context.palette.textFaint,
                      foregroundColor:
                          (!isAnalyzing && (_analyzeBpm || _analyzeChords))
                          ? Colors.white
                          : context.palette.textMuted,
                      tooltip: 'Ejecutar análisis de audio en Rust',
                      onTap: (!isAnalyzing && (_analyzeBpm || _analyzeChords))
                          ? _runSelectedAnalysis
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FaIcon(
                        FontAwesomeIcons.sliders,
                        size: 28,
                        color: context.palette.textFaint,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        isAnalyzing
                            ? 'Procesando audio en Rust...'
                            : 'Elige BPM, Tono o ambos y presiona "Analizar".',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: context.palette.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // Tarjetas principales de Tonalidad y Afinación (ocultas cuando está embebido)
            if (!widget.embedded)
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: context.palette.textMuted,
                    ),
                    child: const Text(
                      'Cancelar',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ] else ...[
            // Fila de Tonalidad y Afinación Recomendada
            // Tarjetas principales de Tonalidad y Afinación (ocultas cuando está embebido)
            if (!widget.embedded)
              Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Tarjeta Tonalidad Detectada
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: context.palette.surfaceMuted,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: context.palette.border),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                'TONALIDAD DETECTADA',
                                style: TextStyle(
                                  fontSize: 9.0,
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF0284C7),
                                  letterSpacing: 0.4,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                currentReport.mainKey.keyNameLat,
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  color: context.palette.textPrimary,
                                ),
                              ),
                              Text(
                                currentReport.mainKey.keyNameAle,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: context.palette.textMuted,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Tooltip(
                          message: 'Cambiar Tono / BPM',
                          child: InkWell(
                            key: const ValueKey('change_audio_key_bpm_btn'),
                            onTap: () {
                              showDialog(
                                context: context,
                                builder: (_) => EditAudioKeyBpmDialog(
                                  report: currentReport,
                                ),
                              );
                            },
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              width: 48,
                              height: 48,
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: context.palette.tintBlue,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: context.palette.tintBlueBorder,
                                  width: 1.0,
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  FaIcon(
                                    FontAwesomeIcons.pen,
                                    size: 13,
                                    color: context.palette.tintBlueText,
                                  ),
                                  const SizedBox(height: 4),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      'Cambiar',
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontSize: 9.0,
                                        fontWeight: FontWeight.w800,
                                        color: context.palette.tintBlueText,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),

                // Tarjeta Afinación de Acordeón Sugerida
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final currentTuning =
                          ref.watch(accordionSimulatorProvider).tuning1;
                      final rawName = currentTuning.name.trim();
                      final parenIdx = rawName.indexOf('(');
                      final tuningTitle = parenIdx > 0
                          ? rawName.substring(0, parenIdx).trim()
                          : rawName;
                      final rowsTones = parenIdx > 0
                          ? rawName
                              .substring(parenIdx)
                              .replaceAll('(', '')
                              .replaceAll(')', '')
                              .trim()
                          : '';
                      final hileraLabel =
                          currentReport.mainKey.recommendedRow == 'row1'
                              ? 'Hilera Afuera'
                              : currentReport.mainKey.recommendedRow == 'row2'
                                  ? 'Hilera Medio'
                                  : 'Hilera Adentro';

                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: context.palette.tintAmber,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFFDE047)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // Tarjetas principales de Tonalidad y Afinación (ocultas cuando está embebido)
            if (!widget.embedded)
              Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          'Afinación Recomendada',
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w900,
                                            color: context.palette.tintAmberText,
                                            letterSpacing: 0.5,
                                          ),
                                        ),
                                      ),
                                      if (currentTuning.name !=
                                          currentReport
                                              .mainKey.recommendedTuning) ...[
                                        const SizedBox(width: 4),
                                        Tooltip(
                                          message:
                                              'Restablecer afinación recomendada',
                                          child: InkWell(
                                            key: const ValueKey(
                                              'reset_recommended_tuning_btn',
                                            ),
                                            onTap: () =>
                                                notifier.applyDetectedTuning(
                                              currentReport.mainKey,
                                            ),
                                            borderRadius:
                                                BorderRadius.circular(4),
                                            child: FaIcon(
                                              FontAwesomeIcons.rotateLeft,
                                              size: 11,
                                              color: context.palette.tintAmberText,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    tuningTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w900,
                                      color: context.palette.textPrimary,
                                    ),
                                  ),
                                  if (rowsTones.isNotEmpty)
                                    Text(
                                      rowsTones,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        color: context.palette.tintAmberText,
                                      ),
                                    ),
                                  Text(
                                    hileraLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: context.palette.tintAmberText,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Tooltip(
                              message: 'Cambiar afinación de acordeón',
                              child: InkWell(
                                key: const ValueKey(
                                  'change_recommended_tuning_btn',
                                ),
                                onTap: () => showTuningPickerDialog(
                                  context: context,
                                  currentTuning: currentTuning,
                                  onTuningChanged: (t) {
                                    if (t != null) notifier.setTuning1(t);
                                  },
                                ),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  width: 48,
                                  height: 48,
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: context.palette.tintAmber,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: context.palette.tintAmberBorder,
                                      width: 1.0,
                                    ),
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      FaIcon(
                                        FontAwesomeIcons.pen,
                                        size: 13,
                                        color: context.palette.tintAmberText,
                                      ),
                                      const SizedBox(height: 4),
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          'Cambiar',
                                          maxLines: 1,
                                          style: TextStyle(
                                            fontSize: 9.0,
                                            fontWeight: FontWeight.w800,
                                            color: context.palette.tintAmberText,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Barra de acciones cuadradas: Ver Partitura + Guardar (izq) y Cargar (der)
            if (!widget.embedded)
              Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: context.palette.surfaceMuted,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: context.palette.borderSubtle),
              ),
              child: Row(
                children: [
                  _AnalysisSquareActionBtn(
                    btnKey: const ValueKey('dialog_view_score_btn'),
                    icon: FontAwesomeIcons.eye,
                    label: 'Partitura',
                    sublabel: 'Ver',
                    backgroundColor: context.palette.tintBlue,
                    borderColor: context.palette.tintBlueBorder,
                    foregroundColor: context.palette.tintBlueText,
                    tooltip: 'Ver partitura interactiva (MusicXML)',
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (_) => const ScoreViewerDialog(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _AnalysisSquareActionBtn(
                    btnKey: const ValueKey('dialog_save_compas_modal_btn'),
                    icon: FontAwesomeIcons.floppyDisk,
                    label: 'Guardar',
                    sublabel: 'XML',
                    backgroundColor: context.palette.tintPurple,
                    borderColor: context.palette.tintPurpleBorder,
                    foregroundColor: context.palette.tintPurpleText,
                    tooltip: 'Abrir modal para guardar compases en XML',
                    onTap: () async {
                      final st = ref.read(accordionSimulatorProvider);
                      final hasChordsInGrid = st.measures.any(
                        (m) => m.beats.any((b) => b.chord.trim().isNotEmpty),
                      );
                      if (!hasChordsInGrid && filteredChords.isNotEmpty) {
                        notifier.applyChordsToMeasures(filteredChords);
                      }
                      if (!context.mounted) return;
                      await showDialog<void>(
                        context: context,
                        builder: (_) => const CompasLibraryDialog(),
                      );
                    },
                  ),
                  const Spacer(),
                  _AnalysisSquareActionBtn(
                    btnKey: const ValueKey('analysis_opt_bpm'),
                    icon: FontAwesomeIcons.gaugeHigh,
                    label: 'BPM',
                    sublabel: _analyzeBpm ? 'Activo' : 'Off',
                    backgroundColor: _analyzeBpm
                        ? context.palette.tintBlue
                        : context.palette.surface,
                    borderColor: _analyzeBpm
                        ? const Color(0xFF3B82F6)
                        : context.palette.border,
                    foregroundColor: _analyzeBpm
                        ? context.palette.tintBlueText
                        : context.palette.textMuted,
                    tooltip: 'Incluir detección de BPM en el análisis',
                    onTap: isAnalyzing
                        ? null
                        : () => setState(() => _analyzeBpm = !_analyzeBpm),
                  ),
                  const SizedBox(width: 8),
                  _AnalysisSquareActionBtn(
                    btnKey: const ValueKey('analysis_opt_chords'),
                    icon: FontAwesomeIcons.music,
                    label: 'Tono',
                    sublabel: _analyzeChords ? 'Activo' : 'Off',
                    backgroundColor: _analyzeChords
                        ? context.palette.tintGreen
                        : context.palette.surface,
                    borderColor: _analyzeChords
                        ? const Color(0xFF22C55E)
                        : context.palette.border,
                    foregroundColor: _analyzeChords
                        ? context.palette.tintGreenText
                        : context.palette.textMuted,
                    tooltip: 'Incluir detección de tono y acordes',
                    onTap: isAnalyzing
                        ? null
                        : () =>
                            setState(() => _analyzeChords = !_analyzeChords),
                  ),
                  const SizedBox(width: 8),
                  _AnalysisSquareActionBtn(
                    btnKey: const ValueKey('run_selected_analysis_btn'),
                    icon: FontAwesomeIcons.wandMagicSparkles,
                    label: isAnalyzing ? 'Rust...' : 'Analizar',
                    sublabel: isAnalyzing ? 'Proceso' : 'Ejecutar',
                    backgroundColor:
                        (!isAnalyzing && (_analyzeBpm || _analyzeChords))
                        ? const Color(0xFF0284C7)
                        : context.palette.border,
                    borderColor:
                        (!isAnalyzing && (_analyzeBpm || _analyzeChords))
                        ? const Color(0xFF0369A1)
                        : context.palette.textFaint,
                    foregroundColor:
                        (!isAnalyzing && (_analyzeBpm || _analyzeChords))
                        ? Colors.white
                        : context.palette.textMuted,
                    tooltip: 'Ejecutar análisis de audio en Rust',
                    onTap: (!isAnalyzing && (_analyzeBpm || _analyzeChords))
                        ? _runSelectedAnalysis
                        : null,
                  ),
                  const SizedBox(width: 8),
                  _AnalysisSquareActionBtn(
                    btnKey: const ValueKey('dialog_load_chords_btn'),
                    icon: FontAwesomeIcons.tableCells,
                    label: 'Cargar',
                    sublabel: '(${filteredChords.length})',
                    backgroundColor: const Color(0xFF16A34A),
                    borderColor: const Color(0xFF15803D),
                    foregroundColor: Colors.white,
                    tooltip: 'Cargar acordes detectados al grid de compases',
                    onTap: () {
                      notifier.applyChordsToMeasures(filteredChords);
                      Navigator.of(context).pop();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            '${filteredChords.length} acordes cargados (>= $minConfPercent% confianza).',
                          ),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),

            // Filtro por porcentaje de confianza + Barra de reproducción + Lista editable
            Expanded(
              child: Builder(
                builder: (ctx) {
                  final simState = ref.watch(accordionSimulatorProvider);
                  final totalDur = simState.totalAudioDuration > 0
                      ? simState.totalAudioDuration
                      : 180.0;
                  final currentTime =
                      simState.currentAudioTime.clamp(0.0, totalDur);

                      void mergeSelected({required bool asBlank}) {
                        if (selectedIndices.isEmpty) return;
                        final sorted = selectedIndices.toList()..sort();
                        final firstIdx = sorted.first;
                        final lastIdx = sorted.last;
                        if (firstIdx < 0 || lastIdx >= filteredChords.length) {
                          return;
                        }
                        final firstSeg = filteredChords[firstIdx];
                        final lastSeg = filteredChords[lastIdx];

                        final merged = DetectedChordSegment(
                          startTime: firstSeg.startTime,
                          endTime: lastSeg.endTime,
                          rootMod: asBlank ? 0 : firstSeg.rootMod,
                          quality: asBlank ? 'nc' : firstSeg.quality,
                          chordName: asBlank ? 'Sin Acorde' : firstSeg.chordName,
                          chordSymbol: asBlank ? 'N.C.' : firstSeg.chordSymbol,
                          noteMods: asBlank ? const [] : firstSeg.noteMods,
                          playbackMidis:
                              asBlank ? const [] : firstSeg.playbackMidis,
                          confidence: firstSeg.confidence,
                        );

                        final startInEditable = editableChords.indexOf(firstSeg);
                        final endInEditable = editableChords.indexOf(lastSeg);
                        if (startInEditable >= 0 &&
                            endInEditable >= startInEditable) {
                          setInnerState(() {
                            undoStack.add(
                              List<DetectedChordSegment>.of(editableChords),
                            );
                            redoStack.clear();
                            editableChords.replaceRange(
                              startInEditable,
                              endInEditable + 1,
                              [merged],
                            );
                            selectedIndices.clear();
                          });
                        }
                      }

                      return Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Wrap(
                              spacing: 4,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  'Confianza (%):',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: context.palette.textSecondary,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                SizedBox(
                                  width: 52,
                                  child: TextFormField(
                                    key: const ValueKey(
                                        'dialog_confidence_filter_input'),
                                    initialValue: '$minConfPercent',
                                    keyboardType: TextInputType.number,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      contentPadding: EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 5,
                                      ),
                                      border: OutlineInputBorder(),
                                    ),
                                    onChanged: (val) {
                                      final parsed = int.tryParse(val.trim());
                                      if (parsed != null) {
                                        setInnerState(() {
                                          minConfPercent = parsed.clamp(0, 100);
                                          selectedIndices.clear();
                                        });
                                      }
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                IconButton(
                                  icon: const FaIcon(
                                      FontAwesomeIcons.backwardStep,
                                      size: 12),
                                  tooltip: 'Compás Anterior',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: notifier.previousBar,
                                ),
                                IconButton(
                                  icon: FaIcon(
                                    simState.isPlayingAudio
                                        ? FontAwesomeIcons.pause
                                        : FontAwesomeIcons.play,
                                    size: 12,
                                    color: const Color(0xFF0284C7),
                                  ),
                                  tooltip: simState.isPlayingAudio
                                      ? 'Pausar'
                                      : 'Reproducir',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: notifier.togglePlayAudio,
                                ),
                                IconButton(
                                  icon: const FaIcon(
                                      FontAwesomeIcons.forwardStep,
                                      size: 12),
                                  tooltip: 'Siguiente Compás',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: notifier.nextBar,
                                ),
                                IconButton(
                                  icon: const FaIcon(FontAwesomeIcons.stop,
                                      size: 12),
                                  tooltip: 'Detener',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: notifier.stopAudio,
                                ),
                                IconButton(
                                  icon: const FaIcon(FontAwesomeIcons.minus,
                                      size: 10),
                                  tooltip: 'Disminuir velocidad',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () =>
                                      notifier.stepAudioPlaybackRate(-1),
                                ),
                                Text(
                                  '${simState.audioPlaybackRate.toStringAsFixed(2)}x',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    fontFamily: 'monospace',
                                  ),
                                ),
                                IconButton(
                                  icon: const FaIcon(FontAwesomeIcons.plus,
                                      size: 10),
                                  tooltip: 'Aumentar velocidad',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () =>
                                      notifier.stepAudioPlaybackRate(1),
                                ),
                                IconButton(
                                  icon: const FaIcon(FontAwesomeIcons.minus,
                                      size: 10),
                                  tooltip: 'Bajar tono (-1 semitono)',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () =>
                                      notifier.setAudioPitchSemitones(
                                    simState.audioPitchSemitones - 1,
                                  ),
                                ),
                                Text(
                                  '${simState.audioPitchSemitones >= 0 ? '+' : ''}${simState.audioPitchSemitones} st',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    fontFamily: 'monospace',
                                    color: simState.audioPitchSemitones == 0
                                        ? context.palette.textSecondary
                                        : const Color(0xFF0284C7),
                                  ),
                                ),
                                IconButton(
                                  icon: const FaIcon(FontAwesomeIcons.plus,
                                      size: 10),
                                  tooltip: 'Subir tono (+1 semitono)',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () =>
                                      notifier.setAudioPitchSemitones(
                                    simState.audioPitchSemitones + 1,
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.undo, size: 15),
                                  tooltip: 'Deshacer',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: undoStack.isEmpty
                                      ? null
                                      : () {
                                          setInnerState(() {
                                            redoStack.add(
                                              List<DetectedChordSegment>.of(
                                                editableChords,
                                              ),
                                            );
                                            editableChords =
                                                undoStack.removeLast();
                                            selectedIndices.clear();
                                          });
                                        },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.redo, size: 15),
                                  tooltip: 'Rehacer',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: redoStack.isEmpty
                                      ? null
                                      : () {
                                          setInnerState(() {
                                            undoStack.add(
                                              List<DetectedChordSegment>.of(
                                                editableChords,
                                              ),
                                            );
                                            editableChords =
                                                redoStack.removeLast();
                                            selectedIndices.clear();
                                          });
                                        },
                                ),
                                if (selectedIndices.isNotEmpty) ...[
                                  TextButton(
                                    onPressed: () =>
                                        mergeSelected(asBlank: false),
                                    style: TextButton.styleFrom(
                                      foregroundColor: const Color(0xFF0284C7),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    child: const Text(
                                      'Combinar',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () =>
                                        mergeSelected(asBlank: true),
                                    style: TextButton.styleFrom(
                                      foregroundColor: const Color(0xFFDC2626),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    child: const Text(
                                      'Espacio (N.C.)',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          SizedBox(
                            width: double.infinity,
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 3,
                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 5,
                                ),
                              ),
                              child: Slider(
                                value: currentTime,
                                min: 0.0,
                                max: totalDur,
                                onChanged: (v) => notifier.seekAudio(v),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Container(
                              decoration: BoxDecoration(
                                color: context.palette.surfaceMuted,
                                borderRadius: BorderRadius.circular(10),
                                border:
                                    Border.all(color: context.palette.borderSubtle),
                              ),
                              child: ExcludeSemantics(
                                child: widget.embedded
                                    ? const Stack(
                                        children: [
                                          FloatingTimelineCompasWidget(
                                            isEmbedded: true,
                                          ),
                                        ],
                                      )
                                    : ListView.separated(
                                padding: const EdgeInsets.all(8),
                                itemCount: filteredChords.length,
                                separatorBuilder: (context, _) => Divider(
                                    height: 8, color: context.palette.borderSubtle),
                                itemBuilder: (context, idx) {
                                  final ch = filteredChords[idx];
                                  final isPlayingNow =
                                      currentTime >= ch.startTime &&
                                          currentTime < ch.endTime;
                                  final isSelected =
                                      selectedIndices.contains(idx);
                                  return GestureDetector(
                                    onSecondaryTapDown: (details) async {
                                      if (!selectedIndices.contains(idx)) {
                                        setInnerState(() {
                                          selectedIndices.add(idx);
                                        });
                                      }
                                      final pos = details.globalPosition;
                                      final action = await showMenu<String>(
                                        context: context,
                                        position: RelativeRect.fromLTRB(
                                          pos.dx,
                                          pos.dy,
                                          pos.dx + 1,
                                          pos.dy + 1,
                                        ),
                                        items: const [
                                          PopupMenuItem(
                                            value: 'merge',
                                            child: Text('Combinar acorde'),
                                          ),
                                          PopupMenuItem(
                                            value: 'blank',
                                            child: Text('Borrar / Espacio en blanco (N.C.)'),
                                          ),
                                        ],
                                      );
                                      if (action == 'merge') {
                                        mergeSelected(asBlank: false);
                                      } else if (action == 'blank') {
                                        mergeSelected(asBlank: true);
                                      }
                                    },
                                    child: InkWell(
                                    onTap: () {
                                      setInnerState(() {
                                        if (isSelected) {
                                          selectedIndices.remove(idx);
                                        } else {
                                          selectedIndices.add(idx);
                                        }
                                      });
                                    },
                                    borderRadius: BorderRadius.circular(6),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: isPlayingNow
                                            ? context.palette.tintAmber
                                            : isSelected
                                                ? context.palette.tintBlue
                                                : Colors.transparent,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          // Tarjetas principales de Tonalidad y Afinación (ocultas cuando está embebido)
            if (!widget.embedded)
              Row(
                                            children: [
                                              Container(
                                                width: 60,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF0284C7)
                                                      .withValues(alpha: 0.1),
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: Center(
                                                  child: Text(
                                                    '${ch.startTime}s - ${ch.endTime}s',
                                                    style: const TextStyle(
                                                      fontSize: 9,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: Color(0xFF0284C7),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 10),
                                              Text(
                                                ch.chordSymbol,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w900,
                                                  color: context.palette.textPrimary,
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Text(
                                                '(${ch.chordName})',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                  color: context.palette.textMuted,
                                                ),
                                              ),
                                            ],
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: context.palette.surface,
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                              border: Border.all(
                                                  color:
                                                      context.palette.border),
                                            ),
                                            child: Text(
                                              '${(ch.confidence * 100).toInt()}% conf.',
                                              style: TextStyle(
                                                fontSize: 8.5,
                                                fontWeight: FontWeight.bold,
                                                color: context.palette.textSecondary,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  );
                                },
                              ),
                            ),
                          ),
                          ),
                          const SizedBox(height: 8),
                          // Tarjetas principales de Tonalidad y Afinación (ocultas cuando está embebido)
            if (!widget.embedded)
              Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              TextButton(
                                onPressed: () => Navigator.of(context).pop(),
                                style: TextButton.styleFrom(
                                  foregroundColor: context.palette.textMuted,
                                ),
                                child: const Text(
                                  'Cancelar',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      );
                },
              ),
            ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Botón cuadrado estándar de 3 filas: Ícono, Nombre y (opcional) información adicional debajo.
class _AnalysisSquareActionBtn extends StatelessWidget {
  final Key btnKey;
  final FaIconData icon;
  final String label;
  final String? sublabel;
  final Color backgroundColor;
  final Color borderColor;
  final Color foregroundColor;
  final String tooltip;
  final VoidCallback? onTap;

  const _AnalysisSquareActionBtn({
    required this.btnKey,
    required this.icon,
    required this.label,
    this.sublabel,
    required this.backgroundColor,
    required this.borderColor,
    required this.foregroundColor,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        key: btnKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 62,
          height: 62,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
          decoration: BoxDecoration(
            color: backgroundColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor, width: 1.0),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FaIcon(icon, size: 15, color: foregroundColor),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 10.0,
                    fontWeight: FontWeight.w900,
                    color: foregroundColor,
                    height: 1.05,
                  ),
                ),
              ),
              if (sublabel != null && sublabel!.isNotEmpty) ...[
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    sublabel!,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 9.0,
                      fontWeight: FontWeight.w800,
                      color: foregroundColor.withValues(alpha: 0.85),
                      height: 1.0,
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