import 'package:flutter/material.dart';
import 'tuning_picker_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../domain/models/audio_analysis_models.dart';
import '../controllers/accordion_controller.dart';
import 'edit_audio_key_bpm_dialog.dart';
import 'score_viewer_dialog.dart';

class AudioAnalysisDialog extends ConsumerWidget {
  final AudioAnalysisReport report;
  final String fileName;

  const AudioAnalysisDialog({
    super.key,
    required this.report,
    required this.fileName,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final currentReport = ref.watch(
      accordionSimulatorProvider.select((s) => s.audioReport),
    ) ?? report;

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
            // Filtro por porcentaje de confianza + Barra de reproducción
            StatefulBuilder(
              builder: (filterCtx, setFilterState) {
                int minConfPercent = 0;
                return StatefulBuilder(
                  builder: (ctx, setInnerState) {
                    final simState = ref.watch(accordionSimulatorProvider);
                    final totalDur = simState.totalAudioDuration > 0
                        ? simState.totalAudioDuration
                        : 180.0;
                    final currentTime =
                        simState.currentAudioTime.clamp(0.0, totalDur);
                    final filteredChords = currentReport.chords
                        .where((c) => (c.confidence * 100) >= minConfPercent)
                        .toList();

                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'Confianza mín. (%):',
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
                                key: const ValueKey('dialog_confidence_filter_input'),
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
                                    });
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            IconButton(
                              icon: const FaIcon(FontAwesomeIcons.backwardStep, size: 12),
                              tooltip: 'Atrás',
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
                              tooltip: simState.isPlayingAudio ? 'Pausar' : 'Reproducir',
                              visualDensity: VisualDensity.compact,
                              onPressed: notifier.toggleAudioPlayback,
                            ),
                            IconButton(
                              icon: const FaIcon(FontAwesomeIcons.forwardStep, size: 12),
                              tooltip: 'Adelante',
                              visualDensity: VisualDensity.compact,
                              onPressed: notifier.nextBar,
                            ),
                            IconButton(
                              icon: const FaIcon(FontAwesomeIcons.stop, size: 12),
                              tooltip: 'Detener',
                              visualDensity: VisualDensity.compact,
                              onPressed: notifier.stopAudio,
                            ),
                            Expanded(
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
                            TextButton.icon(
                              icon: const FaIcon(FontAwesomeIcons.tableCells, size: 11),
                              label: Text(
                                'Aplicar (${filteredChords.length})',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFF059669),
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: () {
                                notifier.applyChordsToMeasures(filteredChords);
                                Navigator.of(context).pop();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      '${filteredChords.length} acordes aplicados (>= $minConfPercent% confianza).',
                                    ),
                                    duration: const Duration(seconds: 2),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                );
              },
            ),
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
                                  'Duración: ${currentReport.duration}s  •  Tempo: ${currentReport.bpm} BPM',
                                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF64748B)),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFECFDF5),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: const Color(0xFFA7F3D0)),
                                  ),
                                  child: Text(
                                    currentReport.engine,
                                    style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFF065F46)),
                                  ),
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
            const Divider(height: 24, color: Color(0xFFE2E8F0)),

            // Fila de Tonalidad y Afinación Recomendada
            // Filtro por porcentaje de confianza + Barra de reproducción
            StatefulBuilder(
              builder: (filterCtx, setFilterState) {
                int minConfPercent = 0;
                return StatefulBuilder(
                  builder: (ctx, setInnerState) {
                    final simState = ref.watch(accordionSimulatorProvider);
                    final totalDur = simState.totalAudioDuration > 0
                        ? simState.totalAudioDuration
                        : 180.0;
                    final currentTime =
                        simState.currentAudioTime.clamp(0.0, totalDur);
                    final filteredChords = currentReport.chords
                        .where((c) => (c.confidence * 100) >= minConfPercent)
                        .toList();

                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'Confianza mín. (%):',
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
                                key: const ValueKey('dialog_confidence_filter_input'),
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
                                    });
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            IconButton(
                              icon: const FaIcon(FontAwesomeIcons.backwardStep, size: 12),
                              tooltip: 'Atrás',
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
                              tooltip: simState.isPlayingAudio ? 'Pausar' : 'Reproducir',
                              visualDensity: VisualDensity.compact,
                              onPressed: notifier.toggleAudioPlayback,
                            ),
                            IconButton(
                              icon: const FaIcon(FontAwesomeIcons.forwardStep, size: 12),
                              tooltip: 'Adelante',
                              visualDensity: VisualDensity.compact,
                              onPressed: notifier.nextBar,
                            ),
                            IconButton(
                              icon: const FaIcon(FontAwesomeIcons.stop, size: 12),
                              tooltip: 'Detener',
                              visualDensity: VisualDensity.compact,
                              onPressed: notifier.stopAudio,
                            ),
                            Expanded(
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
                            TextButton.icon(
                              icon: const FaIcon(FontAwesomeIcons.tableCells, size: 11),
                              label: Text(
                                'Aplicar (${filteredChords.length})',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFF059669),
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: () {
                                notifier.applyChordsToMeasures(filteredChords);
                                Navigator.of(context).pop();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      '${filteredChords.length} acordes aplicados (>= $minConfPercent% confianza).',
                                    ),
                                    duration: const Duration(seconds: 2),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                );
              },
            ),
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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Filtro por porcentaje de confianza + Barra de reproducción
            StatefulBuilder(
              builder: (filterCtx, setFilterState) {
                int minConfPercent = 0;
                return StatefulBuilder(
                  builder: (ctx, setInnerState) {
                    final simState = ref.watch(accordionSimulatorProvider);
                    final totalDur = simState.totalAudioDuration > 0
                        ? simState.totalAudioDuration
                        : 180.0;
                    final currentTime =
                        simState.currentAudioTime.clamp(0.0, totalDur);
                    final filteredChords = currentReport.chords
                        .where((c) => (c.confidence * 100) >= minConfPercent)
                        .toList();

                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'Confianza mín. (%):',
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
                                key: const ValueKey('dialog_confidence_filter_input'),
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
                                    });
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            IconButton(
                              icon: const FaIcon(FontAwesomeIcons.backwardStep, size: 12),
                              tooltip: 'Atrás',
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
                              tooltip: simState.isPlayingAudio ? 'Pausar' : 'Reproducir',
                              visualDensity: VisualDensity.compact,
                              onPressed: notifier.toggleAudioPlayback,
                            ),
                            IconButton(
                              icon: const FaIcon(FontAwesomeIcons.forwardStep, size: 12),
                              tooltip: 'Adelante',
                              visualDensity: VisualDensity.compact,
                              onPressed: notifier.nextBar,
                            ),
                            IconButton(
                              icon: const FaIcon(FontAwesomeIcons.stop, size: 12),
                              tooltip: 'Detener',
                              visualDensity: VisualDensity.compact,
                              onPressed: notifier.stopAudio,
                            ),
                            Expanded(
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
                            TextButton.icon(
                              icon: const FaIcon(FontAwesomeIcons.tableCells, size: 11),
                              label: Text(
                                'Aplicar (${filteredChords.length})',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFF059669),
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: () {
                                notifier.applyChordsToMeasures(filteredChords);
                                Navigator.of(context).pop();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      '${filteredChords.length} acordes aplicados (>= $minConfPercent% confianza).',
                                    ),
                                    duration: const Duration(seconds: 2),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                );
              },
            ),
            Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Flexible(
                              child: Text(
                                'TONALIDAD DETECTADA',
                                style: TextStyle(
                                  fontSize: 9.0,
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF0284C7),
                                  letterSpacing: 0.4,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 4),
                            InkWell(
                              onTap: () {
                                showDialog(
                                  context: context,
                                  builder: (_) => EditAudioKeyBpmDialog(report: currentReport),
                                );
                              },
                              borderRadius: BorderRadius.circular(4),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE0F2FE),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.edit, size: 10, color: Color(0xFF0284C7)),
                                    SizedBox(width: 3),
                                    Text(
                                      'Corregir Tono/BPM',
                                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFF0284C7)),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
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
                          'Cifrado: ${currentReport.mainKey.keyNameAle}  (Confianza ${(currentReport.mainKey.correlation * 100).toInt()}%)',
                          style: const TextStyle(fontSize: 10, color: Color(0xFF64748B), fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),

                // Tarjeta Afinación de Acordeón Sugerida
                Expanded(
                  child: InkWell(
                    onTap: () => showTuningPickerDialog(
                      context: context,
                      currentTuning: ref.read(accordionSimulatorProvider).tuning1,
                      onTuningChanged: (t) {
                        if (t != null) notifier.setTuning1(t);
                      },
                    ),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEFCE8),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFFDE047)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'AFINACIÓN VALLENATA ÓPTIMA',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFFB45309),
                                    letterSpacing: 0.5,
                                  ),
                                ),
                                if (ref.watch(accordionSimulatorProvider).tuning1.name !=
                                    currentReport.mainKey.recommendedTuning)
                                  Tooltip(
                                    message: 'Restablecer afinación recomendada',
                                    child: InkWell(
                                      key: const ValueKey('reset_recommended_tuning_btn'),
                                      onTap: () => notifier.applyDetectedTuning(
                                        currentReport.mainKey,
                                      ),
                                      borderRadius: BorderRadius.circular(4),
                                      child: const Icon(
                                        Icons.refresh,
                                        size: 14,
                                        color: Color(0xFFB45309),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              ref.watch(accordionSimulatorProvider).tuning1.name,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFF78350F),
                              ),
                            ),
                            Text(
                              'Hilera recomendada: ${currentReport.mainKey.recommendedRow.replaceAll("row", "Hilera ")}',
                              style: const TextStyle(fontSize: 10, color: Color(0xFF92400E), fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                    ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const SizedBox(height: 14),

            // Título de Acordes Detectados en la Línea de Tiempo
            // Filtro por porcentaje de confianza + Barra de reproducción
            StatefulBuilder(
              builder: (filterCtx, setFilterState) {
                int minConfPercent = 0;
                return StatefulBuilder(
                  builder: (ctx, setInnerState) {
                    final simState = ref.watch(accordionSimulatorProvider);
                    final totalDur = simState.totalAudioDuration > 0
                        ? simState.totalAudioDuration
                        : 180.0;
                    final currentTime =
                        simState.currentAudioTime.clamp(0.0, totalDur);
                    final filteredChords = currentReport.chords
                        .where((c) => (c.confidence * 100) >= minConfPercent)
                        .toList();

                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'Confianza mín. (%):',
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
                                key: const ValueKey('dialog_confidence_filter_input'),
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
                                    });
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            IconButton(
                              icon: const FaIcon(FontAwesomeIcons.backwardStep, size: 12),
                              tooltip: 'Atrás',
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
                              tooltip: simState.isPlayingAudio ? 'Pausar' : 'Reproducir',
                              visualDensity: VisualDensity.compact,
                              onPressed: notifier.toggleAudioPlayback,
                            ),
                            IconButton(
                              icon: const FaIcon(FontAwesomeIcons.forwardStep, size: 12),
                              tooltip: 'Adelante',
                              visualDensity: VisualDensity.compact,
                              onPressed: notifier.nextBar,
                            ),
                            IconButton(
                              icon: const FaIcon(FontAwesomeIcons.stop, size: 12),
                              tooltip: 'Detener',
                              visualDensity: VisualDensity.compact,
                              onPressed: notifier.stopAudio,
                            ),
                            Expanded(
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
                            TextButton.icon(
                              icon: const FaIcon(FontAwesomeIcons.tableCells, size: 11),
                              label: Text(
                                'Aplicar (${filteredChords.length})',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFF059669),
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: () {
                                notifier.applyChordsToMeasures(filteredChords);
                                Navigator.of(context).pop();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      '${filteredChords.length} acordes aplicados (>= $minConfPercent% confianza).',
                                    ),
                                    duration: const Duration(seconds: 2),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                );
              },
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      const FaIcon(FontAwesomeIcons.music, size: 12, color: Color(0xFF059669)),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'ACORDES EN LA LÍNEA DE TIEMPO (${currentReport.chords.length} segmentos)',
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF059669),
                            letterSpacing: 0.4,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  key: const ValueKey('dialog_view_score_btn'),
                  icon: const FaIcon(FontAwesomeIcons.eye, size: 11),
                  label: const Text('Ver Partitura', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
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
                TextButton.icon(
                  key: const ValueKey('dialog_export_musicxml_btn'),
                  icon: const FaIcon(FontAwesomeIcons.download, size: 11),
                  label: const Text('.musicxml', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF0284C7),
                    visualDensity: VisualDensity.compact,
                  ),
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
                const SizedBox(width: 4),
                TextButton.icon(
                  icon: const FaIcon(FontAwesomeIcons.tableCells, size: 11),
                  label: const Text('Cargar en Compases', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF059669),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () {
                    notifier.applyChordsToMeasures(currentReport.chords);
                    Navigator.of(context).pop();
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Acordes cargados únicamente en cada beat de cambio.'),
                        duration: Duration(seconds: 2),
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 6),

            // Lista de acordes detectados
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: ListView.separated(
                  padding: const EdgeInsets.all(8),
                  itemCount: currentReport.chords.length,
                  separatorBuilder: (context, _) => const Divider(height: 8, color: Color(0xFFE2E8F0)),
                  itemBuilder: (context, idx) {
                    final ch = currentReport.chords[idx];
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        // Filtro por porcentaje de confianza + Barra de reproducción
            StatefulBuilder(
              builder: (filterCtx, setFilterState) {
                int minConfPercent = 0;
                return StatefulBuilder(
                  builder: (ctx, setInnerState) {
                    final simState = ref.watch(accordionSimulatorProvider);
                    final totalDur = simState.totalAudioDuration > 0
                        ? simState.totalAudioDuration
                        : 180.0;
                    final currentTime =
                        simState.currentAudioTime.clamp(0.0, totalDur);
                    final filteredChords = currentReport.chords
                        .where((c) => (c.confidence * 100) >= minConfPercent)
                        .toList();

                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'Confianza mín. (%):',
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
                                key: const ValueKey('dialog_confidence_filter_input'),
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
                                    });
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            IconButton(
                              icon: const FaIcon(FontAwesomeIcons.backwardStep, size: 12),
                              tooltip: 'Atrás',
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
                              tooltip: simState.isPlayingAudio ? 'Pausar' : 'Reproducir',
                              visualDensity: VisualDensity.compact,
                              onPressed: notifier.toggleAudioPlayback,
                            ),
                            IconButton(
                              icon: const FaIcon(FontAwesomeIcons.forwardStep, size: 12),
                              tooltip: 'Adelante',
                              visualDensity: VisualDensity.compact,
                              onPressed: notifier.nextBar,
                            ),
                            IconButton(
                              icon: const FaIcon(FontAwesomeIcons.stop, size: 12),
                              tooltip: 'Detener',
                              visualDensity: VisualDensity.compact,
                              onPressed: notifier.stopAudio,
                            ),
                            Expanded(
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
                            TextButton.icon(
                              icon: const FaIcon(FontAwesomeIcons.tableCells, size: 11),
                              label: Text(
                                'Aplicar (${filteredChords.length})',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFF059669),
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: () {
                                notifier.applyChordsToMeasures(filteredChords);
                                Navigator.of(context).pop();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      '${filteredChords.length} acordes aplicados (>= $minConfPercent% confianza).',
                                    ),
                                    duration: const Duration(seconds: 2),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                );
              },
            ),
            Row(
                          children: [
                            Container(
                              width: 60,
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0284C7).withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Center(
                                child: Text(
                                  '${ch.startTime}s - ${ch.endTime}s',
                                  style: const TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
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
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: const Color(0xFFCBD5E1)),
                          ),
                          child: Text(
                            '${(ch.confidence * 100).toInt()}% conf.',
                            style: const TextStyle(fontSize: 8.5, fontWeight: FontWeight.bold, color: Color(0xFF475569)),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
