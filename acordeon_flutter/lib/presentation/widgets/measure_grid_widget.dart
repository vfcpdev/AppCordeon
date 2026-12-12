import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/constants/audio_transport_constants.dart';
import '../../core/constants/enums.dart';
import '../../core/constants/layout_constants.dart';
import '../../core/text/chord_text_fitter.dart';
import '../../domain/services/bass_rhythm_catalog.dart';
import '../../domain/theory/chord_catalog.dart';
import '../../domain/theory/chord_detector_engine.dart';
import '../../domain/theory/second_voice_engine.dart';
import '../controllers/accordion_controller.dart';
import 'active_chord_banner_widget.dart';
import 'edit_audio_key_bpm_dialog.dart';
import 'compas_config_panel.dart';
import 'compas_library_dialog.dart';
import 'floating_timeline_compas_widget.dart';
import 'scale_theory_modal_dialog.dart';
import 'tonic_notes_matrix_widget.dart';

class MeasureGridWidget extends ConsumerStatefulWidget {
  final int accordionNumber;
  final double? width;
  final bool isUndocked;
  final LayerLink? chordQualityLink;

  const MeasureGridWidget({
    super.key,
    this.accordionNumber = 1,
    this.width,
    this.isUndocked = false,
    this.chordQualityLink,
  });

  @override
  ConsumerState<MeasureGridWidget> createState() => _MeasureGridWidgetState();
}

class _MeasureGridWidgetState extends ConsumerState<MeasureGridWidget> {
  late final ScrollController _compasScrollController;
  int? _autoScrollTargetBar;

  @override
  void initState() {
    super.initState();
    _compasScrollController = ScrollController();
  }

  @override
  void dispose() {
    _compasScrollController.dispose();
    super.dispose();
  }

