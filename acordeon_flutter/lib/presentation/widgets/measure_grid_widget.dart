import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/constants/enums.dart';
import '../../core/constants/layout_constants.dart';
import '../../core/text/chord_text_fitter.dart';
import '../../domain/theory/chord_catalog.dart';
import '../controllers/accordion_controller.dart';
import 'active_chord_banner_widget.dart';
import 'audio_hub_dialog.dart';
import 'bpm_input_control.dart';
import 'edit_audio_key_bpm_dialog.dart';
import 'chord_detector_widget.dart';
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

    final totalBars = state.measures.length;
    final position = _compasScrollController.position;
    final currentOffset = position.pixels;
    final maxScroll = position.maxScrollExtent;
    final viewportHeight = position.viewportDimension;
    final effectiveViewport = viewportHeight > 80 ? viewportHeight : 330.0;

    // Altura real promedio por compás (evita cualquier desfase en compases avanzados)
    final realRowHeight =
        totalBars > 0 && (maxScroll + effectiveViewport) > 0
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
        (state.audioReport?.effectiveBpm ?? state.manualMetronomeBpm)
            .clamp(40.0, 260.0);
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
          final currentBar =
              ref.read(accordionSimulatorProvider).selectedBarIndex;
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
    ref.listen<
      int?
    >(accordionSimulatorProvider.select((s) => s.selectedBarIndex), (
      prevBar,
      currentBar,
    ) {
      if (currentBar != null && currentBar != prevBar) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _handlePlaybackAutoScroll(currentBar);
        });
      }
    });

    final bpm = state.audioReport?.bpm ?? 120;
    final totalBeats = state.measures.length * 4;
    final allMarked = totalBeats > 0 &&
        (state.isMultiBeatAssignmentMode
            ? state.multiBeatAssignmentTargets.length >= totalBeats
            : state.markedBeats.length >= totalBeats);
    final hasMarks = state.isMultiBeatAssignmentMode
        ? state.multiBeatAssignmentTargets.isNotEmpty
        : (state.markedBeats.isNotEmpty ||
            state.multiBeatAssignmentTargets.isNotEmpty);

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
        if (state.measures.isNotEmpty) {
          audioBeatBarIdx = (audioTotal ~/ 4).clamp(0, state.measures.length - 1);
          audioBeatSubIdx = audioTotal % 4;
        }
        bpmBeatBarIdx = state.selectedBarIndex;
        bpmBeatSubIdx = state.selectedBeatIndex;
      } else {
        // Al terminar de analizar el BPM (en reposo): resaltar en amarillo el pulso inicial del audio
        // y en verde el compás del BPM para verificar coincidencia.
        audioBeatBarIdx = 0;
        audioBeatSubIdx = 0;
        bpmBeatBarIdx = state.selectedBarIndex ?? 0;
        bpmBeatSubIdx = state.selectedBeatIndex ?? 0;
      }
    }
    final effectiveWidth = widget.width ?? CompasCardMetrics.gridWidth;
    final isUndocked =
        widget.isUndocked ||
        (widget.accordionNumber == 1
            ? state.isCompas1Undocked
            : state.isCompas2Undocked);

    // Detectar si hay un acorde seleccionado en algún cuadro del compás o en el constructor
    final selectedBar = state.selectedBarIndex;
    final selectedBeat = state.selectedBeatIndex;
    String? selectedChord;
    if (selectedBar != null &&
        selectedBeat != null &&
        selectedBar >= 0 &&
        selectedBar < state.measures.length) {
      final row = state.measures[selectedBar];
      if (selectedBeat >= 0 && selectedBeat < row.beats.length) {
        final c = row.beats[selectedBeat].chord.trim();
        if (c.isNotEmpty) selectedChord = c;
      }
    }

    final constructorChord = ChordCatalog.symbolFor(
      root: state.freeChordRoot,
      type: state.freeChordType,
      extension: state.freeChordFourth,
      bass: state.freeChordBass,
      latin: state.notation != NotationMode.alemana,
    );
    final hasSelectedCell =
        selectedBar != null &&
        selectedBeat != null &&
        selectedBar >= 0 &&
        selectedBar < state.measures.length &&
        selectedBeat >= 0 &&
        selectedBeat < state.measures[selectedBar].beats.length;
    final assignmentTargetCount = state.multiBeatAssignmentTargets.length;
    final insertTargetLabel = hasSelectedCell
        ? 'Compás ${selectedBar + 1} · Tiempo ${selectedBeat + 1}'
        : 'sin casilla seleccionada';
    final canInsertChord =
        constructorChord.isNotEmpty &&
        (state.isMultiBeatAssignmentMode
            ? assignmentTargetCount > 0
            : hasSelectedCell);
    final canToggleMultiBeatAssignment =
        constructorChord.isNotEmpty || state.isMultiBeatAssignmentMode;

    final chordToEdit =
        selectedChord ??
        ((state.multiBeatChord != null && state.multiBeatChord!.isNotEmpty)
            ? state.multiBeatChord
            : (constructorChord.isNotEmpty ? constructorChord : null));

    final hasOccurrences =
        chordToEdit != null &&
        state.measures.any(
          (m) => m.beats.any((b) => b.chord.trim() == chordToEdit),
        );
    final isEditActive = selectedChord != null || hasOccurrences;

    // Estado del fuelle para los botones situados en la barra de herramientas:
    // Determina si hay casillas seleccionadas o marcadas con acordes para cambiar dirección
    BellowsMode activeBellows = BellowsMode.both;
    bool canChangeBellows = false;
    if (state.isMultiBeatAssignmentMode && state.multiBeatAssignmentTargets.isNotEmpty) {
      canChangeBellows = true;
      for (final key in state.multiBeatAssignmentTargets) {
        final m = key ~/ 4;
        final b = key % 4;
        if (m < state.measures.length && b < state.measures[m].beats.length) {
          activeBellows = state.measures[m].beats[b].bellows;
          break;
        }
      }
    } else if (hasMarks) {
      canChangeBellows = true;
      for (final key in state.markedBeats) {
        final m = key ~/ 4;
        final b = key % 4;
        if (m < state.measures.length && b < state.measures[m].beats.length) {
          activeBellows = state.measures[m].beats[b].bellows;
          break;
        }
      }
    } else if (hasSelectedCell) {
      final selectedMeasureBeat = state.measures[selectedBar].beats[selectedBeat];
      canChangeBellows = true;
      activeBellows = selectedMeasureBeat.bellows;
    }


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
                      final ok = notifier.redoGrid();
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
                      final ok = notifier.undoGrid();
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
                    final ok = notifier.redoGrid();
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
                    final res = notifier.markLiveChordChange();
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
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                                // Botón de acoplar / desacoplar y hacer movible el Compás
                                Tooltip(
                                  message: isUndocked
                                      ? 'Acoplar ventana de Compás'
                                      : 'Desacoplar ventana de Compás (mover libremente)',
                                  child: InkWell(
                                    key: ValueKey(
                                      'undock_compas_${widget.accordionNumber}',
                                    ),
                                    onTap: () => notifier.toggleUndockCompas(
                                      widget.accordionNumber,
                                    ),
                                    borderRadius: BorderRadius.circular(4),
                                    child: Container(
                                      padding: const EdgeInsets.all(3.0),
                                      decoration: BoxDecoration(
                                        color: isUndocked
                                            ? context.palette.tintBlue
                                            : context.palette.surface,
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: isUndocked
                                              ? const Color(0xFF3B82F6)
                                              : context.palette.border,
                                          width: 0.8,
                                        ),
                                      ),
                                      child: FaIcon(
                                        isUndocked
                                            ? FontAwesomeIcons.compress
                                            : FontAwesomeIcons
                                                  .arrowUpRightFromSquare,
                                        size: 8.5,
                                        color: isUndocked
                                            ? const Color(0xFF2563EB)
                                            : context.palette.textMuted,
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

                  const SizedBox(height: 6),
                  const _CompasAudioTransportBar(),
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 3.0,
                      vertical: 4.0,
                    ),
                    child: Container(
                      constraints: const BoxConstraints(
                        maxHeight: CompasCardMetrics.measureRowHeight * 4 + 28,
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
                              GestureBinding.instance.pointerSignalResolver.register(
                                pointerSignal,
                                (event) {},
                              );
                              if (_compasScrollController.hasClients) {
                                final pos = _compasScrollController.position;
                                final newOffset = (pos.pixels + pointerSignal.scrollDelta.dy)
                                    .clamp(0.0, pos.maxScrollExtent);
                                if (pos.pixels != newOffset) {
                                  _compasScrollController.jumpTo(newOffset);
                                }
                              }
                            }
                          },
                          child: ref.watch(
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
                            trackBorderColor: context.palette.borderSubtle,
                            padding: EdgeInsets.zero,
                            child: ListView.builder(
                              controller: _compasScrollController,
                              physics: const ClampingScrollPhysics(),
                              padding: const EdgeInsets.only(right: 12),
                              shrinkWrap: true,
                              itemCount: state.measures.length,
                          itemBuilder: (context, mIdx) {
                            final measure = state.measures[mIdx];
                            return Container(
                              margin: const EdgeInsets.only(bottom: 5),
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                color: context.palette.surfaceMuted,
                                borderRadius: BorderRadius.circular(6),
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
                                    height: CompasCardMetrics.beatCellHeight,
                                    decoration: BoxDecoration(
                                      color: context.palette.surfaceSunken,
                                      border: Border(
                                        right: BorderSide(
                                          color: context.palette.borderSubtle,
                                        ),
                                      ),
                                    ),
                                    child: Center(
                                      child: _BeatMarkCheckbox(
                                        key: ValueKey('measure_checkbox_$mIdx'),
                                        isChecked: notifier.isMeasureMarked(
                                          mIdx,
                                        ),
                                        onTap: () =>
                                            notifier.toggleMeasureMark(mIdx),
                                      ),
                                    ),
                                  ),

                                  // Número de compás
                                  Container(
                                    width: 18,
                                    height: CompasCardMetrics.beatCellHeight,
                                    decoration: BoxDecoration(
                                      color: state.mutedMeasures.contains(mIdx)
                                          ? context.palette.tintRed
                                          : context.palette.surfaceSunken,
                                      border: Border(
                                        right: BorderSide(
                                          color: context.palette.border,
                                        ),
                                      ),
                                    ),
                                    child: Center(
                                      child: Text(
                                        '${measure.barNumber}',
                                        style: TextStyle(
                                          fontSize: 9.0,
                                          fontWeight: FontWeight.w900,
                                          color: state.mutedMeasures.contains(mIdx)
                                              ? const Color(0xFFDC2626)
                                              : context.palette.textPrimary,
                                          decoration:
                                              state.mutedMeasures.contains(mIdx)
                                              ? TextDecoration.lineThrough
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
                                      opacity: state.mutedMeasures.contains(mIdx)
                                          ? 0.38
                                          : 1.0,
                                      child: Row(
                                      children: [
                                        for (final entry
                                            in measure.beats
                                                .asMap()
                                                .entries) ...[
                                          if (entry.key > 0)
                                            const SizedBox(width: 1),
                                          Expanded(
                                            child: _InlineBeatChordEditor(
                                              accordionId:
                                                  widget.accordionNumber,
                                              measureIndex: mIdx,
                                              beatIndex: entry.key,
                                              totalMeasures:
                                                  state.measures.length,
                                              chord: entry.value.chord,
                                              timeText: entry.value.timeText,
                                              startTime: entry.value.startTime,
                                              endTime: entry.value.endTime,
                                              bellows: entry.value.bellows,
                                              isCurrentPlayhead:
                                                  state.isPlayingAudio &&
                                                  state.selectedBarIndex ==
                                                      mIdx &&
                                                  state.selectedBeatIndex ==
                                                      entry.key,
                                              isAudioBeat:
                                                  audioBeatBarIdx == mIdx &&
                                                  audioBeatSubIdx == entry.key,
                                              isBpmBeat:
                                                  bpmBeatBarIdx == mIdx &&
                                                  bpmBeatSubIdx == entry.key,
                                              isMarked: notifier.isBeatMarked(
                                                mIdx,
                                                entry.key,
                                              ),
                                              isMultiBeatAssignmentMode: state
                                                  .isMultiBeatAssignmentMode,
                                              isMultiBeatAssignmentTarget: state
                                                  .multiBeatAssignmentTargets
                                                  .contains(
                                                    AccordionSimulatorNotifier.beatKey(
                                                      mIdx,
                                                      entry.key,
                                                    ),
                                                  ),
                                              onToggleMultiBeatAssignmentTarget:
                                                  () => notifier
                                                      .toggleMultiBeatAssignmentTarget(
                                                        mIdx,
                                                        entry.key,
                                                      ),
                                              isYellowDecision: state
                                                  .yellowDecisionBeats
                                                  .contains(
                                                    mIdx * 4 + entry.key,
                                                  ),
                                              isSelected:
                                                  state.selectedBarIndex ==
                                                      mIdx &&
                                                  state.selectedBeatIndex ==
                                                      entry.key,
                                              notation: state.notation,
                                              onChanged: (newChord) {
                                                notifier.updateMeasureBeat(
                                                  mIdx,
                                                  entry.key,
                                                  newChord,
                                                );
                                              },
                                              onCopy: () =>
                                                  notifier.copyChordFromBeat(
                                                    mIdx,
                                                    entry.key,
                                                  ),
                                              onPaste: () =>
                                                  notifier.copiedChord,
                                              onSelected: () {
                                                notifier.selectBeat(
                                                  mIdx,
                                                  entry.key,
                                                );
                                              },
                                              onNavigate: (bar, beat) {
                                                notifier.selectBeat(bar, beat);
                                                _scrollToBar(bar);
                                              },
                                              onBellowsChanged: (bellows) {
                                                notifier.setBeatBellows(
                                                  mIdx,
                                                  entry.key,
                                                  bellows,
                                                );
                                              },
                                              onLiveMarker: () => notifier
                                                  .markLiveChordChange(),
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
                        bottom: BorderSide(color: context.palette.borderSubtle),
                      ),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: SizedBox(
                        width: effectiveWidth > 380 ? effectiveWidth : 380,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            // Botones cuadrados de herramientas
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // 1. Auto-acorde (cuadrado en la misma fila)
                                _AutoChordDetectButton(
                                  accordionNumber: widget.accordionNumber,
                                  isActive:
                                      state.isPlaybackAutoChordDetectEnabled,
                                  onTap: notifier.togglePlaybackAutoChordDetect,
                                ),
                                const SizedBox(width: 3),

                                // 1b. Modo 1 Vez / Sostenido de acorde en compás
                                Tooltip(
                                  message: state.sustainCompasChord
                                      ? 'Sostenido activo (clic para 1 vez)'
                                      : '1 Vez (clic para sostener)',
                                  child: InkWell(
                                    key: ValueKey(
                                      'toggle_sustain_compas_chord_btn_${widget.accordionNumber}',
                                    ),
                                    onTap: notifier.toggleSustainCompasChord,
                                    borderRadius: BorderRadius.circular(6),
                                    child: Container(
                                      width: 29.0,
                                      height: 29.0,
                                      decoration: BoxDecoration(
                                        color: state.sustainCompasChord
                                            ? const Color(0xFF0284C7)
                                            : context.palette.surfaceSunken,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: state.sustainCompasChord
                                              ? const Color(0xFF0369A1)
                                              : context.palette.border,
                                          width: 0.8,
                                        ),
                                      ),
                                      child: Center(
                                        child: FaIcon(
                                          state.sustainCompasChord
                                              ? FontAwesomeIcons.infinity
                                              : FontAwesomeIcons.one,
                                          size: 13.0,
                                          color: state.sustainCompasChord
                                              ? Colors.white
                                              : context.palette.textMuted,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 3),

                                // 5. Acordes Completos por Fuelle (cuadrado 22x22 en la misma fila)
                                _CompleteChordsButton(
                                  accordionNumber: widget.accordionNumber,
                                  hasYellowDecisions:
                                      state.yellowDecisionBeats.isNotEmpty,
                                  yellowDecisionsCount:
                                      state.yellowDecisionBeats.length,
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
                                        ? notifier.toggleMultiBeatAssignmentMode
                                        : null,
                                    borderRadius: BorderRadius.circular(6),
                                    child: Container(
                                      width: 29.0,
                                      height: 29.0,
                                      decoration: BoxDecoration(
                                        color: state.isMultiBeatAssignmentMode
                                            ? const Color(0xFF7C3AED)
                                            : context.palette.surfaceSunken,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: state.isMultiBeatAssignmentMode
                                              ? const Color(0xFF6D28D9)
                                              : context.palette.border,
                                          width: 0.8,
                                        ),
                                      ),
                                      child: Center(
                                        child: FaIcon(
                                          FontAwesomeIcons.squareCheck,
                                          size: 14.0,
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
                                const SizedBox(width: 4),

                                // 8. Botones de Fuelle: Abre (←) y Cierra (→) con soporte Ctrl+Clic en Windows y Toggle de Cascada
                                _BeatBellowsArrows(
                                  bellows: activeBellows,
                                  isEnabled: canChangeBellows,
                                  isCascadeActive: state.isCascadeBellowsActive,
                                  onToggleCascade: notifier.toggleCascadeBellows,
                                  onBellowsChanged: (b, {bool? explicitCascade}) {
                                    final isCtrlPressed = HardwareKeyboard.instance.isControlPressed ||
                                        HardwareKeyboard.instance.isMetaPressed;
                                    final cascade = explicitCascade ?? (isCtrlPressed || state.isCascadeBellowsActive);

                                    if (state.isMultiBeatAssignmentMode && state.multiBeatAssignmentTargets.isNotEmpty) {
                                      for (final key in state.multiBeatAssignmentTargets) {
                                        final m = key ~/ 4;
                                        final beat = key % 4;
                                        notifier.setBeatBellows(m, beat, b, cascadeToSameChord: cascade);
                                      }
                                    } else if (hasMarks) {
                                      for (final key in state.markedBeats) {
                                        final m = key ~/ 4;
                                        final beat = key % 4;
                                        notifier.setBeatBellows(m, beat, b, cascadeToSameChord: cascade);
                                      }
                                    } else if (hasSelectedCell) {
                                      notifier.setBeatBellows(selectedBar, selectedBeat, b, cascadeToSameChord: cascade);
                                    }
                                  },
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
                                        final combined =
                                            notifier.combineMultiBeatTargets();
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
                                        width: 29.0,
                                        height: 29.0,
                                        decoration: BoxDecoration(
                                          color: context.palette.tintBlue,
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(
                                            color: const Color(0xFF38BDF8),
                                            width: 0.8,
                                          ),
                                        ),
                                        child: const Center(
                                          child: FaIcon(
                                            FontAwesomeIcons.objectGroup,
                                            size: 13.0,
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
                                      onTap: notifier.toggleAllBeatMarks,
                                      borderRadius: BorderRadius.circular(6),
                                      child: Container(
                                        width: 29.0,
                                        height: 29.0,
                                        decoration: BoxDecoration(
                                          color: allMarked
                                              ? const Color(0xFF2563EB)
                                              : context.palette.surfaceSunken,
                                          borderRadius: BorderRadius.circular(6),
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
                                            size: 13.0,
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
                                _DeleteAllChordsButton(
                                  isEnabled: hasMarks || hasSelectedCell,
                                  tooltip: allMarked
                                      ? 'Borrar todos los acordes de la cuadrícula'
                                      : (hasMarks
                                          ? 'Borrar acordes de los cuadros seleccionados'
                                          : (hasSelectedCell
                                              ? 'Resetear cuadro de texto (C${selectedBar + 1}.${selectedBeat + 1}) para no ejecutar acorde'
                                              : 'Selecciona un cuadro de texto o marca casillas para resetear/borrar')),
                                  onTap: () {
                                    if (!hasMarks && !hasSelectedCell) {
                                      ScaffoldMessenger.of(context)
                                        ..hideCurrentSnackBar()
                                        ..showSnackBar(
                                          const SnackBar(
                                            content: Text('Selecciona un cuadro de texto o marca casillas para resetear/borrar acordes.'),
                                            duration: Duration(seconds: 2),
                                          ),
                                        );
                                      return;
                                    }
                                    if (hasMarks) {
                                      final deleted = allMarked
                                          ? notifier.deleteAllGridChords()
                                          : notifier.deleteMarkedGridChords();
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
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
                                      final hadChord = selectedChord != null && selectedChord.isNotEmpty;
                                      notifier.resetSelectedBeatChord();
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
                        child: TonicNotesMatrixWidget(),
                      ),
                    ],
                  ),

                  if (state.yellowDecisionBeats.isNotEmpty)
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
                              '${state.yellowDecisionBeats.length} acordes abren o cierran',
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
                              final n = notifier.applyYellowDecision(
                                BellowsMode.pull,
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
                              final n = notifier.applyYellowDecision(
                                BellowsMode.push,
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
                        bottom: BorderSide(color: context.palette.borderSubtle),
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Tooltip(
                              message: state.isPlayingScale &&
                                      !state.isScaleFullRange
                                  ? 'Detener escala en el diapasón'
                                  : 'Ejecutar escala en el diapasón (nota base hasta su octava)',
                              child: GestureDetector(
                                key: ValueKey(
                                  'scale_octave_btn_${widget.accordionNumber}',
                                ),
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  if (state.isPlayingScale &&
                                      !state.isScaleFullRange) {
                                    notifier.stopScaleSequence();
                                  } else {
                                    final isNoteOnly =
                                        ref.read(noteOnlyModeProvider);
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
                                    color: state.isPlayingScale &&
                                            !state.isScaleFullRange
                                        ? const Color(0xFF0284C7)
                                        : context.palette.tintBlue,
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: const Color(0xFF0284C7),
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      FaIcon(
                                        state.isPlayingScale &&
                                                !state.isScaleFullRange
                                            ? FontAwesomeIcons.stop
                                            : FontAwesomeIcons.play,
                                        size: 8.5,
                                        color: state.isPlayingScale &&
                                                !state.isScaleFullRange
                                            ? context.palette.onSolidAccent
                                            : context.palette.tintBlueText,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        'Escala',
                                        style: TextStyle(
                                          fontSize: 9.0,
                                          fontWeight: FontWeight.w800,
                                          color: state.isPlayingScale &&
                                                  !state.isScaleFullRange
                                              ? context.palette.onSolidAccent
                                              : context.palette.tintBlueText,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 5),
                            Builder(
                              builder: (_) {
                                final maxOct = notifier.getMaxScaleOctaves();
                                final currentOct =
                                    state.scaleOctaveCount.clamp(1, maxOct);
                                return Tooltip(
                                  message:
                                      'Límite de octavas según el tono (hasta $maxOct oct.)',
                                  child: Container(
                                    height: 24,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: context.palette.surface,
                                      borderRadius: BorderRadius.circular(5),
                                      border: Border.all(
                                        color: context.palette.border,
                                        width: 0.8,
                                      ),
                                    ),
                                    child: DropdownButtonHideUnderline(
                                      child: DropdownButton<int>(
                                        key: ValueKey(
                                          'scale_octave_dropdown_${widget.accordionNumber}',
                                        ),
                                        value: currentOct,
                                        isDense: true,
                                        dropdownColor: context.palette.surface,
                                        iconSize: 14,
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
                                                color:
                                                    context.palette.textPrimary,
                                              ),
                                            ),
                                          ),
                                        ),
                                        onChanged: (val) {
                                          if (val != null) {
                                            notifier.setScaleOctaveCount(val);
                                          }
                                        },
                                      ),
                                    ),
                                  ),
                                );
                              },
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
                                    activeTrackColor: const Color(0xFF0284C7),
                                    inactiveTrackColor: context.palette.border,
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
                            const Spacer(),
                            Tooltip(
                              message: 'Escalas, Círculo de Tríadas y Teoría del Acordeón',
                              child: InkWell(
                                key: ValueKey(
                                  'open_scales_theory_modal_btn_${widget.accordionNumber}',
                                ),
                                onTap: () => ScaleTheoryModalDialog.show(context),
                                borderRadius: BorderRadius.circular(5),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 3.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: context.palette.tintPurple,
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: context.palette.tintPurpleBorder,
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      FaIcon(
                                        FontAwesomeIcons.sliders,
                                        size: 8.5,
                                        color: context.palette.tintPurpleText,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        'Escalas',
                                        style: TextStyle(
                                          fontSize: 8.5,
                                          fontWeight: FontWeight.w800,
                                          color: context.palette.tintPurpleText,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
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
                                            state.activeScaleStepIndex == i;
                                        final isAvailable = notifier
                                            .isMidiAvailableOnTreble(seq[i]);
                                        final bgColor = isActive
                                            ? (isAvailable
                                                ? const Color(0xFF0284C7)
                                                : const Color(0xFFDC2626))
                                            : (isAvailable
                                                ? context.palette.surface
                                                : context.palette.tintRed);
                                        final borderColor = isActive
                                            ? (isAvailable
                                                ? const Color(0xFF0369A1)
                                                : const Color(0xFF991B1B))
                                            : (isAvailable
                                                ? context.palette.border
                                                : context
                                                    .palette.tintRedBorder);
                                        final textColor = isActive
                                            ? context.palette.onSolidAccent
                                            : (isAvailable
                                                ? context.palette.textPrimary
                                                : context.palette.tintRedText);
                                        return GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: () =>
                                              notifier.previewScaleNote(
                                            seq[i],
                                            i,
                                          ),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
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

                  // Volumen propio del Compás (pista + acordes marcados)
                  Container(
                    padding: const EdgeInsets.fromLTRB(6, 1, 6, 4),
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: context.palette.borderSubtle)),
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

  /// Marcador de posición cuando el Detector de Acordes está desacoplado (flotante).
  Widget _buildDetectorDockPlaceholder(
    BuildContext context,
    double effectiveWidth,
    AccordionSimulatorNotifier notifier,
  ) {
    return Container(
      width: effectiveWidth,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      decoration: BoxDecoration(
        color: context.palette.surfaceMuted,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.palette.border),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FaIcon(
                  FontAwesomeIcons.microchip,
                  size: 9,
                  color: Color(0xFF7C3AED),
                ),
                SizedBox(width: 4),
                Text(
                  'Detector (Móvil)',
                  style: TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.bold,
                    color: context.palette.textMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(width: 10),
            InkWell(
              key: const ValueKey('re_dock_detector_btn'),
              onTap: notifier.toggleUndockChordDetector,
              borderRadius: BorderRadius.circular(4),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: context.palette.tintPurple,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: const Color(0xFFC4B5FD),
                    width: 0.8,
                  ),
                ),
                child: const Text(
                  'Acoplar',
                  style: TextStyle(
                    fontSize: 7.5,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF6D28D9),
                  ),
                ),
              ),
            ),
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

    // Determinar qué acorde inspeccionar:
    // 1) Tiempo seleccionado en el Compás
    // 2) Acorde activo del constructor libre
    final selectedBar = state.selectedBarIndex;
    final selectedBeat = state.selectedBeatIndex;
    MeasureBeat? activeBeat;
    if (selectedBar != null &&
        selectedBeat != null &&
        selectedBar >= 0 &&
        selectedBar < state.measures.length) {
      final row = state.measures[selectedBar];
      if (selectedBeat >= 0 && selectedBeat < row.beats.length) {
        activeBeat = row.beats[selectedBeat];
      }
    }

    String targetChord = '';
    BellowsMode targetBellows = isPrimary ? state.bellows1 : state.bellows2;
    String contextLabel = '';

    if (activeBeat != null && activeBeat.chord.trim().isNotEmpty) {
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
    } else if (state.activeCompasChord.isNotEmpty) {
      targetChord = state.activeCompasChord;
      contextLabel = 'Compás';
    }

    final chordPcs = ChordCatalog.pitchClassesForChordSymbol(targetChord);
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

/// Control de BPM compacto y editable con cuadro de texto y botones de subir / bajar

  Widget _buildClearHarmonicSelectionsSquareButton({
    required BuildContext context,
    required VoidCallback onTap,
    bool isSynced = false,
  }) {
    final message = isSynced
        ? 'Limpiar diapasón y selecciones armónicas (Sincronizado)'
        : 'Limpiar selecciones armónicas (Independiente: Tónica, Cualidad, Estructura, Octava, Extensiones)';

    return Tooltip(
      message: message,
      child: InkWell(
        key: const ValueKey('clear_harmonic_selections_btn'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          width: 33,
          height: 33,
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: context.palette.surfaceSunken,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: isSynced ? const Color(0xFF0284C7) : context.palette.border,
                width: isSynced ? 1.0 : 0.8,
              ),
            ),
            child: const FaIcon(
              FontAwesomeIcons.broom,
              size: 14.5,
              color: Color(0xFFDC2626),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPlayContinuousChordSquareButton({
    required BuildContext context,
    required bool isPlaying,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: isPlaying
          ? 'Detener reproducción continua de acordes'
          : 'Reproducir acorde continuamente en los siguientes compases según BPM',
      child: InkWell(
        key: const ValueKey('play_chord_sequence_btn'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          width: 33,
          height: 33,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isPlaying ? const Color(0xFF10B981) : context.palette.surfaceSunken,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: isPlaying ? const Color(0xFF059669) : context.palette.border,
                width: isPlaying ? 1.2 : 0.8,
              ),
              boxShadow: isPlaying
                  ? [
                      BoxShadow(
                        color: const Color(0xFF10B981).withValues(alpha: 0.35),
                        blurRadius: 4,
                        offset: const Offset(0, 1),
                      ),
                    ]
                  : null,
            ),
            child: FaIcon(
              isPlaying ? FontAwesomeIcons.stop : FontAwesomeIcons.play,
              size: 14.5,
              color: isPlaying ? Colors.white : const Color(0xFF059669),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAddChordSquareButton({
    required BuildContext context,
    required bool canInsertChord,
    required bool isMultiBeatMode,
    required String targetLabel,
    required int targetCount,
    required String chordSymbol,
    required VoidCallback onTap,
  }) {
    final tooltip = isMultiBeatMode
        ? (canInsertChord
            ? 'Asignar $chordSymbol a $targetCount caja${targetCount == 1 ? '' : 's'}'
            : 'Selecciona las cajas de destino para asignar $chordSymbol')
        : (canInsertChord
            ? 'Agregar $chordSymbol a $targetLabel'
            : 'Selecciona un acorde y una casilla del Compás');

    return Tooltip(
      message: tooltip,
      child: InkWell(
        key: const ValueKey('insert_chord_to_compas_btn'),
        onTap: canInsertChord ? onTap : null,
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          width: 33,
          height: 33,
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: canInsertChord
                  ? const Color(0xFF059669)
                  : context.palette.surfaceSunken,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: canInsertChord
                    ? const Color(0xFF047857)
                    : context.palette.border,
                width: 0.8,
              ),
            ),
            child: FaIcon(
              FontAwesomeIcons.plus,
              size: 14.5,
              color: canInsertChord ? Colors.white : context.palette.textFaint,
            ),
          ),
        ),
      ),
    );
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
                                            ? context.palette.tintGreen
                                            : (isPlaying
                                                ? context.palette.tintAmber
                                                : context.palette.surface)))))))),
            border: isAssignmentTarget
                ? Border.all(color: const Color(0xFF7C3AED), width: 1.8)
                : (isBeatMatch
                    ? Border.all(
                        color: const Color(0xFF16A34A),
                        width: 2.5,
                      )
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
                                    color: widget.bellows == BellowsMode.pull
                                        ? const Color(0xFF86EFAC)
                                        : (widget.bellows == BellowsMode.push
                                            ? const Color(0xFFFCA5A5)
                                            : const Color(0xFFF59E0B)),
                                    width: 2.2,
                                  )
                                : (isCellSelected
                                    ? Border.all(
                                        color: const Color(0xFF2563EB),
                                        width: 2.0,
                                      )
                                    : (_isEditing
                                        ? Border.all(
                                            color: const Color(0xFF2563EB),
                                            width: 2.0,
                                          )
                                        : (isMarked
                                            ? Border.all(
                                                color: const Color(0xFF059669),
                                                width: 1.6,
                                              )
                                            : (hasChord
                                    ? (widget.bellows == BellowsMode.pull
                                        ? Border.all(
                                            color: const Color(0xFF15803D),
                                            width: 1.0,
                                          )
                                        : (widget.bellows == BellowsMode.push
                                            ? Border.all(
                                                color: const Color(0xFFB91C1C),
                                                width: 1.0,
                                              )
                                            : Border.all(
                                                color: const Color(0xFFEAB308),
                                                width: 1.2,
                                              )))
                                    : Border.all(
                                        color: context.palette.border,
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
                          color: (widget.bellows == BellowsMode.pull
                                  ? const Color(0xFF2563EB)
                                  : (widget.bellows == BellowsMode.push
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
                              color: (hasChord &&
                                      widget.bellows == BellowsMode.pull)
                                  ? const Color(0xFF1D4ED8)
                                      .withValues(alpha: 0.35)
                                  : ((hasChord &&
                                          widget.bellows == BellowsMode.push)
                                      ? const Color(0xFFB91C1C)
                                          .withValues(alpha: 0.35)
                                      : const Color(0xFF2563EB)
                                          .withValues(alpha: 0.28)),
                              blurRadius: 4,
                              spreadRadius: 0.8,
                            ),
                          ]
                        : (hasChord &&
                                (widget.isYellowDecision ||
                                    widget.bellows == BellowsMode.both)
                            ? [
                                BoxShadow(
                                  color: const Color(0xFFEAB308)
                                      .withValues(alpha: 0.25),
                                  blurRadius: 3,
                                  spreadRadius: 0.5,
                                ),
                              ]
                            : null)))),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              // El ancho disponible determina el modo de la celda del cuadro:
              // - >= 65px: fila horizontal clásica (acorde a la izquierda + fuelle).
              // - < 65px (los 4 cuadros en fila uno al lado del otro): celda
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
                  cursorColor: (isPlaying && hasChord) ||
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
                      color: hasChord &&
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

              final isDarkCell = (isPlaying && hasChord) ||
                  (hasChord &&
                      (widget.bellows == BellowsMode.pull ||
                          widget.bellows == BellowsMode.push));
              final canUndoAnnul =
                  _lastAnnulledChord != null && _lastAnnulledChord!.isNotEmpty;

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
                                              ? context.palette.tintBlueText
                                              : context.palette.textMuted)),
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
              // ignore: dead_code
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
    final defaultStart = widget.startTime ?? ((widget.measureIndex * 4 + widget.beatIndex) * 0.5);
    final defaultEnd = widget.endTime ?? (defaultStart + 0.5);

    final startCtrl = TextEditingController(text: defaultStart.toStringAsFixed(2));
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
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
                final notifier = ProviderScope.containerOf(context, listen: false)
                    .read(accordionSimulatorProvider.notifier);
                notifier.updateMeasureBeatTiming(
                  barIndex: widget.measureIndex,
                  beatIndex: widget.beatIndex,
                  startTime: s,
                  endTime: e,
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

/// Flechas de Abre (←) y Cierre (→) a la derecha de la casilla de verificación
/// para definir la dirección del fuelle del acorde.
/// Solo son válidas/interactivas para tiempos que tengan un acorde registrado.
class _BeatBellowsArrows extends StatelessWidget {
  final BellowsMode bellows;
  final bool isEnabled;
  final bool isCascadeActive;
  final VoidCallback? onToggleCascade;
  final void Function(BellowsMode mode, {bool? explicitCascade})? onBellowsChanged;

  const _BeatBellowsArrows({
    required this.bellows,
    this.isEnabled = true,
    this.isCascadeActive = false,
    this.onToggleCascade,
    this.onBellowsChanged,
  });

  @override
  Widget build(BuildContext context) {
    final isPull = isEnabled && bellows == BellowsMode.pull;
    final isPush = isEnabled && bellows == BellowsMode.push;

    return Opacity(
      opacity: isEnabled ? 1.0 : 0.35,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Flecha Abre (Pull) - Botón cuadrado homogéneo 29.0 x 29.0 px colorizado completamente
          Tooltip(
            message: isEnabled
                ? 'Abre (Fuelle abriendo)'
                : 'Asigna un acorde al tiempo para definir el fuelle',
            child: InkWell(
              key: const ValueKey('bellows_pull_button'),
              onTap: isEnabled
                  ? () {
                      final isCtrl = HardwareKeyboard.instance.isControlPressed ||
                          HardwareKeyboard.instance.isMetaPressed;
                      onBellowsChanged?.call(BellowsMode.pull, explicitCascade: isCtrl ? true : null);
                    }
                  : null,
              onLongPress: isEnabled ? onToggleCascade : null,
              borderRadius: BorderRadius.circular(6),
              child: Stack(
                children: [
                  Container(
                    width: 29.0,
                    height: 29.0,
                    decoration: BoxDecoration(
                      color: isPull ? const Color(0xFF16A34A) : context.palette.surfaceSunken,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: isPull
                            ? const Color(0xFF16A34A)
                            : (isCascadeActive
                                ? const Color(0xFF2563EB)
                                : context.palette.border),
                        width: isCascadeActive ? 1.4 : 0.8,
                      ),
                    ),
                    child: Center(
                      child: FaIcon(
                        FontAwesomeIcons.arrowLeft,
                        size: 13.5,
                        color: isPull ? Colors.white : context.palette.textMuted,
                      ),
                    ),
                  ),
                  if (isCascadeActive)
                    Positioned(
                      right: 1.5,
                      top: 1.5,
                      child: Container(
                        width: 6.0,
                        height: 6.0,
                        decoration: const BoxDecoration(
                          color: Color(0xFF2563EB),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 3),
          // Flecha Cierra (Push) - Botón cuadrado homogéneo 29.0 x 29.0 px colorizado completamente
          Tooltip(
            message: isEnabled
                ? 'Cierra (Fuelle cerrando)'
                : 'Asigna un acorde al tiempo para definir el fuelle',
            child: InkWell(
              key: const ValueKey('bellows_push_button'),
              onTap: isEnabled
                  ? () {
                      final isCtrl = HardwareKeyboard.instance.isControlPressed ||
                          HardwareKeyboard.instance.isMetaPressed;
                      onBellowsChanged?.call(BellowsMode.push, explicitCascade: isCtrl ? true : null);
                    }
                  : null,
              onLongPress: isEnabled ? onToggleCascade : null,
              borderRadius: BorderRadius.circular(6),
              child: Stack(
                children: [
                  Container(
                    width: 29.0,
                    height: 29.0,
                    decoration: BoxDecoration(
                      color: isPush ? const Color(0xFFDC2626) : context.palette.surfaceSunken,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: isPush
                            ? const Color(0xFFDC2626)
                            : (isCascadeActive
                                ? const Color(0xFF2563EB)
                                : context.palette.border),
                        width: isCascadeActive ? 1.4 : 0.8,
                      ),
                    ),
                    child: Center(
                      child: FaIcon(
                        FontAwesomeIcons.arrowRight,
                        size: 13.5,
                        color: isPush ? Colors.white : context.palette.textMuted,
                      ),
                    ),
                  ),
                  if (isCascadeActive)
                    Positioned(
                      right: 1.5,
                      top: 1.5,
                      child: Container(
                        width: 6.0,
                        height: 6.0,
                        decoration: const BoxDecoration(
                          color: Color(0xFF2563EB),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
            ),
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

/// Botón cuadrado azul de la minibarra con ícono de check que marca o desmarca
/// todos los tiempos de la cuadrícula del Compás.
class _SelectAllBeatsButton extends StatelessWidget {
  final bool allMarked;
  final VoidCallback onTap;

  const _SelectAllBeatsButton({
    super.key,
    required this.allMarked,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: allMarked ? 'Deseleccionar todos' : 'Seleccionar todos los acordes',
      child: GestureDetector(
        onTapDown: (_) => onTap(),
        behavior: HitTestBehavior.opaque,
        child: Semantics(
          checked: allMarked,
          label: 'Seleccionar todos los tiempos',
          child: Container(
            width: 29.0,
            height: 29.0,
            decoration: BoxDecoration(
              color: allMarked ? const Color(0xFF0284C7) : Colors.white,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: const Color(0xFF0284C7),
                width: 0.8,
              ),
            ),
            child: Center(
              child: FaIcon(
                FontAwesomeIcons.check,
                size: 13,
                color: allMarked ? Colors.white : const Color(0xFF0284C7),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Botón cuadrado rojo con icono de basura de la minibarra: borra los acordes
/// según el estado de selección de la cuadrícula (todos o casillas marcadas directamente).
class _DeleteAllChordsButton extends StatelessWidget {
  final VoidCallback onTap;
  final String tooltip;
  final bool isEnabled;

  const _DeleteAllChordsButton({
    required this.onTap,
    this.tooltip = 'Borrar acordes',
    this.isEnabled = true,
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
          width: 29.0,
          height: 29.0,
          decoration: BoxDecoration(
            color: isEnabled ? const Color(0xFFDC2626) : const Color(0xFFFCA5A5),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: isEnabled ? const Color(0xFFDC2626) : const Color(0xFFFCA5A5),
              width: 0.8,
            ),
          ),
          child: const Center(
            child: FaIcon(FontAwesomeIcons.trash, size: 13.5, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

/// Botón naranja con ícono de deselección: desmarca todas las casillas
/// marcadas en la cuadrícula del Compás sin borrar los acordes escritos.
class _ClearMarksButton extends StatelessWidget {
  final VoidCallback onTap;
  final bool isEnabled;

  const _ClearMarksButton({
    required this.onTap,
    this.isEnabled = true,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: isEnabled ? 'Desmarcar selección' : 'Sin casillas marcadas',
      child: GestureDetector(
        onTapDown: (_) => onTap(),
        behavior: HitTestBehavior.opaque,
        child: Container(
          width: 29.0,
          height: 29.0,
          decoration: BoxDecoration(
            color: isEnabled ? const Color(0xFFF59E0B) : context.palette.tintAmberBorder,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: isEnabled ? const Color(0xFFF59E0B) : context.palette.tintAmberBorder,
              width: 0.8,
            ),
          ),
          child: Center(
            child: FaIcon(
              FontAwesomeIcons.squareXmark,
              size: 13.5,
              color: isEnabled
                  ? context.palette.onSolidAccent
                  : context.palette.tintAmberText,
            ),
          ),
        ),
      ),
    );
  }
}

/// Botón y menú de opciones para gestionar acordes completos según el fuelle
/// colocado inmediatamente a la derecha del control de BPM.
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
        final count = notifier.applyYellowDecision(BellowsMode.pull);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$count acordes amarillos aplicados a Abre (←).'),
            duration: const Duration(seconds: 2),
          ),
        );
        break;
      case 'apply_push':
        final count = notifier.applyYellowDecision(BellowsMode.push);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$count acordes amarillos aplicados a Cierra (→).'),
            duration: const Duration(seconds: 2),
          ),
        );
        break;
      case 'clear_yellow':
        notifier.clearYellowDecisionBeats();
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
        width: 29.0,
        height: 29.0,
        decoration: BoxDecoration(
          color: hasYellowDecisions
              ? context.palette.tintAmber
              : context.palette.surfaceSunken,
          borderRadius: BorderRadius.circular(6),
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
              size: 13.5,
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
                      style: TextStyle(fontSize: 9, color: context.palette.textMuted),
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
                      style: TextStyle(fontSize: 9, color: context.palette.textMuted),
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
                      style: TextStyle(fontSize: 9, color: context.palette.textMuted),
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
                  style: TextStyle(fontSize: 11, color: context.palette.textMuted),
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
            color: isActive ? const Color(0xFF10B981) : context.palette.surfaceSunken,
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
                    color: isActive ? Colors.white : context.palette.textSecondary,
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

  const _AutoChordDetectButton({
    required this.accordionNumber,
    required this.isActive,
    required this.onTap,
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
          width: 29.0,
          height: 29.0,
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
              size: 13.5,
              color: isActive ? Colors.white : context.palette.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}

/// Botón de control y menú para ajustes de sincronización y fase del pulso (Beat Nudge / Sync).
class _BeatAdjustButton extends StatelessWidget {
  final int accordionNumber;
  final double nudgeOffsetSeconds;
  final void Function(double delta) onNudge;
  final VoidCallback onSync;
  final VoidCallback onReset;

  const _BeatAdjustButton({
    required this.accordionNumber,
    required this.nudgeOffsetSeconds,
    required this.onNudge,
    required this.onSync,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    final ms = (nudgeOffsetSeconds * 1000).round();
    final isNudged = ms != 0;

    return PopupMenuButton<String>(
      key: ValueKey('beat_adjust_menu_btn_$accordionNumber'),
      tooltip:
          'Ajustes del Beat (Fase/Sincronización): ${ms >= 0 ? "+" : ""}$ms ms',
      padding: EdgeInsets.zero,
      offset: const Offset(0, 24),
      onSelected: (val) {
        switch (val) {
          case '-50ms':
            onNudge(-0.050);
            break;
          case '-25ms':
            onNudge(-0.025);
            break;
          case '+25ms':
            onNudge(0.025);
            break;
          case '+50ms':
            onNudge(0.050);
            break;
          case 'sync':
            onSync();
            break;
          case 'reset':
            onReset();
            break;
        }
      },
      itemBuilder: (ctx) => [
        PopupMenuItem<String>(
          enabled: false,
          height: 28,
          child: Text(
            'Ajustes del Beat (Desfase: ${ms >= 0 ? "+" : ""}$ms ms)',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 11,
              color: context.palette.textPrimary,
            ),
          ),
        ),
        const PopupMenuDivider(height: 4),
        const PopupMenuItem<String>(
          value: 'sync',
          height: 32,
          child: Row(
            children: [
              FaIcon(
                FontAwesomeIcons.arrowsRotate,
                size: 12,
                color: Color(0xFF2563EB),
              ),
              SizedBox(width: 8),
              Text(
                'Sincronizar Beat al audio actual',
                style: TextStyle(fontSize: 11),
              ),
            ],
          ),
        ),
        const PopupMenuItem<String>(
          value: '-50ms',
          height: 30,
          child: Row(
            children: [
              FaIcon(
                FontAwesomeIcons.backward,
                size: 11,
                color: Color(0xFFD97706),
              ),
              SizedBox(width: 8),
              Text('Atrasar Beat -50 ms', style: TextStyle(fontSize: 11)),
            ],
          ),
        ),
        const PopupMenuItem<String>(
          value: '-25ms',
          height: 30,
          child: Row(
            children: [
              FaIcon(
                FontAwesomeIcons.backwardStep,
                size: 11,
                color: Color(0xFFD97706),
              ),
              SizedBox(width: 8),
              Text('Atrasar Beat -25 ms', style: TextStyle(fontSize: 11)),
            ],
          ),
        ),
        const PopupMenuItem<String>(
          value: '+25ms',
          height: 30,
          child: Row(
            children: [
              FaIcon(
                FontAwesomeIcons.forwardStep,
                size: 11,
                color: Color(0xFF16A34A),
              ),
              SizedBox(width: 8),
              Text('Adelantar Beat +25 ms', style: TextStyle(fontSize: 11)),
            ],
          ),
        ),
        const PopupMenuItem<String>(
          value: '+50ms',
          height: 30,
          child: Row(
            children: [
              FaIcon(
                FontAwesomeIcons.forward,
                size: 11,
                color: Color(0xFF16A34A),
              ),
              SizedBox(width: 8),
              Text('Adelantar Beat +50 ms', style: TextStyle(fontSize: 11)),
            ],
          ),
        ),
        const PopupMenuDivider(height: 4),
        const PopupMenuItem<String>(
          value: 'reset',
          height: 30,
          child: Row(
            children: [
              FaIcon(
                FontAwesomeIcons.rotateLeft,
                size: 11,
                color: Color(0xFFDC2626),
              ),
              SizedBox(width: 8),
              Text(
                'Restablecer desfase (0 ms)',
                style: TextStyle(fontSize: 11),
              ),
            ],
          ),
        ),
      ],
      child: Container(
        width: 29.0,
        height: 29.0,
        decoration: BoxDecoration(
          color: isNudged ? context.palette.tintBlue : context.palette.surfaceSunken,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isNudged ? const Color(0xFF3B82F6) : context.palette.border,
            width: 0.8,
          ),
        ),
        child: Center(
          child: FaIcon(
            FontAwesomeIcons.sliders,
            size: 13.5,
            color: isNudged
                ? const Color(0xFF1D4ED8)
                : context.palette.textMuted,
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
            color: isOpen ? const Color(0xFF0284C7) : context.palette.surfaceMuted,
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
                    color: isOpen ? Colors.white : context.palette.textSecondary,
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
        .watch(accordionSimulatorProvider.select((s) => s.audioReport?.bpm ?? 120))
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
            onTap: () => notifier.updateAudioBpm((currentBpm - 1).clamp(40, 240)),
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
            onTap: () => notifier.updateAudioBpm((currentBpm + 1).clamp(40, 240)),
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
  const _CompasAudioTransportBar();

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
    final state = ref.watch(accordionSimulatorProvider);
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final duration =
        state.totalAudioDuration > 0 ? state.totalAudioDuration : 180.0;
    final pos = state.currentAudioTime.clamp(0.0, duration);

    return Container(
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
                  state.loadedAudioFileName ?? 'Sin audio cargado',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: context.palette.textPrimary,
                  ),
                ),
              ),
              if (state.loadedAudioFileName != null) ...[
                Container(
                  margin: const EdgeInsets.only(right: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: state.audioReport != null
                        ? context.palette.tintGreenText.withValues(alpha: 0.14)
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
                    state.audioReport != null ? 'Analizado' : 'Sin analizar',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      color: state.audioReport != null
                          ? context.palette.tintGreenText
                          : context.palette.textSecondary,
                    ),
                  ),
                ),
              ],
              Text(
                '${_fmt(pos)} / ${_fmt(duration)}',
                style: TextStyle(
                  fontSize: 10,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w700,
                  color: context.palette.tintBlueText,
                ),
              ),
            ],
          ),
          SizedBox(
            height: 18,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.5),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 9),
              ),
              child: Slider(
                value: pos,
                min: 0.0,
                max: duration,
                activeColor: const Color(0xFF0284C7),
                inactiveColor: context.palette.border,
                onChanged: (v) => notifier.seekAudio(v),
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
                  constraints: const BoxConstraints(minWidth: 31, minHeight: 31),
                  onPressed: () =>
                      notifier.seekAudio((pos - 5).clamp(0.0, duration)),
                  icon: FaIcon(
                    FontAwesomeIcons.backwardStep,
                    size: 13,
                    color: context.palette.textSecondary,
                  ),
                ),
                const SizedBox(width: 4),
                InkWell(
                  onTap: notifier.togglePlayAudio,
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
                      state.isPlayingAudio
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
                  constraints: const BoxConstraints(minWidth: 31, minHeight: 31),
                  onPressed: () =>
                      notifier.seekAudio((pos + 5).clamp(0.0, duration)),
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
                  constraints: const BoxConstraints(minWidth: 31, minHeight: 31),
                  onPressed: notifier.stopAudio,
                  icon: FaIcon(
                    FontAwesomeIcons.stop,
                    size: 12,
                    color: context.palette.textSecondary,
                  ),
                ),
                const SizedBox(width: 8),
                // Tono del audio (- / st / +)
                Tooltip(
                  message: 'Tono del audio',
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(4),
                        onTap: state.audioReport == null
                            ? null
                            : () => showDialog(
                                  context: context,
                                  builder: (_) => EditAudioKeyBpmDialog(
                                    report: state.audioReport!,
                                  ),
                                ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 2,
                          ),
                          child: Text(
                            state.audioReport != null
                                ? '${ChordCatalog.latinRootNames[(state.audioReport!.mainKey.rootMod + state.audioPitchSemitones) % 12]} (${state.audioPitchSemitones >= 0 ? '+' : ''}${state.audioPitchSemitones}st)'
                                : '-- (${state.audioPitchSemitones >= 0 ? '+' : ''}${state.audioPitchSemitones}st)',
                            style: TextStyle(
                              fontSize: 11.0,
                              fontWeight: FontWeight.w900,
                              color: context.palette.textPrimary,
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Bajar tono (-1 semitono)',
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 31,
                          minHeight: 31,
                        ),
                        onPressed: () => notifier.setAudioPitchSemitones(
                          state.audioPitchSemitones - 1,
                        ),
                        icon: FaIcon(
                          FontAwesomeIcons.minus,
                          size: 11,
                          color: context.palette.textSecondary,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Subir tono (+1 semitono)',
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 31,
                          minHeight: 31,
                        ),
                        onPressed: () => notifier.setAudioPitchSemitones(
                          state.audioPitchSemitones + 1,
                        ),
                        icon: FaIcon(
                          FontAwesomeIcons.plus,
                          size: 11,
                          color: context.palette.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 1,
                  height: 18,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  color: context.palette.border,
                ),
                // Velocidad (- / 1.00x / +)
                IconButton(
                  tooltip: 'Disminuir velocidad',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 31, minHeight: 31),
                  onPressed: () => notifier.stepAudioPlaybackRate(-1),
                  icon: FaIcon(
                    FontAwesomeIcons.minus,
                    size: 11,
                    color: context.palette.textSecondary,
                  ),
                ),
                Text(
                  '${state.audioPlaybackRate.toStringAsFixed(2)}x',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: context.palette.textPrimary,
                  ),
                ),
                IconButton(
                  tooltip: 'Aumentar velocidad',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 31, minHeight: 31),
                  onPressed: () => notifier.stepAudioPlaybackRate(1),
                  icon: FaIcon(
                    FontAwesomeIcons.plus,
                    size: 11,
                    color: context.palette.textSecondary,
                  ),
                ),
                Container(
                  width: 1,
                  height: 18,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  color: context.palette.border,
                ),
                IconButton(
                  key: const ValueKey('compas_save_bar_btn'),
                  tooltip: 'Guardar compás modificado',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 31, minHeight: 31),
                  onPressed: () => showDialog(
                    context: context,
                    builder: (_) => const CompasLibraryDialog(),
                  ),
                  icon: FaIcon(
                    FontAwesomeIcons.floppyDisk,
                    size: 13,
                    color: context.palette.tintGreenText,
                  ),
                ),
                IconButton(
                  key: const ValueKey('compas_import_bar_btn'),
                  tooltip: 'Importar archivo de compás (.xml / .json)',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 31, minHeight: 31),
                  onPressed: () => showDialog(
                    context: context,
                    builder: (_) => const CompasLibraryDialog(),
                  ),
                  icon: FaIcon(
                    FontAwesomeIcons.fileImport,
                    size: 13,
                    color: context.palette.tintBlueText,
                  ),
                ),
                Container(
                  width: 1,
                  height: 18,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  color: context.palette.border,
                ),
                // Selector de métrica: 2/4, 3/4, 4/4
                for (final beats in const [2, 3, 4]) ...[
                  Builder(
                    builder: (context) {
                      final currentBeats = state.measures.isNotEmpty
                          ? state.measures.first.beats.length
                          : 4;
                      final isSel = currentBeats == beats;
                      return Padding(
                        padding: const EdgeInsets.only(right: 3),
                        child: InkWell(
                          key: ValueKey('compas_timesig_${beats}_4'),
                          borderRadius: BorderRadius.circular(5),
                          onTap: () => notifier.setCompasBeatsPerBar(beats),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: isSel
                                  ? Theme.of(
                                      context,
                                    ).colorScheme.primary.withValues(alpha: 0.16)
                                  : context.palette.surface,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: isSel
                                    ? Theme.of(context).colorScheme.primary
                                    : context.palette.border,
                                width: isSel ? 1.2 : 0.8,
                              ),
                            ),
                            child: Text(
                              '$beats/4',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: isSel
                                    ? Theme.of(context).colorScheme.primary
                                    : context.palette.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
            ),
          ),
        ],
      ),
    );
  }
}
