import 'dart:async';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../../core/audio/acordeon_engine_ffi.dart';
import '../../core/theme/app_palette.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/constants/audio_transport_constants.dart';
import '../../domain/models/audio_analysis_models.dart';
import '../../domain/theory/hilera_scale_quantizer.dart';
import '../controllers/accordion_controller.dart';
import 'audio_analysis_dialog.dart';
import 'audio_load_feedback.dart';
import 'edit_audio_key_bpm_dialog.dart';

/// Barra de transporte disponible desde que se carga una pista.
///
/// Contiene:
/// 1. Título de la pista con animación de Marquesina continua.
/// 2. Botones de reproducción horizontales y reducidos (Atrás, Play/Pausa, Adelante, Stop, tiempo).
/// 3. Bloque contiguo de opciones: Tono, BPM y Cargar Acordes juntos.
/// 4. Desacople eficaz hacia ventana flotante y re-acople inmediato.
class TrackInfoCardWidget extends ConsumerWidget {
  final bool isFloating;

  const TrackInfoCardWidget({
    super.key,
    this.isFloating = false,
  });

  static String _formatTime(double seconds) {
    if (seconds.isNaN || seconds.isInfinite || seconds < 0) return '00:00';
    final totalSec = seconds.toInt();
    final mins = (totalSec ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSec % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(accordionSimulatorProvider);
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final AudioAnalysisReport? report = state.audioReport;

    // Oculto cuando desacoplada: la versión flotante es LA barra activa.
    if (state.isSongBarUndocked != isFloating) return const SizedBox.shrink();

    final hasAudio = state.loadedAudioFileName != null;
    final isPlaying = state.isPlayingAudio;
    final totalDur = state.totalAudioDuration > 0
        ? state.totalAudioDuration
        : (report?.duration ?? 0.0);

    return Container(
      margin: isFloating ? EdgeInsets.zero : const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: context.palette.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isFloating ? const Color(0xFF38BDF8) : context.palette.border,
          width: isFloating ? 1.5 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: context.palette.shadow.withValues(alpha: isFloating ? 0.16 : 0.05),
            blurRadius: isFloating ? 14 : 6,
            offset: Offset(0, isFloating ? 6 : 2),
          ),
        ],
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
          // ─── Botón cuadrado de Micrófono (Windows) a la izquierda de A1 y A2 ─
          const _LiveMicSquareBtn(),
          const SizedBox(width: 6),
          // ─── Botones A1 (Verde) y A2 (Azul) a la izquierda de Subir Audio ─
          _AccordionToggleSquareBtn(
            key: const ValueKey('track_toggle_a1_btn'),
            label: 'A1',
            isActive: state.showDiapason1,
            activeBg: context.palette.tintGreen,
            activeBorder: const Color(0xFF16A34A),
            activeText: context.palette.tintGreenText,
            onTap: notifier.toggleDiapason1,
          ),
          const SizedBox(width: 6),
          _AccordionToggleSquareBtn(
            key: const ValueKey('track_toggle_a2_btn'),
            label: 'A2',
            isActive: state.showDiapason2,
            activeBg: context.palette.tintBlue,
            activeBorder: const Color(0xFF0284C7),
            activeText: context.palette.tintBlueText,
            onTap: notifier.toggleDiapason2,
          ),
          const SizedBox(width: 8),

          // ─── Botón Cargar Audio cuadrado (altura completa, solo nube) ────
          Tooltip(
            message: 'Seleccionar y cargar archivo MP3 o WAV local de tu equipo',
            child: InkWell(
              key: const ValueKey('track_load_audio_btn'),
              onTap: () async {
                final r = await notifier.pickAndLoadAudio();
                if (context.mounted) presentAudioLoadResult(context, r);
              },
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: AudioTransportConstants.loadAudioButtonSize,
                height: AudioTransportConstants.loadAudioButtonSize,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: state.isAnalyzingAudio
                      ? context.palette.tintAmber
                      : context.palette.tintBlue,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: state.isAnalyzingAudio
                        ? const Color(0xFFF59E0B)
                        : const Color(0xFF7DD3FC),
                    width: 1.2,
                  ),
                ),
                child: state.isAnalyzingAudio
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Color(0xFFD97706),
                        ),
                      )
                    : const FaIcon(
                        FontAwesomeIcons.cloudArrowUp,
                        size: 22,
                        color: Color(0xFF0284C7),
                      ),
              ),
            ),
          ),
          const SizedBox(width: 10),

          // ─── Nombre del audio + Slider debajo + Botones debajo del slider ─
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: context.palette.surfaceMuted,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: context.palette.borderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 140, maxWidth: 220),
                  child: SizedBox(
                    height: 18,
                    child: _MarqueeText(
                      text: hasAudio
                          ? state.loadedAudioFileName!
                          : 'Cargar Audio',
                      style: TextStyle(
                        fontSize: 11.0,
                        fontWeight: FontWeight.w900,
                        color: hasAudio
                            ? context.palette.textPrimary
                            : context.palette.textMuted,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 210,
                  height: 16,
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3.0,
                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4.5),
                      overlayShape: const RoundSliderOverlayShape(overlayRadius: 7.5),
                      activeTrackColor: const Color(0xFF0284C7),
                      inactiveTrackColor: context.palette.border,
                      thumbColor: const Color(0xFF0284C7),
                    ),
                    child: Slider(
                      key: const ValueKey('track_playback_slider'),
                      value: state.currentAudioTime.clamp(0.0, totalDur),
                      min: 0.0,
                      max: totalDur > 0 ? totalDur : 1.0,
                      onChanged: (val) {
                        notifier.seekAudio(val);
                      },
                      onChangeEnd: (val) {
                        notifier.seekAudio(val);
                      },
                    ),
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _PlaybackMiniBtn(
                      icon: FontAwesomeIcons.backwardStep,
                      tooltip: 'Compás Anterior',
                      onTap: notifier.previousBar,
                    ),
                    const SizedBox(width: 4),
                    _PlaybackMiniBtn(
                      icon: isPlaying ? FontAwesomeIcons.pause : FontAwesomeIcons.play,
                      tooltip: isPlaying ? 'Pausar' : 'Reproducir',
                      isPrimary: true,
                      isPlaying: isPlaying,
                      onTap: notifier.togglePlayAudio,
                    ),
                    const SizedBox(width: 4),
                    _PlaybackMiniBtn(
                      icon: FontAwesomeIcons.forwardStep,
                      tooltip: 'Siguiente Compás',
                      onTap: notifier.nextBar,
                    ),
                    const SizedBox(width: 4),
                    _PlaybackMiniBtn(
                      icon: FontAwesomeIcons.stop,
                      tooltip: 'Detener',
                      onTap: notifier.stopAudio,
                    ),
                    const SizedBox(width: 8),
                    Tooltip(
                      message:
                          'Tiempo transcurrido (${AudioTransportConstants.formatDurationMs(state.compasTime)} compás) / Duración total',
                      child: Text(
                        '${AudioTransportConstants.formatDurationMs(state.currentAudioTime)} / ${AudioTransportConstants.formatDurationMs(totalDur)}',
                        key: const ValueKey('track_info_time_display'),
                        style: const TextStyle(
                          fontSize: 9.0,
                          fontWeight: FontWeight.w700,
                          fontFamily: 'monospace',
                          color: Color(0xFF0284C7),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),

          // ─── Botón grande de Analizar Audio (izquierda de Tono) ─────────
          Tooltip(
            message: state.loadedAudioFileName == null
                ? 'No hay audio cargado para analizar'
                : report == null
                    ? 'Analizar audio y abrir reporte'
                    : 'Ver análisis de audio',
            child: InkWell(
              key: const ValueKey('audio_analyze_btn'),
              onTap: () async {
                if (state.loadedAudioFileName == null) {
                  await showDialog<void>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Sin audio'),
                      content: const Text('No hay audio para analizar.'),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          child: const Text('Aceptar'),
                        ),
                      ],
                    ),
                  );
                  return;
                }
                if (context.mounted) {
                  await showDialog<void>(
                    context: context,
                    builder: (_) => AudioAnalysisDialog(
                      report: ref.read(accordionSimulatorProvider).audioReport,
                      fileName: state.loadedAudioFileName!,
                    ),
                  );
                }
              },
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: AudioTransportConstants.loadAudioButtonSize,
                height: AudioTransportConstants.loadAudioButtonSize,
                padding: const EdgeInsets.all(4),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: state.areChordsApplied
                      ? context.palette.tintGreen
                      : state.isAnalyzingAudio
                          ? context.palette.tintAmber
                          : context.palette.surfaceMuted,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: state.areChordsApplied
                        ? const Color(0xFF16A34A)
                        : state.isAnalyzingAudio
                            ? const Color(0xFFF59E0B)
                            : context.palette.border,
                    width: 1.2,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FaIcon(
                      FontAwesomeIcons.magnifyingGlassChart,
                      size: 18,
                      color: state.areChordsApplied
                          ? context.palette.tintGreenText
                          : state.isAnalyzingAudio
                              ? context.palette.tintAmberText
                              : context.palette.textMuted,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      state.isAnalyzingAudio
                          ? 'ANALIZANDO'
                          : state.areChordsApplied
                              ? 'APLICADO'
                              : 'ANALIZAR',
                      style: TextStyle(
                        fontSize: 8.0,
                        fontWeight: FontWeight.w800,
                        color: state.areChordsApplied
                            ? context.palette.tintGreenText
                            : state.isAnalyzingAudio
                                ? context.palette.tintAmberText
                                : context.palette.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),

          // ─── Control integrado del tono actual (- / + arriba, valor abajo) ───
          Container(
            constraints: const BoxConstraints(
              minHeight: AudioTransportConstants.loadAudioButtonSize,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: context.palette.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: report != null
                    ? const Color(0xFF22C55E)
                    : context.palette.border,
                width: 1.2,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _PlaybackMiniBtn(
                      key: const ValueKey('audio_pitch_dec_btn'),
                      icon: FontAwesomeIcons.minus,
                      tooltip: 'Bajar tono (-1 semitono)',
                      size: 26,
                      iconSize: 11.5,
                      onTap: () => notifier.setAudioPitchSemitones(
                        state.audioPitchSemitones - 1,
                      ),
                    ),
                    const SizedBox(width: 6),
                    _PlaybackMiniBtn(
                      key: const ValueKey('audio_pitch_inc_btn'),
                      icon: FontAwesomeIcons.plus,
                      tooltip: 'Subir tono (+1 semitono)',
                      size: 26,
                      iconSize: 11.5,
                      onTap: () => notifier.setAudioPitchSemitones(
                        state.audioPitchSemitones + 1,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Tooltip(
                      message:
                          'Tono actual de la canción (clic para cambiar tono y acordeón)',
                      child: InkWell(
                        key: const ValueKey('track_current_key_badge'),
                        onTap: () => showDialog(
                          context: context,
                          builder: (_) => EditAudioKeyBpmDialog(
                            report:
                                report ?? AudioAnalysisReport.placeholder(120),
                          ),
                        ),
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Builder(
                            builder: (_) {
                              if (report == null) {
                                return Text(
                                  '--',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 14.2,
                                    fontWeight: FontWeight.w900,
                                    color: context.palette.textPrimary,
                                  ),
                                );
                              }
                              const latRoots = [
                                'Do',
                                'Do♯',
                                'Re',
                                'Mi♭',
                                'Mi',
                                'Fa',
                                'Fa♯',
                                'Sol',
                                'La♭',
                                'La',
                                'Si♭',
                                'Si',
                              ];
                              final effRoot =
                                  ((report.keyResult.rootMod +
                                              state.audioPitchSemitones) %
                                          12 +
                                      12) %
                                  12;
                              final modeLabel = report.keyResult.mode == 'minor'
                                  ? 'Menor'
                                  : 'Mayor';
                              return Text(
                                '${latRoots[effRoot]} $modeLabel',
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14.2,
                                  fontWeight: FontWeight.w900,
                                  color: context.palette.textPrimary,
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Tooltip(
                      message: 'Restaurar tono original (0 st)',
                      child: InkWell(
                        key: const ValueKey('audio_pitch_reset_btn'),
                        borderRadius: BorderRadius.circular(4),
                        onTap: () => notifier.setAudioPitchSemitones(0),
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: FaIcon(
                            FontAwesomeIcons.rotateLeft,
                            size: 9.5,
                            color: state.audioPitchSemitones != 0
                                ? const Color(0xFF0284C7)
                                : context.palette.textFaint,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),

          // ─── Selector vertical de Hilera (Af / Med / Ad) ─────────────────
          SizedBox(
            height: AudioTransportConstants.loadAudioButtonSize,
            width: 38,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final h in AccordionHilera.values) ...[
                  if (h != AccordionHilera.afuera) const SizedBox(height: 2),
                  Expanded(
                    child: Tooltip(
                      message:
                          'Hilera ${h.label} · ${HileraScaleQuantizer.hileraScaleLabel(state.tuning1, h)}',
                      child: InkWell(
                        key: ValueKey('hilera_btn_${h.name}'),
                        borderRadius: BorderRadius.circular(5),
                        onTap: () => notifier.setTargetHilera(h),
                        child: Container(
                          width: double.infinity,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: state.selectedHilera == h
                                ? const Color(0xFF0284C7)
                                : context.palette.surface,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: state.selectedHilera == h
                                  ? const Color(0xFF0369A1)
                                  : context.palette.border,
                              width: 0.9,
                            ),
                          ),
                          child: Text(
                            switch (h) {
                              AccordionHilera.afuera => 'Af',
                              AccordionHilera.medio => 'Med',
                              AccordionHilera.adentro => 'Ad',
                            },
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: state.selectedHilera == h
                                  ? Colors.white
                                  : context.palette.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),

          // ─── Control de Velocidad (0.25x - 3.0x) ────────────────────────
          Container(
            constraints: const BoxConstraints(
              minHeight: AudioTransportConstants.loadAudioButtonSize,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: context.palette.surfaceMuted,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: context.palette.borderSubtle),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _PlaybackMiniBtn(
                      key: const ValueKey('audio_speed_dec_btn'),
                      icon: FontAwesomeIcons.minus,
                      tooltip: 'Disminuir velocidad (0.25x–3.0x)',
                      size: 26,
                      iconSize: 11.5,
                      onTap: () => notifier.stepAudioPlaybackRate(-1),
                    ),
                    const SizedBox(width: 6),
                    _PlaybackMiniBtn(
                      key: const ValueKey('audio_speed_inc_btn'),
                      icon: FontAwesomeIcons.plus,
                      tooltip: 'Aumentar velocidad (hasta 3.0x)',
                      size: 26,
                      iconSize: 11.5,
                      onTap: () => notifier.stepAudioPlaybackRate(1),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                SizedBox(
                  width: 108,
                  height: 14,
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 5,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 8,
                      ),
                    ),
                    child: Slider(
                      key: const ValueKey('audio_speed_slider'),
                      value: state.audioPlaybackRate,
                      min: AudioTransportConstants.minPlaybackRate,
                      max: AudioTransportConstants.maxPlaybackRate,
                      activeColor: const Color(0xFF0284C7),
                      inactiveColor: context.palette.borderSubtle,
                      onChanged: notifier.setAudioPlaybackRate,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${state.audioPlaybackRate.toStringAsFixed(2)}x',
                      key: const ValueKey('audio_speed_label'),
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        fontFamily: 'monospace',
                        color: context.palette.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Tooltip(
                      message: 'Restaurar velocidad a 1.00x',
                      child: InkWell(
                        key: const ValueKey('audio_speed_reset_btn'),
                        borderRadius: BorderRadius.circular(4),
                        onTap: () => notifier.setAudioPlaybackRate(1.0),
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: FaIcon(
                            FontAwesomeIcons.rotateLeft,
                            size: 9.5,
                            color: (state.audioPlaybackRate - 1.0).abs() > 0.005
                                ? const Color(0xFF0284C7)
                                : context.palette.textFaint,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),

          // ─── Botón de Desacople / Acople Eficaz ──────────────────────────
          Tooltip(
            message: state.isSongBarUndocked
                ? 'Volver a acoplar la barra de la canción'
                : 'Desacoplar barra de la canción (mover libremente)',
            child: InkWell(
              onTap: notifier.toggleUndockSongBar,
              borderRadius: BorderRadius.circular(6),
              child: Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: state.isSongBarUndocked
                      ? context.palette.tintBlue
                      : context.palette.surfaceMuted,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: state.isSongBarUndocked
                        ? const Color(0xFF3B82F6)
                        : context.palette.border,
                  ),
                ),
                child: FaIcon(
                  state.isSongBarUndocked
                      ? FontAwesomeIcons.compress
                      : FontAwesomeIcons.arrowUpRightFromSquare,
                  size: 9.5,
                  color: state.isSongBarUndocked
                      ? const Color(0xFF2563EB)
                      : context.palette.textMuted,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),

          // ─── Control de BPM del Compás (Slider con -/+ y valor grande) ───
          Builder(
            builder: (context) {
              final currentBpm =
                  (report?.bpm ?? state.manualMetronomeBpm.round())
                      .clamp(40, 240);
              return Container(
                height: AudioTransportConstants.loadAudioButtonSize,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: context.palette.surfaceMuted,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: context.palette.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'BPM COMPÁS',
                          style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.w800,
                            color: context.palette.textMuted,
                            letterSpacing: 0.4,
                          ),
                        ),
                        const SizedBox(height: 4),
                        SizedBox(
                          width: 104,
                          height: 20,
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 3.5,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 6,
                              ),
                              overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 10,
                              ),
                            ),
                            child: Slider(
                              key: const ValueKey('compas_bpm_slider'),
                              value: currentBpm.toDouble(),
                              min: 40.0,
                              max: 240.0,
                              activeColor: const Color(0xFF0284C7),
                              inactiveColor: context.palette.borderSubtle,
                              onChanged: (v) =>
                                  notifier.updateAudioBpm(v.round()),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 6),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 68,
                          child: TextFormField(
                            key: ValueKey('compas_bpm_large_value_$currentBpm'),
                            initialValue: '$currentBpm',
                            keyboardType: TextInputType.number,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              height: 1.0,
                              color: context.palette.textPrimary,
                              fontFamily: 'monospace',
                            ),
                            decoration: InputDecoration(
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 3,
                              ),
                              border: OutlineInputBorder(
                                borderSide: BorderSide(
                                  color: context.palette.border,
                                ),
                              ),
                            ),
                            onFieldSubmitted: (value) {
                              final parsed = int.tryParse(value.trim());
                              if (parsed != null) {
                                notifier.updateAudioBpm(parsed.clamp(40, 240));
                              }
                            },
                          ),
                        ),
                        const SizedBox(height: 3),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Tooltip(
                              message: 'Disminuir BPM (-1)',
                              child: InkWell(
                                key: const ValueKey('compas_bpm_dec_btn'),
                                borderRadius: BorderRadius.circular(4),
                                onTap: () => notifier.updateAudioBpm(
                                  (currentBpm - 1).clamp(40, 240),
                                ),
                                child: Container(
                                  width: 32,
                                  height: 19,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: context.palette.surface,
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color: context.palette.border,
                                      width: 0.8,
                                    ),
                                  ),
                                  child: FaIcon(
                                    FontAwesomeIcons.minus,
                                    size: 9.5,
                                    color: context.palette.textSecondary,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Tooltip(
                              message: 'Aumentar BPM (+1)',
                              child: InkWell(
                                key: const ValueKey('compas_bpm_inc_btn'),
                                borderRadius: BorderRadius.circular(4),
                                onTap: () => notifier.updateAudioBpm(
                                  (currentBpm + 1).clamp(40, 240),
                                ),
                                child: Container(
                                  width: 32,
                                  height: 19,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: context.palette.surface,
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color: context.palette.border,
                                      width: 0.8,
                                    ),
                                  ),
                                  child: FaIcon(
                                    FontAwesomeIcons.plus,
                                    size: 9.5,
                                    color: context.palette.textSecondary,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(width: 8),

          // ─── Control unificado de Sincronización (3 enlaces) ─────────────
          const _UnifiedSyncMenuButton(),
        ],
        ),
      ),
    );
  }
}

/// Botón y panel unificado de sincronización para los 3 enlaces principales:
/// 1) Canción ↔ Compás, 2) Compás ↔ Diapasón, 3) Bajos ↔ Compás / Canción.
class _UnifiedSyncMenuButton extends ConsumerWidget {
  const _UnifiedSyncMenuButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(accordionSimulatorProvider);
    final notifier = ref.read(accordionSimulatorProvider.notifier);

    final activeCount = (state.isAudioCoupled ? 1 : 0) +
        (state.syncDiapason ? 1 : 0) +
        (state.isBassBpmSyncedWithCompas ? 1 : 0);

    final Color bg;
    final Color border;
    final Color fg;
    if (activeCount == 3) {
      bg = context.palette.tintGreen;
      border = const Color(0xFF16A34A);
      fg = context.palette.tintGreenText;
    } else if (activeCount > 0) {
      bg = context.palette.tintBlue;
      border = const Color(0xFF0284C7);
      fg = context.palette.tintBlueText;
    } else {
      bg = context.palette.surfaceMuted;
      border = context.palette.border;
      fg = context.palette.textMuted;
    }

    return MenuAnchor(
      alignmentOffset: const Offset(0, 4),
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(context.palette.surface),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(8),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(10)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: context.palette.border),
          ),
        ),
      ),
      menuChildren: [
        Consumer(
          builder: (context, ref, _) {
            final s = ref.watch(accordionSimulatorProvider);
            final n = ref.read(accordionSimulatorProvider.notifier);
            return SizedBox(
              width: 270,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      FaIcon(
                        FontAwesomeIcons.link,
                        size: 11,
                        color: context.palette.tintBlueText,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Sincronización',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            color: context.palette.textPrimary,
                          ),
                        ),
                      ),
                      TextButton(
                        key: const ValueKey('sync_all_on_btn'),
                        onPressed: () => n.setAllSyncLinks(true),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          'Todo',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: context.palette.tintGreenText,
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      TextButton(
                        key: const ValueKey('sync_all_off_btn'),
                        onPressed: () => n.setAllSyncLinks(false),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          'Libre',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: context.palette.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Divider(height: 12, color: context.palette.borderSubtle),
                  _SyncLinkTile(
                    tileKey: const ValueKey('sync_link_song_compas'),
                    title: 'Canción ↔ Compás',
                    subtitle: 'El audio y el compás avanzan juntos',
                    value: s.isAudioCoupled,
                    onTap: n.toggleAudioCoupling,
                  ),
                  const SizedBox(height: 6),
                  _SyncLinkTile(
                    tileKey: const ValueKey('sync_link_compas_diapason'),
                    title: 'Compás ↔ Diapasón',
                    subtitle: 'El diapasón muestra los acordes del compás',
                    value: s.syncDiapason,
                    onTap: n.toggleSyncDiapason,
                  ),
                  const SizedBox(height: 6),
                  _SyncLinkTile(
                    tileKey: const ValueKey('sync_link_bass_compas_song'),
                    title: 'Bajos ↔ Compás / Canción',
                    subtitle: 'Los bajos siguen el tempo del compás y audio',
                    value: s.isBassBpmSyncedWithCompas,
                    onTap: n.toggleBassBpmSyncWithCompas,
                  ),
                ],
              ),
            );
          },
        ),
      ],
      builder: (context, controller, child) {
        return Tooltip(
          message: 'Gestionar sincronización ($activeCount/3 activos)',
          child: InkWell(
            key: const ValueKey('unified_sync_menu_btn'),
            onTap: () {
              if (controller.isOpen) {
                controller.close();
              } else {
                controller.open();
              }
            },
            onDoubleTap: () => notifier.setAllSyncLinks(activeCount < 3),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 56,
              height: AudioTransportConstants.loadAudioButtonSize,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: border, width: 1.2),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FaIcon(
                    activeCount > 0
                        ? FontAwesomeIcons.link
                        : FontAwesomeIcons.linkSlash,
                    size: 15,
                    color: fg,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'SYNC',
                    style: TextStyle(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w900,
                      color: fg,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: context.palette.surface.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '$activeCount/3',
                      style: TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w900,
                        color: fg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SyncLinkTile extends StatelessWidget {
  final Key tileKey;
  final String title;
  final String subtitle;
  final bool value;
  final VoidCallback onTap;

  const _SyncLinkTile({
    required this.tileKey,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: tileKey,
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: value ? context.palette.tintBlue : context.palette.surfaceMuted,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: value ? const Color(0xFF7DD3FC) : context.palette.borderSubtle,
          ),
        ),
        child: Row(
          children: [
            FaIcon(
              value ? FontAwesomeIcons.link : FontAwesomeIcons.linkSlash,
              size: 12,
              color: value ? const Color(0xFF0284C7) : context.palette.textFaint,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: value
                          ? context.palette.textPrimary
                          : context.palette.textSecondary,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 9.5,
                      color: context.palette.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(
              height: 22,
              child: Switch(
                value: value,
                onChanged: (_) => onTap(),
                activeThumbColor: context.palette.surface,
                activeTrackColor: const Color(0xFF0284C7),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Widget de Marquesina suave para texto en desplazamiento continuo o rebote.
class _MarqueeText extends StatefulWidget {
  final String text;
  final TextStyle style;

  const _MarqueeText({
    required this.text,
    required this.style,
  });

  @override
  State<_MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<_MarqueeText> {
  late final ScrollController _scrollController;
  Timer? _timer;
  bool _scrollingForward = true;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startAnimation());
  }

  void _startAnimation() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 50), (timer) {
      if (!mounted || !_scrollController.hasClients) return;
      final max = _scrollController.position.maxScrollExtent;
      if (max <= 0) return;

      final current = _scrollController.offset;
      if (_scrollingForward) {
        final next = current + 1.2;
        if (next >= max) {
          _scrollingForward = false;
          timer.cancel();
          Future.delayed(const Duration(milliseconds: 1400), () {
            if (mounted) _startAnimation();
          });
        } else {
          _scrollController.jumpTo(next);
        }
      } else {
        final next = current - 2.2;
        if (next <= 0) {
          _scrollingForward = true;
          timer.cancel();
          Future.delayed(const Duration(milliseconds: 1400), () {
            if (mounted) _startAnimation();
          });
        } else {
          _scrollController.jumpTo(next);
        }
      }
    });
  }

  @override
  void didUpdateWidget(covariant _MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
      _scrollingForward = true;
      _startAnimation();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      controller: _scrollController,
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      child: Text(
        widget.text,
        style: widget.style,
        maxLines: 1,
      ),
    );
  }
}

/// Botón pequeño y elegante de transporte para la barra horizontal.
class _PlaybackMiniBtn extends StatelessWidget {
  final dynamic icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool isPrimary;
  final bool isPlaying;
  final double size;
  final double iconSize;

  const _PlaybackMiniBtn({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.isPrimary = false,
    this.isPlaying = false,
    this.size = 22,
    this.iconSize = 8.5,
  });

  @override
  Widget build(BuildContext context) {
    final bgColor = isPrimary
        ? (isPlaying ? const Color(0xFFEF4444) : const Color(0xFF0284C7))
        : context.palette.surface;
    final iconColor = isPrimary ? Colors.white : context.palette.textSecondary;
    final borderColor = isPrimary ? bgColor : context.palette.border;

    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(5),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: borderColor, width: 0.8),
            boxShadow: isPrimary
                ? [
                    BoxShadow(
                      color: bgColor.withValues(alpha: 0.3),
                      blurRadius: 3,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Center(
            child: FaIcon(
              icon,
              size: iconSize,
              color: iconColor,
            ),
          ),
        ),
      ),
    );
  }
}

/// Badge clickeable agrupado para opciones conjuntas (Tono, BPM, Cargar Acordes).
class _GroupedOptionBadge extends StatelessWidget {
  final dynamic icon;
  final String label;
  final String tooltip;
  final Color background;
  final Color border;
  final Color foreground;
  final VoidCallback onTap;

  const _GroupedOptionBadge({
    super.key,
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.background,
    required this.border,
    required this.foreground,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(5),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: border, width: 0.8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FaIcon(icon, size: 8.5, color: foreground),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Botón cuadrado (68x68) con ícono de acordeón para alternar A1 (Verde) y A2 (Azul).
class _LiveMicSquareBtn extends StatefulWidget {
  const _LiveMicSquareBtn();

  @override
  State<_LiveMicSquareBtn> createState() => _LiveMicSquareBtnState();
}

class _LiveMicSquareBtnState extends State<_LiveMicSquareBtn> {
  bool _isListening = false;
  Timer? _pollTimer;
  String? _detectedNote;
  String? _detectedChord;

  @override
  void dispose() {
    _pollTimer?.cancel();
    if (_isListening) {
      AcordeonEngineFFI.instance.stopMicCapture();
    }
    super.dispose();
  }

  void _toggleMic() {
    if (_isListening) {
      _pollTimer?.cancel();
      _pollTimer = null;
      AcordeonEngineFFI.instance.stopMicCapture();
      setState(() {
        _isListening = false;
        _detectedNote = null;
        _detectedChord = null;
      });
      return;
    }

    final started = AcordeonEngineFFI.instance.startMicCapture();
    if (!started) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No se pudo iniciar el micrófono (requiere acordeon_engine.dll actualizado en Windows).',
            ),
            duration: Duration(seconds: 3),
          ),
        );
      }
      return;
    }

    setState(() => _isListening = true);
    _pollTimer = Timer.periodic(const Duration(milliseconds: 120), (_) {
      final raw = AcordeonEngineFFI.instance.pollMicDetectionJson();
      if (raw == null || !mounted) return;
      try {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        setState(() {
          _detectedNote = map['noteName'] as String?;
          _detectedChord = map['chordSymbol'] as String?;
        });
      } catch (_) {}
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final subLabel = _isListening
        ? (_detectedNote ?? _detectedChord ?? 'ON')
        : 'Mic';
    return Tooltip(
      message: _isListening
          ? 'Detener micrófono (${_detectedNote ?? '—'} · ${_detectedChord ?? '—'})'
          : 'Capturar sonido de acordeón real (Windows)',
      child: InkWell(
        key: const ValueKey('live_mic_accordion_btn'),
        onTap: _toggleMic,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 48,
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
          decoration: BoxDecoration(
            color: _isListening
                ? const Color(0xFFDC2626)
                : palette.surfaceMuted,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: _isListening ? const Color(0xFF991B1B) : palette.border,
              width: 1.0,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FaIcon(
                _isListening
                    ? FontAwesomeIcons.microphoneLines
                    : FontAwesomeIcons.microphone,
                size: 16,
                color: _isListening
                    ? palette.onSolidAccent
                    : palette.textSecondary,
              ),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  subLabel,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800,
                    color: _isListening
                        ? palette.onSolidAccent
                        : palette.textPrimary,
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

class _AccordionToggleSquareBtn extends StatelessWidget {
  final String label;
  final bool isActive;
  final Color activeBg;
  final Color activeBorder;
  final Color activeText;
  final VoidCallback onTap;

  const _AccordionToggleSquareBtn({
    super.key,
    required this.label,
    required this.isActive,
    required this.activeBg,
    required this.activeBorder,
    required this.activeText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Mostrar / ocultar Acordeón $label',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: AudioTransportConstants.loadAudioButtonSize,
          height: AudioTransportConstants.loadAudioButtonSize,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isActive ? activeBg : context.palette.surfaceMuted,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isActive ? activeBorder : context.palette.border,
              width: 1.2,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: Image.asset(
                  'assets/accordion_icon.jpg',
                  width: 24,
                  height: 24,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  color: isActive ? activeText : context.palette.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}