  void _scrollToBar(int barIndex) {
    if (_compasScrollController.hasClients) {
      final target = (barIndex * CompasCardMetrics.measureRowHeight).clamp(
        0.0,
        _compasScrollController.position.maxScrollExtent,
      );
      _compasScrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeInOutCubic,
      );
    }
  }

  /// Mantiene el compás activo en el cuarto superior del grid de compases,
  /// usando la altura real medida del viewport (sin deriva acumulada) y
  /// adaptando la velocidad del scroll para BPMs > 100 (y velocidades > 1.0x).
  void _handlePlaybackAutoScroll(int currentBar) {
    if (!_compasScrollController.hasClients) return;
    final state = ref.read(accordionSimulatorProvider);
    if (!state.isPlayingAudio) return;
    if (_autoScrollTargetBar == currentBar) return;
    _autoScrollTargetBar = currentBar;

    final totalBars = state
        .compasGridFor(widget.accordionNumber)
        .measures
        .length;
    final position = _compasScrollController.position;
    final currentOffset = position.pixels;
    final maxScroll = position.maxScrollExtent;
    final viewportHeight = position.viewportDimension;
    final effectiveViewport = viewportHeight > 80 ? viewportHeight : 330.0;

    // Altura real promedio por compás (evita cualquier desfase en compases avanzados)
    final realRowHeight = totalBars > 0 && (maxScroll + effectiveViewport) > 0
        ? (maxScroll + effectiveViewport) / totalBars
        : CompasCardMetrics.measureRowHeight;

    // Anclar el compás activo en el cuarto superior del grid (~12% desde arriba)
    // dejando ~4-5 compases futuros siempre visibles para lectura anticipada.
    final topQuarterLead = (effectiveViewport * 0.12).clamp(
      0.0,
      realRowHeight * 0.75,
    );
    final barTop = currentBar * realRowHeight;
    final target = currentBar == 0
        ? 0.0
        : (barTop - topQuarterLead).clamp(0.0, maxScroll);

    final delta = (target - currentOffset).abs();
    if (delta <= 1.5) return;

    // Calcular BPM efectivo (BPM base * velocidad de reproducción)
    final baseBpm =
        (state.audioReport?.effectiveBpm ?? state.manualMetronomeBpm).clamp(
          40.0,
          260.0,
        );
    final effectiveBpm = (baseBpm * state.audioPlaybackRate).clamp(40.0, 400.0);
    final isLargeJump = delta > effectiveViewport * 1.5;

    if (isLargeJump && effectiveBpm > 130.0) {
      _compasScrollController.jumpTo(target);
      return;
    }

    final int durationMs;
    final Curve curve;
    if (effectiveBpm > 100.0) {
      // Para BPM > 100: transición rápida y proporcional al compás para no atrasarse
      final barDurationMs = (4.0 * 60000.0) / effectiveBpm;
      durationMs = (barDurationMs * 0.075).round().clamp(65, 140);
      curve = Curves.easeOutQuad;
    } else {
      durationMs = isLargeJump ? 160 : 210;
      curve = Curves.easeOutCubic;
    }

    _compasScrollController.animateTo(
      target,
      duration: Duration(milliseconds: durationMs),
      curve: curve,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(accordionSimulatorProvider);
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final isPrimary = widget.accordionNumber == 1;
    final isScalePanelDisabled =
        widget.accordionNumber == 2 && state.isIndependentA2Active;
    final isPlayingScale = state.isPlayingScaleFor(widget.accordionNumber);
    final gridState = state.compasGridFor(widget.accordionNumber);
    final measures = gridState.measures;
    final markedBeats = gridState.selection.markedBeats;
    final multiBeatAssignmentTargets = gridState.selection.targetBeats;
    final yellowDecisionBeats = gridState.yellowDecisionBeats;
    final selectedBar = state.selectedBarIndexFor(widget.accordionNumber);
    final selectedBeat = state.selectedBeatIndexFor(widget.accordionNumber);

    // Al cargar un nuevo archivo de audio, reiniciar el scroll vertical al compás 0 (inicio de la sección)
    ref.listen<String?>(
      accordionSimulatorProvider.select((s) => s.loadedAudioFileName),
      (prevFile, currentFile) {
        if (currentFile != null && currentFile != prevFile) {
          _autoScrollTargetBar = null;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _scrollToBar(0);
          });
        }
      },
    );

    // Al iniciar/detener la reproducción, sincronizar o reiniciar el objetivo de auto-scroll
    ref.listen<bool>(
      accordionSimulatorProvider.select((s) => s.isPlayingAudio),
      (wasPlaying, isPlaying) {
        _autoScrollTargetBar = null;
        if (isPlaying && !(wasPlaying ?? false)) {
          final currentBar = ref
              .read(accordionSimulatorProvider)
              .selectedBarIndexFor(widget.accordionNumber);
          if (currentBar != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              _handlePlaybackAutoScroll(currentBar);
            });
          }
        }
      },
    );

    // Escucha cambios de compás durante reproducción/audio para scroll automático fluido
    ref.listen<int?>(
      accordionSimulatorProvider.select(
        (s) => s.selectedBarIndexFor(widget.accordionNumber),
      ),
      (prevBar, currentBar) {
        if (currentBar != null && currentBar != prevBar) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _handlePlaybackAutoScroll(currentBar);
          });
        }
      },
    );

    final totalBeats = measures.length * 4;
    final allMarked =
        totalBeats > 0 &&
        (state.isMultiBeatAssignmentMode
            ? multiBeatAssignmentTargets.length >= totalBeats
            : markedBeats.length >= totalBeats);
    final hasMarks = state.isMultiBeatAssignmentMode
        ? multiBeatAssignmentTargets.isNotEmpty
        : (markedBeats.isNotEmpty || multiBeatAssignmentTargets.isNotEmpty);

    // Resaltado sincronizado: Audio (amarillo) vs Compás/BPM (verde)
    int? audioBeatBarIdx;
    int? audioBeatSubIdx;
    int? bpmBeatBarIdx;
    int? bpmBeatSubIdx;
    if (state.audioReport != null) {
      final report = state.audioReport!;
      if (state.isPlayingAudio) {
        final audioBpm = report.effectiveBpm;
        final audioRel = (state.currentAudioTime - report.firstBeatOffset)
            .clamp(0.0, double.infinity);
        final audioTotal = (audioRel * audioBpm / 60.0).floor();
        if (measures.isNotEmpty) {
          audioBeatBarIdx = (audioTotal ~/ 4).clamp(0, measures.length - 1);
          audioBeatSubIdx = audioTotal % 4;
        }
        bpmBeatBarIdx = selectedBar;
        bpmBeatSubIdx = selectedBeat;
      } else {
        // Al terminar de analizar el BPM (en reposo): resaltar en amarillo el pulso inicial del audio
        // y en verde el compás del BPM para verificar coincidencia.
        audioBeatBarIdx = 0;
        audioBeatSubIdx = 0;
        bpmBeatBarIdx = selectedBar ?? 0;
        bpmBeatSubIdx = selectedBeat ?? 0;
      }
    }
    final effectiveWidth = widget.width ?? CompasCardMetrics.gridWidth;

    // Detectar si hay un acorde seleccionado en algún cuadro del compás o en el constructor
    String? selectedChord;
    if (selectedBar != null &&
        selectedBeat != null &&
        selectedBar >= 0 &&
        selectedBar < measures.length) {
      final row = measures[selectedBar];
      if (selectedBeat >= 0 && selectedBeat < row.beats.length) {
        final c = row.beats[selectedBeat].chord.trim();
        if (c.isNotEmpty) selectedChord = c;
      }
    }

    final fc = state.freeChordFor(widget.accordionNumber);
    final constructorChord = ChordCatalog.symbolFor(
      root: fc.root,
      type: fc.type,
      extension: fc.fourth,
      bass: fc.bass,
      latin: state.notation != NotationMode.alemana,
    );
    final hasSelectedCell =
        selectedBar != null &&
        selectedBeat != null &&
        selectedBar >= 0 &&
        selectedBar < measures.length &&
        selectedBeat >= 0 &&
        selectedBeat < measures[selectedBar].beats.length;
    final assignmentTargetCount = multiBeatAssignmentTargets.length;
    final canToggleMultiBeatAssignment =
        constructorChord.isNotEmpty || state.isMultiBeatAssignmentMode;

    return SizedBox(
      width: effectiveWidth,
      child: SingleChildScrollView(
        physics: const ClampingScrollPhysics(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Focus(
              autofocus: false,
              onKeyEvent: (node, event) {
                if (event is KeyDownEvent) {
                  final isAnyEditing =
                      FocusManager.instance.primaryFocus?.context?.widget
                          is EditableText;
                  if (!isAnyEditing) {
                    final isControlOrMeta =
                        HardwareKeyboard.instance.isControlPressed ||
                        HardwareKeyboard.instance.isMetaPressed;
                    if (isControlOrMeta &&
                        event.logicalKey == LogicalKeyboardKey.keyZ) {
                      if (HardwareKeyboard.instance.isShiftPressed) {
                        final ok = notifier.redoGrid(
                          accordionNumber: widget.accordionNumber,
                        );
                        if (ok && mounted) {
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              const SnackBar(
                                content: Text('Rehecho cambio en compases.'),
                                duration: Duration(milliseconds: 1200),
                              ),
                            );
                        }
                        return KeyEventResult.handled;
                      } else {
                        final ok = notifier.undoGrid(
                          accordionNumber: widget.accordionNumber,
                        );
                        if (ok && mounted) {
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              const SnackBar(
                                content: Text('Deshecho cambio en compases.'),
                                duration: Duration(milliseconds: 1200),
                              ),
                            );
                        }
                        return KeyEventResult.handled;
                      }
                    } else if (isControlOrMeta &&
                        event.logicalKey == LogicalKeyboardKey.keyY) {
                      final ok = notifier.redoGrid(
                        accordionNumber: widget.accordionNumber,
                      );
                      if (ok && mounted) {
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            const SnackBar(
                              content: Text('Rehecho cambio en compases.'),
                              duration: Duration(milliseconds: 1200),
                            ),
                          );
                      }
                      return KeyEventResult.handled;
                    } else if (event.logicalKey == LogicalKeyboardKey.space) {
                      final res = notifier.markLiveChordChange(
                        accordionNumber: widget.accordionNumber,
                      );
                      if (res != null) {
                        return KeyEventResult.handled;
                      }
                    }
                  }
                }
                return KeyEventResult.ignored;
              },
              child: Container(
                key: const ValueKey('measure_grid_section_card'),
                width: effectiveWidth,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: context.palette.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: context.palette.border),
                  boxShadow: [
                    BoxShadow(
                      color: context.palette.shadow.withValues(alpha: 0.05),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. Cabecera superior: título del Compás, con la misma tipografía que Acorde.
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isPrimary
                            ? context.palette.surfaceMuted
                            : context.palette.tintGreen,
                        border: Border(
                          bottom: BorderSide(
                            color: isPrimary
                                ? context.palette.borderSubtle
                                : context.palette.tintGreenBorder,
                          ),
                        ),
                      ),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final naturalWidth = constraints.maxWidth > 340.0
                              ? constraints.maxWidth
                              : 340.0;
                          return FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: SizedBox(
                              width: naturalWidth,
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _MetronomeButton(
                                        accordionNumber: widget.accordionNumber,
                                        isActive: state.isMetronomeActive,
                                        onTap: notifier.toggleMetronome,
                                      ),
                                      const SizedBox(width: 4),
                                      // Botón para abrir/cerrar la Banda Flotante de Compás (línea de tiempo)
                                      _FloatingTimelineToggleBtn(
                                        accordionNumber: widget.accordionNumber,
                                      ),
                                      const SizedBox(width: 4),
                                      Tooltip(
                                        message:
                                            'Cambiar métrica del compás (4/4 ↔ 6/8)',
                                        child: InkWell(
                                          key: ValueKey(
                                            'compas_time_signature_btn_',
                                          ),
                                          onTap: notifier
                                              .toggleCompasTimeSignature,
                                          borderRadius: BorderRadius.circular(
                                            5,
                                          ),
                                          child: Container(
                                            height: 29,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                            ),
                                            alignment: Alignment.center,
                                            decoration: BoxDecoration(
                                              color:
                                                  state.compasTimeSignature ==
                                                      '6/8'
                                                  ? context.palette.tintBlue
                                                  : context
                                                        .palette
                                                        .surfaceSunken,
                                              borderRadius:
                                                  BorderRadius.circular(5),
                                              border: Border.all(
                                                color:
                                                    state.compasTimeSignature ==
                                                        '6/8'
                                                    ? const Color(0xFF0284C7)
                                                    : context.palette.border,
                                                width: 0.8,
                                              ),
                                            ),
                                            child: Text(
                                              state.compasTimeSignature,
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w900,
                                                color:
                                                    state.compasTimeSignature ==
                                                        '6/8'
                                                    ? context
                                                          .palette
                                                          .tintBlueText
                                                    : context
                                                          .palette
                                                          .textPrimary,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      const Flexible(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerLeft,
                                          child: _CompasBpmCompactWidget(),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),

                    const SizedBox(height: 6),
                    _CompasAudioTransportBar(
                      accordionNumber: widget.accordionNumber,
                      isDeleteEnabled: hasMarks || hasSelectedCell,
                      deleteTooltip: allMarked
                          ? 'Borrar todos los acordes de la cuadrícula'
                          : (hasMarks
                                ? 'Borrar acordes de los cuadros seleccionados'
                                : (hasSelectedCell
                                      ? 'Resetear cuadro de texto (C${selectedBar + 1}.${selectedBeat + 1}) para no ejecutar acorde'
                                      : 'Selecciona un cuadro de texto o marca casillas para resetear/borrar')),
                      onDeleteTap: () {
                        if (!hasMarks && !hasSelectedCell) {
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Selecciona un cuadro de texto o marca casillas para resetear/borrar acordes.',
                                ),
                                duration: Duration(seconds: 2),
                              ),
                            );
                          return;
                        }
                        if (hasMarks) {
                          final deleted = allMarked
                              ? notifier.deleteAllGridChords(
                                  accordionNumber: widget.accordionNumber,
                                )
                              : notifier.deleteMarkedGridChords(
                                  accordionNumber: widget.accordionNumber,
                                );
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                allMarked
                                    ? (deleted > 0
                                          ? 'Acordes borrados de la cuadrícula.'
                                          : 'La cuadrícula ya está vacía.')
                                    : (deleted > 0
                                          ? 'Se borraron $deleted acordes de los cuadros seleccionados.'
                                          : 'No hay acordes en los cuadros seleccionados.'),
                              ),
                              duration: const Duration(seconds: 2),
                            ),
                          );
                        } else if (hasSelectedCell) {
                          final hadChord =
                              selectedChord != null && selectedChord.isNotEmpty;
                          notifier.resetSelectedBeatChord(
                            accordionNumber: widget.accordionNumber,
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                hadChord
                                    ? 'Cuadro de texto del compás ${selectedBar + 1}.${selectedBeat + 1} reseteado (silencio, no se ejecuta acorde).'
                                    : 'El cuadro de texto del compás ${selectedBar + 1}.${selectedBeat + 1} ya está vacío (silencio).',
                              ),
                              duration: const Duration(seconds: 2),
                            ),
                          );
                        }
                      },
                    ),
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 3.0,
                        vertical: 4.0,
                      ),
                      child: Container(
                        constraints: const BoxConstraints(
                          maxHeight:
                              CompasCardMetrics.measureRowHeight * 4 + 28,
                        ),
                        // Aislamiento completo del scroll del compás:
                        // 1. NotificationListener absorbe las notificaciones de scroll para que no viajen a HomeScreen.
                        // 2. Listener + pointerSignalResolver consume los eventos de rueda del ratón/trackpad,
                        //    evitando que muevan el resto de la interfaz principal.
                        child: NotificationListener<ScrollNotification>(
                          onNotification: (notification) => true,
                          child: Listener(
                            onPointerSignal: (pointerSignal) {
                              if (pointerSignal is PointerScrollEvent) {
                                GestureBinding.instance.pointerSignalResolver
                                    .register(pointerSignal, (event) {});
                                if (_compasScrollController.hasClients) {
                                  final pos = _compasScrollController.position;
                                  final newOffset =
                                      (pos.pixels +
                                              pointerSignal.scrollDelta.dy)
                                          .clamp(0.0, pos.maxScrollExtent);
                                  if (pos.pixels != newOffset) {
                                    _compasScrollController.jumpTo(newOffset);
                                  }
                                }
                              }
                            },
                            child:
                                ref.watch(
                                  floatingTimelineProvider.select(
                                    (s) => s.isVisible,
                                  ),
                                )
                                ? const SizedBox(
                                    height: 360,
                                    child: Stack(
                                      children: [
                                        FloatingTimelineCompasWidget(
                                          isEmbedded: true,
                                        ),
                                      ],
                                    ),
                                  )
                                : RawScrollbar(
                                    controller: _compasScrollController,
                                    thumbVisibility: true,
                                    trackVisibility: true,
                                    thickness: 8.0,
                                    radius: const Radius.circular(4),
                                    thumbColor: context.palette.textFaint,
                                    trackColor: context.palette.surfaceSunken,
                                    trackBorderColor:
                                        context.palette.borderSubtle,
                                    padding: EdgeInsets.zero,
                                    child: ListView.builder(
                                      controller: _compasScrollController,
                                      physics: const ClampingScrollPhysics(),
                                      padding: const EdgeInsets.only(right: 12),
                                      shrinkWrap: true,
                                      itemCount: measures.length,
                                      itemBuilder: (context, mIdx) {
                                        final measure = measures[mIdx];
                                        return Container(
                                          margin: const EdgeInsets.only(
                                            bottom: 5,
                                          ),
                                          clipBehavior: Clip.antiAlias,
                                          decoration: BoxDecoration(
                                            color: context.palette.surfaceMuted,
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                            border: Border.all(
                                              color: context.palette.border,
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              // Checkbox de marcado del compás, a la izquierda del
                                              // número: marca o desmarca los 4 tiempos del compás.
                                              Container(
                                                width: 15,
                                                height: CompasCardMetrics
                                                    .beatCellHeight,
                                                decoration: BoxDecoration(
                                                  color: context
                                                      .palette
                                                      .surfaceSunken,
                                                  border: Border(
                                                    right: BorderSide(
                                                      color: context
                                                          .palette
                                                          .borderSubtle,
                                                    ),
                                                  ),
                                                ),
                                                child: Center(
                                                  child: _BeatMarkCheckbox(
                                                    key: ValueKey(
                                                      'measure_checkbox_$mIdx',
                                                    ),
                                                    isChecked: notifier
                                                        .isMeasureMarked(
                                                          mIdx,
                                                          accordionNumber: widget
                                                              .accordionNumber,
                                                        ),
                                                    onTap: () => notifier
                                                        .toggleMeasureMark(
                                                          mIdx,
                                                          accordionNumber: widget
                                                              .accordionNumber,
                                                        ),
                                                  ),
                                                ),
                                              ),

                                              // Número de compás
                                              Container(
                                                width: 18,
                                                height: CompasCardMetrics
                                                    .beatCellHeight,
                                                decoration: BoxDecoration(
                                                  color:
                                                      state.mutedMeasures
                                                          .contains(mIdx)
                                                      ? context.palette.tintRed
                                                      : context
                                                            .palette
                                                            .surfaceSunken,
                                                  border: Border(
                                                    right: BorderSide(
                                                      color: context
                                                          .palette
                                                          .border,
                                                    ),
                                                  ),
                                                ),
                                                child: Center(
                                                  child: Text(
                                                    '${measure.barNumber}',
                                                    style: TextStyle(
                                                      fontSize: 9.0,
                                                      fontWeight:
                                                          FontWeight.w900,
                                                      color:
                                                          state.mutedMeasures
                                                              .contains(mIdx)
                                                          ? const Color(
                                                              0xFFDC2626,
                                                            )
                                                          : context
                                                                .palette
                                                                .textPrimary,
                                                      decoration:
                                                          state.mutedMeasures
                                                              .contains(mIdx)
                                                          ? TextDecoration
                                                                .lineThrough
                                                          : TextDecoration.none,
                                                    ),
                                                  ),
                                                ),
                                              ),

                                              // 4 Cuadros del compás en fila horizontal, uno al lado
                                              // del otro; separados por un hueco que deja ver el
                                              // fondo del compás como divisor entre cuadros.
                                              Expanded(
                                                child: Opacity(
                                                  opacity:
                                                      state.mutedMeasures
                                                          .contains(mIdx)
                                                      ? 0.38
                                                      : 1.0,
                                                  child: Row(
                                                    children: [
                                                      for (final entry
                                                          in measure.beats
                                                              .asMap()
                                                              .entries) ...[
                                                        if (entry.key > 0)
                                                          const SizedBox(
                                                            width: 1,
                                                          ),
                                                        Expanded(
                                                          child: _InlineBeatChordEditor(
                                                            accordionId: widget
                                                                .accordionNumber,
                                                            measureIndex: mIdx,
                                                            beatIndex:
                                                                entry.key,
                                                            totalMeasures:
                                                                measures.length,
                                                            chord: entry
                                                                .value
                                                                .chord,
                                                            timeText: entry
                                                                .value
                                                                .timeText,
                                                            startTime: entry
                                                                .value
                                                                .startTime,
                                                            endTime: entry
                                                                .value
                                                                .endTime,
                                                            bellows: entry
                                                                .value
                                                                .bellows,
                                                            isCurrentPlayhead:
                                                                state
                                                                    .isPlayingAudio &&
                                                                selectedBar ==
                                                                    mIdx &&
                                                                selectedBeat ==
                                                                    entry.key,
                                                            isAudioBeat:
                                                                audioBeatBarIdx ==
                                                                    mIdx &&
                                                                audioBeatSubIdx ==
                                                                    entry.key,
                                                            isBpmBeat:
                                                                bpmBeatBarIdx ==
                                                                    mIdx &&
                                                                bpmBeatSubIdx ==
                                                                    entry.key,
                                                            isMarked: notifier
                                                                .isBeatMarked(
                                                                  mIdx,
                                                                  entry.key,
                                                                  accordionNumber:
                                                                      widget
                                                                          .accordionNumber,
                                                                ),
                                                            isMultiBeatAssignmentMode:
                                                                state
                                                                    .isMultiBeatAssignmentMode,
                                                            isMultiBeatAssignmentTarget:
                                                                multiBeatAssignmentTargets
                                                                    .contains(
                                                                      AccordionSimulatorNotifier.beatKey(
                                                                        mIdx,
                                                                        entry
                                                                            .key,
                                                                      ),
                                                                    ),
                                                            onToggleMultiBeatAssignmentTarget:
                                                                () => notifier
                                                                    .toggleMultiBeatAssignmentTarget(
                                                                      mIdx,
                                                                      entry.key,
                                                                      accordionNumber:
                                                                          widget
                                                                              .accordionNumber,
                                                                    ),
                                                            isYellowDecision:
                                                                yellowDecisionBeats
                                                                    .contains(
                                                                      mIdx * 4 +
                                                                          entry
                                                                              .key,
                                                                    ),
                                                            isSelected:
                                                                selectedBar ==
                                                                    mIdx &&
                                                                selectedBeat ==
                                                                    entry.key,
                                                            notation:
                                                                state.notation,
                                                            onChanged: (newChord) {
                                                              notifier.updateMeasureBeat(
                                                                mIdx,
                                                                entry.key,
                                                                newChord,
                                                                accordionNumber:
                                                                    widget
                                                                        .accordionNumber,
                                                              );
                                                            },
                                                            onCopy: () => notifier
                                                                .copyChordFromBeat(
                                                                  mIdx,
                                                                  entry.key,
                                                                  accordionNumber:
                                                                      widget
                                                                          .accordionNumber,
                                                                ),
                                                            onPaste: () =>
                                                                notifier
                                                                    .copiedChord,
                                                            onSelected: () {
                                                              notifier.selectBeat(
                                                                mIdx,
                                                                entry.key,
                                                                accordionNumber:
                                                                    widget
                                                                        .accordionNumber,
                                                              );
                                                            },
                                                            onNavigate: (bar, beat) {
                                                              notifier.selectBeat(
                                                                bar,
                                                                beat,
                                                                accordionNumber:
                                                                    widget
                                                                        .accordionNumber,
                                                              );
                                                              _scrollToBar(bar);
                                                            },
                                                            onBellowsChanged: (bellows) {
                                                              notifier.setBeatBellows(
                                                                mIdx,
                                                                entry.key,
                                                                bellows,
                                                                accordionNumber:
                                                                    widget
                                                                        .accordionNumber,
                                                              );
                                                            },
                                                            onLiveMarker: () =>
                                                                notifier.markLiveChordChange(
                                                                  accordionNumber:
                                                                      widget
                                                                          .accordionNumber,
                                                                ),
                                                          ),
                                                        ),
                                                      ],
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ),

                    // Minibarra de herramientas (ubicada debajo del grid de compases)
                    Container(
                      padding: const EdgeInsets.fromLTRB(4, 3, 4, 3),
                      decoration: BoxDecoration(
                        color: context.palette.surfaceMuted,
                        border: Border(
                          top: BorderSide(color: context.palette.borderSubtle),
                          bottom: BorderSide(
                            color: context.palette.borderSubtle,
                          ),
                        ),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minWidth: effectiveWidth > 380
                                ? effectiveWidth
                                : 380,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              // Botones cuadrados de herramientas
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // Combo de octavas a la izquierda de Play.
                                  _ScaleOctaveCombo(
                                    accordionNumber: widget.accordionNumber,
                                  ),
                                  const SizedBox(width: 4),

                                  // Selector externo de modo: N (Solo Nota), A (Acorde), Ar (Arpegio).
                                  _FreeChordModeSelector(
                                    accordionNumber: widget.accordionNumber,
                                  ),
                                  const SizedBox(width: 4),
                                  // 0. Play Acorde Libre con pin Fijo en la esquina superior derecha.
                                  _FreeChordPlayButton(
                                    accordionNumber: widget.accordionNumber,
                                  ),
                                  const SizedBox(width: 3),
                                  _ArpeggioBellowsSelector(
                                    accordionNumber: widget.accordionNumber,
                                  ),
                                  const SizedBox(width: 3),

                                  // Identificador de Acorde: detecta acorde según botones seleccionados en el diapasón.
                                  Tooltip(
                                    message: state.detectorMode
                                        ? 'Desactivar Identificador de Acorde (diapasón)'
                                        : 'Activar Identificador de Acorde (selección en diapasón)',
                                    child: InkWell(
                                      key: const ValueKey(
                                        'chord_identifier_btn',
                                      ),
                                      onTap: notifier.toggleDetectorMode,
                                      borderRadius: BorderRadius.circular(6),
                                      child: Container(
                                        width: AudioTransportConstants
                                            .loadAudioButtonSize,
                                        height: AudioTransportConstants
                                            .loadAudioButtonSize,
                                        decoration: BoxDecoration(
                                          color: state.detectorMode
                                              ? const Color(0xFF0284C7)
                                              : context.palette.surfaceSunken,
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          border: Border.all(
                                            color: state.detectorMode
                                                ? const Color(0xFF0369A1)
                                                : context.palette.border,
                                            width: 0.8,
                                          ),
                                        ),
                                        child: Center(
                                          child: FaIcon(
                                            FontAwesomeIcons.earListen,
                                            size: 18.0,
                                            color: state.detectorMode
                                                ? Colors.white
                                                : context.palette.textMuted,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 3),

                                  // 7. Selección múltiple de casillas de acorde
                                  Tooltip(
                                    message: state.isMultiBeatAssignmentMode
                                        ? 'Cancelar selección de cajas ($assignmentTargetCount seleccionada${assignmentTargetCount == 1 ? '' : 's'})'
                                        : 'Activar asignación múltiple de $constructorChord tocando sus cajas',
                                    child: InkWell(
                                      key: const ValueKey(
                                        'multi_beat_assignment_mode_btn',
                                      ),
                                      onTap: canToggleMultiBeatAssignment
                                          ? () => notifier
                                                .toggleMultiBeatAssignmentMode(
                                                  accordionNumber:
                                                      widget.accordionNumber,
                                                )
                                          : null,
                                      borderRadius: BorderRadius.circular(6),
                                      child: Container(
                                        width: AudioTransportConstants
                                            .loadAudioButtonSize,
                                        height: AudioTransportConstants
                                            .loadAudioButtonSize,
                                        decoration: BoxDecoration(
                                          color: state.isMultiBeatAssignmentMode
                                              ? const Color(0xFF7C3AED)
                                              : context.palette.surfaceSunken,
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          border: Border.all(
                                            color:
                                                state.isMultiBeatAssignmentMode
                                                ? const Color(0xFF6D28D9)
                                                : context.palette.border,
                                            width: 0.8,
                                          ),
                                        ),
                                        child: Center(
                                          child: FaIcon(
                                            FontAwesomeIcons.squareCheck,
                                            size: 20.0,
                                            color: canToggleMultiBeatAssignment
                                                ? (state.isMultiBeatAssignmentMode
                                                      ? Colors.white
                                                      : const Color(0xFF7C3AED))
                                                : context.palette.textFaint,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),

                              // Botones de acción masiva: Combinar, Seleccionar todo (>2) y Borrar (único)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (state.isMultiBeatAssignmentMode &&
                                      assignmentTargetCount >= 2) ...[
                                    Tooltip(
                                      message:
                                          'Combinar $assignmentTargetCount celdas seleccionadas con el mismo acorde',
                                      child: InkWell(
                                        key: const ValueKey(
                                          'combine_multi_beat_btn',
                                        ),
                                        onTap: () {
                                          final combined = notifier
                                              .combineMultiBeatTargets(
                                                accordionNumber:
                                                    widget.accordionNumber,
                                              );
                                          ScaffoldMessenger.of(context)
                                            ..hideCurrentSnackBar()
                                            ..showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  combined != null
                                                      ? 'Celdas combinadas con $combined.'
                                                      : 'Ninguna celda seleccionada contiene un acorde para combinar.',
                                                ),
                                                duration: const Duration(
                                                  seconds: 2,
                                                ),
                                              ),
                                            );
                                        },
                                        borderRadius: BorderRadius.circular(6),
                                        child: Container(
                                          width: AudioTransportConstants
                                              .loadAudioButtonSize,
                                          height: AudioTransportConstants
                                              .loadAudioButtonSize,
                                          decoration: BoxDecoration(
                                            color: context.palette.tintBlue,
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                            border: Border.all(
                                              color: const Color(0xFF38BDF8),
                                              width: 0.8,
                                            ),
                                          ),
                                          child: const Center(
                                            child: FaIcon(
                                              FontAwesomeIcons.objectGroup,
                                              size: 20.0,
                                              color: Color(0xFF0284C7),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                  ],
                                  if (state.isMultiBeatAssignmentMode &&
                                      assignmentTargetCount > 2) ...[
                                    Tooltip(
                                      message: allMarked
                                          ? 'Deseleccionar todas las celdas'
                                          : 'Seleccionar todas las celdas',
                                      child: InkWell(
                                        key: const ValueKey(
                                          'select_all_multi_beat_btn',
                                        ),
                                        onTap: () =>
                                            notifier.toggleAllBeatMarks(
                                              accordionNumber:
                                                  widget.accordionNumber,
                                            ),
                                        borderRadius: BorderRadius.circular(6),
                                        child: Container(
                                          width: AudioTransportConstants
                                              .loadAudioButtonSize,
                                          height: AudioTransportConstants
                                              .loadAudioButtonSize,
                                          decoration: BoxDecoration(
                                            color: allMarked
                                                ? const Color(0xFF2563EB)
                                                : context.palette.surfaceSunken,
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                            border: Border.all(
                                              color: allMarked
                                                  ? const Color(0xFF1D4ED8)
                                                  : context.palette.border,
                                              width: 0.8,
                                            ),
                                          ),
                                          child: Center(
                                            child: FaIcon(
                                              FontAwesomeIcons.checkDouble,
                                              size: 20.0,
                                              color: allMarked
                                                  ? Colors.white
                                                  : const Color(0xFF2563EB),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    // Matriz de botones de Tónica (2x6) y Cualidades (1x6) debajo,
                    // con columna de botones de acción a la derecha (Limpiar Selecciones Armónicas, Reproducir Acorde Continuo, Agregar Acorde)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TonicNotesMatrixWidget(
                            accordionNumber: widget.accordionNumber,
                          ),
                        ),
                      ],
                    ),

                    if (yellowDecisionBeats.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: context.palette.tintAmber,
                          border: Border(
                            bottom: BorderSide(color: Color(0xFFFDE047)),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              size: 11,
                              color: context.palette.tintAmberText,
                            ),
                            const SizedBox(width: 3),
                            Expanded(
                              child: Text(
                                '${yellowDecisionBeats.length} acordes abren o cierran',
                                style: TextStyle(
                                  fontSize: 8.0,
                                  fontWeight: FontWeight.w900,
                                  color: context.palette.tintAmberText,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            InkWell(
                              key: ValueKey(
                                'apply_yellow_pull_quick_${widget.accordionNumber}',
                              ),
                              onTap: () {
                                final n = notifier.applyYellowDecisionFor(
                                  BellowsMode.pull,
                                  accordionNumber: widget.accordionNumber,
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      '$n acordes asignados a Abre (←)',
                                    ),
                                    duration: const Duration(seconds: 2),
                                  ),
                                );
                              },
                              borderRadius: BorderRadius.circular(3),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: context.palette.tintBlue,
                                  borderRadius: BorderRadius.circular(3),
                                  border: Border.all(
                                    color: const Color(0xFF3B82F6),
                                    width: 0.8,
                                  ),
                                ),
                                child: Text(
                                  'Abre',
                                  style: TextStyle(
                                    fontSize: 7.7,
                                    fontWeight: FontWeight.bold,
                                    color: context.palette.tintBlueText,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 3),
                            InkWell(
                              key: ValueKey(
                                'apply_yellow_push_quick_${widget.accordionNumber}',
                              ),
                              onTap: () {
                                final n = notifier.applyYellowDecisionFor(
                                  BellowsMode.push,
                                  accordionNumber: widget.accordionNumber,
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      '$n acordes asignados a Cierra (→)',
                                    ),
                                    duration: const Duration(seconds: 2),
                                  ),
                                );
                              },
                              borderRadius: BorderRadius.circular(3),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: context.palette.tintRed,
                                  borderRadius: BorderRadius.circular(3),
                                  border: Border.all(
                                    color: const Color(0xFFEF4444),
                                    width: 0.8,
                                  ),
                                ),
                                child: Text(
                                  'Cierra',
                                  style: TextStyle(
                                    fontSize: 7.7,
                                    fontWeight: FontWeight.bold,
                                    color: context.palette.tintRedText,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    // Barra de reproducción de Escala (debajo de botones de notas y sobre celdas del compás)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: context.palette.surfaceMuted,
                        border: Border(
                          bottom: BorderSide(
                            color: context.palette.borderSubtle,
                          ),
                        ),
                      ),
                      child: IgnorePointer(
                        ignoring: isScalePanelDisabled,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Tooltip(
                                    message: isScalePanelDisabled
                                        ? 'Escala desactivada para A2 independiente'
                                        : isPlayingScale &&
                                              !state.isScaleFullRange
                                        ? 'Detener escala en el diapasón'
                                        : 'Ejecutar escala en el diapasón (nota base hasta su octava)',
                                    child: GestureDetector(
                                      key: ValueKey(
                                        'scale_octave_btn_${widget.accordionNumber}',
                                      ),
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () {
                                        if (isPlayingScale &&
                                            !state.isScaleFullRange) {
                                          notifier.stopScaleSequence();
                                        } else {
                                          final isNoteOnly = ref.read(
                                            noteOnlyModeProvider,
                                          );
                                          notifier.playScaleSequence(
                                            fullRange: false,
                                            asChords: !isNoteOnly,
                                          );
                                        }
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color:
                                              isPlayingScale &&
                                                  !state.isScaleFullRange
                                              ? const Color(0xFF0284C7)
                                              : context.palette.tintBlue,
                                          borderRadius: BorderRadius.circular(
                                            5,
                                          ),
                                          border: Border.all(
                                            color: const Color(0xFF0284C7),
                                            width: 0.8,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            FaIcon(
                                              isPlayingScale &&
                                                      !state.isScaleFullRange
                                                  ? FontAwesomeIcons.stop
                                                  : FontAwesomeIcons.play,
                                              size: 8.5,
                                              color:
                                                  isPlayingScale &&
                                                      !state.isScaleFullRange
                                                  ? context
                                                        .palette
                                                        .onSolidAccent
                                                  : context
                                                        .palette
                                                        .tintBlueText,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              'Escala',
                                              style: TextStyle(
                                                fontSize: 9.0,
                                                fontWeight: FontWeight.w800,
                                                color:
                                                    isPlayingScale &&
                                                        !state.isScaleFullRange
                                                    ? context
                                                          .palette
                                                          .onSolidAccent
                                                    : context
                                                          .palette
                                                          .tintBlueText,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  FaIcon(
                                    FontAwesomeIcons.gaugeHigh,
                                    size: 9.5,
                                    color: context.palette.textMuted,
                                  ),
                                  SizedBox(
                                    width: 82,
                                    height: 18,
                                    child: SliderTheme(
                                      data: SliderThemeData(
                                        trackHeight: 2.8,
                                        thumbShape: const RoundSliderThumbShape(
                                          enabledThumbRadius: 5,
                                        ),
                                        overlayShape:
                                            const RoundSliderOverlayShape(
                                              overlayRadius: 8,
                                            ),
                                        activeTrackColor: const Color(
                                          0xFF0284C7,
                                        ),
                                        inactiveTrackColor:
                                            context.palette.border,
                                        thumbColor: const Color(0xFF0284C7),
                                      ),
                                      child: Slider(
                                        key: ValueKey(
                                          'scale_speed_slider_${widget.accordionNumber}',
                                        ),
                                        value: state.scaleSpeed.clamp(0.3, 2.5),
                                        min: 0.3,
                                        max: 2.5,
                                        onChanged: notifier.setScaleSpeed,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 28,
                                    child: Text(
                                      '${state.scaleSpeed.toStringAsFixed(1)}x',
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        fontSize: 8.5,
                                        fontWeight: FontWeight.w800,
                                        fontFamily: 'monospace',
                                        color: context.palette.textSecondary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Tooltip(
                                    message:
                                        'Escalas, Círculo de Tríadas y Teoría del Acordeón',
                                    child: InkWell(
                                      key: ValueKey(
                                        'open_scales_theory_modal_btn_${widget.accordionNumber}',
                                      ),
                                      onTap: () =>
                                          ScaleTheoryModalDialog.show(context),
                                      borderRadius: BorderRadius.circular(5),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 3.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: context.palette.tintPurple,
                                          borderRadius: BorderRadius.circular(
                                            5,
                                          ),
                                          border: Border.all(
                                            color: context
                                                .palette
                                                .tintPurpleBorder,
                                            width: 0.8,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            FaIcon(
                                              FontAwesomeIcons.sliders,
                                              size: 8.5,
                                              color: context
                                                  .palette
                                                  .tintPurpleText,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              'Escalas',
                                              style: TextStyle(
                                                fontSize: 8.5,
                                                fontWeight: FontWeight.w800,
                                                color: context
                                                    .palette
                                                    .tintPurpleText,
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
                            Builder(
                              builder: (_) {
                                final seq = notifier.getScaleMidiSequence();
                                if (seq.isEmpty) return const SizedBox.shrink();
                                const latNames = [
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
                                const amNames = [
                                  'C',
                                  'C♯',
                                  'D',
                                  'E♭',
                                  'E',
                                  'F',
                                  'F♯',
                                  'G',
                                  'A♭',
                                  'A',
                                  'B♭',
                                  'B',
                                ];
                                final isLatin =
                                    state.notation == NotationMode.latina;
                                return Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Wrap(
                                    spacing: 3,
                                    runSpacing: 3,
                                    children: [
                                      for (var i = 0; i < seq.length; i++)
                                        Builder(
                                          builder: (_) {
                                            final isActive =
                                                isPlayingScale &&
                                                state.activeScaleStepIndex == i;
                                            final isAvailable = notifier
                                                .isMidiAvailableOnTreble(
                                                  seq[i],
                                                );
                                            final bgColor = isActive
                                                ? (isAvailable
                                                      ? const Color(0xFF0284C7)
                                                      : const Color(0xFFDC2626))
                                                : (isAvailable
                                                      ? context.palette.surface
                                                      : context
                                                            .palette
                                                            .tintRed);
                                            final borderColor = isActive
                                                ? (isAvailable
                                                      ? const Color(0xFF0369A1)
                                                      : const Color(0xFF991B1B))
                                                : (isAvailable
                                                      ? context.palette.border
                                                      : context
                                                            .palette
                                                            .tintRedBorder);
                                            final textColor = isActive
                                                ? context.palette.onSolidAccent
                                                : (isAvailable
                                                      ? context
                                                            .palette
                                                            .textPrimary
                                                      : context
                                                            .palette
                                                            .tintRedText);
                                            return GestureDetector(
                                              behavior: HitTestBehavior.opaque,
                                              onTap: () => notifier
                                                  .previewScaleNote(seq[i], i),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 4.5,
                                                      vertical: 1.5,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: bgColor,
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                  border: Border.all(
                                                    color: borderColor,
                                                    width: 0.7,
                                                  ),
                                                ),
                                                child: Text(
                                                  '${isLatin ? latNames[seq[i] % 12] : amNames[seq[i] % 12]}${(seq[i] ~/ 12) - 1}',
                                                  style: TextStyle(
                                                    fontSize: 8.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: textColor,
                                                  ),
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Volumen propio del Compás (pista + acordes marcados)
                    Container(
                      padding: const EdgeInsets.fromLTRB(6, 1, 6, 4),
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(color: context.palette.borderSubtle),
                        ),
                      ),
                      child: Row(
                        children: [
                          const FaIcon(
                            FontAwesomeIcons.volumeLow,
                            size: 9,
                            color: Color(0xFF0284C7),
                          ),
                          const SizedBox(width: 2),
                          Expanded(
                            child: SizedBox(
                              height: 20,
                              child: SliderTheme(
                                data: SliderThemeData(
                                  trackHeight: 3,
                                  thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 5,
                                  ),
                                  overlayShape: const RoundSliderOverlayShape(
                                    overlayRadius: 8,
                                  ),
                                  activeTrackColor: const Color(0xFF0284C7),
                                  inactiveTrackColor: context.palette.border,
                                  thumbColor: const Color(0xFF0284C7),
                                ),
                                child: Slider(
                                  value: state.compasVolume,
                                  min: 0.0,
                                  max: 1.0,
                                  onChanged: notifier.setCompasVolume,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 22,
                            child: Text(
                              '${(state.compasVolume * 100).toInt()}%',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                fontSize: 8,
                                fontWeight: FontWeight.w800,
                                color: context.palette.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            _buildChordBellowsInfoCard(context, state, effectiveWidth),
          ],
        ),
      ),
    );
  }

  /// Sección informativa que reporta si el acorde está completo o incompleto según el fuelle.
  Widget _buildChordBellowsInfoCard(
    BuildContext context,
    AccordionSimulatorState state,
    double cardWidth,
  ) {
    final isPrimary = widget.accordionNumber == 1;
    final treble = isPrimary ? state.trebleData1 : state.trebleData2;
    final notation = state.notation;
    final isLatin = notation != NotationMode.alemana;
    final grid = state.compasGridFor(widget.accordionNumber);

    // Determinar qué acorde inspeccionar:
    // 1) Tiempo seleccionado en el Compás
    // 2) Acorde activo del constructor libre
    final selectedBar = state.selectedBarIndexFor(widget.accordionNumber);
    final selectedBeat = state.selectedBeatIndexFor(widget.accordionNumber);
    MeasureBeat? activeBeat;
    if (selectedBar != null &&
        selectedBeat != null &&
        selectedBar >= 0 &&
        selectedBar < grid.measures.length) {
      final row = grid.measures[selectedBar];
      if (selectedBeat >= 0 && selectedBeat < row.beats.length) {
        activeBeat = row.beats[selectedBeat];
      }
    }

    String targetChord = '';
    BellowsMode targetBellows = isPrimary ? state.bellows1 : state.bellows2;
    String contextLabel = '';
    Set<int> chordPcs = const <int>{};

    final linkedA2 =
        (!isPrimary && (state.isTransposeA2Active || state.isReplicaA2Active))
        ? ref.watch(transposedA2ChordResultProvider)
        : null;
    final secondVoices = (!isPrimary && state.isSecondVoiceActive)
        ? ref.watch(secondVoiceResolutionsProvider)
        : const <SecondVoiceResolution>[];
    final fc = state.freeChordFor(widget.accordionNumber);
    final isIndA2 = !isPrimary && state.isIndependentA2Active;

    if (linkedA2 != null) {
      targetChord = linkedA2.formattedSymbol(notation);
      chordPcs = linkedA2.pitchClasses.isNotEmpty
          ? linkedA2.pitchClasses
          : ChordCatalog.pitchClassesForChordSymbol(targetChord);
      contextLabel = state.isReplicaA2Active ? 'Réplica' : 'Traslación';
    } else if (secondVoices.isNotEmpty) {
      final midis = secondVoices.map((r) => r.targetMidi).toList();
      chordPcs = midis.map((m) => m % 12).toSet();
      if (chordPcs.length >= 2) {
        final detected = ChordDetectorEngine.detect(
          midiNotes: midis,
          notation: notation,
        );
        if (detected != null) {
          targetChord = detected.formattedSymbol(notation);
        }
      }
      if (targetChord.isEmpty) {
        final names = isLatin
            ? ChordCatalog.latinRootNames
            : ChordCatalog.germanRootNames;
        targetChord = names[secondVoices.last.targetMidi % 12];
      }
      targetBellows = secondVoices.last.targetBellows;
      contextLabel = '2da Voz';
    } else if (isIndA2 && fc.root >= 0) {
      targetChord = ChordCatalog.symbolFor(
        root: fc.root,
        type: fc.type.isNotEmpty ? fc.type : 'maj',
        extension: fc.fourth,
        bass: fc.bass,
        latin: isLatin,
        display: true,
      );
      contextLabel = 'Ind';
    } else if (!isIndA2 &&
        activeBeat != null &&
        activeBeat.chord.trim().isNotEmpty) {
      targetChord = activeBeat.chord.trim();
      targetBellows = activeBeat.bellows != BellowsMode.both
          ? activeBeat.bellows
          : targetBellows;
      contextLabel = 'C${activeBeat.barIndex + 1}.${activeBeat.beatIndex + 1}';
    } else if (state.isFreeChordBeingEdited && state.freeChordRoot >= 0) {
      targetChord = ChordCatalog.symbolFor(
        root: state.freeChordRoot,
        type: state.freeChordType.isNotEmpty ? state.freeChordType : 'maj',
        extension: state.freeChordFourth,
        bass: state.freeChordBass,
        latin: isLatin,
        display: true,
      );
      contextLabel = 'Constructor';
    } else if (state.detectedChord != null) {
      targetChord = state.detectedChord!.formattedSymbol(notation);
      contextLabel = 'Diapasón';
    } else if (!isIndA2 && state.activeCompasChord.isNotEmpty) {
      // En Independencia el Compás de A1 no alimenta al Acordeón 2.
      targetChord = state.activeCompasChord;
      contextLabel = 'Compás';
    }

    if (chordPcs.isEmpty && targetChord.isNotEmpty) {
      chordPcs = ChordCatalog.pitchClassesForChordSymbol(targetChord);
    }
    final hasTarget = targetChord.isNotEmpty && chordPcs.isNotEmpty;

    // Si ninguna parte ha definido una nota o acorde válido, no debe mostrar nada.
    if (!hasTarget) {
      return const SizedBox.shrink();
    }

    // Clases de altura disponibles físicamente en el diapasón según el fuelle
    final pullPcs = <int>{};
    final pushPcs = <int>{};
    for (final row in treble.values) {
      for (final btn in row) {
        pullPcs.add(btn.pull % 12);
        pushPcs.add(btn.push % 12);
      }
    }

    final missingPush = chordPcs.difference(pushPcs);
    final missingPull = chordPcs.difference(pullPcs);
    final isCompletePush = hasTarget && missingPush.isEmpty;
    final isCompletePull = hasTarget && missingPull.isEmpty;

    final namesList = isLatin
        ? ChordCatalog.latinRootNames
        : ChordCatalog.germanRootNames;
    final chordNoteNames = chordPcs.map((pc) => namesList[pc]).toList();
    final missingPushNames = missingPush.map((pc) => namesList[pc]).toList();
    final missingPullNames = missingPull.map((pc) => namesList[pc]).toList();

    final isSelectedPull = targetBellows == BellowsMode.pull;
    final isSelectedPush = targetBellows == BellowsMode.push;
    final currentIsComplete = isSelectedPull
        ? isCompletePull
        : (isSelectedPush
              ? isCompletePush
              : (isCompletePush || isCompletePull));

    return Container(
      width: cardWidth,
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
      decoration: BoxDecoration(
        color: context.palette.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: !hasTarget
              ? context.palette.border
              : (currentIsComplete
                    ? const Color(0xFF86EFAC)
                    : const Color(0xFFFCA5A5)),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: context.palette.shadow.withValues(alpha: 0.03),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FaIcon(
                  FontAwesomeIcons.circleInfo,
                  size: 9.5,
                  color: !hasTarget
                      ? context.palette.textMuted
                      : (currentIsComplete
                            ? const Color(0xFF16A34A)
                            : const Color(0xFFDC2626)),
                ),
                const SizedBox(width: 4),
                Text(
                  'Estado del Acorde',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    color: context.palette.textPrimary,
                  ),
                ),
                if (contextLabel.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: context.palette.surfaceSunken,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      contextLabel,
                      style: TextStyle(
                        fontSize: 7.5,
                        fontWeight: FontWeight.w700,
                        color: context.palette.textSecondary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 4),
          if (!hasTarget)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 2),
              child: Text(
                'Selecciona un compás o acorde para ver disponibilidad por fuelle.',
                style: TextStyle(
                  fontSize: 8.0,
                  color: context.palette.textFaint,
                  fontStyle: FontStyle.italic,
                ),
              ),
            )
          else ...[
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Acorde: $targetChord',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w900,
                      color: context.palette.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '(${chordNoteNames.join('·')})',
                    style: TextStyle(
                      fontSize: 8.0,
                      fontWeight: FontWeight.w600,
                      color: context.palette.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 5),
            _buildBellowsCompletenessRow(
              label: 'Cierra',
              isPush: true,
              isComplete: isCompletePush,
              isTargetBellows: isSelectedPush,
              missingNames: missingPushNames,
              totalNotes: chordPcs.length,
            ),
            const SizedBox(height: 3),
            _buildBellowsCompletenessRow(
              label: 'Abre',
              isPush: false,
              isComplete: isCompletePull,
              isTargetBellows: isSelectedPull,
              missingNames: missingPullNames,
              totalNotes: chordPcs.length,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBellowsCompletenessRow({
    required String label,
    required bool isPush,
    required bool isComplete,
    required bool isTargetBellows,
    required List<String> missingNames,
    required int totalNotes,
  }) {
    final accentColor = isPush
        ? const Color(0xFFDC2626)
        : const Color(0xFF16A34A);
    final badgeBg = isComplete
        ? context.palette.tintGreen
        : context.palette.tintRed;
    final badgeFg = isComplete
        ? const Color(0xFF15803D)
        : const Color(0xFFB91C1C);
    final presentCount = totalNotes - missingNames.length;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
      decoration: BoxDecoration(
        color: isTargetBellows
            ? (isPush ? context.palette.tintRed : context.palette.tintGreen)
            : context.palette.surfaceMuted,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: isTargetBellows ? accentColor : context.palette.borderSubtle,
          width: isTargetBellows ? 1.2 : 0.8,
        ),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            FaIcon(
              isPush ? FontAwesomeIcons.arrowRight : FontAwesomeIcons.arrowLeft,
              size: 7.5,
              color: accentColor,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 8.5,
                fontWeight: FontWeight.w800,
                color: accentColor,
              ),
            ),
            const SizedBox(width: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0.5),
              decoration: BoxDecoration(
                color: badgeBg,
                borderRadius: BorderRadius.circular(3),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FaIcon(
                    isComplete
                        ? FontAwesomeIcons.check
                        : FontAwesomeIcons.xmark,
                    size: 6.5,
                    color: badgeFg,
                  ),
                  const SizedBox(width: 2),
                  Text(
                    isComplete
                        ? 'Completo'
                        : 'Incompleto ($presentCount/$totalNotes)',
                    style: TextStyle(
                      fontSize: 7.5,
                      fontWeight: FontWeight.w800,
                      color: badgeFg,
                    ),
                  ),
                ],
              ),
            ),
            if (!isComplete && missingNames.isNotEmpty) ...[
              const SizedBox(width: 3),
              Text(
                'Falta: ${missingNames.join(',')}',
                style: const TextStyle(
                  fontSize: 7.0,
                  color: Color(0xFFDC2626),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Modificadores de cualidad y extensión armónica para digitación rápida
enum _ChordModKey {
  mayor, // '0'
  menor, // '.' o ','
  septima, // '/'
  aumentada, // '+'
  disminuida, // '-'
  sus, // '8'
  cuarta, // '9'
}

class _ChordTools {
  static const roots = [
    'Do#',
    'Dob',
    'Do♭',
    'Do',
    'Re#',
    'Reb',
    'Re♭',
    'Re',
    'Mi#',
    'Mib',
    'Mi♭',
    'Mi',
    'Fa#',
    'Fab',
    'Fa♭',
    'Fa',
    'Sol#',
    'Solb',
    'Sol♭',
    'Sol',
    'La#',
    'Lab',
    'La♭',
    'La',
    'Si#',
    'Sib',
    'Si♭',
    'Si',
    'C#',
    'Db',
    'C♭',
    'C',
    'D#',
    'Eb',
    'D♭',
    'D',
    'E#',
    'Eb',
    'E♭',
    'E',
    'F#',
    'Fb',
    'F♭',
    'F',
    'G#',
    'Gb',
    'G♭',
    'G',
    'A#',
    'Ab',
    'A♭',
    'A',
    'B#',
    'Bb',
    'B♭',
    'B',
  ];

  static (String, String) splitChord(String chord) {
    final trimmed = chord.trim();
    for (final r in roots) {
      if (trimmed.startsWith(r)) {
        return (r, trimmed.substring(r.length));
      }
    }
    return ('', trimmed);
  }

  static _ChordModKey? parseModifierKey(KeyEvent event) {
    final char = event.character;
    if (char == '.' || char == ',') return _ChordModKey.menor;
    if (char == '/') return _ChordModKey.septima;
    if (char == '+') return _ChordModKey.aumentada;
    if (char == '-') return _ChordModKey.disminuida;

    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.period ||
        key == LogicalKeyboardKey.numpadDecimal ||
        key == LogicalKeyboardKey.comma) {
      return _ChordModKey.menor;
    }
    if (key == LogicalKeyboardKey.slash ||
        key == LogicalKeyboardKey.numpadDivide) {
      return _ChordModKey.septima;
    }
    if (key == LogicalKeyboardKey.add || key == LogicalKeyboardKey.numpadAdd) {
      return _ChordModKey.aumentada;
    }
    if (key == LogicalKeyboardKey.minus ||
        key == LogicalKeyboardKey.numpadSubtract) {
      return _ChordModKey.disminuida;
    }
    return null;
  }

  static String applyModifier(
    String chord,
    _ChordModKey mod,
    NotationMode notation,
  ) {
    var (root, rest) = splitChord(chord);
    if (root.isEmpty) {
      root = notation == NotationMode.alemana ? 'C' : 'Do';
    }

    final has7 = rest.contains('7');

    switch (mod) {
      case _ChordModKey.mayor:
        // Cero para Mayor: limpia menor (m), dim, aug, sus y deja la tríada mayor
        return has7 ? '${root}7' : root;

      case _ChordModKey.menor:
        // Punto para menor: 'm'
        return has7 ? '${root}m7' : '${root}m';

      case _ChordModKey.septima:
        // Barra diagonal con la 7ma: conmuta la séptima
        if (has7) {
          return root + rest.replaceAll('7', '');
        } else {
          return '$root$rest 7'.replaceAll(' ', '');
        }

      case _ChordModKey.aumentada:
        // Más para Aumentada: 'aug'
        if (rest.contains('aug')) {
          return root + (has7 ? '7' : '');
        }
        return has7 ? '${root}aug7' : '${root}aug';

      case _ChordModKey.disminuida:
        // Menos para Disminuida: 'dim'
        if (rest.contains('dim')) {
          return root + (has7 ? '7' : '');
        }
        return has7 ? '${root}dim7' : '${root}dim';

      case _ChordModKey.sus:
        // 8 para Sus: 'sus'
        if (rest.contains('sus')) {
          return root + (has7 ? '7' : '');
        }
        return has7 ? '${root}sus7' : '${root}sus';

      case _ChordModKey.cuarta:
        // 9 para la Cuarta: '4' o 'sus4'
        if (rest.contains('sus')) {
          return has7 ? '${root}sus47' : '${root}sus4';
        }
        if (rest.contains('4')) {
          return root + (has7 ? '7' : '');
        }
        return has7 ? '${root}47' : '${root}4';
    }
  }
}

/// Celda de tiempo/acorde editable en línea: al hacer clic recibe foco directamente
/// sin abrir ningún diálogo modal.
class _InlineBeatChordEditor extends StatefulWidget {
  final int accordionId;
  final int measureIndex;
  final int beatIndex;
  final int totalMeasures;
  final String chord;
  final String timeText;
  final double? startTime;
  final double? endTime;
  final BellowsMode bellows;
  final bool isMultiBeatAssignmentMode;
  final bool isMultiBeatAssignmentTarget;
  final bool isCurrentPlayhead;
  final bool isAudioBeat;
  final bool isBpmBeat;
  final bool isMarked;
  final bool isYellowDecision;
  final bool isSelected;
  final NotationMode notation;
  final ValueChanged<String> onChanged;
  final VoidCallback? onToggleMultiBeatAssignmentTarget;
  final String? Function()? onCopy;
  final String? Function()? onPaste;
  final VoidCallback? onSelected;
  final void Function(int bar, int beat)? onNavigate;
  final ValueChanged<BellowsMode>? onBellowsChanged;
  final VoidCallback? onLiveMarker;

  const _InlineBeatChordEditor({
    required this.accordionId,
    required this.measureIndex,
    required this.beatIndex,
    required this.totalMeasures,
    required this.chord,
    required this.timeText,
    this.startTime,
    this.endTime,
    this.bellows = BellowsMode.both,
    this.isMultiBeatAssignmentMode = false,
    this.isMultiBeatAssignmentTarget = false,
    required this.isCurrentPlayhead,
    this.isAudioBeat = false,
    this.isBpmBeat = false,
    required this.isMarked,
    this.isYellowDecision = false,
    this.isSelected = false,
    this.notation = NotationMode.latina,
    required this.onChanged,
    this.onToggleMultiBeatAssignmentTarget,
    this.onCopy,
    this.onPaste,
    this.onSelected,
    this.onNavigate,
    this.onBellowsChanged,
    this.onLiveMarker,
  });

  @override
  State<_InlineBeatChordEditor> createState() => _InlineBeatChordEditorState();
}

class _InlineBeatChordEditorState extends State<_InlineBeatChordEditor> {
  // Registro separado por accordionId para evitar interferencia entre acordeones
  static final Map<int, Map<String, _InlineBeatChordEditorState>> _registries =
      {};
  static final Map<int, String?> _selectedKeys = {};

  Map<String, _InlineBeatChordEditorState> get _registry =>
      _registries.putIfAbsent(widget.accordionId, () => {});

  String? get _selectedKey => _selectedKeys[widget.accordionId];
  set _selectedKey(String? val) => _selectedKeys[widget.accordionId] = val;

  late TextEditingController _controller;
  late final FocusNode _focusNode;
  late final FocusNode _cellFocusNode;
  bool _isEditing = false;
  String? _lastAnnulledChord;

  void _annulChord() {
    final current = widget.chord.trim();
    if (current.isEmpty) return;
    setState(() {
      _lastAnnulledChord = current;
      _controller.text = '';
      _isEditing = false;
    });
    widget.onChanged('');
  }

  void _undoAnnulChord() {
    final prev = _lastAnnulledChord;
    if (prev == null || prev.isEmpty) return;
    setState(() {
      _lastAnnulledChord = null;
      _controller.text = prev;
    });
    widget.onChanged(prev);
  }

  String get _nodeKey => '${widget.measureIndex}_${widget.beatIndex}';
  bool get _isSelected => widget.isSelected;
  bool get _isCellHighlighted => _isSelected && !_isEditing;

  /// Deselecciona de forma exclusiva todos los demás cuadros y textboxes del acordeón.
  /// Garantiza que al seleccionar un textbox u otro cuadro, el anterior quede totalmente deseleccionado.
  void _deselectOtherCells() {
    for (final entry in _registry.entries) {
      if (entry.key != _nodeKey) {
        entry.value._setIdle();
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _registry[_nodeKey] = this;
    final initialChord = ChordCatalog.formatChordForNotation(
      widget.chord,
      widget.notation,
    );
    _controller = TextEditingController(text: initialChord);

    _cellFocusNode = FocusNode(debugLabel: 'beat_cell_$_nodeKey');
    _cellFocusNode.onKeyEvent = _handleCellKeyEvent;

    _focusNode = FocusNode(debugLabel: 'beat_text_$_nodeKey');
    _focusNode.onKeyEvent = _handleTextFieldKeyEvent;

    _focusNode.addListener(() {
      final hasFocus = _focusNode.hasFocus;
      if (hasFocus) {
        if (widget.isMultiBeatAssignmentMode) {
          _focusNode.unfocus();
          return;
        }
        _selectedKey = _nodeKey;
        _deselectOtherCells();
        if (!_isEditing) {
          _isEditing = true;
          _controller.selection = TextSelection(
            baseOffset: 0,
            extentOffset: _controller.text.length,
          );
        }
        _update();
      } else {
        if (_isEditing) {
          _isEditing = false;
          _controller.selection = const TextSelection.collapsed(offset: -1);
          _commit();
          _update();
        }
      }
    });

    _cellFocusNode.addListener(() {
      if (_cellFocusNode.hasFocus) {
        if (widget.isMultiBeatAssignmentMode) {
          _cellFocusNode.unfocus();
          return;
        }
        if (_selectedKey != _nodeKey) {
          _selectedKey = _nodeKey;
          _deselectOtherCells();
          _update();
        }
      } else {
        _update();
      }
    });

    if (widget.isSelected) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _activateEdit();
      });
    }
  }

  void _update() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant _InlineBeatChordEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.measureIndex != widget.measureIndex ||
        oldWidget.beatIndex != widget.beatIndex) {
      _registry.remove('${oldWidget.measureIndex}_${oldWidget.beatIndex}');
      _registry[_nodeKey] = this;
    }
    if (!oldWidget.isMultiBeatAssignmentMode &&
        widget.isMultiBeatAssignmentMode) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.isMultiBeatAssignmentMode) _setIdle();
      });
    }
    final formattedChord = ChordCatalog.formatChordForNotation(
      widget.chord,
      widget.notation,
    );
    if ((oldWidget.chord != widget.chord ||
            oldWidget.notation != widget.notation) &&
        !_isEditing) {
      _controller.value = TextEditingValue(
        text: formattedChord,
        selection: const TextSelection.collapsed(offset: -1),
      );
    }
    if (widget.isSelected && !oldWidget.isSelected && !_isEditing) {
      _selectedKey = _nodeKey;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.isSelected && !_isEditing) {
          _activateEdit(notifySelection: false);
        }
      });
    } else if (!widget.isSelected && oldWidget.isSelected) {
      if (_selectedKey == _nodeKey) {
        _selectedKey = null;
      }
      _setIdle();
    }
  }

  @override
  void dispose() {
    _registry.remove(_nodeKey);
    if (_selectedKey == _nodeKey) {
      _selectedKey = null;
    }
    _controller.dispose();
    _focusNode.dispose();
    _cellFocusNode.dispose();
    super.dispose();
  }

  void _commit() {
    final trimmed = _controller.text.trim();
    final formatted = ChordCatalog.formatChordForNotation(
      trimmed,
      widget.notation,
    );
    if (formatted != widget.chord) {
      widget.onChanged(formatted);
    }
  }

  void _moveSelection(int delta) {
    _commit();
    final currentIndex = widget.measureIndex * 4 + widget.beatIndex;
    final totalSlots = widget.totalMeasures * 4;
    final nextIndex = currentIndex + delta;

    if (nextIndex >= 0 && nextIndex < totalSlots) {
      final nextM = nextIndex ~/ 4;
      final nextB = nextIndex % 4;
      final targetKey = '${nextM}_$nextB';

      _selectedKey = targetKey;
      _deselectOtherCells();

      widget.onNavigate?.call(nextM, nextB);

      final targetState = _registry[targetKey];
      if (targetState != null) {
        targetState._activateEdit();
      }
    }
  }

  void _setSelected() {
    _commit();
    _selectedKey = _nodeKey;
    _deselectOtherCells();
    _isEditing = false;
    _controller.selection = const TextSelection.collapsed(offset: -1);
    if (_focusNode.hasFocus) {
      _focusNode.unfocus();
    }
    _cellFocusNode.requestFocus();
    widget.onSelected?.call();
    if (mounted) {
      setState(() {});
    }
  }

  void _setIdle() {
    _isEditing = false;
    _controller.selection = const TextSelection.collapsed(offset: -1);
    if (_focusNode.hasFocus) {
      _focusNode.unfocus();
    }
    if (_cellFocusNode.hasFocus) {
      _cellFocusNode.unfocus();
    }
    if (mounted) setState(() {});
  }

  void _activateEdit({bool notifySelection = true}) {
    if (widget.isMultiBeatAssignmentMode) return;
    _selectedKey = _nodeKey;
    _deselectOtherCells();
    if (notifySelection) widget.onSelected?.call();
    _isEditing = true;
    _focusNode.requestFocus();
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _controller.text.length,
    );
    if (mounted) {
      setState(() {});
    }
  }

  void _applyChord(String chord) {
    final formatted = ChordCatalog.formatChordForNotation(
      chord,
      widget.notation,
    );
    _controller.value = TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
    widget.onChanged(formatted);
    if (mounted) setState(() {});
  }

  KeyEventResult _handleChordClipboardKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent ||
        !(HardwareKeyboard.instance.isControlPressed ||
            HardwareKeyboard.instance.isMetaPressed)) {
      return KeyEventResult.ignored;
    }

    if (event.logicalKey == LogicalKeyboardKey.keyC) {
      final copied = widget.onCopy?.call();
      return copied == null ? KeyEventResult.ignored : KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.keyV) {
      final chord = widget.onPaste?.call();
      if (chord == null) return KeyEventResult.ignored;
      _applyChord(chord);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _handleCellKeyEvent(FocusNode node, KeyEvent event) {
    final clipboardResult = _handleChordClipboardKeyEvent(event);
    if (clipboardResult == KeyEventResult.handled) return clipboardResult;
    if (_isEditing) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) {
      // Modificadores armónicos: . Menor, / 7ma, + Aumentada, - Disminuida
      final mod = _ChordTools.parseModifierKey(event);
      if (mod != null) {
        final updated = _ChordTools.applyModifier(
          _controller.text,
          mod,
          widget.notation,
        );
        _applyChord(updated);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.space) {
        widget.onLiveMarker?.call();
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.backspace ||
          event.logicalKey == LogicalKeyboardKey.delete) {
        _applyChord('');
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
        // Flecha izquierda: pone en foco el cuadro seleccionado para edición
        _activateEdit();
        return KeyEventResult.handled;
      } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
        // Flecha derecha: permanece el cuadro seleccionado con su foco activo
        return KeyEventResult.handled;
      } else if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
        // Flecha abajo: navega al compás/cuadro siguiente
        _moveSelection(1);
        return KeyEventResult.handled;
      } else if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
        // Flecha arriba: sube al compás/cuadro anterior
        _moveSelection(-1);
        return KeyEventResult.handled;
      } else if (event.logicalKey == LogicalKeyboardKey.tab) {
        // Tab / Shift+Tab para navegar adelante / atrás
        final isShift = HardwareKeyboard.instance.isShiftPressed;
        _moveSelection(isShift ? -1 : 1);
        return KeyEventResult.handled;
      } else if (event.logicalKey == LogicalKeyboardKey.enter ||
          event.logicalKey == LogicalKeyboardKey.numpadEnter) {
        _activateEdit();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _handleTextFieldKeyEvent(FocusNode node, KeyEvent event) {
    final clipboardResult = _handleChordClipboardKeyEvent(event);
    if (clipboardResult == KeyEventResult.handled) return clipboardResult;
    if (event is KeyDownEvent) {
      if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
        // Flecha derecha: saca de foco de edición, pero permanece el cuadro seleccionado
        _commit();
        _setSelected();
        return KeyEventResult.handled;
      } else if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
        // Flecha abajo: sube/baja y cambia al compás/cuadro siguiente
        _moveSelection(1);
        return KeyEventResult.handled;
      } else if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
        // Flecha arriba: sube al compás/cuadro anterior
        _moveSelection(-1);
        return KeyEventResult.handled;
      } else if (event.logicalKey == LogicalKeyboardKey.tab) {
        // Tab / Shift+Tab para navegar adelante / atrás
        final isShift = HardwareKeyboard.instance.isShiftPressed;
        _commit();
        _moveSelection(isShift ? -1 : 1);
        return KeyEventResult.handled;
      } else if (event.logicalKey == LogicalKeyboardKey.escape) {
        // Escape: saca de foco de edición pero mantiene cuadro seleccionado
        _commit();
        _setSelected();
        return KeyEventResult.handled;
      } else if (event.logicalKey == LogicalKeyboardKey.enter ||
          event.logicalKey == LogicalKeyboardKey.numpadEnter) {
        _commit();
        _moveSelection(1);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final hasChord = widget.chord.isNotEmpty;
    final isPlaying = widget.isCurrentPlayhead;
    final isAudioBeat = widget.isAudioBeat;
    final isBpmBeat = widget.isBpmBeat;
    final isBeatMatch = isAudioBeat && isBpmBeat;
    final isCellSelected = _isCellHighlighted;
    final isFocusedOrSelected = _isEditing || isCellSelected;
    final isAssignmentTarget = widget.isMultiBeatAssignmentTarget;
    final isMarked = widget.isMarked;

    return Focus(
      focusNode: _cellFocusNode,
      child: GestureDetector(
        onTap: () {
          if (widget.isMultiBeatAssignmentMode) {
            widget.onToggleMultiBeatAssignmentTarget?.call();
          } else {
            _activateEdit();
          }
        },
        child: AnimatedContainer(
          key: ValueKey('beat_cell_${widget.measureIndex}_${widget.beatIndex}'),
          duration: const Duration(milliseconds: 120),
          // Altura mínima un 5% mayor; se permite crecer si el contenido interno
          // (ej. flechas de fuelle en modo compacto) supera el mínimo. {P} C {Q}
          constraints: const BoxConstraints(
            minHeight: CompasCardMetrics.beatCellHeight,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 1.5, vertical: 0.5),
          decoration: BoxDecoration(
            // Radio condicional: bordes "Stateful" no ocasionan problemas; el
            // divisor entre cuadros es un hueco (no un borde), así que el
            // radio siempre se admite sobre bordes uniformes.
            borderRadius: BorderRadius.circular(4),
            color: isAssignmentTarget
                ? context.palette.tintPurple
                : (isPlaying && hasChord
                      ? context.palette.textPrimary
                      : (hasChord
                            ? (widget.bellows == BellowsMode.pull
                                  ? const Color(0xFF16A34A)
                                  : (widget.bellows == BellowsMode.push
                                        ? const Color(0xFFDC2626)
                                        : const Color(0xFFFEF08A)))
                            : (isBeatMatch
                                  ? context.palette.tintGreen
                                  : (isAudioBeat
                                        ? const Color(0xFFFEF08A)
                                        : (isBpmBeat
                                              ? context.palette.tintGreen
                                              : (isCellSelected
                                                    ? context.palette.tintBlue
                                                    : (isMarked
                                                          ? context
                                                                .palette
                                                                .tintGreen
                                                          : (isPlaying
                                                                ? context
                                                                      .palette
                                                                      .tintAmber
                                                                : context
                                                                      .palette
                                                                      .surface)))))))),
            border: isAssignmentTarget
                ? Border.all(color: const Color(0xFF7C3AED), width: 1.8)
                : (isBeatMatch
                      ? Border.all(color: const Color(0xFF16A34A), width: 2.5)
                      : (isAudioBeat
                            ? Border.all(
                                color: const Color(0xFFEAB308),
                                width: 2.4,
                              )
                            : (isBpmBeat
                                  ? Border.all(
                                      color: const Color(0xFF16A34A),
                                      width: 2.4,
                                    )
                                  : (isPlaying
                                        ? Border.all(
                                            color:
                                                widget.bellows ==
                                                    BellowsMode.pull
                                                ? const Color(0xFF86EFAC)
                                                : (widget.bellows ==
                                                          BellowsMode.push
                                                      ? const Color(0xFFFCA5A5)
                                                      : const Color(
                                                          0xFFF59E0B,
                                                        )),
                                            width: 2.2,
                                          )
                                        : (isCellSelected
                                              ? Border.all(
                                                  color: const Color(
                                                    0xFF2563EB,
                                                  ),
                                                  width: 2.0,
                                                )
                                              : (_isEditing
                                                    ? Border.all(
                                                        color: const Color(
                                                          0xFF2563EB,
                                                        ),
                                                        width: 2.0,
                                                      )
                                                    : (isMarked
                                                          ? Border.all(
                                                              color:
                                                                  const Color(
                                                                    0xFF059669,
                                                                  ),
                                                              width: 1.6,
                                                            )
                                                          : (hasChord
                                                                ? (widget.bellows ==
                                                                          BellowsMode
                                                                              .pull
                                                                      ? Border.all(
                                                                          color: const Color(
                                                                            0xFF15803D,
                                                                          ),
                                                                          width:
                                                                              1.0,
                                                                        )
                                                                      : (widget.bellows ==
                                                                                BellowsMode.push
                                                                            ? Border.all(
                                                                                color: const Color(
                                                                                  0xFFB91C1C,
                                                                                ),
                                                                                width: 1.0,
                                                                              )
                                                                            : Border.all(
                                                                                color: const Color(
                                                                                  0xFFEAB308,
                                                                                ),
                                                                                width: 1.2,
                                                                              )))
                                                                : Border.all(
                                                                    color: context
                                                                        .palette
                                                                        .border,
                                                                    width: 1.0,
                                                                  ))))))))),
            boxShadow: isAssignmentTarget
                ? [
                    BoxShadow(
                      color: const Color(0xFF7C3AED).withValues(alpha: 0.24),
                      blurRadius: 4,
                      spreadRadius: 0.8,
                    ),
                  ]
                : (isBeatMatch
                      ? const [
                          BoxShadow(
                            color: Color(0x99FACC15),
                            blurRadius: 5,
                            spreadRadius: 1,
                          ),
                        ]
                      : (isPlaying
                            ? [
                                BoxShadow(
                                  color:
                                      (widget.bellows == BellowsMode.pull
                                              ? const Color(0xFF2563EB)
                                              : (widget.bellows ==
                                                        BellowsMode.push
                                                    ? const Color(0xFFDC2626)
                                                    : const Color(0xFFEAB308)))
                                          .withValues(alpha: 0.45),
                                  blurRadius: 6,
                                  spreadRadius: 1.2,
                                ),
                              ]
                            : (isCellSelected
                                  ? [
                                      BoxShadow(
                                        color:
                                            (hasChord &&
                                                widget.bellows ==
                                                    BellowsMode.pull)
                                            ? const Color(
                                                0xFF1D4ED8,
                                              ).withValues(alpha: 0.35)
                                            : ((hasChord &&
                                                      widget.bellows ==
                                                          BellowsMode.push)
                                                  ? const Color(
                                                      0xFFB91C1C,
                                                    ).withValues(alpha: 0.35)
                                                  : const Color(
                                                      0xFF2563EB,
                                                    ).withValues(alpha: 0.28)),
                                        blurRadius: 4,
                                        spreadRadius: 0.8,
                                      ),
                                    ]
                                  : (hasChord &&
                                            (widget.isYellowDecision ||
                                                widget.bellows ==
                                                    BellowsMode.both)
                                        ? [
                                            BoxShadow(
                                              color: const Color(
                                                0xFFEAB308,
                                              ).withValues(alpha: 0.25),
                                              blurRadius: 3,
                                              spreadRadius: 0.5,
                                            ),
                                          ]
                                        : null)))),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              // El ancho disponible determina el modo de la celda del cuadro:
              // - >= 72px: fila horizontal clásica (acorde a la izquierda + fuelle).
              // - < 72px (los 4 cuadros en fila uno al lado del otro): celda
              //   compacta vertical con el acorde centrado; el tiempo y el
              //   fuelle se ocultan si no caben. La marcación por checkbox vive
              //   a la izquierda del número del compás, no en la celda.
              final showArrows = constraints.maxWidth >= 110;
              final showTime = constraints.maxWidth >= 155;
              final chordTextWidth =
                  (constraints.maxWidth - (showArrows ? 30 : 0)).clamp(
                    1.0,
                    double.infinity,
                  );
              final chordFontSize = ChordTextFitter.fitFontSize(
                text: _controller.text,
                availableWidth: chordTextWidth,
                baseFontSize: 11.3,
                minFontSize: 6.6,
              );

              final chordField = Tooltip(
                message: hasChord
                    ? 'Acorde: ${widget.chord} · Ctrl+C copiar · Ctrl+V pegar'
                    : 'Ctrl+V pegar acorde copiado',
                waitDuration: const Duration(milliseconds: 600),
                child: TextField(
                  controller: _controller,
                  focusNode: _focusNode,
                  scrollPadding: EdgeInsets.zero,
                  readOnly: widget.isMultiBeatAssignmentMode || !_isEditing,
                  textAlignVertical: TextAlignVertical.center,
                  textAlign: showArrows ? TextAlign.start : TextAlign.center,
                  onTap: () {
                    if (widget.isMultiBeatAssignmentMode) {
                      widget.onToggleMultiBeatAssignmentTarget?.call();
                    } else if (!_isEditing) {
                      _activateEdit();
                    }
                  },
                  style: TextStyle(
                    fontSize: chordFontSize,
                    letterSpacing: -0.2,
                    fontWeight: (isFocusedOrSelected || hasChord || isPlaying)
                        ? FontWeight.w900
                        : FontWeight.w600,
                    color: isAssignmentTarget
                        ? context.palette.tintPurpleText
                        : (isPlaying && hasChord
                              ? Colors.white
                              : (hasChord
                                    ? (widget.bellows == BellowsMode.pull ||
                                              widget.bellows == BellowsMode.push
                                          ? Colors.white
                                          : context.palette.tintAmberText)
                                    : (isFocusedOrSelected
                                          ? context.palette.tintBlueText
                                          : context.palette.textFaint))),
                  ),
                  cursorColor:
                      (isPlaying && hasChord) ||
                          (hasChord &&
                              (widget.bellows == BellowsMode.pull ||
                                  widget.bellows == BellowsMode.push))
                      ? Colors.white
                      : context.palette.tintBlueText,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: '-',
                    hintStyle: TextStyle(
                      fontSize: 11.0,
                      fontWeight: FontWeight.w500,
                      color:
                          hasChord &&
                              (widget.bellows == BellowsMode.pull ||
                                  widget.bellows == BellowsMode.push)
                          ? Colors.white70
                          : context.palette.textFaint,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 10,
                    ),
                    border: InputBorder.none,
                  ),
                  onChanged: (_) {
                    _commit();
                  },
                  onSubmitted: (_) {
                    _commit();
                    _moveSelection(1);
                  },
                ),
              );

              final isDarkCell =
                  (isPlaying && hasChord) ||
                  (hasChord &&
                      (widget.bellows == BellowsMode.pull ||
                          widget.bellows == BellowsMode.push));
              final canUndoAnnul =
                  _lastAnnulledChord != null && _lastAnnulledChord!.isNotEmpty;

              if (constraints.maxWidth >= 72) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Tooltip(
                      message: hasChord
                          ? 'Anular acorde de esta casilla'
                          : 'Sin acorde para anular',
                      child: GestureDetector(
                        key: ValueKey(
                          'annul_beat_btn_${widget.measureIndex}_${widget.beatIndex}',
                        ),
                        behavior: HitTestBehavior.opaque,
                        onTap: hasChord ? _annulChord : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 3,
                            vertical: 4,
                          ),
                          child: FaIcon(
                            FontAwesomeIcons.ban,
                            size: 9.0,
                            color: hasChord
                                ? (isDarkCell
                                      ? Colors.white70
                                      : const Color(0xFFDC2626))
                                : (isDarkCell
                                      ? Colors.white30
                                      : context.palette.border),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IgnorePointer(
                            ignoring: widget.isMultiBeatAssignmentMode,
                            child: chordField,
                          ),
                          if (showTime)
                            InkWell(
                              onTap: () => _showBeatTimingDialog(context),
                              child: Tooltip(
                                message: 'Editar tiempo del compás: ',
                                child: Text(
                                  widget.timeText,
                                  style: TextStyle(
                                    fontSize: 7.7,
                                    fontWeight: (isCellSelected || isPlaying)
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    color: isDarkCell
                                        ? Colors.white70
                                        : (hasChord &&
                                                  (widget.isYellowDecision ||
                                                      widget.bellows ==
                                                          BellowsMode.both)
                                              ? context.palette.tintAmberText
                                              : (isCellSelected
                                                    ? context
                                                          .palette
                                                          .tintBlueText
                                                    : context
                                                          .palette
                                                          .textMuted)),
                                    fontFamily: 'monospace',
                                    decoration: TextDecoration.underline,
                                    decorationStyle: TextDecorationStyle.dotted,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Tooltip(
                      message: canUndoAnnul
                          ? 'Deshacer anulación (restaurar $_lastAnnulledChord)'
                          : 'Nada para deshacer',
                      child: GestureDetector(
                        key: ValueKey(
                          'undo_annul_beat_btn_${widget.measureIndex}_${widget.beatIndex}',
                        ),
                        behavior: HitTestBehavior.opaque,
                        onTap: canUndoAnnul ? _undoAnnulChord : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 3,
                            vertical: 4,
                          ),
                          child: FaIcon(
                            FontAwesomeIcons.rotateLeft,
                            size: 9.0,
                            color: canUndoAnnul
                                ? (isDarkCell
                                      ? Colors.white
                                      : const Color(0xFF0284C7))
                                : (isDarkCell
                                      ? Colors.white30
                                      : context.palette.border),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Expanded(
                        child: IgnorePointer(
                          ignoring: widget.isMultiBeatAssignmentMode,
                          child: chordField,
                        ),
                      ),
                      if (showTime) ...[
                        InkWell(
                          onTap: () => _showBeatTimingDialog(context),
                          child: Tooltip(
                            message: 'Editar tiempo del compás: ',
                            child: Text(
                              widget.timeText,
                              style: TextStyle(
                                fontSize: 7.7,
                                fontWeight: (isCellSelected || isPlaying)
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: isDarkCell
                                    ? Colors.white70
                                    : (hasChord &&
                                              (widget.isYellowDecision ||
                                                  widget.bellows ==
                                                      BellowsMode.both)
                                          ? context.palette.tintAmberText
                                          : (isCellSelected
                                                ? context.palette.tintBlueText
                                                : context.palette.textMuted)),
                                fontFamily: 'monospace',
                                decoration: TextDecoration.underline,
                                decorationStyle: TextDecorationStyle.dotted,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                      ],
                    ],
                  ),
                  // Barra inferior de cada casilla: Prohibido a la izquierda + Deshacer a la derecha
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 1, 4, 1),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Tooltip(
                          message: hasChord
                              ? 'Anular acorde de esta casilla'
                              : 'Sin acorde para anular',
                          child: GestureDetector(
                            key: ValueKey(
                              'annul_beat_btn_${widget.measureIndex}_${widget.beatIndex}',
                            ),
                            behavior: HitTestBehavior.opaque,
                            onTap: hasChord ? _annulChord : null,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3,
                                vertical: 1,
                              ),
                              child: FaIcon(
                                FontAwesomeIcons.ban,
                                size: 8.5,
                                color: hasChord
                                    ? (isDarkCell
                                          ? Colors.white.withValues(alpha: 0.9)
                                          : const Color(0xFFDC2626))
                                    : context.palette.border,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Tooltip(
                          message: canUndoAnnul
                              ? 'Deshacer anulación (restaurar $_lastAnnulledChord)'
                              : 'Nada para deshacer',
                          child: GestureDetector(
                            key: ValueKey(
                              'undo_annul_beat_btn_${widget.measureIndex}_${widget.beatIndex}',
                            ),
                            behavior: HitTestBehavior.opaque,
                            onTap: canUndoAnnul ? _undoAnnulChord : null,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3,
                                vertical: 1,
                              ),
                              child: FaIcon(
                                FontAwesomeIcons.rotateLeft,
                                size: 8.5,
                                color: canUndoAnnul
                                    ? (isDarkCell
                                          ? Colors.white
                                          : const Color(0xFF0284C7))
                                    : (isDarkCell
                                          ? Colors.white30
                                          : context.palette.border),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  void _showBeatTimingDialog(BuildContext context) {
    final defaultStart =
        widget.startTime ??
        ((widget.measureIndex * 4 + widget.beatIndex) * 0.5);
    final defaultEnd = widget.endTime ?? (defaultStart + 0.5);

    final startCtrl = TextEditingController(
      text: defaultStart.toStringAsFixed(2),
    );
    final endCtrl = TextEditingController(text: defaultEnd.toStringAsFixed(2));

    showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(
          'Editar Tiempo Compás ${widget.measureIndex + 1}.${widget.beatIndex + 1}',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Ajusta los segundos de inicio y fin para sincronizar exactamente con el audio.',
              style: TextStyle(fontSize: 11, color: context.palette.textMuted),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: startCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Tiempo Inicio (segundos)',
                isDense: true,
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.timer_outlined, size: 16),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: endCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Tiempo Fin (segundos)',
                isDense: true,
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.timer_off_outlined, size: 16),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              final s = double.tryParse(startCtrl.text.trim());
              final e = double.tryParse(endCtrl.text.trim());
              if (s != null && e != null && s >= 0 && s <= e) {
                // Notifier actualización formal mediante Hoare Triples
                final notifier = ProviderScope.containerOf(
                  context,
                  listen: false,
                ).read(accordionSimulatorProvider.notifier);
                notifier.updateMeasureBeatTiming(
                  barIndex: widget.measureIndex,
                  beatIndex: widget.beatIndex,
                  startTime: s,
                  endTime: e,
                  accordionNumber: widget.accordionId,
                );
                Navigator.pop(dialogCtx);
              }
            },
            child: const Text('Aplicar'),
          ),
        ],
      ),
    );
  }
}

/// Checkbox compacto para marcar un tiempo del Compás.
/// Optimizado con área táctil cómoda y respuesta instantánea sin retrasos.
class _BeatMarkCheckbox extends StatelessWidget {
  final bool isChecked;
  final VoidCallback? onTap;

  const _BeatMarkCheckbox({super.key, required this.isChecked, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      checked: isChecked,
      label: 'Seleccionar tiempo',
      child: GestureDetector(
        onTapDown: (_) => onTap?.call(),
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 2),
          child: Container(
            width: 13,
            height: 13,
            decoration: BoxDecoration(
              color: isChecked ? const Color(0xFF059669) : Colors.white,
              borderRadius: BorderRadius.circular(3),
              border: Border.all(
                color: isChecked
                    ? const Color(0xFF059669)
                    : context.palette.textFaint,
                width: 1.2,
              ),
            ),
            child: isChecked
                ? Center(
                    child: FaIcon(
                      FontAwesomeIcons.check,
                      size: 8,
                      color: context.palette.onSolidAccent,
                    ),
                  )
                : null,
          ),
        ),
      ),
    );
  }
}

/// Botón cuadrado rojo con icono de basura: borra los acordes según el estado
/// de selección de la cuadrícula (todos, casillas marcadas o casilla enfocada).
class _DeleteAllChordsButton extends StatelessWidget {
  final VoidCallback onTap;
  final String tooltip;
  final bool isEnabled;
  final double size;

  const _DeleteAllChordsButton({
    required this.onTap,
    this.tooltip = 'Borrar acordes',
    this.isEnabled = true,
    this.size = AudioTransportConstants.matrixButtonSize,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      key: const ValueKey('delete_grid_chords_btn'),
      message: tooltip,
      child: GestureDetector(
        onTapDown: (_) => onTap(),
        behavior: HitTestBehavior.opaque,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: isEnabled
                ? const Color(0xFFDC2626)
                : const Color(0xFFFCA5A5),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: isEnabled
                  ? const Color(0xFFDC2626)
                  : const Color(0xFFFCA5A5),
              width: 0.8,
            ),
          ),
          child: Center(
            child: FaIcon(
              FontAwesomeIcons.trash,
              size: size <= 36 ? 13.0 : 14.0,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

/// Botón y menú de opciones para gestionar acordes completos según el fuelle
/// colocado inmediatamente a la derecha del control de BPM.
// ignore: unused_element
class _CompleteChordsButton extends ConsumerWidget {
  final int accordionNumber;
  final bool hasYellowDecisions;
  final int yellowDecisionsCount;

  const _CompleteChordsButton({
    required this.accordionNumber,
    required this.hasYellowDecisions,
    required this.yellowDecisionsCount,
  });

  void _handleAction(BuildContext context, WidgetRef ref, String action) {
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    switch (action) {
      case 'assign':
        final res = notifier.assignCompleteChordsBellows(accordionNumber);
        final assigned = res['assigned'] ?? 0;
        final yellow = res['yellow'] ?? 0;
        final incomplete = res['incomplete'] ?? 0;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '$assigned acordes asignados. $yellow en amarillo (abren o cierran) para decidir. $incomplete incompletos.',
            ),
            duration: const Duration(seconds: 3),
          ),
        );
        break;
      case 'select':
        final count = notifier.selectCompleteChordsBeats(accordionNumber);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '$count tiempos con acordes completos seleccionados en el compás.',
            ),
            duration: const Duration(seconds: 2),
          ),
        );
        break;
      case 'mark_yellow':
        final count = notifier.markYellowDecisionBeats(accordionNumber);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '$count acordes completos abriendo o cerrando marcados en amarillo.',
            ),
            duration: const Duration(seconds: 2),
          ),
        );
        break;
      case 'apply_pull':
        final count = notifier.applyYellowDecisionFor(
          BellowsMode.pull,
          accordionNumber: accordionNumber,
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$count acordes amarillos aplicados a Abre (←).'),
            duration: const Duration(seconds: 2),
          ),
        );
        break;
      case 'apply_push':
        final count = notifier.applyYellowDecisionFor(
          BellowsMode.push,
          accordionNumber: accordionNumber,
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$count acordes amarillos aplicados a Cierra (→).'),
            duration: const Duration(seconds: 2),
          ),
        );
        break;
      case 'clear_yellow':
        notifier.clearYellowDecisionBeats(accordionNumber: accordionNumber);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Marcas amarillas de decisión eliminadas.'),
            duration: Duration(seconds: 2),
          ),
        );
        break;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<String>(
      key: ValueKey('complete_chords_btn_$accordionNumber'),
      tooltip: 'Opciones de Acordes Completos por Fuelle',
      offset: const Offset(0, 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      elevation: 6,
      onSelected: (val) => _handleAction(context, ref, val),
      child: Container(
        width: AudioTransportConstants.loadAudioButtonSize,
        height: AudioTransportConstants.loadAudioButtonSize,
        decoration: BoxDecoration(
          color: hasYellowDecisions
              ? context.palette.tintAmber
              : context.palette.surfaceSunken,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: hasYellowDecisions
                ? const Color(0xFFEAB308)
                : context.palette.border,
            width: hasYellowDecisions ? 1.0 : 0.8,
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            FaIcon(
              FontAwesomeIcons.checkDouble,
              size: 20.0,
              color: hasYellowDecisions
                  ? const Color(0xFFB45309)
                  : const Color(0xFF0284C7),
            ),
            if (hasYellowDecisions)
              Positioned(
                top: 1,
                right: 1,
                child: Container(
                  width: 6.5,
                  height: 6.5,
                  decoration: const BoxDecoration(
                    color: Color(0xFFF59E0B),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
      ),
      itemBuilder: (context) => [
        PopupMenuItem<String>(
          key: ValueKey('assign_complete_chords_opt'),
          value: 'assign',
          child: Row(
            children: [
              FaIcon(
                FontAwesomeIcons.wandMagicSparkles,
                size: 12,
                color: Color(0xFF0284C7),
              ),
              SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Asignar acordes completos',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'Auto-asigna unívocos y marca amarillos para decidir',
                      style: TextStyle(
                        fontSize: 9,
                        color: context.palette.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem<String>(
          key: ValueKey('select_complete_chords_opt'),
          value: 'select',
          child: Row(
            children: [
              FaIcon(
                FontAwesomeIcons.squareCheck,
                size: 12,
                color: Color(0xFF059669),
              ),
              SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Seleccionar en compás',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'Marca checkboxes de tiempos con notas completas',
                      style: TextStyle(
                        fontSize: 9,
                        color: context.palette.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem<String>(
          key: ValueKey('mark_yellow_chords_opt'),
          value: 'mark_yellow',
          child: Row(
            children: [
              FaIcon(
                FontAwesomeIcons.circleExclamation,
                size: 12,
                color: Color(0xFFD97706),
              ),
              SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Marcar amarillos para decidir',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'Resalta acordes que abren o cierran para elegir',
                      style: TextStyle(
                        fontSize: 9,
                        color: context.palette.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (hasYellowDecisions) ...[
          const PopupMenuDivider(),
          const PopupMenuItem<String>(
            key: ValueKey('apply_yellow_pull_opt'),
            value: 'apply_pull',
            child: Row(
              children: [
                FaIcon(
                  FontAwesomeIcons.arrowLeft,
                  size: 12,
                  color: Color(0xFF2563EB),
                ),
                SizedBox(width: 8),
                Text(
                  'Aplicar todos los amarillos a Abre (←)',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1D4ED8),
                  ),
                ),
              ],
            ),
          ),
          PopupMenuItem<String>(
            key: ValueKey('apply_yellow_push_opt'),
            value: 'apply_push',
            child: Row(
              children: [
                FaIcon(
                  FontAwesomeIcons.arrowRight,
                  size: 12,
                  color: Color(0xFFDC2626),
                ),
                SizedBox(width: 8),
                Text(
                  'Aplicar todos los amarillos a Cierra (→)',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFB91C1C),
                  ),
                ),
              ],
            ),
          ),
          PopupMenuItem<String>(
            key: ValueKey('clear_yellow_opt'),
            value: 'clear_yellow',
            child: Row(
              children: [
                FaIcon(
                  FontAwesomeIcons.xmark,
                  size: 12,
                  color: context.palette.textFaint,
                ),
                SizedBox(width: 8),
                Text(
                  'Limpiar marcas amarillas',
                  style: TextStyle(
                    fontSize: 11,
                    color: context.palette.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Botón del metrónomo para activar/desactivar el click rítmico sincronizado al compás.
class _MetronomeButton extends StatelessWidget {
  final int accordionNumber;
  final bool isActive;
  final VoidCallback onTap;

  const _MetronomeButton({
    required this.accordionNumber,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: isActive
          ? 'Metrónomo Activo (Click encendido)'
          : 'Activar Metrónomo (Click sincronizado con compás)',
      child: GestureDetector(
        key: ValueKey('metronome_toggle_btn_$accordionNumber'),
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) {
          onTap();
          double panelLeft = CompasConfigPanel.savedLeft;
          double panelTop = CompasConfigPanel.savedTop;
          late OverlayEntry entry;
          entry = OverlayEntry(
            builder: (ctx) => StatefulBuilder(
              builder: (ctx, setOverlayState) => Positioned(
                top: panelTop,
                left: panelLeft,
                child: CompasConfigPanel(
                  onClose: () => entry.remove(),
                  onDragDelta: (delta) {
                    setOverlayState(() {
                      panelTop = (panelTop + delta.dy).clamp(0.0, 900.0);
                      panelLeft = (panelLeft + delta.dx).clamp(0.0, 1400.0);
                      CompasConfigPanel.savedTop = panelTop;
                      CompasConfigPanel.savedLeft = panelLeft;
                    });
                  },
                ),
              ),
            ),
          );
          Overlay.of(context).insert(entry);
        },
        child: Container(
          width: 40.0,
          height: 40.0,
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
          decoration: BoxDecoration(
            color: isActive
                ? const Color(0xFF10B981)
                : context.palette.surfaceSunken,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: isActive
                  ? const Color(0xFF059669)
                  : context.palette.border,
              width: 0.8,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FaIcon(
                FontAwesomeIcons.stopwatch,
                size: 13.0,
                color: isActive ? Colors.white : context.palette.textMuted,
              ),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'Compás',
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 7.5,
                    fontWeight: FontWeight.w800,
                    color: isActive
                        ? Colors.white
                        : context.palette.textSecondary,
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

/// Botón para activar/desactivar la detección automática de acordes en reproducción
/// (actuando exclusivamente cuando se detecta un cambio armónico).
class _AutoChordDetectButton extends StatelessWidget {
  final int accordionNumber;
  final bool isActive;
  final VoidCallback onTap;
  final double size;

  const _AutoChordDetectButton({
    required this.accordionNumber,
    required this.isActive,
    required this.onTap,
    this.size = AudioTransportConstants.matrixButtonSize,
  });

  @override
  Widget build(BuildContext context) {
    const activeBg = Color(0xFF0D9488); // Teal
    const activeBorder = Color(0xFF0F766E);

    return Tooltip(
      message: isActive
          ? 'Auto-Acorde Activo: Detecta y asigna acordes al reproducir SOLO en cada cambio armónico'
          : 'Activar Detección Automática de Acordes en Reproducción (solo en cambios de acorde)',
      child: InkWell(
        key: ValueKey('auto_chord_detect_btn_$accordionNumber'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: isActive ? activeBg : context.palette.surfaceSunken,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: isActive ? activeBorder : context.palette.border,
              width: 0.8,
            ),
          ),
          child: Center(
            child: FaIcon(
              FontAwesomeIcons.bolt,
              size: size <= 36 ? 14.0 : 20.0,
              color: isActive ? Colors.white : context.palette.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}

/// Botón cuadrado de la cabecera del Compás para mostrar u ocultar la
/// Banda Flotante de Compás (línea de tiempo). Comparte estilo con los
/// botones Optimizar y XML de la misma fila.
class _FloatingTimelineToggleBtn extends ConsumerWidget {
  final int accordionNumber;

  const _FloatingTimelineToggleBtn({required this.accordionNumber});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOpen = ref.watch(
      floatingTimelineProvider.select((s) => s.isVisible),
    );
    final ctrl = ref.read(floatingTimelineProvider.notifier);

    return Tooltip(
      message: isOpen
          ? 'Ocultar banda flotante con línea de tiempo'
          : 'Mostrar banda flotante de compás (línea de tiempo)',
      child: GestureDetector(
        key: ValueKey('toggle_floating_timeline_btn_$accordionNumber'),
        behavior: HitTestBehavior.opaque,
        onTap: ctrl.toggle,
        child: Container(
          width: 40.0,
          height: 40.0,
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
          decoration: BoxDecoration(
            color: isOpen
                ? const Color(0xFF0284C7)
                : context.palette.surfaceMuted,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: isOpen ? const Color(0xFF38BDF8) : context.palette.border,
              width: 0.8,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FaIcon(
                FontAwesomeIcons.timeline,
                size: 13.0,
                color: isOpen ? Colors.white : context.palette.textSecondary,
              ),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  isOpen ? 'Activa' : 'Banda',
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 7.5,
                    fontWeight: FontWeight.w800,
                    color: isOpen
                        ? Colors.white
                        : context.palette.textSecondary,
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

class _CompasBpmCompactWidget extends ConsumerWidget {
  const _CompasBpmCompactWidget();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentBpm = ref
        .watch(
          accordionSimulatorProvider.select((s) => s.audioReport?.bpm ?? 120),
        )
        .round()
        .clamp(40, 240);
    final notifier = ref.read(accordionSimulatorProvider.notifier);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: context.palette.surfaceMuted,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: context.palette.border, width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'BPM',
                style: TextStyle(
                  fontSize: 7.5,
                  fontWeight: FontWeight.w800,
                  color: context.palette.textMuted,
                ),
              ),
              SizedBox(
                width: 66,
                height: 16,
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2.5,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 5,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 8,
                    ),
                  ),
                  child: Slider(
                    key: const ValueKey('compas_bpm_slider'),
                    value: currentBpm.toDouble(),
                    min: 40.0,
                    max: 240.0,
                    activeColor: const Color(0xFF0284C7),
                    inactiveColor: context.palette.borderSubtle,
                    onChanged: (v) => notifier.updateAudioBpm(v.round()),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 4),
          SizedBox(
            width: 38,
            child: Text(
              '$currentBpm',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w900,
                color: context.palette.textPrimary,
                fontFamily: 'monospace',
              ),
            ),
          ),
          InkWell(
            key: const ValueKey('compas_bpm_dec_btn'),
            onTap: () =>
                notifier.updateAudioBpm((currentBpm - 1).clamp(40, 240)),
            borderRadius: BorderRadius.circular(5),
            child: SizedBox(
              width: 26,
              height: 26,
              child: Center(
                child: FaIcon(
                  FontAwesomeIcons.minus,
                  size: 11,
                  color: context.palette.textSecondary,
                ),
              ),
            ),
          ),
          InkWell(
            key: const ValueKey('compas_bpm_inc_btn'),
            onTap: () =>
                notifier.updateAudioBpm((currentBpm + 1).clamp(40, 240)),
            borderRadius: BorderRadius.circular(5),
            child: SizedBox(
              width: 26,
              height: 26,
              child: Center(
                child: FaIcon(
                  FontAwesomeIcons.plus,
                  size: 11,
                  color: context.palette.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompasAudioTransportBar extends ConsumerWidget {
  final int accordionNumber;
  final bool isDeleteEnabled;
  final String deleteTooltip;
  final VoidCallback? onDeleteTap;

  const _CompasAudioTransportBar({
    this.accordionNumber = 1,
    this.isDeleteEnabled = false,
    this.deleteTooltip = 'Borrar acordes',
    this.onDeleteTap,
  });

  String _fmt(double sec) {
    final s = sec.clamp(0.0, 36000.0);
    final m = s ~/ 60;
    final rem = s - m * 60;
    final whole = rem.floor();
    final ms = ((rem - whole) * 1000).round().clamp(0, 999);
    return '${m.toString().padLeft(2, '0')}:${whole.toString().padLeft(2, '0')}.${ms.toString().padLeft(3, '0')}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAcc2 = accordionNumber == 2;
    final state = ref.watch(accordionSimulatorProvider);
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final rawDuration = isAcc2
        ? state.totalAudioDuration2
        : state.totalAudioDuration;
    final duration = rawDuration > 0 ? rawDuration : 180.0;
    final pos = (isAcc2 ? state.currentAudioTime2 : state.currentAudioTime)
        .clamp(0.0, duration);
    final fileName = isAcc2
        ? state.loadedAudioFileName2
        : state.loadedAudioFileName;
    final isPlaying = isAcc2 ? state.isPlayingAudio2 : state.isPlayingAudio;
    final pitchSt = isAcc2
        ? state.audioPitchSemitones2
        : state.audioPitchSemitones;

    const matrixGap = 4.0;
    const btnSize = AudioTransportConstants.matrixButtonSize;

    final hasCustomAudioAdjust =
        pitchSt != 0 || (state.audioPlaybackRate - 1.0).abs() > 0.001;

    return Container(
      key: ValueKey('compas_transport_parent_container_$accordionNumber'),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: context.palette.surfaceSunken,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.palette.borderSubtle),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Contenedor izquierdo (~85% del ancho): barra de reproducción del compás.
          Expanded(
            child: Container(
              key: ValueKey('compas_playback_bar_container_$accordionNumber'),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: context.palette.surfaceMuted,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: context.palette.borderSubtle),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          fileName ?? 'Sin audio cargado',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: context.palette.textPrimary,
                          ),
                        ),
                      ),
                      if (!isAcc2 && fileName != null) ...[
                        Container(
                          margin: const EdgeInsets.only(right: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: state.audioReport != null
                                ? context.palette.tintGreenText.withValues(
                                    alpha: 0.14,
                                  )
                                : context.palette.surfaceSunken,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: state.audioReport != null
                                  ? context.palette.tintGreenText
                                  : context.palette.border,
                              width: 0.7,
                            ),
                          ),
                          child: Text(
                            state.audioReport != null
                                ? 'Analizado'
                                : 'Sin analizar',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              color: state.audioReport != null
                                  ? context.palette.tintGreenText
                                  : context.palette.textSecondary,
                            ),
                          ),
                        ),

                        if (state.audioReport != null)
                          Container(
                            key: ValueKey(
                              'compas_audio_air_badge_$accordionNumber',
                            ),
                            margin: const EdgeInsets.only(right: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: context.palette.tintBlue,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: const Color(0xFF0284C7),
                                width: 0.7,
                              ),
                            ),
                            child: Text(
                              BassRhythmCatalog.classifyAir(
                                bpm: state.audioReport!.effectiveBpm,
                                timeSignature: state.compasTimeSignature,
                              ),
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                color: context.palette.tintBlueText,
                              ),
                            ),
                          ),
                      ],
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(
                            '${_fmt(pos)} / ${_fmt(duration)}',
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 10,
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w700,
                              color: context.palette.tintBlueText,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(
                    height: 18,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 5.5,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 9,
                        ),
                      ),
                      child: Slider(
                        key: ValueKey(
                          'compas_audio_progress_slider_$accordionNumber',
                        ),
                        value: pos,
                        min: 0.0,
                        max: duration,
                        activeColor: const Color(0xFF0284C7),
                        inactiveColor: context.palette.border,
                        onChanged: (v) => isAcc2
                            ? notifier.seekAudio2(v)
                            : notifier.seekAudio(v),
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 31,
                              minHeight: 31,
                            ),
                            onPressed: () {
                              final target = (pos - 5).clamp(0.0, duration);
                              isAcc2
                                  ? notifier.seekAudio2(target)
                                  : notifier.seekAudio(target);
                            },
                            icon: FaIcon(
                              FontAwesomeIcons.backwardStep,
                              size: 13,
                              color: context.palette.textSecondary,
                            ),
                          ),
                          const SizedBox(width: 4),
                          InkWell(
                            onTap: isAcc2
                                ? notifier.toggleAudio2PlayPause
                                : notifier.togglePlayAudio,
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              width: 31,
                              height: 31,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: const Color(0xFF0284C7),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: FaIcon(
                                isPlaying
                                    ? FontAwesomeIcons.pause
                                    : FontAwesomeIcons.play,
                                size: 12,
                                color: context.palette.onSolidAccent,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 31,
                              minHeight: 31,
                            ),
                            onPressed: () {
                              final target = (pos + 5).clamp(0.0, duration);
                              isAcc2
                                  ? notifier.seekAudio2(target)
                                  : notifier.seekAudio(target);
                            },
                            icon: FaIcon(
                              FontAwesomeIcons.forwardStep,
                              size: 13,
                              color: context.palette.textSecondary,
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 31,
                              minHeight: 31,
                            ),
                            onPressed: isAcc2
                                ? notifier.stopAudio2
                                : notifier.stopAudio,
                            icon: FaIcon(
                              FontAwesomeIcons.stop,
                              size: 12,
                              color: context.palette.textSecondary,
                            ),
                          ),
                          Container(
                            width: 1,
                            height: 18,
                            margin: const EdgeInsets.symmetric(horizontal: 6),
                            color: context.palette.border,
                          ),
                          _CompasAudioSettingsButton(
                            accordionNumber: accordionNumber,
                            hasCustomAudioAdjust: hasCustomAudioAdjust,
                            pitchSt: pitchSt,
                            playbackRate: state.audioPlaybackRate,
                          ),
                          const SizedBox(width: 4),
                          _AutoChordDetectButton(
                            accordionNumber: accordionNumber,
                            isActive: state.isPlaybackAutoChordDetectEnabled,
                            onTap: notifier.togglePlaybackAutoChordDetect,
                            size: btnSize,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          // Contenedor derecho (~15% del ancho): matriz 2x2 de botones cuadrados
          // compartiendo el mismo padre que la barra de reproducción.
          Container(
            key: ValueKey('compas_action_matrix_container_$accordionNumber'),
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: context.palette.surfaceMuted,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: context.palette.borderSubtle),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _MatrixSquareIconButton(
                      buttonKey: const ValueKey('compas_save_bar_btn'),
                      tooltip: 'Guardar compases',
                      icon: FontAwesomeIcons.floppyDisk,
                      iconColor: context.palette.tintGreenText,
                      size: btnSize,
                      onTap: () => showDialog(
                        context: context,
                        builder: (_) => const CompasLibraryDialog(),
                      ),
                    ),
                    const SizedBox(width: matrixGap),
                    _MatrixSquareIconButton(
                      buttonKey: const ValueKey('compas_import_bar_btn'),
                      tooltip: 'Importar archivo de compás (.xml / .json)',
                      icon: FontAwesomeIcons.fileImport,
                      iconColor: context.palette.tintBlueText,
                      size: btnSize,
                      onTap: () => showDialog(
                        context: context,
                        builder: (_) => const CompasLibraryDialog(),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: matrixGap),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _DeleteAllChordsButton(
                      isEnabled: isDeleteEnabled,
                      tooltip: deleteTooltip,
                      size: btnSize,
                      onTap: onDeleteTap ?? () {},
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Botón de engranaje que abre/cierra la ventana flotante **no modal** de
/// ajustes de tono (pitch) y velocidad de reproducción.
class _CompasAudioSettingsButton extends StatefulWidget {
  final int accordionNumber;
  final bool hasCustomAudioAdjust;
  final int pitchSt;
  final double playbackRate;

  const _CompasAudioSettingsButton({
    required this.accordionNumber,
    required this.hasCustomAudioAdjust,
    required this.pitchSt,
    required this.playbackRate,
  });

  @override
  State<_CompasAudioSettingsButton> createState() =>
      _CompasAudioSettingsButtonState();
}

class _CompasAudioSettingsButtonState
    extends State<_CompasAudioSettingsButton> {
  static OverlayEntry? _overlayEntry;

  void _togglePanel() {
    if (_overlayEntry != null) {
      _overlayEntry?.remove();
      _overlayEntry = null;
      if (mounted) setState(() {});
      return;
    }

    double panelLeft = _CompasAudioPitchSpeedPanel.savedLeft;
    double panelTop = _CompasAudioPitchSpeedPanel.savedTop;
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setOverlayState) => Positioned(
          top: panelTop,
          left: panelLeft,
          child: _CompasAudioPitchSpeedPanel(
            accordionNumber: widget.accordionNumber,
            onClose: () {
              entry.remove();
              if (_overlayEntry == entry) {
                _overlayEntry = null;
              }
              if (mounted) setState(() {});
            },
            onDragDelta: (delta) {
              setOverlayState(() {
                panelTop = (panelTop + delta.dy).clamp(0.0, 900.0);
                panelLeft = (panelLeft + delta.dx).clamp(0.0, 1400.0);
                _CompasAudioPitchSpeedPanel.savedTop = panelTop;
                _CompasAudioPitchSpeedPanel.savedLeft = panelLeft;
              });
            },
          ),
        ),
      ),
    );
    _overlayEntry = entry;
    Overlay.of(context).insert(entry);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final isOpen = _overlayEntry != null;
    final active = widget.hasCustomAudioAdjust || isOpen;
    return Tooltip(
      message:
          'Ajustes de tono (${widget.pitchSt >= 0 ? '+' : ''}${widget.pitchSt}st) y velocidad (${widget.playbackRate.toStringAsFixed(2)}x)',
      child: InkWell(
        key: ValueKey('compas_audio_settings_btn_${widget.accordionNumber}'),
        borderRadius: BorderRadius.circular(6),
        onTap: _togglePanel,
        child: Container(
          width: 31,
          height: 31,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? const Color(0xFF0284C7).withValues(alpha: 0.16)
                : context.palette.surfaceSunken,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: active ? const Color(0xFF0284C7) : context.palette.border,
              width: 0.8,
            ),
          ),
          child: FaIcon(
            FontAwesomeIcons.gear,
            size: 13,
            color: active
                ? context.palette.tintBlueText
                : context.palette.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// Ventana flotante **no modal** con controles amplios de tono (pitch en
/// semitonos) y velocidad de reproducción para el audio del Compás.
class _CompasAudioPitchSpeedPanel extends ConsumerWidget {
  static double savedLeft = 180.0;
  static double savedTop = 120.0;

  final int accordionNumber;
  final VoidCallback onClose;
  final ValueChanged<Offset> onDragDelta;

  const _CompasAudioPitchSpeedPanel({
    required this.accordionNumber,
    required this.onClose,
    required this.onDragDelta,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAcc2 = accordionNumber == 2;
    final state = ref.watch(accordionSimulatorProvider);
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final pitchSt = isAcc2
        ? state.audioPitchSemitones2
        : state.audioPitchSemitones;
    final rate = state.audioPlaybackRate;
    final hasKeyReport = !isAcc2 && state.audioReport != null;
    final keyLabel = hasKeyReport
        ? ChordCatalog.latinRootNames[(state.audioReport!.mainKey.rootMod +
                  pitchSt) %
              12]
        : null;

    void setPitch(int next) {
      if (isAcc2) {
        notifier.setAudioPitchSemitones2(next);
      } else {
        notifier.setAudioPitchSemitones(next);
      }
    }

    return Material(
      elevation: 10,
      borderRadius: BorderRadius.circular(12),
      color: context.palette.surface,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: context.palette.border),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GestureDetector(
              onPanUpdate: (d) => onDragDelta(d.delta),
              behavior: HitTestBehavior.opaque,
              child: Row(
                children: [
                  FaIcon(
                    FontAwesomeIcons.gear,
                    size: 15,
                    color: context.palette.tintBlueText,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Tono y velocidad del audio',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: context.palette.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    visualDensity: VisualDensity.compact,
                    onPressed: onClose,
                    icon: FaIcon(
                      FontAwesomeIcons.xmark,
                      size: 14,
                      color: context.palette.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            // Sección de Tono (Pitch)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.palette.surfaceMuted,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: context.palette.borderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'Tono (semitonos)',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: context.palette.textSecondary,
                          ),
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (keyLabel != null) ...[
                            InkWell(
                              borderRadius: BorderRadius.circular(4),
                              onTap: () {
                                onClose();
                                showDialog<void>(
                                  context: context,
                                  builder: (_) => EditAudioKeyBpmDialog(
                                    report: state.audioReport!,
                                  ),
                                );
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                child: Text(
                                  keyLabel,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w900,
                                    color: context.palette.tintBlueText,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                          ],
                          Text(
                            '${pitchSt >= 0 ? '+' : ''}${pitchSt}st',
                            key: ValueKey(
                              'compas_modal_pitch_label_$accordionNumber',
                            ),
                            style: TextStyle(
                              fontSize: 15,
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w900,
                              color: context.palette.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _ModalStepButton(
                        buttonKey: ValueKey(
                          'compas_modal_pitch_dec_btn_$accordionNumber',
                        ),
                        tooltip: 'Bajar tono (-1 semitono)',
                        icon: FontAwesomeIcons.minus,
                        onTap: () => setPitch(pitchSt - 1),
                      ),
                      Expanded(
                        child: Slider(
                          value: pitchSt.toDouble(),
                          min: AudioTransportConstants.minPitchSemitones
                              .toDouble(),
                          max: AudioTransportConstants.maxPitchSemitones
                              .toDouble(),
                          divisions:
                              AudioTransportConstants.maxPitchSemitones -
                              AudioTransportConstants.minPitchSemitones,
                          activeColor: const Color(0xFF0284C7),
                          onChanged: (v) => setPitch(v.round()),
                        ),
                      ),
                      _ModalStepButton(
                        buttonKey: ValueKey(
                          'compas_modal_pitch_inc_btn_$accordionNumber',
                        ),
                        tooltip: 'Subir tono (+1 semitono)',
                        icon: FontAwesomeIcons.plus,
                        onTap: () => setPitch(pitchSt + 1),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        key: ValueKey(
                          'compas_modal_pitch_reset_btn_$accordionNumber',
                        ),
                        onPressed: pitchSt == 0 ? null : () => setPitch(0),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 38),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        child: const Text('0st'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            // Sección de Velocidad (Playback rate)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.palette.surfaceMuted,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: context.palette.borderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'Velocidad de reproducción',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: context.palette.textSecondary,
                          ),
                        ),
                      ),
                      Text(
                        '${rate.toStringAsFixed(2)}x',
                        key: ValueKey(
                          'compas_modal_speed_label_$accordionNumber',
                        ),
                        style: TextStyle(
                          fontSize: 15,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w900,
                          color: context.palette.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _ModalStepButton(
                        buttonKey: ValueKey(
                          'compas_modal_speed_dec_btn_$accordionNumber',
                        ),
                        tooltip: 'Disminuir velocidad',
                        icon: FontAwesomeIcons.minus,
                        onTap: () => notifier.stepAudioPlaybackRate(-1),
                      ),
                      Expanded(
                        child: Slider(
                          value: rate,
                          min: AudioTransportConstants.minPlaybackRate,
                          max: AudioTransportConstants.maxPlaybackRate,
                          activeColor: const Color(0xFF0284C7),
                          onChanged: notifier.setAudioPlaybackRate,
                        ),
                      ),
                      _ModalStepButton(
                        buttonKey: ValueKey(
                          'compas_modal_speed_inc_btn_$accordionNumber',
                        ),
                        tooltip: 'Aumentar velocidad',
                        icon: FontAwesomeIcons.plus,
                        onTap: () => notifier.stepAudioPlaybackRate(1),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        key: ValueKey(
                          'compas_modal_speed_reset_btn_$accordionNumber',
                        ),
                        onPressed: (rate - 1.0).abs() < 0.001
                            ? null
                            : () => notifier.setAudioPlaybackRate(1.0),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(52, 38),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        child: const Text('1.00x'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final preset in const [
                        0.5,
                        0.75,
                        1.0,
                        1.2,
                        1.5,
                        2.0,
                      ])
                        ChoiceChip(
                          label: Text(
                            '${preset.toStringAsFixed(2)}x',
                            style: const TextStyle(fontSize: 11),
                          ),
                          selected: (rate - preset).abs() < 0.01,
                          onSelected: (_) =>
                              notifier.setAudioPlaybackRate(preset),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: onClose,
                child: const Text('Listo'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModalStepButton extends StatelessWidget {
  final Key buttonKey;
  final String tooltip;
  final FaIconData icon;
  final VoidCallback onTap;

  const _ModalStepButton({
    required this.buttonKey,
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        key: buttonKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: context.palette.surfaceSunken,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: context.palette.border),
          ),
          child: FaIcon(icon, size: 14, color: context.palette.textPrimary),
        ),
      ),
    );
  }
}

class _MatrixSquareIconButton extends StatelessWidget {
  final Key buttonKey;
  final String tooltip;
  final FaIconData icon;
  final Color iconColor;
  final double size;
  final VoidCallback onTap;

  const _MatrixSquareIconButton({
    required this.buttonKey,
    required this.tooltip,
    required this.icon,
    required this.iconColor,
    required this.size,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        key: buttonKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: context.palette.surfaceSunken,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: context.palette.border, width: 0.8),
          ),
          child: Center(child: FaIcon(icon, size: 14, color: iconColor)),
        ),
      ),
    );
  }
}

/// Combo de octavas disponibles para la escala de la nota/acorde seleccionado.
///
/// {P}: `getMaxScaleOctaves()` >= 1 para la tónica actual.
/// {C}: al elegir un valor se llama a `setScaleOctaveCount`.
/// {Q}: el valor mostrado queda acotado a `[1, maxOct]`.
class _ScaleOctaveCombo extends ConsumerWidget {
  final int accordionNumber;

  const _ScaleOctaveCombo({required this.accordionNumber});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final isDisabled = ref.watch(
      accordionSimulatorProvider.select(
        (s) => accordionNumber == 2 && s.isIndependentA2Active,
      ),
    );
    final scaleOctaveCount = ref.watch(
      accordionSimulatorProvider.select((s) => s.scaleOctaveCount),
    );
    final maxOct = notifier.getMaxScaleOctaves();
    final currentOct = scaleOctaveCount.clamp(1, maxOct);
    return Tooltip(
      message: isDisabled
          ? 'Escala desactivada para A2 independiente'
          : 'Octavas de la escala según el tono (hasta $maxOct oct.)',
      child: SizedBox(
        width: 62,
        height: 22,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: context.palette.surface,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: context.palette.border, width: 0.8),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              key: ValueKey('scale_octave_dropdown_$accordionNumber'),
              value: currentOct,
              isDense: true,
              isExpanded: true,
              dropdownColor: context.palette.surface,
              iconSize: 12,
              style: TextStyle(
                fontSize: 9.0,
                fontWeight: FontWeight.w800,
                color: context.palette.textPrimary,
              ),
              items: List.generate(
                maxOct,
                (idx) => DropdownMenuItem<int>(
                  value: idx + 1,
                  child: Text(
                    '${idx + 1} Oct',
                    style: TextStyle(
                      fontSize: 9.0,
                      fontWeight: FontWeight.w800,
                      color: context.palette.textPrimary,
                    ),
                  ),
                ),
              ),
              onChanged: isDisabled
                  ? null
                  : (val) {
                      if (val != null) notifier.setScaleOctaveCount(val);
                    },
            ),
          ),
        ),
      ),
    );
  }
}

Color _arpeggioBellowsColor(BellowsMode bellows) => switch (bellows) {
  BellowsMode.pull => const Color(0xFF16A34A), // Abre -> Verde
  BellowsMode.push => const Color(0xFFDC2626), // Cierra -> Rojo
  BellowsMode.both => const Color(0xFF0D9488), // Ambos -> Teal
};

Color _arpeggioBellowsBorderColor(BellowsMode bellows) => switch (bellows) {
  BellowsMode.pull => const Color(0xFF15803D),
  BellowsMode.push => const Color(0xFFB91C1C),
  BellowsMode.both => const Color(0xFF0F766E),
};

/// Selector externo de 3 opciones para el Acorde Libre:
/// - **N**: Solo Nota (`noteOnlyModeProvider = true`).
/// - **A**: Acorde en bloque (`noteOnlyModeProvider = false`, `harmonic`).
/// - **Ar**: Arpegio desde la tónica o nota más baja (`noteOnlyModeProvider = false`, `melodic`),
///   coloreado según el estado del fuelle (Abre = verde, Cierra = rojo).
class _FreeChordModeSelector extends ConsumerWidget {
  final int accordionNumber;

  const _FreeChordModeSelector({required this.accordionNumber});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final isNoteOnly = ref.watch(noteOnlyModeProvider);
    final mode = ref.watch(
      accordionSimulatorProvider.select(
        (s) => s.freeChordModeFor(accordionNumber),
      ),
    );
    final bellows = ref.watch(
      accordionSimulatorProvider.select(
        (s) => s.freeChordFor(accordionNumber).bellows,
      ),
    );
    final isArpeggio = !isNoteOnly && mode == 'melodic';
    final isChord = !isNoteOnly && !isArpeggio;

    void selectNote() {
      ref.read(noteOnlyModeProvider.notifier).setNoteOnly(true);
      notifier.syncNoteOnlyMode(true, accordionNumber: accordionNumber);
    }

    void selectChord() {
      ref.read(noteOnlyModeProvider.notifier).setNoteOnly(false);
      notifier.syncNoteOnlyMode(false, accordionNumber: accordionNumber);
      notifier.setFreeChordModeFor(accordionNumber, 'harmonic');
    }

    void selectArpeggio() {
      ref.read(noteOnlyModeProvider.notifier).setNoteOnly(false);
      notifier.syncNoteOnlyMode(false, accordionNumber: accordionNumber);
      notifier.setFreeChordModeFor(accordionNumber, 'melodic');
    }

    final arColor = _arpeggioBellowsColor(bellows);
    final arBorder = _arpeggioBellowsBorderColor(bellows);

    return Container(
      key: ValueKey('free_chord_mode_toggle_$accordionNumber'),
      height: AudioTransportConstants.loadAudioButtonSize,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: context.palette.surfaceSunken,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: context.palette.border, width: 0.8),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _ModeOptionChip(
            key: ValueKey('free_chord_mode_n_$accordionNumber'),
            label: 'N',
            tooltip: 'Solo Nota',
            active: isNoteOnly,
            activeColor: const Color(0xFF0284C7),
            activeBorderColor: const Color(0xFF0369A1),
            onTap: selectNote,
          ),
          _ModeOptionChip(
            key: ValueKey('free_chord_mode_a_$accordionNumber'),
            label: 'A',
            tooltip: 'Acorde en bloque',
            active: isChord,
            activeColor: const Color(0xFF059669),
            activeBorderColor: const Color(0xFF047857),
            onTap: selectChord,
          ),
          _ModeOptionChip(
            key: ValueKey('free_chord_mode_ar_$accordionNumber'),
            label: 'Ar',
            tooltip: 'Arpegio desde la nota más baja (color según fuelle)',
            active: isArpeggio,
            activeColor: arColor,
            activeBorderColor: arBorder,
            onTap: selectArpeggio,
          ),
        ],
      ),
    );
  }
}

class _ModeOptionChip extends StatelessWidget {
  final String label;
  final String tooltip;
  final bool active;
  final Color activeColor;
  final Color activeBorderColor;
  final VoidCallback onTap;

  const _ModeOptionChip({
    super.key,
    required this.label,
    required this.tooltip,
    required this.active,
    required this.activeColor,
    required this.activeBorderColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Container(
          width: 26,
          height: 19,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? activeColor : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: active ? activeBorderColor : context.palette.borderSubtle,
              width: 0.7,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 9.0,
              height: 1.0,
              fontWeight: FontWeight.w900,
              color: active ? Colors.white : context.palette.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Botón de Play del Acorde Libre con el pin **Fijo** en la esquina superior
/// derecha. Ejecuta Solo Nota (`N`), Acorde (`A`) o Arpegio (`Ar`).
class _FreeChordPlayButton extends ConsumerWidget {
  final int accordionNumber;

  const _FreeChordPlayButton({required this.accordionNumber});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final isNoteOnly = ref.watch(noteOnlyModeProvider);
    final mode = ref.watch(
      accordionSimulatorProvider.select(
        (s) => s.freeChordModeFor(accordionNumber),
      ),
    );
    final bellows = ref.watch(
      accordionSimulatorProvider.select(
        (s) => s.freeChordFor(accordionNumber).bellows,
      ),
    );
    final isMelodic = mode == 'melodic';
    final isArpeggio = !isNoteOnly && isMelodic;
    final isFixed = ref.watch(
      accordionSimulatorProvider.select(
        (s) => s.isFreeChordFixedFor(accordionNumber),
      ),
    );

    final size = AudioTransportConstants.loadAudioButtonSize;
    final Color accent;
    final Color borderColor;
    if (isNoteOnly) {
      accent = const Color(0xFF0284C7);
      borderColor = isFixed ? const Color(0xFF38BDF8) : const Color(0xFF0369A1);
    } else if (isArpeggio) {
      accent = _arpeggioBellowsColor(bellows);
      borderColor = isFixed
          ? Colors.white.withValues(alpha: 0.85)
          : _arpeggioBellowsBorderColor(bellows);
    } else {
      accent = const Color(0xFF059669);
      borderColor = isFixed ? const Color(0xFF34D399) : const Color(0xFF047857);
    }

    return Tooltip(
      message: isNoteOnly
          ? 'Reproducir Solo Nota (N)'
          : (isArpeggio ? 'Reproducir Arpegio (Ar)' : 'Reproducir Acorde (A)'),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: accent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: borderColor, width: isFixed ? 2.0 : 0.8),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: InkWell(
                key: ValueKey('free_chord_play_btn_$accordionNumber'),
                borderRadius: BorderRadius.circular(8),
                onTap: () async {
                  if (isArpeggio) {
                    final result = await notifier.arpeggioFreeChord(
                      accordionNumber: accordionNumber,
                    );
                    if (!context.mounted) return;
                    final message = switch (result) {
                      ArpeggioPlaybackResult.played => null,
                      ArpeggioPlaybackResult.noChord =>
                        'Selecciona un acorde antes de arpegiarlo.',
                      ArpeggioPlaybackResult.noVoicing =>
                        'No hay una digitación disponible para este acorde.',
                      ArpeggioPlaybackResult.directionUnavailable =>
                        'El acorde no tiene digitación completa en el fuelle elegido.',
                    };
                    if (message == null) return;
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(SnackBar(content: Text(message)));
                  } else {
                    notifier.playFreeChord(accordionNumber: accordionNumber);
                  }
                },
                child: const Center(
                  child: FaIcon(
                    FontAwesomeIcons.play,
                    size: 18.0,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            Positioned(
              top: 3,
              right: 3,
              child: _FixedPinInsidePlay(
                key: ValueKey(
                  accordionNumber == 1
                      ? 'free_chord_fixed_checkbox'
                      : 'free_chord_fixed_checkbox_2',
                ),
                isActive: isFixed,
                onTap: () => notifier.toggleFreeChordFixed(
                  accordionNumber: accordionNumber,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArpeggioBellowsSelector extends ConsumerWidget {
  final int accordionNumber;

  const _ArpeggioBellowsSelector({required this.accordionNumber});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(accordionSimulatorProvider);
    final isNoteOnly = ref.watch(noteOnlyModeProvider);
    if (isNoteOnly || state.freeChordModeFor(accordionNumber) != 'melodic') {
      return const SizedBox.shrink();
    }

    final selectedMode = state.panelFor(accordionNumber).arpeggioBellowsMode;
    final notifier = ref.read(accordionSimulatorProvider.notifier);

    return Container(
      height: AudioTransportConstants.loadAudioButtonSize,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: context.palette.surfaceSunken,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: context.palette.border, width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final mode in ArpeggioBellowsMode.values)
            Tooltip(
              message: switch (mode) {
                ArpeggioBellowsMode.anyDirection =>
                  'Libre: elige abre o cierra en cada nota usando el voicing seleccionado',
                ArpeggioBellowsMode.opening =>
                  'Solo Abre; no reproduce si el acorde no cabe completo',
                ArpeggioBellowsMode.closing =>
                  'Solo Cierra; no reproduce si el acorde no cabe completo',
              },
              child: InkWell(
                key: ValueKey(
                  'arpeggio_bellows_mode_${accordionNumber}_${mode.name}',
                ),
                borderRadius: BorderRadius.circular(4),
                onTap: () =>
                    notifier.setArpeggioBellowsMode(accordionNumber, mode),
                child: Container(
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  decoration: BoxDecoration(
                    color: selectedMode == mode
                        ? switch (mode) {
                            ArpeggioBellowsMode.anyDirection => const Color(
                              0xFF0D9488,
                            ),
                            ArpeggioBellowsMode.opening => const Color(
                              0xFF16A34A,
                            ),
                            ArpeggioBellowsMode.closing => const Color(
                              0xFFDC2626,
                            ),
                          }
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    mode.label,
                    style: TextStyle(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w800,
                      color: selectedMode == mode
                          ? Colors.white
                          : context.palette.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FixedPinInsidePlay extends StatelessWidget {
  final bool isActive;
  final VoidCallback onTap;

  const _FixedPinInsidePlay({
    super.key,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: isActive
          ? 'Fijo activo: el acorde se sigue reproduciendo'
          : 'Activar Fijo: mantiene el acorde reproduciéndose',
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 80),
          width: 20,
          height: 20,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isActive
                ? const Color(0xFFDC2626)
                : Colors.black.withValues(alpha: 0.28),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: isActive
                  ? Colors.white
                  : Colors.white.withValues(alpha: 0.45),
              width: 0.8,
            ),
          ),
          child: FaIcon(
            FontAwesomeIcons.thumbtack,
            size: 10.5,
            color: isActive ? Colors.white : const Color(0xFFE2E8F0),
          ),
        ),
      ),
    );
  }
}
