import 'package:flutter/material.dart';
import 'tuning_picker_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../domain/models/audio_analysis_models.dart';
import '../controllers/accordion_controller.dart';
import 'edit_audio_key_bpm_dialog.dart';
import 'score_viewer_dialog.dart';

class AudioAnalysisDialog extends ConsumerStatefulWidget {
  final AudioAnalysisReport? report;
  final String fileName;

  const AudioAnalysisDialog({
    super.key,
    this.report,
    required this.fileName,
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
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Cabecera del Análisis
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
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFF0F172A),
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
                                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF64748B)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 20, color: Color(0xFF64748B)),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const Divider(height: 18, color: Color(0xFFE2E8F0)),

            // Selector de módulos de análisis: BPM, Acordes o ambos
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  const Text(
                    'Analizar:',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilterChip(
                    key: const ValueKey('analysis_opt_bpm'),
                    label: const Text(
                      'BPM',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                    ),
                    selected: _analyzeBpm,
                    selectedColor: const Color(0xFFDBEAFE),
                    checkmarkColor: const Color(0xFF1D4ED8),
                    visualDensity: VisualDensity.compact,
                    onSelected: isAnalyzing
                        ? null
                        : (v) => setState(() => _analyzeBpm = v),
                  ),
                  const SizedBox(width: 6),
                  FilterChip(
                    key: const ValueKey('analysis_opt_chords'),
                    label: const Text(
                      'Acordes',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                    ),
                    selected: _analyzeChords,
                    selectedColor: const Color(0xFFDCFCE7),
                    checkmarkColor: const Color(0xFF15803D),
                    visualDensity: VisualDensity.compact,
                    onSelected: isAnalyzing
                        ? null
                        : (v) => setState(() => _analyzeChords = v),
                  ),
                  const Spacer(),
                  ElevatedButton.icon(
                    key: const ValueKey('run_selected_analysis_btn'),
                    onPressed:
                        (!isAnalyzing && (_analyzeBpm || _analyzeChords))
                            ? _runSelectedAnalysis
                            : null,
                    icon: isAnalyzing
                        ? const SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const FaIcon(
                            FontAwesomeIcons.wandMagicSparkles,
                            size: 12,
                          ),
                    label: Text(
                      isAnalyzing ? 'Analizando...' : 'Analizar',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            if (currentReport == null) ...[
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const FaIcon(
                        FontAwesomeIcons.sliders,
                        size: 28,
                        color: Color(0xFF94A3B8),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        isAnalyzing
                            ? 'Procesando audio en Rust...'
                            : 'Elige BPM, Acordes o ambos y presiona "Analizar".',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF64748B),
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
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Tarjeta Tonalidad Detectada
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFCBD5E1)),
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
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              Text(
                                currentReport.mainKey.keyNameAle,
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: Color(0xFF64748B),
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
                                color: const Color(0xFFE0F2FE),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFF7DD3FC),
                                  width: 1.0,
                                ),
                              ),
                              child: const Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  FaIcon(
                                    FontAwesomeIcons.pen,
                                    size: 13,
                                    color: Color(0xFF0284C7),
                                  ),
                                  SizedBox(height: 4),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      'Cambiar',
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontSize: 9.0,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF0284C7),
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
                          color: const Color(0xFFFEFCE8),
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
                                  Row(
                                    children: [
                                      const Flexible(
                                        child: Text(
                                          'Afinación Recomendada',
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w900,
                                            color: Color(0xFFB45309),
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
                                            child: const FaIcon(
                                              FontAwesomeIcons.rotateLeft,
                                              size: 11,
                                              color: Color(0xFFB45309),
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
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFF78350F),
                                    ),
                                  ),
                                  if (rowsTones.isNotEmpty)
                                    Text(
                                      rowsTones,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFFB45309),
                                      ),
                                    ),
                                  Text(
                                    hileraLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: Color(0xFF92400E),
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
                                    color: const Color(0xFFFEF3C7),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: const Color(0xFFF59E0B),
                                      width: 1.0,
                                    ),
                                  ),
                                  child: const Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      FaIcon(
                                        FontAwesomeIcons.pen,
                                        size: 13,
                                        color: Color(0xFFB45309),
                                      ),
                                      SizedBox(height: 4),
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          'Cambiar',
                                          maxLines: 1,
                                          style: TextStyle(
                                            fontSize: 9.0,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFFB45309),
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
                const SizedBox(width: 12),
                SizedBox(
                  height: 76,
                  child: ElevatedButton.icon(
                    onPressed: () {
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
                    icon: const FaIcon(FontAwesomeIcons.tableCells, size: 16),
                    label: Text(
                      'Cargar (${filteredChords.length})',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF16A34A),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const SizedBox(height: 14),

            // Título de Acordes Detectados en la Línea de Tiempo
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      const FaIcon(FontAwesomeIcons.music, size: 12, color: Color(0xFF059669)),
                      const SizedBox(width: 6),
                    ],
                  ),
                ),
                TextButton.icon(
                  key: const ValueKey('dialog_view_score_btn'),
                  icon: const FaIcon(FontAwesomeIcons.eye, size: 11),
                  label: const Text('Partitura', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF0369A1),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => showDialog(
                    context: context,
                    builder: (_) => const ScoreViewerDialog(),
                  ),
                ),
                const SizedBox(width: 2),
                IconButton(
                  key: const ValueKey('dialog_export_musicxml_btn'),
                  icon: const FaIcon(FontAwesomeIcons.download, size: 13, color: Color(0xFF0284C7)),
                  tooltip: 'Exportar .musicxml',
                  visualDensity: VisualDensity.compact,
                  onPressed: () async {
                    final mode = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Extraer Melodía de Acordeón (.musicxml)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                        content: const Text(
                          'Selecciona el modo de extracción en Rust según el tipo de archivo cargado:',
                          style: TextStyle(fontSize: 12.5),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            child: const Text('Cancelar'),
                          ),
                          OutlinedButton.icon(
                            key: const ValueKey('export_musicxml_instrumental_btn'),
                            icon: const FaIcon(FontAwesomeIcons.sliders, size: 12),
                            label: const Text('Solista / Instrumental'),
                            onPressed: () => Navigator.of(ctx).pop(false),
                          ),
                          ElevatedButton.icon(
                            key: const ValueKey('export_musicxml_vocal_suppression_btn'),
                            icon: const FaIcon(FontAwesomeIcons.microphoneSlash, size: 12),
                            label: const Text('Canción con Voz'),
                            onPressed: () => Navigator.of(ctx).pop(true),
                          ),
                        ],
                      ),
                    );
                    if (mode == null || !context.mounted) return;
                    final xml = await notifier.exportAudioMelodyMusicXml(vocalSuppression: mode);
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          xml != null
                              ? 'Partitura MusicXML generada (${mode ? "con filtro anti-voz" : "modo instrumental"}).'
                              : 'No fue posible generar la partitura MusicXML.',
                        ),
                        duration: const Duration(seconds: 3),
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 6),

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
                                const Text(
                                  'Confianza (%):',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF475569),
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
                                        ? const Color(0xFF475569)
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
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(10),
                                border:
                                    Border.all(color: const Color(0xFFE2E8F0)),
                              ),
                              child: ExcludeSemantics(
                                child: ListView.separated(
                                padding: const EdgeInsets.all(8),
                                itemCount: filteredChords.length,
                                separatorBuilder: (context, _) => const Divider(
                                    height: 8, color: Color(0xFFE2E8F0)),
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
                                            ? const Color(0xFFFEF9C3)
                                            : isSelected
                                                ? const Color(0xFFE0F2FE)
                                                : Colors.transparent,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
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
                                                style: const TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w900,
                                                  color: Color(0xFF0F172A),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Text(
                                                '(${ch.chordName})',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                  color: Color(0xFF64748B),
                                                ),
                                              ),
                                            ],
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: Colors.white,
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                              border: Border.all(
                                                  color:
                                                      const Color(0xFFCBD5E1)),
                                            ),
                                            child: Text(
                                              '${(ch.confidence * 100).toInt()}% conf.',
                                              style: const TextStyle(
                                                fontSize: 8.5,
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFF475569),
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
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              TextButton(
                                onPressed: () => Navigator.of(context).pop(),
                                style: TextButton.styleFrom(
                                  foregroundColor: const Color(0xFF64748B),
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
