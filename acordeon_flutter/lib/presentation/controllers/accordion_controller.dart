import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/audio/acordeon_engine_ffi.dart';
import '../../core/audio/analysis/chord_segmenter.dart'
    show HarmonicChordSegmenter;
import '../../core/audio/analysis/chroma_extractor.dart';
import '../../core/audio/analysis/fft_processor.dart';
import '../../core/audio/analysis/pcm_decoder.dart';
import '../../core/audio/analysis/tuning_recommender.dart';
import '../../core/audio/audio_analyzer.dart';
import '../../core/audio/audio_analyzer_service.dart';
import '../../core/audio/audio_engine_bridge.dart';
import '../../core/audio/audio_file_loader_interface.dart';
import '../../core/audio/audio_file_player.dart';
import '../../core/audio/demo_track_generator.dart';
import '../../core/audio/web_audio_decoder.dart';
import '../../core/constants/audio_transport_constants.dart';
import '../../core/constants/enums.dart';
import '../../core/di/providers.dart';
import '../../core/storage/ui_preferences_store.dart';
import '../../domain/commands/accordion_commands.dart';
import '../../domain/memento/grid_memento.dart';
import '../../domain/models/accordion_data.dart';
import '../../domain/models/audio_analysis_models.dart';
import '../../domain/models/bass_matrix_layout.dart';
import '../../domain/models/bass_rhythm_pattern.dart';
import '../../domain/models/diapason_state.dart';
import '../../domain/models/free_chord_state.dart';
import '../../domain/models/accordion_panel_state.dart';
import '../../domain/models/measure_json_serializer.dart';
import '../../domain/models/measure_models.dart';
import '../../domain/models/tuning.dart';
import '../../domain/theory/second_voice_engine.dart';
import '../../domain/services/accordion_note_mapper.dart';
import '../../domain/services/bass_rhythm_catalog.dart';
import '../../domain/services/bass_row_pair_resolver.dart';
import '../../domain/services/compas_xml_serializer.dart';
import '../../domain/services/grid_metrics_service.dart' as grid_metrics;
import '../../domain/services/high_precision_rhythm_clock.dart';
import '../../domain/services/hoare_contract.dart';
import '../../domain/services/musicxml_rhythm_importer.dart';
import '../../domain/theory/chord_catalog.dart';
import '../../domain/theory/chord_detector_engine.dart';
import '../../domain/theory/chord_voicing_finder.dart';
import '../../domain/theory/hilera_scale_quantizer.dart';
import '../../domain/models/compas_grid_state.dart';
import '../../domain/models/grid_selection_model.dart';
import 'free_chord_playback_coordinator.dart';
import 'subcontrollers/accordion_audio_analysis_controller.dart';
import 'subcontrollers/accordion_bass_rhythm_controller.dart';
import 'subcontrollers/accordion_harmonic_controller.dart';
import 'subcontrollers/accordion_transport_controller.dart';

export '../../domain/models/compas_grid_state.dart';
export '../../domain/models/grid_selection_model.dart';
export '../../domain/models/measure_json_serializer.dart';
export '../../domain/models/measure_models.dart';

export '../../domain/models/free_chord_state.dart';

/// Resultado de una operación de carga de audio. La UI decide cómo mostrarlo.
sealed class AudioLoadResult {
  const AudioLoadResult();
}

class AudioLoadSuccess extends AudioLoadResult {
  final String fileName;
  const AudioLoadSuccess(this.fileName);
}

class AudioAnalysisSuccess extends AudioLoadResult {
  final AudioAnalysisReport report;
  final String fileName;
  const AudioAnalysisSuccess(this.report, this.fileName);
}

class AudioLoadCancelled extends AudioLoadResult {
  const AudioLoadCancelled();
}

class AudioLoadFailure extends AudioLoadResult {
  final String message;
  const AudioLoadFailure(this.message);
}

/// Delegaciones al servicio de métricas de cuadrícula en domain (única
/// implementación; el controller solo redirige para conservar la API interna).
String _findChordForTime(
  List<DetectedChordSegment> chords,
  double timeSeconds,
) => grid_metrics.findChordForTime(chords, timeSeconds);

typedef _ArpeggioStep = ({int midi, BellowsMode? bellows, String? buttonId});

/// Agrupa el estado de acople/desacople y posición de los paneles flotantes
/// (Cuadro de compás 1/2, Barra de canción y Detector de acordes).
class DockState {
  final bool isCompas1Undocked;
  final Offset compas1Position;
  final bool isCompas2Undocked;
  final Offset compas2Position;
  final bool isSongBarUndocked;
  final Offset songBarPosition;
  final bool isChordDetectorUndocked;
  final Offset chordDetectorPosition;

  const DockState({
    this.isCompas1Undocked = false,
    this.compas1Position = const Offset(220, 70),
    this.isCompas2Undocked = false,
    this.compas2Position = const Offset(440, 70),
    this.isSongBarUndocked = false,
    this.songBarPosition = const Offset(20, 50),
    this.isChordDetectorUndocked = false,
    this.chordDetectorPosition = const Offset(390, 150),
  });

  DockState copyWith({
    bool? isCompas1Undocked,
    Offset? compas1Position,
    bool? isCompas2Undocked,
    Offset? compas2Position,
    bool? isSongBarUndocked,
    Offset? songBarPosition,
    bool? isChordDetectorUndocked,
    Offset? chordDetectorPosition,
  }) {
    return DockState(
      isCompas1Undocked: isCompas1Undocked ?? this.isCompas1Undocked,
      compas1Position: compas1Position ?? this.compas1Position,
      isCompas2Undocked: isCompas2Undocked ?? this.isCompas2Undocked,
      compas2Position: compas2Position ?? this.compas2Position,
      isSongBarUndocked: isSongBarUndocked ?? this.isSongBarUndocked,
      songBarPosition: songBarPosition ?? this.songBarPosition,
      isChordDetectorUndocked:
          isChordDetectorUndocked ?? this.isChordDetectorUndocked,
      chordDetectorPosition:
          chordDetectorPosition ?? this.chordDetectorPosition,
    );
  }
}

/// Agrupa la configuración de la Sección 5: Acorde Libre y Escalas.
/// Implementación consolidada en domain/models; ver el export al inicio
/// del archivo.

/// Agrupa el transporte del reproductor y la sincronización con el Compás.
class AudioTransportState {
  final bool isPlayingAudio;
  final double currentAudioTime;
  final double? currentCompasTime;
  final double totalAudioDuration;
  final bool isAudioCoupled;
  final double compasVolume;
  final double playbackRate;
  final int pitchSemitones;
  final bool isBassBpmSyncedWithCompas;
  final bool areChordsApplied;
  final double? loopStartSec;
  final double? loopEndSec;
  final bool isLoopAbEnabled;

  const AudioTransportState({
    this.isPlayingAudio = false,
    this.currentAudioTime = 0.0,
    this.currentCompasTime,
    this.totalAudioDuration = 180.0,
    this.isAudioCoupled = true,
    this.compasVolume = 0.8,
    this.playbackRate = AudioTransportConstants.defaultPlaybackRate,
    this.pitchSemitones = AudioTransportConstants.defaultPitchSemitones,
    this.isBassBpmSyncedWithCompas = false,
    this.areChordsApplied = false,
    this.loopStartSec,
    this.loopEndSec,
    this.isLoopAbEnabled = false,
  });

  AudioTransportState copyWith({
    bool? isPlayingAudio,
    double? currentAudioTime,
    double? currentCompasTime,
    double? totalAudioDuration,
    bool? isAudioCoupled,
    double? compasVolume,
    double? playbackRate,
    int? pitchSemitones,
    bool? isBassBpmSyncedWithCompas,
    bool? areChordsApplied,
    double? loopStartSec,
    double? loopEndSec,
    bool? isLoopAbEnabled,
    bool clearLoopAb = false,
  }) {
    return AudioTransportState(
      isPlayingAudio: isPlayingAudio ?? this.isPlayingAudio,
      currentAudioTime: currentAudioTime ?? this.currentAudioTime,
      currentCompasTime: currentCompasTime ?? this.currentCompasTime,
      totalAudioDuration: totalAudioDuration ?? this.totalAudioDuration,
      isAudioCoupled: isAudioCoupled ?? this.isAudioCoupled,
      compasVolume: compasVolume ?? this.compasVolume,
      playbackRate: playbackRate ?? this.playbackRate,
      pitchSemitones: pitchSemitones ?? this.pitchSemitones,
      isBassBpmSyncedWithCompas:
          isBassBpmSyncedWithCompas ?? this.isBassBpmSyncedWithCompas,
      areChordsApplied: areChordsApplied ?? this.areChordsApplied,
      loopStartSec: clearLoopAb ? null : (loopStartSec ?? this.loopStartSec),
      loopEndSec: clearLoopAb ? null : (loopEndSec ?? this.loopEndSec),
      isLoopAbEnabled: clearLoopAb
          ? false
          : (isLoopAbEnabled ?? this.isLoopAbEnabled),
    );
  }
}

/// Estado global del simulador de Acordeón
class AccordionSimulatorState {
  // Configuración General
  // Slices por acordeón (split de estado). Se mantienen campos legacy para compatibilidad.
  final AccordionPanelState panel1;
  final AccordionPanelState panel2;
  final NotationMode notation;
  final bool showDiapason1;
  final bool showDiapason2;

  // Acordeón 1 (Principal)
  final TuningDefinition tuning1;
  final BellowsMode bellows1;
  final bool isBass1Collapsed;
  final bool mirror1;
  final double volume1;
  final bool isMuted1;

  // Acordeón 2 (Comparativo / Equivalente)
  final TuningDefinition tuning2;
  final BellowsMode bellows2;
  final bool isBass2Collapsed;
  final bool mirror2;
  final double volume2;
  final bool isMuted2;
  final bool syncVolume;

  // Botones activos (pulsados actualmente)
  final Set<String> activeButtons;

  // Reproductor & Cuadrícula de Compases
  final AudioTransportState transport;
  double get compasTime =>
      transport.currentCompasTime ?? transport.currentAudioTime;
  final bool syncDiapason;

  /// Notas MIDI que están sonando en el compás actual (para el diapasón).
  final Set<int> playingChordNotes;
  final Set<int> playingChordNotes2;

  /// Índice de la digitación ergonómica (4–5 botones) actualmente visualizada para el acorde del compás en A1 y A2.
  final int compasVoicingIndex;
  final int compasVoicingIndex2;
  final int customVoicingsRevision;

  /// Réplica física: mismos botones/posiciones en A2 (mismo buttonId).
  final bool isReplicaA2Active;

  /// Traslación musical: mismo acorde/notas, digitación adaptada a la afinación de A2.
  final bool isTransposeA2Active;
  final bool isDualAudioSynced;
  final bool isIndependentA2Active;
  final bool isSecondVoiceActive;
  final int secondVoiceKeyRoot;
  final SecondVoiceIntervalMode secondVoiceIntervalMode;
  final SecondVoiceBellowsPreference secondVoiceBellowsPreference;
  final Map<String, SecondVoiceResolution> activeSecondVoices;
  final TrebleButtonModel? lastSecondVoiceButton;
  final String freeChordMode2;
  final bool isFreeChordFixed2;

  SecondVoiceResolution? get activeSecondVoice =>
      activeSecondVoices.isEmpty ? null : activeSecondVoices.values.last;

  int get effectiveSecondVoiceKeyRoot => secondVoiceKeyRoot >= 0
      ? secondVoiceKeyRoot
      : HileraScaleQuantizer.rootModForHilera(tuning1, selectedHilera);

  /// Modo de vínculo activo entre Diapasón 1 y Diapasón 2.
  ///
  /// La independencia tiene prioridad y la traslación es excluyente con ella.
  AccordionSyncMode get accordionSyncMode {
    if (isIndependentA2Active) return AccordionSyncMode.independencia;
    if (isTransposeA2Active) return AccordionSyncMode.traslacion;
    if (isReplicaA2Active) return AccordionSyncMode.replica;
    return AccordionSyncMode.traslacion;
  }

  /// A2 recibe espejo de A1 (por botón físico en Réplica, por nota musical en Traslación).
  bool get isA2LinkedToA1 => isReplicaA2Active || isTransposeA2Active;

  bool isPlayingScaleFor(int accordionNumber) =>
      accordionNumber == 2 && isIndependentA2Active
      ? panel2.isPlayingScale
      : isPlayingScale;

  bool isScaleFullRangeFor(int accordionNumber) =>
      accordionNumber == 2 && isIndependentA2Active
      ? panel2.isScaleFullRange
      : isScaleFullRange;

  int? activeScaleStepIndexFor(int accordionNumber) =>
      accordionNumber == 2 && isIndependentA2Active
      ? panel2.activeScaleStepIndex
      : activeScaleStepIndex;

  double scaleSpeedFor(int accordionNumber) =>
      accordionNumber == 2 && isIndependentA2Active
      ? panel2.scaleSpeed
      : scaleSpeed;

  int? selectedBarIndexFor(int accordionNumber) =>
      accordionNumber == 2 && isIndependentA2Active
      ? selectedBarIndex2
      : selectedBarIndex;
  int? selectedBeatIndexFor(int accordionNumber) =>
      accordionNumber == 2 && isIndependentA2Active
      ? selectedBeatIndex2
      : selectedBeatIndex;
  bool isManualBeatSelectionFor(int accordionNumber) =>
      accordionNumber == 2 ? isManualBeatSelection2 : isManualBeatSelection;
  bool detectorModeFor(int accordionNumber) =>
      accordionNumber == 2 ? detectorMode2 : detectorMode;
  List<String> detectorSelectedButtonsFor(int accordionNumber) =>
      accordionNumber == 2 ? detectorSelectedButtons2 : detectorSelectedButtons;
  DetectedChordModel? detectedChordFor(int accordionNumber) =>
      accordionNumber == 2 ? detectedChord2 : detectedChord;

  /// Slice de estado por acordeón (split real, compat): combina panel + campos legacy.
  AccordionPanelState panelFor(int accordionNumber) {
    if (accordionNumber == 2) {
      final base = panel2;
      return base.copyWith(
        isVisible: showDiapason2,
        tuning: tuning2,
        bellows: bellows2,
        isBassCollapsed: isBass2Collapsed,
        mirror: mirror2,
        volume: volume2,
        isMuted: isMuted2,
        compasVoicingIndex: compasVoicingIndex2,
        freeChord: freeChord2,
        compasGrid: base.compasGrid,
        freeChordMode: freeChordMode2,
        isFreeChordFixed: isFreeChordFixed2,
        scaleOctaveCount: scaleOctaveCount2,
        arpeggioActiveButtonId: arpeggioActiveButtonId2,
        selectedHilera: selectedHilera2,
        selectedBarIndex: selectedBarIndex2,
        selectedBeatIndex: selectedBeatIndex2,
        isManualBeatSelection: isManualBeatSelection2,
        activeButtons: activeButtons.where((k) => k.startsWith('a2_')).toSet(),
        playingChordNotes: playingChordNotes2,
        sustainedVisualChord: sustainedVisualChord2,
        detectorMode: detectorMode2,
        detectorSelectedButtons: detectorSelectedButtons2,
      );
    }
    final base = panel1;
    return base.copyWith(
      isVisible: showDiapason1,
      tuning: tuning1,
      bellows: bellows1,
      isBassCollapsed: isBass1Collapsed,
      mirror: mirror1,
      volume: volume1,
      isMuted: isMuted1,
      compasVoicingIndex: compasVoicingIndex,
      freeChord: freeChord,
      compasGrid: compasGridState,
      freeChordMode: freeChordMode,
      isFreeChordFixed: isFreeChordFixed,
      scaleOctaveCount: scaleOctaveCount,
      isScaleFullRange: isScaleFullRange,
      isPlayingScale: isPlayingScale,
      activeScaleStepIndex: activeScaleStepIndex,
      scaleSpeed: scaleSpeed,
      arpeggioActiveButtonId: arpeggioActiveButtonId,
      selectedHilera: selectedHilera,
      selectedBarIndex: selectedBarIndex,
      selectedBeatIndex: selectedBeatIndex,
      isManualBeatSelection: isManualBeatSelection,
      activeButtons: activeButtons.where((k) => !k.startsWith('a2_')).toSet(),
      playingChordNotes: playingChordNotes,
      sustainedVisualChord: sustainedVisualChord,
      detectorMode: detectorMode,
      detectorSelectedButtons: detectorSelectedButtons,
    );
  }

  /// Aplica un slice por acordeón sobre los campos legacy (compatibilidad).
  AccordionSimulatorState copyWithPanel(AccordionPanelState panel) {
    if (panel.accordionNumber == 2) {
      final mergedActive = <String>{
        ...activeButtons.where((k) => !k.startsWith('a2_')),
        ...panel.activeButtons.where(
          (k) => k.startsWith('a2_') || !k.startsWith('a1_'),
        ),
      };
      return copyWith(
        panel2: panel,
        showDiapason2: panel.isVisible,
        tuning2: panel.tuning,
        bellows2: panel.bellows,
        isBass2Collapsed: panel.isBassCollapsed,
        mirror2: panel.mirror,
        volume2: panel.volume,
        isMuted2: panel.isMuted,
        compasVoicingIndex2: panel.compasVoicingIndex,
        freeChord2: panel.freeChord,
        freeChordMode2: panel.freeChordMode,
        isFreeChordFixed2: panel.isFreeChordFixed,
        scaleOctaveCount2: panel.scaleOctaveCount,
        arpeggioActiveButtonId2: panel.arpeggioActiveButtonId,
        clearArpeggioActiveButton2: panel.arpeggioActiveButtonId == null,
        selectedHilera2: panel.selectedHilera,
        activeButtons: mergedActive,
        selectedBarIndex2: panel.selectedBarIndex,
        clearSelectedBarIndex2: panel.selectedBarIndex == null,
        selectedBeatIndex2: panel.selectedBeatIndex,
        clearSelectedBeatIndex2: panel.selectedBeatIndex == null,
        isManualBeatSelection2: panel.isManualBeatSelection,
        detectorMode2: panel.detectorMode,
        detectorSelectedButtons2: panel.detectorSelectedButtons,
        playingChordNotes2: panel.playingChordNotes,
        sustainedVisualChord2: panel.sustainedVisualChord,
      );
    }
    final mergedActive = <String>{
      ...activeButtons.where((k) => k.startsWith('a2_')),
      ...panel.activeButtons.where((k) => !k.startsWith('a2_')),
    };
    return copyWith(
      panel1: panel,
      measures: panel.compasGrid.measures,
      markedBeats: panel.compasGrid.selection.markedBeats,
      multiBeatAssignmentTargets: panel.compasGrid.selection.targetBeats,
      yellowDecisionBeats: panel.compasGrid.yellowDecisionBeats,
      showDiapason1: panel.isVisible,
      tuning1: panel.tuning,
      bellows1: panel.bellows,
      isBass1Collapsed: panel.isBassCollapsed,
      mirror1: panel.mirror,
      volume1: panel.volume,
      isMuted1: panel.isMuted,
      compasVoicingIndex: panel.compasVoicingIndex,
      freeChord: panel.freeChord,
      freeChordMode: panel.freeChordMode,
      isFreeChordFixed: panel.isFreeChordFixed,
      scaleOctaveCount: panel.scaleOctaveCount,
      isScaleFullRange: panel.isScaleFullRange,
      isPlayingScale: panel.isPlayingScale,
      activeScaleStepIndex: panel.activeScaleStepIndex,
      clearActiveScaleStep: panel.activeScaleStepIndex == null,
      scaleSpeed: panel.scaleSpeed,
      arpeggioActiveButtonId: panel.arpeggioActiveButtonId,
      clearArpeggioActiveButton: panel.arpeggioActiveButtonId == null,
      selectedHilera: panel.selectedHilera,
      activeButtons: mergedActive,
      selectedBarIndex: panel.selectedBarIndex,
      selectedBeatIndex: panel.selectedBeatIndex,
      isManualBeatSelection: panel.isManualBeatSelection,
      detectorMode: panel.detectorMode,
      detectorSelectedButtons: panel.detectorSelectedButtons,
    );
  }

  FreeChordState freeChordFor(int accordionNumber) =>
      (accordionNumber == 2 && isIndependentA2Active) ? freeChord2 : freeChord;

  String freeChordModeFor(int accordionNumber) =>
      accordionNumber == 1 ? freeChordMode : freeChordMode2;

  bool isFreeChordFixedFor(int accordionNumber) =>
      accordionNumber == 1 ? isFreeChordFixed : isFreeChordFixed2;
  int compasVoicingIndexFor(int accordionNumber) =>
      accordionNumber == 1 || isReplicaA2Active
      ? compasVoicingIndex
      : compasVoicingIndex2;

  DiapasonState get diapason1 => DiapasonState(
    id: 1,
    isVisible: showDiapason1,
    tuning: tuning1,
    bellows: bellows1,
    isBassCollapsed: isBass1Collapsed,
    mirror: mirror1,
    volume: volume1,
    isMuted: isMuted1,
    compasVoicingIndex: compasVoicingIndex,
  );

  DiapasonState get diapason2 => DiapasonState(
    id: 2,
    isVisible: showDiapason2,
    tuning: tuning2,
    bellows: bellows2,
    isBassCollapsed: isBass2Collapsed,
    mirror: mirror2,
    volume: volume2,
    isMuted: isMuted2,
    compasVoicingIndex: compasVoicingIndex2,
  );

  DiapasonState diapason(int accordionNumber) =>
      accordionNumber == 1 ? diapason1 : diapason2;

  AccordionSimulatorState copyWithDiapason(
    int accordionNumber,
    DiapasonState d,
  ) {
    if (accordionNumber == 1) {
      return copyWith(
        showDiapason1: d.isVisible,
        tuning1: d.tuning,
        bellows1: d.bellows,
        isBass1Collapsed: d.isBassCollapsed,
        mirror1: d.mirror,
        volume1: d.volume,
        isMuted1: d.isMuted,
        compasVoicingIndex: d.compasVoicingIndex,
      );
    }
    return copyWith(
      showDiapason2: d.isVisible,
      tuning2: d.tuning,
      bellows2: d.bellows,
      isBass2Collapsed: d.isBassCollapsed,
      mirror2: d.mirror,
      volume2: d.volume,
      isMuted2: d.isMuted,
      compasVoicingIndex2: d.compasVoicingIndex,
    );
  }

  /// Acorde que permanece visualizado en el diapasón durante beats vacíos de prolongación hasta el siguiente cambio.
  final String sustainedVisualChord;
  final String sustainedVisualChord2;
  final bool sequenceMode;
  final int visibleGridRows;
  final List<MeasureRow> measures;
  final int? selectedBarIndex;
  final int? selectedBeatIndex;
  final bool isManualBeatSelection;
  // Selección por acordeón (A2 independiente)
  final int? selectedBarIndex2;
  final int? selectedBeatIndex2;
  final bool isManualBeatSelection2;
  // Detector por acordeón
  final bool detectorMode2;
  final List<String> detectorSelectedButtons2;
  final DetectedChordModel? detectedChord2;

  /// Tiempos marcados con el checkbox de la cuadrícula. Si hay alguno, la
  /// inserción desde el Constructor y la reproducción se limitan a ellos.
  final Set<int>? _markedBeats;
  Set<int> get markedBeats => _markedBeats ?? const {};

  final bool isMultiBeatAssignmentMode;
  final Set<int>? _multiBeatAssignmentTargets;
  Set<int> get multiBeatAssignmentTargets =>
      _multiBeatAssignmentTargets ?? const {};

  /// Tiempos resaltados en amarillo para decidir el fuelle (acordes completos abriendo o cerrando).
  final Set<int>? _yellowDecisionBeats;
  Set<int> get yellowDecisionBeats => _yellowDecisionBeats ?? const {};

  /// Índices de compases anulados de forma absoluta (no ejecutan acordes en ninguno de sus tiempos).
  final Set<int>? _mutedMeasures;
  Set<int> get mutedMeasures => _mutedMeasures ?? const {};

  /// Si está activo, el beat del metrónomo y el beat del audio permanecen
  /// sincronizados automáticamente a la misma velocidad.
  final bool isAudioMetronomeAutoSync;

  /// Hilera física objetivo del acordeón (Afuera / Medio / Adentro) a cuya escala
  /// se alinean el tono del audio y los acordes del compás.
  final AccordionHilera selectedHilera;
  final AccordionHilera selectedHilera2;
  final String? loadedAudioFileName2;
  final bool isPlayingAudio2;
  final double currentAudioTime2;
  final double totalAudioDuration2;
  final double audioVolume2;
  final int audioPitchSemitones2;

  /// Indica si el modo Optimizar (eliminación de acordes repetidos redundantes) está activo.
  final bool isOptimizeChordsActive;

  /// Si está activo, la secuencia de escala continúa hasta la nota más aguda del diapasón.
  final bool isScaleFullRange;

  /// Indica si se está reproduciendo la secuencia de escala.
  final bool isPlayingScale;

  /// Índice de la nota actualmente activa en la secuencia de escala.
  final int? activeScaleStepIndex;

  /// Botón físico que se está tocando en la secuencia del arpegio (modo A).
  /// Clave `a<acordeón>_<id del botón>`; `null` cuando no hay secuencia activa.
  final String? arpeggioActiveButtonId;
  final String? arpeggioActiveButtonId2;

  String? arpeggioActiveButtonIdFor(int acc) =>
      acc == 2 ? arpeggioActiveButtonId2 : arpeggioActiveButtonId;

  /// Velocidad de reproducción de la secuencia de escala (`0.3x` a `2.5x`, default `1.0x`).
  final double scaleSpeed;

  /// Cantidad máxima de octavas a recorrer en la escala (1..maxOctavas, incluso si la última es incompleta).
  final int scaleOctaveCount;
  final int scaleOctaveCount2;
  final String compasTimeSignature;

  int scaleOctaveCountFor(int acc) => (acc == 2 && isIndependentA2Active)
      ? scaleOctaveCount2
      : scaleOctaveCount;

  final bool canUndoGrid;
  final bool canRedoGrid;
  final bool canUndoGrid2;
  final bool canRedoGrid2;

  bool canUndoGridFor(int acc) =>
      acc == 2 && isIndependentA2Active ? canUndoGrid2 : canUndoGrid;
  bool canRedoGridFor(int acc) =>
      acc == 2 && isIndependentA2Active ? canRedoGrid2 : canRedoGrid;

  /// Indica si el borrado de diapasón y el borrado armónico de compás están sincronizados.
  final bool isClearSynced;

  /// Modelo unificado de selecciones de la cuadrícula de compases (Value Object / High Cohesion).
  GridSelectionModel get gridSelection => GridSelectionModel(
    markedBeats: markedBeats,
    targetBeats: multiBeatAssignmentTargets,
  );

  /// Sub-estado cohesivo inmutable para la gestión de la cuadrícula de compases (Modular State).
  CompasGridState get compasGridState => CompasGridState(
    measures: measures,
    selection: gridSelection,
    yellowDecisionBeats: yellowDecisionBeats,
    mutedMeasures: mutedMeasures,
    timeSignature: compasTimeSignature,
    isMultiBeatAssignmentMode: isMultiBeatAssignmentMode,
  );

  // Sección 5: Acorde Libre y Escalas
  final FreeChordState freeChord;
  final FreeChordState freeChord2;

  // Sección 3: Detector Inteligente de Acordes
  final bool detectorMode;
  final String detectorDirection; // auto, push, pull
  final List<String> detectorSelectedButtons;
  final DetectedChordModel? detectedChord;

  // Carga y Análisis de Audio con DSP Rust
  final AudioAnalysisReport? audioReport;
  final bool isAnalyzingAudio;

  /// Escaneo completo de acordes de la pista en curso (banda de audio).
  final bool isScanningChords;

  /// Escaneo completo activado por el usuario (toggle "Escanear todo").
  final bool isScanAllActive;

  /// Número de acordes detectados por el último escaneo (0 = sin resultados).
  final int scannedChordCount;

  /// Detección automática de acordes al cargar/emitir audio (escaneo en segundo plano).
  final bool isAutoChordScanOnLoadEnabled;
  final String? loadedAudioFileName;

  // Asignación de acorde a múltiples compases (modal movible)
  final bool showMultiBeatModal;
  final String? _multiBeatPattern;
  String get multiBeatPattern => _multiBeatPattern ?? '';
  final String? multiBeatChord;

  // Paneles acoplables/desacoplables y movibles (Compás 1/2, Barra de canción,
  // Detector de acordes).
  final DockState dock;

  // Metrónomo y Marcación en Vivo con Barra Espaciadora
  final bool? _isMetronomeActive;
  bool get isMetronomeActive => _isMetronomeActive ?? false;

  final double? _metronomeVolume;
  double get metronomeVolume => _metronomeVolume ?? 0.8;

  final List<BassRhythmPattern> bassRhythmPatterns;
  final String? selectedBassRhythmPatternId;
  final AccordionRowTarget selectedBassRowTarget;
  final BassColumnFilter bassColumnFilter;
  final bool isBassMetronomeActive;
  final double bassRhythmElapsedSeconds;
  final double? _manualMetronomeBpm;
  double get manualMetronomeBpm => _manualMetronomeBpm ?? 120.0;

  /// BPM específico asignado al subsistema de bajos con influencia directa en su tempo.
  final double? bassBpm;

  /// Retorna el tempo efectivo para los bajos, priorizando la influencia del BPM
  /// configurado para los bajos y manteniendo coherencia con el patrón y el compás.
  double get effectiveBassBpm {
    if (transport.isBassBpmSyncedWithCompas) {
      return (audioReport?.bpm ?? 120).toDouble();
    }
    if (bassBpm != null && bassBpm! > 0) return bassBpm!;
    final pattern = selectedBassRhythmPattern;
    if (pattern?.quarterNotesPerMinute != null &&
        pattern!.quarterNotesPerMinute! > 0) {
      return pattern.quarterNotesPerMinute!;
    }
    if (audioReport != null) return audioReport!.bpm.toDouble();
    return manualMetronomeBpm;
  }

  /// Captura de patrón en curso (matriz 2×2 de bajos 7/8/4/5). `null` cuando
  /// no hay captura activa.
  final BassRhythmRecorder? bassRhythmRecorder;
  bool get isBassCaptureActive => bassRhythmRecorder?.isRecording ?? false;

  /// Panel inline de captura visible sobre el propio panel de bajos (no
  /// modal: los bajos deben seguir tocables durante la captura).
  final bool isBassCapturePanelOpen;

  BassRhythmPattern? get selectedBassRhythmPattern {
    final selectedId = selectedBassRhythmPatternId;
    if (selectedId == null) return null;
    for (final pattern in bassRhythmPatterns) {
      if (pattern.id == selectedId) return pattern;
    }
    return null;
  }

  double get bassRhythmPositionQuarterBeats {
    final pattern = selectedBassRhythmPattern;
    if (pattern == null || pattern.durationQuarterBeats <= 0) return 0;
    final bpm = effectiveBassBpm;
    final elapsedSeconds = isPlayingAudio
        ? math.max(0.0, compasTime - effectiveAudioStartOffset)
        : bassRhythmElapsedSeconds;
    return (elapsedSeconds * bpm / 60.0) % pattern.durationQuarterBeats;
  }

  Set<int> get activeBassRhythmButtonIndexes {
    final pattern = selectedBassRhythmPattern;
    if (pattern == null) return const {};
    final position = bassRhythmPositionQuarterBeats;
    final rawIndexes = {
      for (final hit in pattern.hits)
        if (position >= hit.onsetQuarterBeats &&
            position < hit.onsetQuarterBeats + hit.durationQuarterBeats)
          ...hit.buttonIndexes,
    };
    return rawIndexes
        .map(
          (idx) =>
              BassRowPairResolver.remapButtonIndex(idx, selectedBassRowTarget),
        )
        .toSet();
  }

  Map<int, BassRhythmHit> get activeBassRhythmHits {
    final pattern = selectedBassRhythmPattern;
    if (pattern == null) return const {};
    final position = bassRhythmPositionQuarterBeats;
    final result = <int, BassRhythmHit>{};
    for (final hit in pattern.hits) {
      if (position >= hit.onsetQuarterBeats &&
          position < hit.onsetQuarterBeats + hit.durationQuarterBeats) {
        for (final buttonIndex in hit.buttonIndexes) {
          final remapped = BassRowPairResolver.remapButtonIndex(
            buttonIndex,
            selectedBassRowTarget,
          );
          result[remapped] = hit;
        }
      }
    }
    return result;
  }

  final bool? _isLiveChordMarkerActive;
  bool get isLiveChordMarkerActive => _isLiveChordMarkerActive ?? false;

  /// Indica si la asignación de fuelle se propaga en cascada a todos los compases
  /// con el mismo acorde (SPEC-002).
  final bool? _isCascadeBellowsActive;
  bool get isCascadeBellowsActive => _isCascadeBellowsActive ?? false;

  final String copiedChord;

  /// Marca temporal (s) del primer toque de Control para calibrar el BPM.
  /// Valor negativo = calibración inactiva.
  final double? _bpmCalibrationStart;
  double get bpmCalibrationStart => _bpmCalibrationStart ?? -1.0;
  bool get isCalibratingBpm => bpmCalibrationStart >= 0.0;

  /// Desplazamiento temporal (s) donde inicia el Compás 1 en el archivo de audio.
  /// Permite sincronizar intros, silencios o anacrusas.
  final double? _audioStartOffset;
  double get audioStartOffset => _audioStartOffset ?? 0.0;

  /// Detección automática del acorde en reproducción sólo cuando hay cambios de acorde.
  final bool? _isPlaybackAutoChordDetectEnabled;
  bool get isPlaybackAutoChordDetectEnabled =>
      _isPlaybackAutoChordDetectEnabled ?? false;

  /// Micro-ajuste o ajuste fino del desfase del pulso (s) respecto a la cuadrícula.
  final double? _beatNudgeOffset;
  double get beatNudgeOffset => _beatNudgeOffset ?? 0.0;

  /// Desplazamiento temporal total acumulado (inicio de audio + micro-ajuste de beat).
  double get effectiveAudioStartOffset => audioStartOffset + beatNudgeOffset;

  // Getters de compatibilidad: exponen los grupos como campos planos para no
  // romper widgets ni pruebas existentes.
  bool get isPlayingAudio => transport.isPlayingAudio;
  double get currentAudioTime => transport.currentAudioTime;
  double? get currentCompasTime => transport.currentCompasTime;
  double get totalAudioDuration => transport.totalAudioDuration;
  bool get isAudioCoupled => transport.isAudioCoupled;
  double get compasVolume => transport.compasVolume;

  int get freeChordRoot => freeChord.root;
  String get freeChordType => freeChord.type;
  String get freeChordFourth => freeChord.fourth;
  String get freeChordOctave => freeChord.octave;
  String get freeChordMode => freeChord.mode;
  bool get isFreeChordFixed => freeChord.isFixed;
  bool get isFreeChordBeingEdited => freeChord.isBeingEdited;
  BellowsMode get freeChordBellows => freeChord.bellows;
  String get freeChordScaleHarmonicMode => freeChord.scaleHarmonicMode;
  String get freeChordBass => freeChord.bass;

  bool get isCompas1Undocked => dock.isCompas1Undocked;
  Offset get compas1Position => dock.compas1Position;
  bool get isCompas2Undocked => dock.isCompas2Undocked;
  Offset get compas2Position => dock.compas2Position;
  bool get isSongBarUndocked => dock.isSongBarUndocked;
  Offset get songBarPosition => dock.songBarPosition;
  double get audioPlaybackRate => transport.playbackRate;
  int get audioPitchSemitones => transport.pitchSemitones;
  bool get isBassBpmSyncedWithCompas => transport.isBassBpmSyncedWithCompas;
  bool get areChordsApplied => transport.areChordsApplied;
  double? get loopStartSec => transport.loopStartSec;
  double? get loopEndSec => transport.loopEndSec;
  bool get isLoopAbEnabled => transport.isLoopAbEnabled;
  bool get hasValidLoopAb =>
      transport.loopStartSec != null &&
      transport.loopEndSec != null &&
      transport.loopEndSec! > transport.loopStartSec! + 0.05;
  bool get isChordDetectorUndocked => dock.isChordDetectorUndocked;
  Offset get chordDetectorPosition => dock.chordDetectorPosition;

  /// La cuadrícula efectiva: A2 conserva la propia aunque esté enlazado a A1.
  CompasGridState compasGridFor(int accordionNumber) =>
      accordionNumber == 2 && isIndependentA2Active
      ? panel2.compasGrid
      : compasGridState;

  Set<int> mutedMeasuresFor(int accordionNumber) =>
      compasGridFor(accordionNumber).mutedMeasures;

  String compasTimeSignatureFor(int accordionNumber) =>
      compasGridFor(accordionNumber).timeSignature;

  bool isMultiBeatAssignmentModeFor(int accordionNumber) =>
      compasGridFor(accordionNumber).isMultiBeatAssignmentMode;

  /// Acorde del Compás que corresponde a cada acordeón.
  String compasChordFor(int accordionNumber) {
    if (accordionNumber != 2 || !isIndependentA2Active) {
      return activeCompasChord;
    }

    final barIndex = selectedBarIndex2;
    final beatIndex = selectedBeatIndex2 ?? 0;
    if (barIndex != null &&
        barIndex >= 0 &&
        barIndex < panel2.compasGrid.measures.length) {
      final beats = panel2.compasGrid.measures[barIndex].beats;
      if (beatIndex >= 0 && beatIndex < beats.length) {
        final chord = beats[beatIndex].chord.trim();
        if (chord.isNotEmpty || isManualBeatSelection2) return chord;
        if (sustainedVisualChord2.isNotEmpty) return sustainedVisualChord2;
      }
    }
    return sustainedVisualChord2;
  }

  /// Acorde de la casilla seleccionada, sin heredar acordes de otras casillas.
  String get activeCompasChord {
    final barIndex = selectedBarIndex;
    final beatIndex = selectedBeatIndex ?? 0;
    if (barIndex != null && barIndex >= 0 && barIndex < measures.length) {
      final beats = measures[barIndex].beats;
      if (beatIndex >= 0 && beatIndex < beats.length) {
        final chord = beats[beatIndex].chord.trim();
        if (chord.isNotEmpty || isManualBeatSelection) return chord;
        if (sustainedVisualChord.isNotEmpty) return sustainedVisualChord;
      }
    }
    if (sustainedVisualChord.isNotEmpty) return sustainedVisualChord;
    if (!transport.isAudioCoupled) return '';
    return _findChordForTime(
      audioReport?.chords ?? const [],
      transport.currentAudioTime,
    );
  }

  AccordionSimulatorState({
    AccordionPanelState? panel1,
    AccordionPanelState? panel2,
    required this.notation,
    required this.showDiapason1,
    required this.showDiapason2,
    required this.tuning1,
    required this.bellows1,
    required this.isBass1Collapsed,
    required this.mirror1,
    required this.volume1,
    required this.isMuted1,
    required this.tuning2,
    required this.bellows2,
    required this.isBass2Collapsed,
    required this.mirror2,
    required this.volume2,
    required this.isMuted2,
    required this.syncVolume,
    required this.activeButtons,
    this.transport = const AudioTransportState(),
    required this.syncDiapason,
    required this.playingChordNotes,
    this.playingChordNotes2 = const {},
    this.compasVoicingIndex = 0,
    this.compasVoicingIndex2 = 0,
    this.customVoicingsRevision = 0,
    this.isReplicaA2Active = false,
    this.isTransposeA2Active = false,
    this.isDualAudioSynced = false,
    this.isIndependentA2Active = false,
    this.isSecondVoiceActive = false,
    this.secondVoiceKeyRoot = -1,
    this.secondVoiceIntervalMode = SecondVoiceIntervalMode.thirdAbove,
    this.secondVoiceBellowsPreference =
        SecondVoiceBellowsPreference.matchBellows,
    this.activeSecondVoices = const {},
    this.lastSecondVoiceButton,
    this.freeChordMode2 = 'harmonic',
    this.isFreeChordFixed2 = false,
    this.sustainedVisualChord = '',
    this.sustainedVisualChord2 = '',
    required this.sequenceMode,
    required this.visibleGridRows,
    required this.measures,
    this.selectedBarIndex,
    this.selectedBeatIndex,
    this.isManualBeatSelection = false,
    this.selectedBarIndex2,
    this.selectedBeatIndex2,
    this.isManualBeatSelection2 = false,
    this.detectorMode2 = false,
    this.detectorSelectedButtons2 = const [],
    this.detectedChord2,
    Set<int>? markedBeats,
    this.isMultiBeatAssignmentMode = false,
    Set<int>? multiBeatAssignmentTargets,
    Set<int>? yellowDecisionBeats,
    Set<int>? mutedMeasures,
    this.isAudioMetronomeAutoSync = true,
    this.selectedHilera = AccordionHilera.medio,
    this.selectedHilera2 = AccordionHilera.medio,
    this.loadedAudioFileName2,
    this.isPlayingAudio2 = false,
    this.currentAudioTime2 = 0.0,
    this.totalAudioDuration2 = 0.0,
    this.audioVolume2 = 0.8,
    this.audioPitchSemitones2 = 0,
    this.isOptimizeChordsActive = false,
    this.isScaleFullRange = false,
    this.isPlayingScale = false,
    this.activeScaleStepIndex,
    this.arpeggioActiveButtonId,
    this.arpeggioActiveButtonId2,
    this.scaleSpeed = 1.0,
    this.scaleOctaveCount = 1,
    this.scaleOctaveCount2 = 1,
    this.compasTimeSignature = '4/4',
    this.freeChord = const FreeChordState(),
    this.freeChord2 = const FreeChordState(),
    required this.detectorMode,
    required this.detectorDirection,
    required this.detectorSelectedButtons,
    this.detectedChord,
    this.audioReport,
    this.isAnalyzingAudio = false,
    this.isScanningChords = false,
    this.isScanAllActive = false,
    this.scannedChordCount = 0,
    this.isAutoChordScanOnLoadEnabled = false,
    this.loadedAudioFileName,
    this.showMultiBeatModal = false,
    String? multiBeatPattern,
    this.multiBeatChord,
    this.dock = const DockState(),
    bool? isMetronomeActive,
    double? metronomeVolume,
    this.bassRhythmPatterns = const [],
    this.selectedBassRhythmPatternId,
    this.selectedBassRowTarget = AccordionRowTarget.middleRow,
    this.bassColumnFilter = BassColumnFilter.all,
    this.isBassMetronomeActive = false,
    this.bassRhythmElapsedSeconds = 0.0,
    double? manualMetronomeBpm,
    this.bassBpm,
    this.bassRhythmRecorder,
    this.isBassCapturePanelOpen = false,
    bool? isLiveChordMarkerActive,
    bool? isCascadeBellowsActive,
    this.copiedChord = '',
    double? bpmCalibrationStart,
    double? audioStartOffset,
    bool? isPlaybackAutoChordDetectEnabled,
    double? beatNudgeOffset,
    this.canUndoGrid = false,
    this.canRedoGrid = false,
    this.canUndoGrid2 = false,
    this.canRedoGrid2 = false,
    this.isClearSynced = false,
  }) : panel1 =
           panel1 ??
           AccordionPanelState(
             accordionNumber: 1,
             isVisible: showDiapason1,
             tuning: tuning1,
             bellows: bellows1,
             isBassCollapsed: isBass1Collapsed,
             mirror: mirror1,
             volume: volume1,
             isMuted: isMuted1,
             compasVoicingIndex: compasVoicingIndex,
             freeChord: freeChord,
             freeChordMode: freeChord.mode,
             isFreeChordFixed: freeChord.isFixed,
             scaleOctaveCount: scaleOctaveCount,
             arpeggioActiveButtonId: arpeggioActiveButtonId,
             selectedHilera: selectedHilera,
             selectedBarIndex: selectedBarIndex,
             selectedBeatIndex: selectedBeatIndex,
             isManualBeatSelection: isManualBeatSelection,
             activeButtons: activeButtons
                 .where((k) => !k.startsWith('a2_'))
                 .toSet(),
             playingChordNotes: playingChordNotes,
             sustainedVisualChord: sustainedVisualChord,
             detectorMode: detectorMode,
             detectorSelectedButtons: detectorSelectedButtons,
           ),
       panel2 =
           panel2 ??
           AccordionPanelState(
             accordionNumber: 2,
             isVisible: showDiapason2,
             tuning: tuning2,
             bellows: bellows2,
             isBassCollapsed: isBass2Collapsed,
             mirror: mirror2,
             volume: volume2,
             isMuted: isMuted2,
             compasVoicingIndex: compasVoicingIndex2,
             freeChord: freeChord2,
             freeChordMode: freeChordMode2,
             isFreeChordFixed: isFreeChordFixed2,
             scaleOctaveCount: scaleOctaveCount2,
             arpeggioActiveButtonId: arpeggioActiveButtonId2,
             selectedHilera: selectedHilera2,
             selectedBarIndex: selectedBarIndex2,
             selectedBeatIndex: selectedBeatIndex2,
             isManualBeatSelection: isManualBeatSelection2,
             activeButtons: activeButtons
                 .where((k) => k.startsWith('a2_'))
                 .toSet(),
             playingChordNotes: playingChordNotes,
             sustainedVisualChord: sustainedVisualChord,
             detectorMode: detectorMode2,
             detectorSelectedButtons: detectorSelectedButtons2,
           ),
       _audioStartOffset = audioStartOffset ?? 0.0,
       _bpmCalibrationStart = bpmCalibrationStart ?? -1.0,
       _manualMetronomeBpm = manualMetronomeBpm ?? 120.0,
       _isPlaybackAutoChordDetectEnabled =
           isPlaybackAutoChordDetectEnabled ?? false,
       _beatNudgeOffset = beatNudgeOffset ?? 0.0,
       _markedBeats = markedBeats ?? const {},
       _multiBeatAssignmentTargets = multiBeatAssignmentTargets ?? const {},
       _yellowDecisionBeats = yellowDecisionBeats ?? const {},
       _mutedMeasures = mutedMeasures ?? const {},
       _multiBeatPattern = multiBeatPattern ?? '',
       _isMetronomeActive = isMetronomeActive ?? false,
       _metronomeVolume = metronomeVolume ?? 0.8,
       _isCascadeBellowsActive = isCascadeBellowsActive ?? false,
       _isLiveChordMarkerActive = isLiveChordMarkerActive ?? false;

  AccordionSimulatorState copyWith({
    AccordionPanelState? panel1,
    AccordionPanelState? panel2,
    NotationMode? notation,
    bool? showDiapason1,
    bool? showDiapason2,
    TuningDefinition? tuning1,
    BellowsMode? bellows1,
    bool? isBass1Collapsed,
    bool? mirror1,
    double? volume1,
    bool? isMuted1,
    TuningDefinition? tuning2,
    BellowsMode? bellows2,
    bool? isBass2Collapsed,
    bool? mirror2,
    double? volume2,
    bool? isMuted2,
    bool? syncVolume,
    Set<String>? activeButtons,
    AudioTransportState? transport,
    bool? isPlayingAudio,
    double? currentAudioTime,
    double? currentCompasTime,
    double? totalAudioDuration,
    bool? syncDiapason,
    bool? isAudioCoupled,
    double? compasVolume,
    Set<int>? playingChordNotes,
    Set<int>? playingChordNotes2,
    int? compasVoicingIndex,
    int? compasVoicingIndex2,
    int? customVoicingsRevision,
    bool? isReplicaA2Active,
    bool? isTransposeA2Active,
    bool? isDualAudioSynced,
    bool? isIndependentA2Active,
    bool? isSecondVoiceActive,
    int? secondVoiceKeyRoot,
    SecondVoiceIntervalMode? secondVoiceIntervalMode,
    SecondVoiceBellowsPreference? secondVoiceBellowsPreference,
    Map<String, SecondVoiceResolution>? activeSecondVoices,
    bool clearActiveSecondVoice = false,
    TrebleButtonModel? lastSecondVoiceButton,
    String? freeChordMode2,
    bool? isFreeChordFixed2,
    String? sustainedVisualChord,
    String? sustainedVisualChord2,
    bool? sequenceMode,
    int? visibleGridRows,
    List<MeasureRow>? measures,
    int? selectedBarIndex,
    int? selectedBeatIndex,
    bool? isManualBeatSelection,
    int? selectedBarIndex2,
    bool clearSelectedBarIndex2 = false,
    int? selectedBeatIndex2,
    bool clearSelectedBeatIndex2 = false,
    bool? isManualBeatSelection2,
    bool? detectorMode2,
    List<String>? detectorSelectedButtons2,
    DetectedChordModel? detectedChord2,
    bool clearDetectedChord2 = false,
    Set<int>? markedBeats,
    bool? isMultiBeatAssignmentMode,
    Set<int>? multiBeatAssignmentTargets,
    Set<int>? yellowDecisionBeats,
    Set<int>? mutedMeasures,
    bool? isAudioMetronomeAutoSync,
    AccordionHilera? selectedHilera,
    AccordionHilera? selectedHilera2,
    String? loadedAudioFileName2,
    bool clearAudio2 = false,
    bool? isPlayingAudio2,
    double? currentAudioTime2,
    double? totalAudioDuration2,
    double? audioVolume2,
    int? audioPitchSemitones2,
    bool? isOptimizeChordsActive,
    bool? isScaleFullRange,
    bool? isPlayingScale,
    int? activeScaleStepIndex,
    bool clearActiveScaleStep = false,
    String? arpeggioActiveButtonId,
    bool clearArpeggioActiveButton = false,
    String? arpeggioActiveButtonId2,
    bool clearArpeggioActiveButton2 = false,
    String? compasTimeSignature,
    double? scaleSpeed,
    int? scaleOctaveCount,
    int? scaleOctaveCount2,
    FreeChordState? freeChord,
    FreeChordState? freeChord2,
    int? freeChordRoot,
    String? freeChordType,
    String? freeChordFourth,
    String? freeChordOctave,
    String? freeChordMode,
    bool? isFreeChordFixed,
    bool? isFreeChordBeingEdited,
    BellowsMode? freeChordBellows,
    String? freeChordScaleHarmonicMode,
    bool? detectorMode,
    String? detectorDirection,
    List<String>? detectorSelectedButtons,
    DetectedChordModel? detectedChord,
    AudioAnalysisReport? audioReport,
    bool? isAnalyzingAudio,
    bool? isScanningChords,
    bool? isScanAllActive,
    int? scannedChordCount,
    bool? isAutoChordScanOnLoadEnabled,
    String? loadedAudioFileName,
    bool clearAudio = false,
    bool clearAudioReport = false,
    bool clearDetectedChord = false,
    bool? showMultiBeatModal,
    String? multiBeatPattern,
    String? multiBeatChord,
    bool clearMultiBeatChord = false,
    DockState? dock,
    bool? isCompas1Undocked,
    Offset? compas1Position,
    bool? isCompas2Undocked,
    Offset? compas2Position,
    bool? isSongBarUndocked,
    Offset? songBarPosition,
    bool? isChordDetectorUndocked,
    Offset? chordDetectorPosition,
    String? freeChordBass,
    bool? isMetronomeActive,
    double? metronomeVolume,
    List<BassRhythmPattern>? bassRhythmPatterns,
    String? selectedBassRhythmPatternId,
    bool clearSelectedBassRhythmPattern = false,
    AccordionRowTarget? selectedBassRowTarget,
    BassColumnFilter? bassColumnFilter,
    bool? isBassMetronomeActive,
    double? bassRhythmElapsedSeconds,
    double? manualMetronomeBpm,
    double? bassBpm,
    BassRhythmRecorder? bassRhythmRecorder,
    bool clearBassRhythmRecorder = false,
    bool? isBassCapturePanelOpen,
    bool? isLiveChordMarkerActive,
    bool? isCascadeBellowsActive,
    String? copiedChord,
    double? bpmCalibrationStart,
    double? audioStartOffset,
    bool? isPlaybackAutoChordDetectEnabled,
    double? beatNudgeOffset,
    bool? canUndoGrid,
    bool? canRedoGrid,
    bool? canUndoGrid2,
    bool? canRedoGrid2,
    bool? isClearSynced,
  }) {
    // Merge del transporte: primero el grupo, luego los campos planos.
    final mergedTransport = (transport ?? this.transport).copyWith(
      isPlayingAudio: isPlayingAudio,
      currentAudioTime: currentAudioTime,
      currentCompasTime: currentCompasTime ?? compasTime,
      totalAudioDuration: totalAudioDuration,
      isAudioCoupled: isAudioCoupled,
      compasVolume: compasVolume,
    );
    // Merge del acorde libre: primero el grupo, luego los campos planos.
    final mergedFreeChord = (freeChord ?? this.freeChord).copyWith(
      root: freeChordRoot,
      type: freeChordType,
      fourth: freeChordFourth,
      octave: freeChordOctave,
      mode: freeChordMode,
      isFixed: isFreeChordFixed,
      isBeingEdited: isFreeChordBeingEdited,
      bellows: freeChordBellows,
      scaleHarmonicMode: freeChordScaleHarmonicMode,
      bass: freeChordBass,
    );
    // Merge del estado de acople: primero el grupo, luego los campos planos.
    final mergedDock = (dock ?? this.dock).copyWith(
      isCompas1Undocked: isCompas1Undocked,
      compas1Position: compas1Position,
      isCompas2Undocked: isCompas2Undocked,
      compas2Position: compas2Position,
      isSongBarUndocked: isSongBarUndocked,
      songBarPosition: songBarPosition,
      isChordDetectorUndocked: isChordDetectorUndocked,
      chordDetectorPosition: chordDetectorPosition,
    );

    return AccordionSimulatorState(
      panel1: panel1 ?? this.panel1,
      panel2: panel2 ?? this.panel2,
      audioStartOffset: audioStartOffset ?? this.audioStartOffset,
      bpmCalibrationStart: bpmCalibrationStart ?? this.bpmCalibrationStart,
      isPlaybackAutoChordDetectEnabled:
          isPlaybackAutoChordDetectEnabled ??
          this.isPlaybackAutoChordDetectEnabled,
      beatNudgeOffset: beatNudgeOffset ?? this.beatNudgeOffset,
      notation: notation ?? this.notation,
      showDiapason1: showDiapason1 ?? this.showDiapason1,
      showDiapason2: showDiapason2 ?? this.showDiapason2,
      tuning1: tuning1 ?? this.tuning1,
      bellows1: bellows1 ?? this.bellows1,
      isBass1Collapsed: isBass1Collapsed ?? this.isBass1Collapsed,
      mirror1: mirror1 ?? this.mirror1,
      volume1: volume1 ?? this.volume1,
      isMuted1: isMuted1 ?? this.isMuted1,
      tuning2: tuning2 ?? this.tuning2,
      bellows2: bellows2 ?? this.bellows2,
      isBass2Collapsed: isBass2Collapsed ?? this.isBass2Collapsed,
      mirror2: mirror2 ?? this.mirror2,
      volume2: volume2 ?? this.volume2,
      isMuted2: isMuted2 ?? this.isMuted2,
      syncVolume: syncVolume ?? this.syncVolume,
      activeButtons: activeButtons ?? this.activeButtons,
      transport: mergedTransport,
      syncDiapason: syncDiapason ?? this.syncDiapason,
      playingChordNotes: playingChordNotes ?? this.playingChordNotes,
      playingChordNotes2: playingChordNotes2 ?? this.playingChordNotes2,
      compasVoicingIndex: compasVoicingIndex ?? this.compasVoicingIndex,
      compasVoicingIndex2: compasVoicingIndex2 ?? this.compasVoicingIndex2,
      customVoicingsRevision:
          customVoicingsRevision ?? this.customVoicingsRevision,
      isReplicaA2Active: isReplicaA2Active ?? this.isReplicaA2Active,
      isTransposeA2Active: isTransposeA2Active ?? this.isTransposeA2Active,
      isDualAudioSynced: isDualAudioSynced ?? this.isDualAudioSynced,
      isIndependentA2Active:
          isIndependentA2Active ?? this.isIndependentA2Active,
      isSecondVoiceActive: isSecondVoiceActive ?? this.isSecondVoiceActive,
      secondVoiceKeyRoot: secondVoiceKeyRoot ?? this.secondVoiceKeyRoot,
      secondVoiceIntervalMode:
          secondVoiceIntervalMode ?? this.secondVoiceIntervalMode,
      secondVoiceBellowsPreference:
          secondVoiceBellowsPreference ?? this.secondVoiceBellowsPreference,
      activeSecondVoices: clearActiveSecondVoice
          ? const {}
          : (activeSecondVoices ?? this.activeSecondVoices),
      lastSecondVoiceButton:
          lastSecondVoiceButton ?? this.lastSecondVoiceButton,
      freeChordMode2: freeChordMode2 ?? this.freeChordMode2,
      isFreeChordFixed2: isFreeChordFixed2 ?? this.isFreeChordFixed2,
      sustainedVisualChord: sustainedVisualChord ?? this.sustainedVisualChord,
      sustainedVisualChord2:
          sustainedVisualChord2 ?? this.sustainedVisualChord2,
      sequenceMode: sequenceMode ?? this.sequenceMode,
      visibleGridRows: visibleGridRows ?? this.visibleGridRows,
      measures: measures ?? this.measures,
      selectedBarIndex: selectedBarIndex ?? this.selectedBarIndex,
      selectedBeatIndex: selectedBeatIndex ?? this.selectedBeatIndex,
      isManualBeatSelection:
          isManualBeatSelection ?? this.isManualBeatSelection,
      selectedBarIndex2: clearSelectedBarIndex2
          ? null
          : (selectedBarIndex2 ?? this.selectedBarIndex2),
      selectedBeatIndex2: clearSelectedBeatIndex2
          ? null
          : (selectedBeatIndex2 ?? this.selectedBeatIndex2),
      isManualBeatSelection2:
          isManualBeatSelection2 ?? this.isManualBeatSelection2,
      detectorMode2: detectorMode2 ?? this.detectorMode2,
      detectorSelectedButtons2:
          detectorSelectedButtons2 ?? this.detectorSelectedButtons2,
      detectedChord2: clearDetectedChord2
          ? null
          : (detectedChord2 ?? this.detectedChord2),
      markedBeats: markedBeats ?? this.markedBeats,
      isMultiBeatAssignmentMode:
          isMultiBeatAssignmentMode ?? this.isMultiBeatAssignmentMode,
      multiBeatAssignmentTargets:
          multiBeatAssignmentTargets ?? this.multiBeatAssignmentTargets,
      yellowDecisionBeats: yellowDecisionBeats ?? this.yellowDecisionBeats,
      mutedMeasures: mutedMeasures ?? this.mutedMeasures,
      isAudioMetronomeAutoSync:
          isAudioMetronomeAutoSync ?? this.isAudioMetronomeAutoSync,
      selectedHilera: selectedHilera ?? this.selectedHilera,
      selectedHilera2: selectedHilera2 ?? this.selectedHilera2,
      loadedAudioFileName2: clearAudio2
          ? null
          : (loadedAudioFileName2 ?? this.loadedAudioFileName2),
      isPlayingAudio2: isPlayingAudio2 ?? this.isPlayingAudio2,
      currentAudioTime2: currentAudioTime2 ?? this.currentAudioTime2,
      totalAudioDuration2: totalAudioDuration2 ?? this.totalAudioDuration2,
      audioVolume2: audioVolume2 ?? this.audioVolume2,
      audioPitchSemitones2: audioPitchSemitones2 ?? this.audioPitchSemitones2,
      isOptimizeChordsActive:
          isOptimizeChordsActive ?? this.isOptimizeChordsActive,
      isScaleFullRange: isScaleFullRange ?? this.isScaleFullRange,
      isPlayingScale: isPlayingScale ?? this.isPlayingScale,
      activeScaleStepIndex: clearActiveScaleStep
          ? null
          : (activeScaleStepIndex ?? this.activeScaleStepIndex),
      arpeggioActiveButtonId: clearArpeggioActiveButton
          ? null
          : (arpeggioActiveButtonId ?? this.arpeggioActiveButtonId),
      arpeggioActiveButtonId2: clearArpeggioActiveButton2
          ? null
          : (arpeggioActiveButtonId2 ?? this.arpeggioActiveButtonId2),
      compasTimeSignature: compasTimeSignature ?? this.compasTimeSignature,
      scaleSpeed: scaleSpeed ?? this.scaleSpeed,
      scaleOctaveCount: scaleOctaveCount ?? this.scaleOctaveCount,
      scaleOctaveCount2: scaleOctaveCount2 ?? this.scaleOctaveCount2,
      freeChord: mergedFreeChord,
      freeChord2: freeChord2 ?? this.freeChord2,
      detectorMode: detectorMode ?? this.detectorMode,
      detectorDirection: detectorDirection ?? this.detectorDirection,
      detectorSelectedButtons:
          detectorSelectedButtons ?? this.detectorSelectedButtons,
      detectedChord: clearDetectedChord
          ? null
          : (detectedChord ?? this.detectedChord),
      audioReport: clearAudio || clearAudioReport
          ? null
          : (audioReport ?? this.audioReport),
      isAnalyzingAudio: isAnalyzingAudio ?? this.isAnalyzingAudio,
      isScanningChords: isScanningChords ?? this.isScanningChords,
      isScanAllActive: isScanAllActive ?? this.isScanAllActive,
      scannedChordCount: scannedChordCount ?? this.scannedChordCount,
      isAutoChordScanOnLoadEnabled:
          isAutoChordScanOnLoadEnabled ?? this.isAutoChordScanOnLoadEnabled,
      loadedAudioFileName: clearAudio
          ? null
          : (loadedAudioFileName ?? this.loadedAudioFileName),
      showMultiBeatModal: showMultiBeatModal ?? this.showMultiBeatModal,
      multiBeatPattern: multiBeatPattern ?? this.multiBeatPattern,
      multiBeatChord: clearMultiBeatChord
          ? null
          : (multiBeatChord ?? this.multiBeatChord),
      dock: mergedDock,
      isMetronomeActive: isMetronomeActive ?? this.isMetronomeActive,
      metronomeVolume: metronomeVolume ?? this.metronomeVolume,
      bassRhythmPatterns: bassRhythmPatterns ?? this.bassRhythmPatterns,
      selectedBassRhythmPatternId: clearSelectedBassRhythmPattern
          ? null
          : (selectedBassRhythmPatternId ?? this.selectedBassRhythmPatternId),
      selectedBassRowTarget:
          selectedBassRowTarget ?? this.selectedBassRowTarget,
      bassColumnFilter: bassColumnFilter ?? this.bassColumnFilter,
      isBassMetronomeActive:
          isBassMetronomeActive ?? this.isBassMetronomeActive,
      bassRhythmElapsedSeconds:
          bassRhythmElapsedSeconds ?? this.bassRhythmElapsedSeconds,
      manualMetronomeBpm: manualMetronomeBpm ?? this.manualMetronomeBpm,
      bassBpm: bassBpm ?? this.bassBpm,
      bassRhythmRecorder: clearBassRhythmRecorder
          ? null
          : (bassRhythmRecorder ?? this.bassRhythmRecorder),
      isBassCapturePanelOpen:
          isBassCapturePanelOpen ?? this.isBassCapturePanelOpen,
      isLiveChordMarkerActive:
          isLiveChordMarkerActive ?? this.isLiveChordMarkerActive,
      isCascadeBellowsActive:
          isCascadeBellowsActive ?? this.isCascadeBellowsActive,
      copiedChord: copiedChord ?? this.copiedChord,
      canUndoGrid: canUndoGrid ?? this.canUndoGrid,
      canRedoGrid: canRedoGrid ?? this.canRedoGrid,
      canUndoGrid2: canUndoGrid2 ?? this.canUndoGrid2,
      canRedoGrid2: canRedoGrid2 ?? this.canRedoGrid2,
      isClearSynced: isClearSynced ?? this.isClearSynced,
    );
  }

  Map<String, List<TrebleButtonModel>> get trebleData1 =>
      AccordionData.getTransposedTreble(tuning1.offset);

  List<BassButtonModel> get bassData1 =>
      AccordionData.getTransposedBasses(tuning1.offset);

  Map<String, List<TrebleButtonModel>> get trebleData2 =>
      AccordionData.getTransposedTreble(tuning2.offset);

  List<BassButtonModel> get bassData2 =>
      AccordionData.getTransposedBasses(tuning2.offset);
}

class AccordionSimulatorNotifier extends Notifier<AccordionSimulatorState>
    with HoareContract {
  late AudioEngine _audioBridge;
  late AudioAnalyzer _analyzer;
  late AudioFileLoader _fileLoader;
  late AudioFilePlayer _audioPlayer;
  late AudioFilePlayer _audioPlayer2;
  Timer? _audio2Timer;
  late DemoTrackGenerator _demoGenerator;
  late FreeChordPlaybackCoordinator _freeChordCoordinator;
  Uint8List? _loadedAudioBytes;
  Uint8List? _cachedWaveformSource;
  List<double> _cachedWaveformPeaks = const [];

  /// Devuelve una envolvente normalizada `[0.0, 1.0]` para dibujar la onda del audio cargado.
  /// Para WAV 16-bit lee amplitudes PCM reales; para MP3/otros usa una envolvente rápida
  /// cacheada sobre el flujo de bytes.
  List<double> getAudioWaveformPeaks({int bins = 600}) {
    final bytes = _loadedAudioBytes;
    if (bytes == null || bytes.length < 64) return const [];
    if (identical(_cachedWaveformSource, bytes) &&
        _cachedWaveformPeaks.length == bins) {
      return _cachedWaveformPeaks;
    }

    final peaks = List<double>.filled(bins, 0.0);
    final isWav =
        bytes.length > 44 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46;

    if (isWav) {
      final dataStart = 44;
      final totalSamples = (bytes.length - dataStart) ~/ 2;
      if (totalSamples > 0) {
        final samplesPerBin = (totalSamples / bins).clamp(1.0, double.infinity);
        final stride = (samplesPerBin / 48.0).ceil().clamp(1, 64);
        var maxPeak = 1e-4;
        for (var b = 0; b < bins; b++) {
          final startS = (b * samplesPerBin).floor();
          final endS = ((b + 1) * samplesPerBin).floor().clamp(
            startS + 1,
            totalSamples,
          );
          var peak = 0.0;
          for (var s = startS; s < endS; s += stride) {
            final idx = dataStart + s * 2;
            if (idx + 1 >= bytes.length) break;
            var v = bytes[idx] | (bytes[idx + 1] << 8);
            if (v >= 32768) v -= 65536;
            final amp = v.abs() / 32768.0;
            if (amp > peak) peak = amp;
          }
          peaks[b] = peak;
          if (peak > maxPeak) maxPeak = peak;
        }
        for (var b = 0; b < bins; b++) {
          peaks[b] = (peaks[b] / maxPeak).clamp(0.04, 1.0);
        }
      }
    } else {
      // Para MP3/AAC/OGG: envolvente de energía suavizada sobre los bloques del archivo
      final start = (bytes.length * 0.01).floor().clamp(0, bytes.length - 1);
      final usable = (bytes.length - start).clamp(1, bytes.length);
      final bytesPerBin = (usable / bins).clamp(1.0, double.infinity);
      final stride = (bytesPerBin / 40.0).ceil().clamp(1, 128);
      var minE = double.infinity;
      var maxE = 0.0;
      for (var b = 0; b < bins; b++) {
        final sIdx = start + (b * bytesPerBin).floor();
        final eIdx = (start + ((b + 1) * bytesPerBin).floor()).clamp(
          sIdx + 1,
          bytes.length,
        );
        var sum = 0.0;
        var count = 0;
        for (var i = sIdx; i < eIdx; i += stride) {
          sum += (bytes[i] - 128).abs();
          count++;
        }
        final avg = count > 0 ? sum / count : 0.0;
        peaks[b] = avg;
        if (avg < minE) minE = avg;
        if (avg > maxE) maxE = avg;
      }
      final span = (maxE - minE).abs();
      for (var b = 0; b < bins; b++) {
        final norm = span > 1e-4 ? (peaks[b] - minE) / span : 0.45;
        peaks[b] = (0.14 + 0.86 * norm).clamp(0.10, 1.0);
      }
    }

    _cachedWaveformSource = bytes;
    _cachedWaveformPeaks = peaks;
    return peaks;
  }

  /// Mueve un acorde de una casilla `(fromBar, fromBeat)` a `(toBar, toBeat)`
  /// preservando su dirección de fuelle y guardando historial para deshacer.
  void moveMeasureBeatChord({
    required int fromBar,
    required int fromBeat,
    required int toBar,
    required int toBeat,
  }) {
    if (fromBar == toBar && fromBeat == toBeat) return;
    if (fromBar < 0 ||
        fromBar >= state.measures.length ||
        toBar < 0 ||
        toBar >= state.measures.length) {
      return;
    }
    if (fromBeat < 0 || fromBeat >= 4 || toBeat < 0 || toBeat >= 4) return;

    final src = state.measures[fromBar].beats[fromBeat];
    final chord = src.chord.trim();
    if (chord.isEmpty) return;

    saveGridSnapshot();
    final updated = List<MeasureRow>.from(state.measures);

    final srcRow = updated[fromBar];
    final srcBeats = List<MeasureBeat>.from(srcRow.beats);
    srcBeats[fromBeat] = srcBeats[fromBeat].copyWith(chord: '');
    updated[fromBar] = MeasureRow(barNumber: srcRow.barNumber, beats: srcBeats);

    final dstRow = updated[toBar];
    final dstBeats = List<MeasureBeat>.from(dstRow.beats);
    dstBeats[toBeat] = dstBeats[toBeat].copyWith(
      chord: chord,
      bellows: src.bellows,
    );
    updated[toBar] = MeasureRow(barNumber: dstRow.barNumber, beats: dstBeats);

    final nextMarked = Set<int>.from(state.markedBeats);
    if (nextMarked.isNotEmpty) {
      nextMarked.remove(beatKey(fromBar, fromBeat));
      nextMarked.add(beatKey(toBar, toBeat));
    }

    state = state.copyWith(
      measures: updated,
      markedBeats: nextMarked,
      selectedBarIndex: toBar,
      selectedBeatIndex: toBeat,
      canUndoGrid: _gridHistory.canUndo,
      canRedoGrid: _gridHistory.canRedo,
    );
    _persistMeasuresState();
  }

  void _persistMeasuresState() {
    try {
      final jsonStr = MeasureJsonSerializer.exportToJson(
        state.measures,
        bpm: state.audioReport?.bpm,
        tuning: state.tuning1.name,
        markedBeats: state.markedBeats,
        measures2: state.panel2.compasGrid.measures,
        markedBeats2: state.panel2.compasGrid.selection.markedBeats,
      );
      savePersistedMeasuresJson(jsonStr);
    } catch (_) {
      // Ignorar errores de serialización/almacenamiento.
    }
  }

  Set<int> _syncMarkedBeatOnChordEdit(
    Set<int> current,
    int barIndex,
    int beatIndex,
    String chord,
  ) {
    if (current.isEmpty) return current;
    final next = Set<int>.from(current);
    final key = beatKey(barIndex, beatIndex);
    if (chord.trim().isNotEmpty) {
      next.add(key);
    } else {
      next.remove(key);
    }
    return next;
  }

  /// Ejecuta/audiciona inmediatamente el acorde de un cuadro específico.
  void auditionBeatChord(
    int barIndex,
    int beatIndex, {
    int accordionNumber = 1,
  }) {
    _playBeatChord(barIndex, beatIndex, accordionNumber: accordionNumber);
  }

  /// Identificador de la carga vigente. Sirve para descartar hidrataciones de
  /// duración que llegan tarde (p. ej. al reemplazar la pista antes de que el
  /// navegador publique `loadedmetadata`).
  int _audioLoadGeneration = 0;

  /// Marca de ciclo de vida para no mutar el estado tras el `dispose` del
  /// notifier (p. ej. hidrataciones de duración que llegan tarde en tests).
  bool _disposed = false;
  final GridHistoryManager _gridHistory = GridHistoryManager();
  final GridHistoryManager _gridHistory2 = GridHistoryManager();

  /// Visibilidad de prueba: reemplaza el estado completo sin pasar por copyWith.
  @visibleForTesting
  void applyRawState(AccordionSimulatorState s) => state = s;

  /// Reemplaza el estado completo. Uso interno desde coordinadores de la misma
  /// capa de presentación que comparten la misma fuente de verdad.
  void replaceState(AccordionSimulatorState s) => state = s;

  bool get canUndoGrid => _gridHistory.canUndo;
  bool get canRedoGrid => _gridHistory.canRedo;

  /// Guarda una instantánea del estado de la cuadrícula antes de una mutación destructiva o masiva (Memento Pattern).
  int _gridOwnerFor(int accordionNumber) =>
      accordionNumber == 2 && state.isIndependentA2Active ? 2 : 1;

  GridHistoryManager _historyFor(int owner) =>
      owner == 2 ? _gridHistory2 : _gridHistory;

  void _replaceGrid(int accordionNumber, CompasGridState grid) {
    if (_gridOwnerFor(accordionNumber) == 2) {
      state = state.copyWith(panel2: state.panel2.copyWith(compasGrid: grid));
      return;
    }
    state = state.copyWith(
      measures: grid.measures,
      markedBeats: grid.selection.markedBeats,
      multiBeatAssignmentTargets: grid.selection.targetBeats,
      yellowDecisionBeats: grid.yellowDecisionBeats,
      mutedMeasures: grid.mutedMeasures,
      compasTimeSignature: grid.timeSignature,
      isMultiBeatAssignmentMode: grid.isMultiBeatAssignmentMode,
    );
  }

  void saveGridSnapshot({int accordionNumber = 1}) {
    final owner = _gridOwnerFor(accordionNumber);
    final grid = state.compasGridFor(accordionNumber);
    final history = _historyFor(owner);
    history.saveSnapshot(
      measures: grid.measures,
      markedBeats: grid.selection.markedBeats,
      multiBeatAssignmentTargets: grid.selection.targetBeats,
      yellowDecisionBeats: grid.yellowDecisionBeats,
    );
    state = state.copyWith(
      canUndoGrid: owner == 1 ? history.canUndo : state.canUndoGrid,
      canRedoGrid: owner == 1 ? history.canRedo : state.canRedoGrid,
      canUndoGrid2: owner == 2 ? history.canUndo : state.canUndoGrid2,
      canRedoGrid2: owner == 2 ? history.canRedo : state.canRedoGrid2,
    );
  }

  /// Deshace la última modificación en la cuadrícula de compases devolviendo el estado previo (Memento Pattern).
  bool undoGrid({int accordionNumber = 1}) {
    final owner = _gridOwnerFor(accordionNumber);
    final grid = state.compasGridFor(accordionNumber);
    final history = _historyFor(owner);
    final memento = history.undo(
      currentMeasures: grid.measures,
      currentMarkedBeats: grid.selection.markedBeats,
      currentMultiBeatAssignmentTargets: grid.selection.targetBeats,
      currentYellowDecisionBeats: grid.yellowDecisionBeats,
    );
    if (memento != null) {
      _replaceGrid(
        accordionNumber,
        grid.copyWith(
          measures: memento.measures,
          selection: GridSelectionModel(
            markedBeats: memento.markedBeats,
            targetBeats: memento.multiBeatAssignmentTargets,
          ),
          yellowDecisionBeats: memento.yellowDecisionBeats,
        ),
      );
      state = state.copyWith(
        canUndoGrid: owner == 1 ? history.canUndo : state.canUndoGrid,
        canRedoGrid: owner == 1 ? history.canRedo : state.canRedoGrid,
        canUndoGrid2: owner == 2 ? history.canUndo : state.canUndoGrid2,
        canRedoGrid2: owner == 2 ? history.canRedo : state.canRedoGrid2,
      );
      _persistMeasuresState();
      return true;
    }
    return false;
  }

  /// Rehace la última acción deshecha en la cuadrícula de compases (Memento Pattern).
  bool redoGrid({int accordionNumber = 1}) {
    final owner = _gridOwnerFor(accordionNumber);
    final grid = state.compasGridFor(accordionNumber);
    final history = _historyFor(owner);
    final memento = history.redo(
      currentMeasures: grid.measures,
      currentMarkedBeats: grid.selection.markedBeats,
      currentMultiBeatAssignmentTargets: grid.selection.targetBeats,
      currentYellowDecisionBeats: grid.yellowDecisionBeats,
    );
    if (memento != null) {
      _replaceGrid(
        accordionNumber,
        grid.copyWith(
          measures: memento.measures,
          selection: GridSelectionModel(
            markedBeats: memento.markedBeats,
            targetBeats: memento.multiBeatAssignmentTargets,
          ),
          yellowDecisionBeats: memento.yellowDecisionBeats,
        ),
      );
      state = state.copyWith(
        canUndoGrid: owner == 1 ? history.canUndo : state.canUndoGrid,
        canRedoGrid: owner == 1 ? history.canRedo : state.canRedoGrid,
        canUndoGrid2: owner == 2 ? history.canUndo : state.canUndoGrid2,
        canRedoGrid2: owner == 2 ? history.canRedo : state.canRedoGrid2,
      );
      _persistMeasuresState();
      return true;
    }
    return false;
  }

  @override
  AccordionSimulatorState build() {
    _audioBridge = ref.read(audioEngineProvider);
    _analyzer = ref.read(audioAnalyzerProvider);
    _fileLoader = ref.read(audioFileLoaderProvider);
    _audioPlayer = ref.read(audioFilePlayerProvider);
    _audioPlayer2 = ref.read(audioFilePlayer2Provider);
    _demoGenerator = ref.read(demoTrackGeneratorProvider);
    _freeChordCoordinator = FreeChordPlaybackCoordinator(() => state, (s) {
      // El coordinador programa resaltados diferidos (bajos/diapasón): si el
      // provider ya se dispuso, escribir estado lanzaría en Riverpod.
      if (_disposed || !ref.mounted) return;
      state = s;
    }, () => _audioBridge);
    _transportController = AccordionTransportController();
    _bassRhythmController = AccordionBassRhythmController();
    _harmonicController = AccordionHarmonicController();
    _audioAnalysisController = const AccordionAudioAnalysisController();
    ref.onDispose(() {
      _disposed = true;
      _freeChordCoordinator.dispose();
      _transportController.dispose();
      _playbackTimer?.cancel();
      _audio2Timer?.cancel();
      _beatChordReleaseTimer?.cancel();
      _standaloneMetronomeTimer?.cancel();
      _fixedChordTimer?.cancel();
      _fixedChordTimer2?.cancel();
      _bassCaptureTimer?.cancel();
      for (final timer in _scaleSequenceTimers.values) {
        timer.cancel();
      }
      _scaleSequenceTimers.clear();
      _releaseScaleNotes(1);
      _releaseScaleNotes(2);
      _preScaleBellows.clear();
      _stopActiveBassNotes();
    });

    // Generar compases iniciales por defecto (8 compases con 4 tiempos)
    var initialMeasures = List.generate(8, (bIdx) {
      return MeasureRow(
        barNumber: bIdx + 1,
        beats: List.generate(4, (beatIdx) {
          final timeSec = (bIdx * 4 + beatIdx) * 0.5;
          return MeasureBeat(
            barIndex: bIdx,
            beatIndex: beatIdx,
            chord: '',
            timeText: formatBeatTime(timeSec),
            isContinue: false,
          );
        }),
      );
    });

    // Al iniciar la aplicación siempre comenzamos con compases limpios
    // (sin restaurar acordes de audios anteriores).

    final savedVisibility = loadAccordionVisibility();

    Future.microtask(_loadPersistedVoicings);

    return AccordionSimulatorState(
      notation: NotationMode.latina,
      showDiapason1: savedVisibility?.showDiapason1 ?? true,
      showDiapason2: savedVisibility?.showDiapason2 ?? true,
      tuning1: TuningRegistry.defaultTunings[0], // Cinco Letras
      bellows1: BellowsMode.both,
      isBass1Collapsed: false,
      mirror1: false,
      volume1: 0.8,
      isMuted1: false,
      tuning2: TuningRegistry.defaultTunings[1], // Rey Vallenato
      bellows2: BellowsMode.both,
      isBass2Collapsed: true,
      mirror2: false,
      volume2: 0.8,
      isMuted2: false,
      syncVolume: true,
      activeButtons: const {},
      transport: const AudioTransportState(
        isPlayingAudio: false,
        currentAudioTime: 0.0,
        currentCompasTime: 0.0,
        totalAudioDuration: 180.0,
        isAudioCoupled: true,
        compasVolume: 0.8,
      ),
      syncDiapason: true,
      playingChordNotes: const {},
      sequenceMode: true,
      visibleGridRows: 4,
      measures: initialMeasures,
      selectedBarIndex: null,
      selectedBeatIndex: null,
      freeChord: const FreeChordState(
        root: -1, // Diapasón limpio al iniciar (sin acorde seleccionado)
        type: '',
        fourth: 'none',
        octave: 'all',
        mode: 'harmonic',
        isFixed: false,
        bellows: BellowsMode.both,
        scaleHarmonicMode: 'triad',
      ),
      detectorMode: false,
      detectorDirection: 'auto',
      detectorSelectedButtons: const [],
      detectedChord: null,
      bassRhythmPatterns: BassRhythmCatalog.patterns,
    );
  }

  // Toggles de cabecera (unificados por número de diapasón)
  void toggleDiapason(int accordionNumber) {
    final current = state.diapason(accordionNumber);
    final updated = current.copyWith(isVisible: !current.isVisible);
    state = state.copyWithDiapason(accordionNumber, updated);
    saveAccordionVisibility(
      showDiapason1: state.showDiapason1,
      showDiapason2: state.showDiapason2,
    );
  }

  void toggleDiapason1() => toggleDiapason(1);
  void toggleDiapason2() => toggleDiapason(2);
  int _secondVoiceAudioPitchSemitones(SecondVoiceIntervalMode mode) =>
      switch (mode) {
        SecondVoiceIntervalMode.thirdAbove => 4,
        SecondVoiceIntervalMode.sixthBelow => -8,
        SecondVoiceIntervalMode.octave => 12,
      };

  void _syncAudio2SecondVoicePitch({
    required bool active,
    SecondVoiceIntervalMode? mode,
  }) {
    final targetPitch = active
        ? _secondVoiceAudioPitchSemitones(mode ?? state.secondVoiceIntervalMode)
        : 0;
    _audioPlayer2.setPitchSemitones(targetPitch);
    state = state.copyWith(audioPitchSemitones2: targetPitch);
  }

  void toggleDualAudioSync() {
    final next = !state.isDualAudioSynced;
    if (!next && state.isSecondVoiceActive) {
      final nextButtons = Set<String>.from(state.activeButtons);
      for (final res in state.activeSecondVoices.values) {
        nextButtons.remove('a2_${res.targetButton.id}');
        _noteOffForPanel(2, res.targetMidi);
      }
      _audioPlayer2.setPitchSemitones(0);
      state = state.copyWith(
        isDualAudioSynced: false,
        isSecondVoiceActive: false,
        audioPitchSemitones2: 0,
        activeButtons: nextButtons,
        clearActiveSecondVoice: true,
      );
      return;
    }
    state = state.copyWith(isDualAudioSynced: next);
  }

  void resetIndAndSecondVoiceModes() {
    final nextButtons = Set<String>.from(state.activeButtons);
    for (final res in state.activeSecondVoices.values) {
      nextButtons.remove('a2_${res.targetButton.id}');
      _noteOffForPanel(2, res.targetMidi);
    }
    _audioPlayer2.setPitchSemitones(0);
    state = state.copyWith(
      isIndependentA2Active: false,
      isReplicaA2Active: false,
      isTransposeA2Active: false,
      isSecondVoiceActive: false,
      audioPitchSemitones2: 0,
      freeChord2: const FreeChordState(),
      activeButtons: nextButtons,
      clearActiveSecondVoice: true,
    );
  }

  /// Quita de [buttons] los botones `a2_` que agregó la traslación y apaga
  /// las notas correspondientes, para no dejar teclas ni audio colgados en el
  /// Diapasón 2 al salir de Traslación.
  Set<String> _clearTransposedA2Buttons(Set<String> buttons) {
    final mirroredFromA1 = <String>{
      for (final id in buttons)
        if (id.startsWith('a1_'))
          'a2_${id.substring(3)}'
        else if (!id.startsWith('a2_'))
          'a2_$id',
    };
    final toRemove = <String>{
      ..._transposedA2Keys,
      ..._transposedA2KeyBySource.values,
      ...mirroredFromA1,
    };
    if (toRemove.isEmpty && _transposedPressedMidis.isEmpty) return buttons;
    final nextButtons = Set<String>.from(buttons)..removeAll(toRemove);
    _transposedA2Keys.clear();
    _transposedA2KeyBySource.clear();
    for (final midi in _transposedPressedMidis.values) {
      _noteOffForPanel(2, midi);
    }
    _transposedPressedMidis.clear();
    return nextButtons;
  }

  void toggleReplicaA2() {
    final next = !state.isReplicaA2Active;
    var nextButtons = Set<String>.from(state.activeButtons);
    nextButtons = _clearTransposedA2Buttons(nextButtons);
    _audioPlayer2.setPitchSemitones(0);
    state = state.copyWith(
      isReplicaA2Active: next,
      isTransposeA2Active: false,
      isIndependentA2Active: false,
      isSecondVoiceActive: false,
      audioPitchSemitones2: 0,
      // En Réplica, A2 refleja los mismos botones físicos de A1.
      freeChord2: const FreeChordState(root: -1, type: '', fourth: 'none'),
      bellows2: next ? state.bellows1 : state.bellows2,
      activeButtons: nextButtons,
      clearActiveSecondVoice: true,
    );
  }

  /// Traslación musical: A2 reproduce el mismo acorde que A1, pero con digitación adaptada a su afinación.
  void toggleTransposeA2() {
    final next = !state.isTransposeA2Active;
    final initialVoicing = next
        ? _initialTranslationVoicingSelection(
            state.freeChord.root,
            state.freeChord.type,
            extension: state.freeChord.fourth,
          )
        : null;
    var nextButtons = Set<String>.from(state.activeButtons);
    nextButtons = _clearTransposedA2Buttons(nextButtons);
    _audioPlayer2.setPitchSemitones(0);
    state = state.copyWith(
      isTransposeA2Active: next,
      isReplicaA2Active: false,
      isIndependentA2Active: false,
      isSecondVoiceActive: false,
      audioPitchSemitones2: 0,
      bellows2: next
          ? (initialVoicing?.bellows ?? state.bellows1)
          : state.bellows2,
      compasVoicingIndex2: next
          ? (initialVoicing?.index ?? 0)
          : state.compasVoicingIndex2,
      // En Traslación, A2 no usa su constructor propio: toma el acorde de A1.
      freeChord2: const FreeChordState(root: -1, type: '', fourth: 'none'),
      activeButtons: nextButtons,
      clearActiveSecondVoice: true,
    );
  }

  void toggleIndependentA2() {
    final next = !state.isIndependentA2Active;
    final independentGrid = state.panel2.compasGrid.measures.isEmpty
        ? state.compasGridState.copyWith(
            measures: [
              for (final measure in state.measures)
                MeasureRow(
                  barNumber: measure.barNumber,
                  beats: [
                    for (final beat in measure.beats) beat.copyWith(chord: ''),
                  ],
                ),
            ],
            selection: const GridSelectionModel(),
            yellowDecisionBeats: const {},
            mutedMeasures: const {},
            isMultiBeatAssignmentMode: false,
          )
        : state.panel2.compasGrid;
    final nextButtons =
        next && (state.isTransposeA2Active || state.isReplicaA2Active)
        ? _clearTransposedA2Buttons(state.activeButtons)
        : null;
    _audioPlayer2.setPitchSemitones(0);
    state = state.copyWith(
      isIndependentA2Active: next,
      isTransposeA2Active: next ? false : state.isTransposeA2Active,
      isReplicaA2Active: next ? false : state.isReplicaA2Active,
      isSecondVoiceActive: next ? false : state.isSecondVoiceActive,
      audioPitchSemitones2: next ? 0 : state.audioPitchSemitones2,
      clearActiveSecondVoice: next,
      activeButtons: nextButtons,
      panel2: next
          ? state.panel2.copyWith(compasGrid: independentGrid)
          : state.panel2,
      // A1 conserva su propio Compás (solo se desvincula el de A2).
      freeChord2: next
          ? const FreeChordState(root: -1, type: '', fourth: 'none')
          : state.freeChord2,
    );
  }

  /// Fija el vínculo entre Diapasón 1 y Diapasón 2 en uno de los tres modos:
  /// traslación, réplica o independencia. Es idempotente: si el modo ya estaba
  /// activo no muta el estado ni duplica audio.
  void setAccordionSyncMode(AccordionSyncMode mode) {
    // NO tocar syncDiapason: A1 conserva su vínculo con el Compás.
    final modeIsActive = switch (mode) {
      AccordionSyncMode.traslacion => state.isTransposeA2Active,
      AccordionSyncMode.replica => state.isReplicaA2Active,
      AccordionSyncMode.independencia => state.isIndependentA2Active,
    };
    if (modeIsActive) return;
    if (mode == AccordionSyncMode.independencia) {
      toggleIndependentA2();
      return;
    }
    if (state.isIndependentA2Active) toggleIndependentA2();
    if (mode == AccordionSyncMode.traslacion) {
      if (state.isReplicaA2Active) toggleReplicaA2();
      if (!state.isTransposeA2Active) toggleTransposeA2();
      return;
    }
    if (state.isTransposeA2Active) toggleTransposeA2();
    if (!state.isReplicaA2Active) toggleReplicaA2();
  }

  bool toggleSecondVoice() {
    final next = !state.isSecondVoiceActive;
    if (next && !state.isDualAudioSynced) {
      return false;
    }
    final nextButtons = Set<String>.from(state.activeButtons);
    if (!next) {
      for (final res in state.activeSecondVoices.values) {
        nextButtons.remove('a2_${res.targetButton.id}');
        _noteOffForPanel(2, res.targetMidi);
      }
    }
    if (next &&
        !_audioPlayer2.isLoaded &&
        _loadedAudioBytes != null &&
        _loadedAudioBytes!.isNotEmpty) {
      loadAudioBytes2(
        _loadedAudioBytes!,
        state.loadedAudioFileName ?? 'audio_2.wav',
      );
    }
    state = state.copyWith(
      isSecondVoiceActive: next,
      isTransposeA2Active: next ? false : state.isTransposeA2Active,
      isReplicaA2Active: next ? false : state.isReplicaA2Active,
      isIndependentA2Active: next ? false : state.isIndependentA2Active,
      showDiapason2: next ? true : state.showDiapason2,
      bellows2:
          (next &&
              state.secondVoiceBellowsPreference ==
                  SecondVoiceBellowsPreference.matchBellows)
          ? state.bellows1
          : state.bellows2,
      activeButtons: nextButtons,
      clearActiveSecondVoice: !next,
    );
    _syncAudio2SecondVoicePitch(active: next);
    return true;
  }

  void setSecondVoiceKeyRoot(int rootPc) {
    state = state.copyWith(secondVoiceKeyRoot: rootPc);
    if (state.isSecondVoiceActive) _recalculateActiveSecondVoices();
  }

  void setSecondVoiceIntervalMode(SecondVoiceIntervalMode mode) {
    state = state.copyWith(secondVoiceIntervalMode: mode);
    if (state.isSecondVoiceActive) {
      _recalculateActiveSecondVoices();
      _syncAudio2SecondVoicePitch(active: true, mode: mode);
    }
  }

  void setSecondVoiceBellowsPreference(SecondVoiceBellowsPreference pref) {
    state = state.copyWith(secondVoiceBellowsPreference: pref);
    if (state.isSecondVoiceActive) _recalculateActiveSecondVoices();
  }

  void _recalculateActiveSecondVoices() {
    if (!state.isSecondVoiceActive) return;
    final nextButtons = Set<String>.from(state.activeButtons);
    for (final oldRes in state.activeSecondVoices.values) {
      nextButtons.remove('a2_${oldRes.targetButton.id}');
      _noteOffForPanel(2, oldRes.targetMidi);
    }

    final updated = <String, SecondVoiceResolution>{};
    TrebleButtonModel? lastBtn = state.lastSecondVoiceButton;

    for (final entry in state.activeSecondVoices.entries) {
      final oldRes = entry.value;
      final srcBtn = _findTrebleButton(
        state.trebleData1,
        oldRes.sourceButton.id,
      );
      if (srcBtn == null) continue;
      final effectiveBellows = state.bellows1 == BellowsMode.both
          ? oldRes.sourceBellows
          : state.bellows1;
      final srcMidi = effectiveBellows == BellowsMode.pull
          ? srcBtn.pull
          : srcBtn.push;
      final newRes = SecondVoiceEngine.resolve(
        sourceButton: srcBtn,
        sourceBellows: effectiveBellows,
        sourceMidi: srcMidi,
        trebleData2: state.trebleData2,
        keyRootPc: state.effectiveSecondVoiceKeyRoot,
        intervalMode: state.secondVoiceIntervalMode,
        bellowsPreference: state.secondVoiceBellowsPreference,
        sameTuning: state.tuning1.offset == state.tuning2.offset,
        lastTargetButton: lastBtn,
      );
      if (newRes != null) {
        updated[entry.key] = newRes;
        nextButtons.add('a2_${newRes.targetButton.id}');
        lastBtn = newRes.targetButton;
        if (!state.isMuted2) {
          _noteOnForPanel(
            2,
            newRes.targetMidi,
            velocity: 0.8,
          );
        }
      }
    }

    final syncedBellows2 = updated.isNotEmpty
        ? updated.values.last.targetBellows
        : (state.secondVoiceBellowsPreference ==
                  SecondVoiceBellowsPreference.matchBellows
              ? state.bellows1
              : state.bellows2);

    state = state.copyWith(
      activeSecondVoices: updated,
      activeButtons: nextButtons,
      lastSecondVoiceButton: lastBtn,
      bellows2: syncedBellows2,
    );
  }

  void toggleUndockCompas(int accordionNumber) {
    if (accordionNumber == 1) {
      state = state.copyWith(isCompas1Undocked: !state.isCompas1Undocked);
    } else {
      state = state.copyWith(isCompas2Undocked: !state.isCompas2Undocked);
    }
  }

  void setCompasPosition(int accordionNumber, Offset position) {
    if (accordionNumber == 1) {
      state = state.copyWith(compas1Position: position);
    } else {
      state = state.copyWith(compas2Position: position);
    }
  }

  void toggleUndockSongBar() {
    state = state.copyWith(isSongBarUndocked: !state.isSongBarUndocked);
  }

  void setSongBarPosition(Offset position) {
    state = state.copyWith(songBarPosition: position);
  }

  void toggleUndockChordDetector() {
    state = state.copyWith(
      isChordDetectorUndocked: !state.isChordDetectorUndocked,
    );
  }

  void setChordDetectorPosition(Offset position) {
    state = state.copyWith(chordDetectorPosition: position);
  }

  bool _targetsIndependentA2(int accordionNumber) =>
      accordionNumber == 2 && state.isIndependentA2Active;

  void _stopScaleIfAffected(int accordionNumber) {
    if (state.isPlayingScaleFor(accordionNumber)) {
      stopScaleSequence(accordionNumber: accordionNumber);
    }
  }

  Set<String> _activeButtonsAfterIndependentA2Edit() =>
      state.isPlayingScaleFor(1)
      ? state.activeButtons
      : state.activeButtons.where((key) => key.startsWith('a2_')).toSet();

  void setFreeChordBass(String bass, {int accordionNumber = 1}) {
    _stopScaleIfAffected(accordionNumber);
    if (_targetsIndependentA2(accordionNumber)) {
      state = state.copyWith(
        freeChord2: state.freeChord2.copyWith(bass: bass, isBeingEdited: true),
        sustainedVisualChord: '',
        activeButtons: _activeButtonsAfterIndependentA2Edit(),
        playingChordNotes: const {},
        compasVoicingIndex2: 0,
        detectorMode: false,
        detectorSelectedButtons: const [],
        clearDetectedChord: true,
      );
      return;
    }
    state = state.copyWith(
      freeChordBass: bass,
      isFreeChordBeingEdited: true,
      sustainedVisualChord: '',
      activeButtons: const {},
      playingChordNotes: const {},
      compasVoicingIndex: 0,
      compasVoicingIndex2: state.isIndependentA2Active
          ? state.compasVoicingIndex2
          : 0,
      detectorMode: false,
      detectorSelectedButtons: const [],
      clearDetectedChord: true,
    );
  }

  void setNotation(NotationMode notation) {
    if (state.notation == notation) return;

    final convertedMeasures = state.measures.map((row) {
      final updatedBeats = row.beats.map((beat) {
        if (beat.chord.trim().isEmpty) return beat;
        final converted = ChordCatalog.formatChordForNotation(
          beat.chord,
          notation,
        );
        return beat.copyWith(chord: converted);
      }).toList();
      return MeasureRow(barNumber: row.barNumber, beats: updatedBeats);
    }).toList();

    final convertedDetected =
        state.detectedChord != null && state.detectedChord!.notes.isNotEmpty
        ? ChordDetectorEngine.detect(
            midiNotes: state.detectedChord!.notes,
            notation: notation,
          )
        : null;

    state = state.copyWith(
      notation: notation,
      measures: convertedMeasures,
      detectedChord: convertedDetected ?? state.detectedChord,
      multiBeatChord:
          state.multiBeatChord != null && state.multiBeatChord!.isNotEmpty
          ? ChordCatalog.formatChordForNotation(state.multiBeatChord!, notation)
          : state.multiBeatChord,
    );
  }

  late final AccordionTransportController _transportController;
  AccordionTransportController get transportController => _transportController;

  late final AccordionBassRhythmController _bassRhythmController;
  AccordionBassRhythmController get bassRhythmController =>
      _bassRhythmController;

  late final AccordionHarmonicController _harmonicController;
  AccordionHarmonicController get harmonicController => _harmonicController;

  late final AccordionAudioAnalysisController _audioAnalysisController;
  AccordionAudioAnalysisController get audioAnalysisController =>
      _audioAnalysisController;

  Timer? _playbackTimer;

  // Carga y Análisis de Audio con DSP Rust
  /// IMPORTANTE (Web): no debe haber ningún `await` antes de `pickAudioFile()`
  /// para que el navegador conserve el gesto del usuario y abra el selector.
  Future<AudioLoadResult> pickAndLoadAudio() async {
    try {
      final picked = await _fileLoader.pickAudioFile();
      if (picked == null) return const AudioLoadCancelled();
      final result = loadAudioBytes(picked.bytes, picked.name);
      if (result is AudioLoadFailure) return result;
      return await _confirmEffectiveAudioLoad(picked.name);
    } catch (e) {
      state = state.copyWith(isAnalyzingAudio: false);
      return AudioLoadFailure('Error al cargar audio: $e');
    }
  }

  /// Carga una pista demo clásica de Vallenato sin analizarla.
  Future<AudioLoadResult> loadDemoAudioTrack() async {
    try {
      final result = loadAudioBytes(
        _demoGenerator.generate(),
        DemoTrackGenerator.demoFileName,
      );
      if (result is AudioLoadFailure) return result;
      return await _confirmEffectiveAudioLoad(DemoTrackGenerator.demoFileName);
    } catch (e) {
      state = state.copyWith(isAnalyzingAudio: false);
      return AudioLoadFailure('Error al procesar demo: $e');
    }
  }

  /// Confirma que el reproductor decodificó efectivamente el archivo.
  ///
  /// {P}: hay una pista registrada y el reproductor ya recibió los bytes.
  /// {Q}: devuelve [AudioLoadSuccess] con la duración hidratada cuando el
  ///      reproductor expone una duración positiva; en plataformas sin
  ///      transport (stub nativo) también hay éxito. Si el navegador no pudo
  ///      decodificar el archivo, la pista fantasma se limpia y se devuelve
  ///      [AudioLoadFailure].
  Future<AudioLoadResult> _confirmEffectiveAudioLoad(String fileName) async {
    if (!_audioPlayer.isLoaded) {
      // Plataforma sin reproducción real (stub): la pista se acepta.
      return AudioLoadSuccess(fileName);
    }
    final duration = await _audioPlayer.waitForDuration(
      timeout: const Duration(seconds: 8),
    );
    if (duration > 0) {
      if (!_disposed && state.loadedAudioFileName == fileName) {
        state = state.copyWith(totalAudioDuration: duration);
        generateMeasuresForAudio(
          durationSeconds: duration,
          bpm: state.audioReport?.bpm ?? 120,
        );
      }
      return AudioLoadSuccess(fileName);
    }
    // El navegador no publicó metadatos: el archivo no es decodificable.
    clearAudioReport();
    return const AudioLoadFailure(
      'El navegador no pudo decodificar el archivo de audio seleccionado.',
    );
  }

  /// Carga audio para reproducción. El análisis se solicita explícitamente mediante
  /// [analyzeLoadedAudio].
  ///
  /// {P}: `bytes` no vacío y `fileName` identifica la pista.
  /// {Q}: la pista queda disponible para reproducción y no se invoca el analizador.
  ///      La duración real puede resolverse de forma asíncrona cuando el
  ///      navegador publica `loadedmetadata`; [unawaited] de [_hydrateAudioDuration]
  ///      mantiene el transporte sincronizado sin bloquear el gesto del usuario.
  ///      En plataformas nativas el reproductor es un stub sin audio: la pista
  ///      se acepta pero sin transport real (`isLoaded == false`).
  AudioLoadResult loadAudioBytes(Uint8List bytes, String fileName) {
    // {P}: bytes no vacío y fileName identificable.
    if (bytes.isEmpty || fileName.trim().isEmpty) {
      return const AudioLoadFailure(
        'El archivo de audio está vacío o no tiene nombre.',
      );
    }
    if (state.isAnalyzingAudio) {
      return const AudioLoadFailure(
        'Espera a que termine el análisis actual antes de cargar otra pista.',
      );
    }

    // Detener cualquier reproducción anterior antes de cargar la nueva pista.
    _playbackTimer?.cancel();
    _audioPlayer.stop();
    _allNotesOffForPanel(1);
    _currentBeatNotes = [];

    try {
      _audioPlayer.load(bytes, _mimeTypeFor(fileName));
      _audioPlayer.setVolume(state.compasVolume);
    } catch (e) {
      return AudioLoadFailure(
        'Error al preparar la pista para reproducción: $e',
      );
    }

    // La duración puede no conocerse todavía: en web el `<audio>` publica
    // `loadedmetadata` después de `load()`. No se trata como error; se hidrata
    // en segundo plano para conservar la carga efectiva del archivo.
    final loadedDuration = _audioPlayer.durationSeconds;
    _loadedAudioBytes = Uint8List.fromList(bytes);

    // Invalida cualquier hidratación en vuelo de una pista anterior.
    final generation = ++_audioLoadGeneration;

    state = state.copyWith(
      isAnalyzingAudio: false,
      clearAudioReport: true,
      loadedAudioFileName: fileName,
      totalAudioDuration: loadedDuration > 0 ? loadedDuration : 0.0,
      currentAudioTime: 0.0,
      currentCompasTime: 0.0,
      isPlayingAudio: false,
    );
    if (loadedDuration > 0) {
      generateMeasuresForAudio(
        durationSeconds: loadedDuration,
        bpm: state.audioReport?.bpm ?? 120,
      );
    }
    _hydrateAudioDuration(generation, fileName);
    // {Q}: la pista queda registrada sin reproducción activa ni análisis pendiente.
    ensure(
      'loadAudioBytes',
      'la pista cargada queda registrada',
      state.loadedAudioFileName == fileName,
    );
    ensure(
      'loadAudioBytes',
      'no hay reproducción activa tras la carga',
      !state.isPlayingAudio,
    );
    if (state.isSecondVoiceActive && state.loadedAudioFileName2 == null) {
      loadAudioBytes2(bytes, fileName);
    }
    _maybeAutoScanLoadedAudio(generation, fileName);
    return AudioLoadSuccess(fileName);
  }

  /// Lanza la detección automática de acordes en segundo plano tras cargar/emitir audio.
  /// Solo actúa cuando el modo está activo y no hay otro escaneo en curso.
  void _maybeAutoScanLoadedAudio(int generation, String fileName) {
    if (!state.isAutoChordScanOnLoadEnabled) return;
    unawaited(() async {
      if (generation != _audioLoadGeneration) return;
      if (_disposed) return;
      if (_loadedAudioBytes == null) return;
      if (state.loadedAudioFileName != fileName) return;
      if (state.isScanningChords || state.isAnalyzingAudio) return;
      await scanAllChords();
    }());
  }

  /// Completa la duración real del audio cuando el reproductor la publica.
  ///
  /// {P}: `generation` corresponde a la última carga y `fileName` sigue siendo
  ///      la pista activa.
  /// {Q}: si el reproductor expone una duración finita y positiva,
  ///      `totalAudioDuration` coincide con ella; en caso contrario el estado
  ///      no se altera.
  void _hydrateAudioDuration(int generation, String fileName) {
    unawaited(() async {
      final duration = await _audioPlayer.waitForDuration();
      if (_disposed) return;
      if (generation != _audioLoadGeneration) return;
      if (state.loadedAudioFileName != fileName) return;
      if (!duration.isFinite || duration <= 0) return;
      state = state.copyWith(totalAudioDuration: duration);
      generateMeasuresForAudio(
        durationSeconds: duration,
        bpm: state.audioReport?.bpm ?? 120,
      );
    }());
  }

  /// Analiza la pista previamente cargada y aplica sus resultados al acordeón.
  ///
  /// {P}: hay una pista cargada y el analizador no está ocupado.
  /// {Q}: el reporte, afinación y compases reflejan el análisis; ante error,
  /// `isAnalyzingAudio` vuelve a `false` y se devuelve un fallo explícito.
  Future<AudioLoadResult> analyzeLoadedAudio({
    bool analyzeBpm = true,
    bool analyzeChords = true,
  }) async {
    if (!analyzeBpm && !analyzeChords) {
      return const AudioLoadFailure(
        'Selecciona al menos BPM o Acordes para analizar.',
      );
    }
    final bytes = _loadedAudioBytes;
    final fileName = state.loadedAudioFileName;
    if (bytes == null || fileName == null) {
      return const AudioLoadFailure('Primero carga un archivo de audio.');
    }
    if (state.isAnalyzingAudio) {
      return const AudioLoadFailure('El análisis de audio ya está en curso.');
    }

    final previousReport = state.audioReport;
    state = state.copyWith(isAnalyzingAudio: true);
    try {
      final report = await _analyzer.analyzeAudio(bytes, fileName);
      final playerDuration = state.totalAudioDuration;
      final effectiveDuration =
          (playerDuration > report.duration && report.duration <= 15.0)
          ? playerDuration
          : report.duration;

      final mergedReport = AudioAnalysisReport(
        duration: effectiveDuration,
        bpm: analyzeBpm
            ? report.bpm
            : (previousReport?.bpm ?? state.manualMetronomeBpm.round()),
        bpmExact: analyzeBpm
            ? report.bpmExact
            : (previousReport?.bpmExact ?? state.manualMetronomeBpm),
        firstBeatOffset: analyzeBpm
            ? report.firstBeatOffset
            : (previousReport?.firstBeatOffset ?? state.audioStartOffset),
        mainKey: analyzeChords
            ? report.keyResult
            : (previousReport?.keyResult ?? report.keyResult),
        chords: analyzeChords
            ? report.chords
            : (previousReport?.chords ?? const []),
      );

      final initialOffset = analyzeBpm
          ? mergedReport.firstBeatOffset
          : (state.audioStartOffset > 0.0
                ? state.audioStartOffset
                : mergedReport.firstBeatOffset);

      state = state.copyWith(
        isAnalyzingAudio: false,
        audioReport: mergedReport,
        totalAudioDuration: effectiveDuration,
        audioStartOffset: initialOffset,
        beatNudgeOffset: analyzeBpm ? 0.0 : state.beatNudgeOffset,
        currentAudioTime: 0.0,
        currentCompasTime: 0.0,
      );

      if (analyzeChords) {
        applyDetectedTuning(mergedReport.keyResult);
      }
      if (analyzeBpm || previousReport == null) {
        generateMeasuresForAudio(
          durationSeconds: effectiveDuration,
          bpm: mergedReport.bpm,
          startOffset: initialOffset,
        );
      }
      if (analyzeBpm) {
        _syncMainMetronome();
      }

      return AudioAnalysisSuccess(mergedReport, fileName);
    } catch (e) {
      state = state.copyWith(isAnalyzingAudio: false);
      return AudioLoadFailure('Error al analizar audio: $e');
    }
  }

  /// Asigna directamente el reporte de análisis de audio (útil para pruebas y sincronización).
  void setAudioReport(AudioAnalysisReport? report) {
    state = state.copyWith(audioReport: report);
  }

  /// Calibración del BPM con dos toques de la tecla Control (State: inactivo → esperando 2º toque).
  ///
  /// 1er toque: fija el inicio del Compás 1 en el segundo actual del audio (`audioStartOffset`)
  /// y regenera la cuadrícula alineada a ese punto de inicio.
  /// 2º toque: registra el inicio del compás siguiente (Compás 2), calcula el BPM con
  /// [CalibrateBpmFromTapsCommand], actualiza la tonalidad y aplica con precisión los
  /// cambios de acordes a los compases automáticamente.
  ///
  /// {P}: existe `audioReport`.
  /// {Q}: retorna el nuevo BPM tras el 2º toque válido (con `audioReport.bpm` y `audioStartOffset`
  ///      actualizados y cambios de acordes aplicados), o `null` tras el 1er toque / toque inválido.
  int? tapBpmCalibration() {
    final report = state.audioReport;
    if (report == null) return null;

    final now = state.currentAudioTime;
    if (!state.isCalibratingBpm) {
      // 1er toque: fija el inicio del Compás 1 en 'now'
      state = state.copyWith(bpmCalibrationStart: now, audioStartOffset: now);
      final dur = state.totalAudioDuration > 0
          ? state.totalAudioDuration
          : (report.duration > 0 ? report.duration : 60.0);
      generateMeasuresForAudio(
        durationSeconds: dur,
        bpm: report.bpm,
        startOffset: now,
      );
      return null;
    }

    final startTime = state.bpmCalibrationStart;
    final command = CalibrateBpmFromTapsCommand(
      startTime: startTime,
      endTime: now,
    );

    if (!command.canExecute()) {
      // Toque inválido (orden o rango): se toma como nuevo inicio de compás 1.
      state = state.copyWith(bpmCalibrationStart: now, audioStartOffset: now);
      return null;
    }

    final bpm = command.execute();
    // {P} del 2º toque: BPM calculado dentro del rango musical válido.
    require(
      'tapBpmCalibration',
      'el BPM calculado debe estar en [30,300]',
      bpm >= 30 && bpm <= 300,
    );
    state = state.copyWith(
      bpmCalibrationStart: -1.0,
      audioStartOffset: startTime,
    );
    updateAudioKeyAndBpm(
      rootMod: report.mainKey.rootMod,
      mode: report.mainKey.mode,
      bpm: bpm,
    );
    // Aplicar automáticamente la detección precisa de cambios de acorde al compás
    applyDetectedChordChangesToGrid();
    // {Q}: la calibración termina inactiva y el BPM aplicado coincide con el calculado.
    ensure(
      'tapBpmCalibration',
      'la calibración queda inactiva tras el 2º toque',
      !state.isCalibratingBpm,
    );
    ensure(
      'tapBpmCalibration',
      'el BPM aplicado coincide con el calculado',
      state.audioReport?.bpm == bpm,
    );
    return bpm;
  }

  /// Cancela una calibración de BPM en curso.
  void cancelBpmCalibration() =>
      state = state.copyWith(bpmCalibrationStart: -1.0);

  /// Tipo MIME según la extensión del archivo cargado.
  static String _mimeTypeFor(String fileName) {
    final name = fileName.toLowerCase();
    if (name.endsWith('.wav')) return 'audio/wav';
    if (name.endsWith('.mp3')) return 'audio/mpeg';
    if (name.endsWith('.ogg') || name.endsWith('.oga')) return 'audio/ogg';
    if (name.endsWith('.m4a') || name.endsWith('.mp4')) return 'audio/mp4';
    if (name.endsWith('.flac')) return 'audio/flac';
    if (name.endsWith('.aac')) return 'audio/aac';
    if (name.endsWith('.webm')) return 'audio/webm';
    return 'audio/mpeg';
  }

  void clearAudioReport() {
    stopAudio();
    _loadedAudioBytes = null;
    activeSavedAnalysisId = null;
    // Invalida hidrataciones pendientes de la pista cerrada.
    _audioLoadGeneration++;
    state = state.copyWith(
      clearAudio: true,
      isPlayingAudio: false,
      currentAudioTime: 0.0,
      totalAudioDuration: 0.0,
    );
  }

  void updateAudioKey(int rootMod, String mode) {
    final report = state.audioReport;
    updateAudioKeyAndBpm(rootMod: rootMod, mode: mode, bpm: report?.bpm ?? 120);
  }

  void updateAudioBpm(int newBpm) {
    final report = state.audioReport;
    updateAudioKeyAndBpm(
      rootMod: report?.mainKey.rootMod ?? 0,
      mode: report?.mainKey.mode ?? 'major',
      bpm: newBpm,
    );
    state = state.copyWith(manualMetronomeBpm: newBpm.toDouble());
    if (state.isMetronomeActive || state.isAudioMetronomeAutoSync) {
      _syncMainMetronome();
    }
  }

  /// Actualiza la tonalidad principal y el BPM de forma conjunta y atómica,
  /// recalculando de forma efectiva los acordes en el reporte y en la cuadrícula
  /// de compases.
  ///
  /// Si aún no hay reporte (pista cargada sin analizar), se crea uno de reserva
  /// para que las opciones de tono/BPM estén siempre disponibles.
  ///
  /// {P}: `bpm` se clampea a [30, 300] y `rootMod` se interpreta módulo 12.
  /// {Q}: `audioReport` refleja el BPM clampeado y la tónica indicada, la
  ///      cuadrícula se reconstruye coherente y la afinación se aplica al
  ///      diapasón.
  void updateAudioKeyAndBpm({
    required int rootMod,
    required String mode,
    required int bpm,
  }) {
    final existingReport = state.audioReport;

    // {P}: bpm ∈ [30, 300] tras el clampeo y rootMod dentro de 0..11 módulo 12.
    require(
      'updateAudioKeyAndBpm',
      'bpm debe estar en [30,300] tras clampear',
      bpm.clamp(30, 300) >= 30 && bpm.clamp(30, 300) <= 300,
    );
    require(
      'updateAudioKeyAndBpm',
      'rootMod debe representarse módulo 12',
      rootMod >= 0,
    );

    final clampedBpm = bpm.clamp(30, 300);
    final report =
        existingReport ?? AudioAnalysisReport.placeholder(clampedBpm);
    final effectiveDuration = state.totalAudioDuration > 0
        ? state.totalAudioDuration
        : report.duration;
    final semitoneOffset =
        ((rootMod % 12) - (report.mainKey.rootMod % 12) + 12) % 12;

    final keyNames = _buildKeyNames(rootMod: rootMod, mode: mode);
    final (recName, recOffset, recRow) = const TuningRecommender().recommend(
      rootMod % 12,
    );
    final preferFlats = TuningRegistry.usesFlats(recOffset);

    final updatedKey = report.mainKey.copyWith(
      rootMod: rootMod % 12,
      mode: mode,
      keyNameLat: keyNames.$1,
      keyNameAle: keyNames.$2,
      recommendedTuning: recName,
      recommendedOffset: recOffset,
      recommendedRow: recRow,
    );

    // 1. Recalcular y transponer acordes del timeline
    final updatedChords = _transposeTimelineChords(
      chords: report.chords,
      semitoneOffset: semitoneOffset,
      newMode: mode,
      previousMode: report.mainKey.mode,
      preferFlats: preferFlats,
    );

    final updatedReport = report.copyWith(
      duration: effectiveDuration,
      bpm: clampedBpm,
      mainKey: updatedKey,
      chords: updatedChords,
    );

    final secondsPerBeat = 60.0 / clampedBpm;
    final totalBeats = (effectiveDuration / secondsPerBeat).ceil();
    final totalBars = ((totalBeats + 3) ~/ 4).clamp(8, 500);

    final newMeasures = _rebuildMeasuresForKeyChange(
      currentMeasures: state.measures,
      chords: updatedChords,
      totalBars: totalBars,
      secondsPerBeat: secondsPerBeat,
      bpmChanged: clampedBpm != report.bpm,
      semitoneOffset: semitoneOffset,
      preferFlats: preferFlats,
    );

    // Aplicar cambio real de tono (WSOLA en Rust) automáticamente al cambiar el tono original
    var nextPitch = state.audioPitchSemitones;
    if (existingReport != null && semitoneOffset != 0) {
      final pitchDelta = HileraScaleQuantizer.shortestPitchDelta(
        sourceRootMod: report.mainKey.rootMod,
        targetRootMod: rootMod % 12,
      );
      if (pitchDelta != 0) {
        nextPitch = AudioTransportConstants.clampPitchSemitones(
          state.audioPitchSemitones + pitchDelta,
        );
        _audioPlayer.setPitchSemitones(nextPitch);
      }
    }

    final quantizedMeasures =
        (semitoneOffset != 0 && mode.toLowerCase() != 'minor')
        ? _transposeAndQuantizeMeasures(
            newMeasures,
            semitones: 0,
            hileraRootMod: rootMod % 12,
            preferFlats: preferFlats,
          )
        : newMeasures;

    state = state.copyWith(
      audioReport: updatedReport,
      measures: quantizedMeasures,
      selectedHilera: AccordionHilera.fromRowId(recRow),
      transport: nextPitch != state.audioPitchSemitones
          ? state.transport.copyWith(pitchSemitones: nextPitch)
          : state.transport,
    );

    // {Q}: el reporte actualizado refleja el BPM clampeado y la cuadrícula es coherente.
    ensure(
      'updateAudioKeyAndBpm',
      'el reporte actualizado mantiene el BPM clampeado',
      state.audioReport!.bpm == clampedBpm,
    );
    ensure(
      'updateAudioKeyAndBpm',
      'la cuadrícula reconstruida es no vacía',
      state.measures.isNotEmpty,
    );

    applyDetectedTuning(updatedKey);
  }

  /// Construye los nombres de tonalidad (latino y alemán) para `rootMod`/`mode`.
  /// Devuelve `(keyNameLat, keyNameAle)`.
  static (String, String) _buildKeyNames({
    required int rootMod,
    required String mode,
  }) {
    const noteNamesLat = [
      'Do',
      'Do♯',
      'Re',
      'Mi♭',
      'Mi',
      'Fa',
      'Fa♯',
      'Sol',
      'Sol♯',
      'La',
      'Si♭',
      'Si',
    ];
    const noteNamesAle = [
      'C',
      'C#',
      'D',
      'Eb',
      'E',
      'F',
      'F#',
      'G',
      'G#',
      'A',
      'Bb',
      'B',
    ];

    final isMajor = mode.toLowerCase() == 'major';
    return (
      '${noteNamesLat[rootMod % 12]} ${isMajor ? 'Mayor' : 'Menor'}',
      '${noteNamesAle[rootMod % 12]} ${isMajor ? 'Major' : 'Minor'}',
    );
  }

  /// Transpone los acordes del timeline al nuevo semitono. Si no hubo cambio de
  /// semitono ni de modo, devuelve la lista original sin copiar.
  static List<DetectedChordSegment> _transposeTimelineChords({
    required List<DetectedChordSegment> chords,
    required int semitoneOffset,
    required String newMode,
    required String previousMode,
    required bool preferFlats,
  }) {
    if (semitoneOffset == 0 && previousMode == newMode) return chords;
    return chords.map((ch) {
      final newSymbol = ChordCatalog.transposeChordSymbol(
        ch.chordSymbol,
        semitoneOffset,
        preferFlats: preferFlats,
      );
      final newName = ChordCatalog.transposeChordName(
        ch.chordName,
        semitoneOffset,
        preferFlats: preferFlats,
      );
      final newRootMod = ((ch.rootMod + semitoneOffset) % 12 + 12) % 12;
      return ch.copyWith(
        rootMod: newRootMod,
        chordSymbol: newSymbol,
        chordName: newName,
      );
    }).toList();
  }

  /// Visibilidad de prueba: delega en [_buildKeyNames].
  @visibleForTesting
  static (String, String) buildKeyNamesForTest({
    required int rootMod,
    required String mode,
  }) => _buildKeyNames(rootMod: rootMod, mode: mode);

  /// Visibilidad de prueba: delega en [_transposeTimelineChords].
  @visibleForTesting
  static List<DetectedChordSegment> transposeTimelineChordsForTest({
    required List<DetectedChordSegment> chords,
    required int semitoneOffset,
    required String newMode,
    required String previousMode,
    required bool preferFlats,
  }) => _transposeTimelineChords(
    chords: chords,
    semitoneOffset: semitoneOffset,
    newMode: newMode,
    previousMode: previousMode,
    preferFlats: preferFlats,
  );

  /// Visibilidad de prueba: delega en [_rebuildMeasuresForKeyChange].
  @visibleForTesting
  static List<MeasureRow> rebuildMeasuresForKeyChangeForTest({
    required List<MeasureRow> currentMeasures,
    required List<DetectedChordSegment> chords,
    required int totalBars,
    required double secondsPerBeat,
    required bool bpmChanged,
    required int semitoneOffset,
    required bool preferFlats,
  }) => _rebuildMeasuresForKeyChange(
    currentMeasures: currentMeasures,
    chords: chords,
    totalBars: totalBars,
    secondsPerBeat: secondsPerBeat,
    bpmChanged: bpmChanged,
    semitoneOffset: semitoneOffset,
    preferFlats: preferFlats,
  );

  /// Delegaciones al servicio de dominio: la implementación vive en
  /// `domain/services/grid_metrics_service.dart` (único punto de verdad).
  static String formatBeatTime(double seconds) =>
      grid_metrics.formatBeatTime(seconds);

  static MeasureRow buildMeasureRow({
    required int barIndex,
    required double secondsPerBeat,
    double startOffset = 0.0,
    List<DetectedChordSegment> chords = const [],
    double chordProbeBias = 0.0,
    bool isContinue = false,
  }) => grid_metrics.buildMeasureRow(
    barIndex: barIndex,
    secondsPerBeat: secondsPerBeat,
    startOffset: startOffset,
    chords: chords,
    chordProbeBias: chordProbeBias,
    isContinue: isContinue,
  );

  /// Visibilidad de prueba: delega en [grid_metrics.formatBeatTime].
  @visibleForTesting
  static String formatBeatTimeForTest(double seconds) =>
      grid_metrics.formatBeatTime(seconds);

  /// Reconstruye (o transpone) la cuadrícula de compases tras un cambio de
  /// tonalidad/BPM, respetando los acordes ya cargados cuando existan.
  static List<MeasureRow> _rebuildMeasuresForKeyChange({
    required List<MeasureRow> currentMeasures,
    required List<DetectedChordSegment> chords,
    required int totalBars,
    required double secondsPerBeat,
    required bool bpmChanged,
    required int semitoneOffset,
    required bool preferFlats,
  }) {
    final bool hasLoadedChords = currentMeasures.any(
      (m) => m.beats.any((b) => b.chord.trim().isNotEmpty),
    );

    final List<MeasureRow> newMeasures;
    if (hasLoadedChords && chords.isNotEmpty) {
      var prevChord = '';
      newMeasures = List.generate(totalBars, (barIdx) {
        final rawRow = buildMeasureRow(
          barIndex: barIdx,
          secondsPerBeat: secondsPerBeat,
          chords: chords,
          chordProbeBias: secondsPerBeat * 0.5,
        );
        final sparseBeats = rawRow.beats.map((b) {
          final ch = b.chord.trim();
          if (ch.isEmpty || ch == 'N.C.') {
            prevChord = '';
            return b.copyWith(chord: '', isContinue: false);
          }
          if (ch != prevChord) {
            prevChord = ch;
            return b.copyWith(chord: ch, isContinue: false);
          }
          return b.copyWith(chord: '', isContinue: false);
        }).toList();
        return MeasureRow(barNumber: rawRow.barNumber, beats: sparseBeats);
      });
    } else if (bpmChanged) {
      newMeasures = List.generate(
        totalBars,
        (barIdx) =>
            buildMeasureRow(barIndex: barIdx, secondsPerBeat: secondsPerBeat),
      );
    } else if (hasLoadedChords && semitoneOffset != 0) {
      newMeasures = currentMeasures.map((m) {
        return MeasureRow(
          barNumber: m.barNumber,
          beats: m.beats.map((b) {
            if (b.chord.trim().isEmpty) return b;
            final transposed = ChordCatalog.transposeChordSymbol(
              b.chord,
              semitoneOffset,
              preferFlats: preferFlats,
            );
            return b.copyWith(chord: transposed);
          }).toList(),
        );
      }).toList();
    } else {
      newMeasures = currentMeasures;
    }
    return newMeasures;
  }

  void applyDetectedTuning(KeyDetectionResult keyResult) {
    final match = TuningRegistry.defaultTunings.firstWhere(
      (t) => t.offset == keyResult.recommendedOffset,
      orElse: () => TuningRegistry.defaultTunings.first,
    );
    setTuning1(match);
  }

  /// Genera la cantidad de compases vacíos necesarios para cubrir la duración
  /// completa del audio cargado según su BPM y su desplazamiento de inicio de Compás 1.
  void generateMeasuresForAudio({
    required double durationSeconds,
    required int bpm,
    double? exactBpm,
    double? startOffset,
  }) {
    // {P}: BPM efectivo > 0 y duración no negativa.
    require(
      'generateMeasuresForAudio',
      'durationSeconds no negativa',
      durationSeconds >= 0.0,
    );
    final offset = startOffset ?? state.effectiveAudioStartOffset;
    final resolvedBpm = (exactBpm != null && exactBpm > 0)
        ? exactBpm
        : (bpm > 0 ? bpm.toDouble() : 120.0);
    final secondsPerBeat = 60.0 / resolvedBpm;
    final effectiveDuration = math.max(0.0, durationSeconds - offset);
    final totalBeats = (effectiveDuration / secondsPerBeat).ceil();
    // 4 tiempos por compás, con un mínimo de 8 compases
    final totalBars = ((totalBeats + 3) ~/ 4).clamp(8, 500);

    final generated = List.generate(
      totalBars,
      (barIdx) => buildMeasureRow(
        barIndex: barIdx,
        secondsPerBeat: secondsPerBeat,
        startOffset: offset,
      ),
    );

    state = state.copyWith(
      measures: generated,
      selectedBarIndex: 0,
      selectedBeatIndex: 0,
      isManualBeatSelection: false,
      audioStartOffset: offset,
    );

    // {Q}: la cuadrícula generada tiene entre 8 y 500 compases y cada compás 4 beats.
    ensure(
      'generateMeasuresForAudio',
      'la cuadrícula generada tiene entre 8 y 500 compases',
      state.measures.length >= 8 && state.measures.length <= 500,
    );
    ensure(
      'generateMeasuresForAudio',
      'cada compás tiene exactamente 4 tiempos',
      state.measures.every((m) => m.beats.length == 4),
    );
  }

  /// Aplica los cambios de acordes detectados en el archivo de audio a la cuadrícula de compases,
  /// usando evaluación nativa por compás en caché de Rust (Viterbi por pulso) si está disponible,
  /// o el mapeo de segmentos de `ApplyMeasureChordsFromAudioCommand` como respaldo.
  ApplyMeasureChordsResult? applyDetectedChordChangesToGrid() {
    final report = state.audioReport;
    if (report == null || report.chords.isEmpty || state.measures.isEmpty) {
      return null;
    }

    final analyzer = _analyzer;
    final syncedOffset = state.effectiveAudioStartOffset;
    final syncedBpm = report.effectiveBpm;
    if (analyzer is BeatAlignedAudioAnalyzer &&
        syncedBpm > 0 &&
        syncedOffset >= 0.0) {
      final beatChords = analyzer.detectBeatChordsCached(
        bpm: syncedBpm,
        startOffset: syncedOffset,
        beatsPerBar: 4,
      );
      if (beatChords != null && beatChords.isNotEmpty) {
        _gridHistory.saveSnapshot(
          measures: state.measures,
          markedBeats: state.markedBeats,
          yellowDecisionBeats: state.yellowDecisionBeats,
        );

        final secondsPerBeat = 60.0 / syncedBpm;
        final updatedMeasures = <MeasureRow>[];
        final updatedMarkedBeats = <int>{};
        var totalChanges = 0;
        var previousChord = '';

        for (var barIdx = 0; barIdx < state.measures.length; barIdx++) {
          final oldRow = state.measures[barIdx];
          final newBeats = <MeasureBeat>[];

          for (var beatIdx = 0; beatIdx < 4; beatIdx++) {
            final flatIdx = barIdx * 4 + beatIdx;
            final beatTime = syncedOffset + flatIdx * secondsPerBeat;
            final mins = (beatTime ~/ 60).toString().padLeft(2, '0');
            final secs = ((beatTime % 60).toInt()).toString().padLeft(2, '0');

            String chordText = '';
            bool isChange = false;
            if (flatIdx < beatChords.length) {
              final bc = beatChords[flatIdx];
              if (bc.isChordChange &&
                  bc.quality != 'nc' &&
                  bc.chordSymbol != 'N.C.') {
                final candidate = state.notation == NotationMode.alemana
                    ? bc.chordSymbol
                    : (bc.chordName.isNotEmpty ? bc.chordName : bc.chordSymbol);
                if (candidate.isNotEmpty && candidate != previousChord) {
                  chordText = candidate;
                  isChange = true;
                  previousChord = candidate;
                  updatedMarkedBeats.add(flatIdx);
                  totalChanges++;
                }
              } else if (bc.quality == 'nc') {
                previousChord = '';
              }
            }

            newBeats.add(
              MeasureBeat(
                barIndex: barIdx,
                beatIndex: beatIdx,
                chord: isChange ? chordText : '',
                timeText: '$mins:$secs',
                isContinue: false,
              ),
            );
          }

          updatedMeasures.add(
            MeasureRow(barNumber: oldRow.barNumber, beats: newBeats),
          );
        }

        final nativeResult = ApplyMeasureChordsResult(
          updatedMeasures: updatedMeasures,
          updatedMarkedBeats: updatedMarkedBeats,
          totalChordChanges: totalChanges,
        );

        state = state.copyWith(
          measures: nativeResult.updatedMeasures,
          markedBeats: nativeResult.updatedMarkedBeats,
        );
        return nativeResult;
      }
    }

    final command = ApplyMeasureChordsFromAudioCommand(
      measures: state.measures,
      chords: report.chords,
      bpm: report.bpm.toDouble(),
      startOffset: state.audioStartOffset,
      notation: state.notation,
    );

    if (!command.canExecute()) return null;

    _gridHistory.saveSnapshot(
      measures: state.measures,
      markedBeats: state.markedBeats,
      yellowDecisionBeats: state.yellowDecisionBeats,
    );

    final result = command.execute();

    state = state.copyWith(
      measures: result.updatedMeasures,
      markedBeats: result.updatedMarkedBeats,
    );

    return result;
  }

  /// Aplica los acordes detectados escribiéndolos únicamente en el beat exacto donde cambia el acorde,
  /// dejando en blanco los beats posteriores donde se mantiene sonando.
  void applyChordsToMeasures(List<DetectedChordSegment> chords) {
    if (chords.isEmpty) return;

    final report = state.audioReport;
    final effectiveBpm = (report?.effectiveBpm ?? state.manualMetronomeBpm)
        .clamp(30.0, 300.0);
    final secondsPerBeat = 60.0 / effectiveBpm;
    final offset = state.effectiveAudioStartOffset;

    final duration = report?.duration ?? chords.last.endTime;
    final effectiveDuration = math.max(0.0, duration - offset);
    final totalBeats = (effectiveDuration / secondsPerBeat).ceil();
    final totalBars = ((totalBeats + 3) ~/ 4).clamp(8, 500);

    // Si existe caché nativo de compases en Rust, usar la evaluación exacta de Viterbi por beat
    final analyzer = _analyzer;
    if (analyzer is BeatAlignedAudioAnalyzer && report != null) {
      final beatChords = analyzer.detectBeatChordsCached(
        bpm: effectiveBpm,
        startOffset: offset,
        beatsPerBar: 4,
      );
      if (beatChords != null && beatChords.isNotEmpty) {
        _gridHistory.saveSnapshot(
          measures: state.measures,
          markedBeats: state.markedBeats,
          yellowDecisionBeats: state.yellowDecisionBeats,
        );
        final newMarked = <int>{};
        var prevSym = '';
        final updatedMeasures = List.generate(totalBars, (barIdx) {
          final beats = List.generate(4, (beatIdx) {
            final flatIdx = barIdx * 4 + beatIdx;
            final beatTime = offset + flatIdx * secondsPerBeat;
            var cellChord = '';
            if (flatIdx < beatChords.length) {
              final bc = beatChords[flatIdx];
              if (bc.isChordChange &&
                  bc.quality != 'nc' &&
                  bc.chordSymbol != 'N.C.' &&
                  bc.chordSymbol.isNotEmpty) {
                if (bc.chordSymbol != prevSym) {
                  cellChord = bc.chordSymbol;
                  prevSym = bc.chordSymbol;
                  newMarked.add(flatIdx);
                }
              } else if (bc.quality == 'nc') {
                prevSym = '';
              }
            }
            return MeasureBeat(
              barIndex: barIdx,
              beatIndex: beatIdx,
              chord: cellChord,
              timeText: formatBeatTime(beatTime),
              startTime: beatTime,
              endTime: beatTime + secondsPerBeat,
              isContinue: false,
            );
          });
          return MeasureRow(barNumber: barIdx + 1, beats: beats);
        });

        state = state.copyWith(
          measures: updatedMeasures,
          markedBeats: newMarked,
        );
        return;
      }
    }

    _gridHistory.saveSnapshot(
      measures: state.measures,
      markedBeats: state.markedBeats,
      yellowDecisionBeats: state.yellowDecisionBeats,
    );

    final newMarked = <int>{};
    var prevChord = '';
    final updatedMeasures = List.generate(totalBars, (barIdx) {
      final rawRow = buildMeasureRow(
        barIndex: barIdx,
        secondsPerBeat: secondsPerBeat,
        startOffset: offset,
        chords: chords,
        chordProbeBias: secondsPerBeat * 0.5,
        isContinue: false,
      );
      final sparseBeats = rawRow.beats.map((b) {
        final flatIdx = barIdx * 4 + b.beatIndex;
        final ch = b.chord.trim();
        if (ch.isEmpty || ch == 'N.C.') {
          prevChord = '';
          return b.copyWith(chord: '', isContinue: false);
        }
        if (ch != prevChord) {
          prevChord = ch;
          newMarked.add(flatIdx);
          return b.copyWith(chord: ch, isContinue: false);
        }
        return b.copyWith(chord: '', isContinue: false);
      }).toList();
      return MeasureRow(barNumber: rawRow.barNumber, beats: sparseBeats);
    });

    state = state.copyWith(measures: updatedMeasures, markedBeats: newMarked);
  }

  /// Genera en memoria la partitura `MusicXML 4.0` (melodía de acordeón + acordes en el beat)
  /// sin abrir diálogo de guardado, lista para renderizar en el visor de partituras.
  String? generateAudioMelodyMusicXml({required bool vocalSuppression}) {
    final report = state.audioReport;
    if (report == null) return null;

    final rawName = state.loadedAudioFileName ?? 'acordeon_transcripcion';
    final dotIdx = rawName.lastIndexOf('.');
    final baseTitle = dotIdx > 0 ? rawName.substring(0, dotIdx) : rawName;

    String? xmlContent;
    final analyzer = _analyzer;
    if (analyzer is ScoreTranscriberAudioAnalyzer) {
      xmlContent = analyzer.exportMelodyMusicXml(
        encodedBytes: _loadedAudioBytes,
        bpm: report.effectiveBpm,
        startOffset: state.audioStartOffset,
        tuningOffset: state.tuning1.offset + state.audioPitchSemitones,
        vocalSuppression: vocalSuppression,
        title: baseTitle,
      );
    }

    final rawXml =
        xmlContent ??
        _buildFallbackChordSheetMusicXml(
          title: baseTitle,
          report: report,
          startOffset: state.audioStartOffset,
        );
    return _applySelectedKeyAndTuningToMusicXml(rawXml, report: report);
  }

  /// Actualiza `<part-name>` y `<key>` (`fifths`/`mode`) en el MusicXML generado
  /// para reflejar siempre la tonalidad efectiva actual y la afinación seleccionada.
  String _applySelectedKeyAndTuningToMusicXml(
    String xml, {
    required AudioAnalysisReport report,
  }) {
    const majorFifths = [0, -5, 2, -3, 4, -1, 6, 1, -4, 3, -2, 5];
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
    final effectiveRootMod =
        ((report.keyResult.rootMod + state.audioPitchSemitones) % 12 + 12) % 12;
    final mode = report.keyResult.mode == 'minor' ? 'minor' : 'major';
    final fifths = mode == 'minor'
        ? majorFifths[(effectiveRootMod + 3) % 12]
        : majorFifths[effectiveRootMod];
    final keyLabel =
        '${latRoots[effectiveRootMod]} ${mode == 'minor' ? 'Menor' : 'Mayor'}';
    final partLabel = 'Acordeón · $keyLabel · ${state.tuning1.name}';

    var updated = xml.replaceAll(
      RegExp(r'<part-name>[\s\S]*?</part-name>'),
      '<part-name>$partLabel</part-name>',
    );
    updated = updated.replaceAll(
      RegExp(r'<key>[\s\S]*?</key>'),
      '<key><fifths>$fifths</fifths><mode>$mode</mode></key>',
    );
    return updated;
  }

  /// Abre un archivo `.musicxml` o `.xml` externo desde disco para visualizarlo en el visor de partituras.
  Future<String?> pickExternalMusicXmlFile() {
    return ref
        .read(fileStorageProvider)
        .pickTextFile(allowedExtensions: const ['musicxml', 'xml']);
  }

  /// Extrae la melodía del acordeón y los acordes en el beat hacia un archivo estándar `.musicxml`
  /// empleando el motor Rust (`vocalSuppression == false` para instrumental/solista, `true` para canción con voz).
  Future<String?> exportAudioMelodyMusicXml({
    required bool vocalSuppression,
    String? precomputedXml,
  }) async {
    final report = state.audioReport;
    if (report == null && precomputedXml == null) return null;

    final rawName = state.loadedAudioFileName ?? 'acordeon_transcripcion';
    final dotIdx = rawName.lastIndexOf('.');
    final baseTitle = dotIdx > 0 ? rawName.substring(0, dotIdx) : rawName;
    final modeSuffix = vocalSuppression ? 'voz_filtrada' : 'instrumental';
    final outFileName = '${baseTitle}_$modeSuffix.musicxml';

    final xmlContent =
        precomputedXml ??
        generateAudioMelodyMusicXml(vocalSuppression: vocalSuppression);
    if (xmlContent == null) return null;

    await ref
        .read(fileStorageProvider)
        .saveFile(fileName: outFileName, content: xmlContent);
    return xmlContent;
  }

  String _buildFallbackChordSheetMusicXml({
    required String title,
    required AudioAnalysisReport report,
    required double startOffset,
  }) {
    final safeTitle = title
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');
    final spb = 60.0 / report.effectiveBpm.clamp(30.0, 300.0);
    final totalBeats =
        ((report.duration - startOffset).clamp(2.0, 3600.0) / spb).ceil();
    final totalBars = ((totalBeats + 3) ~/ 4).clamp(1, 500);

    final buf = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="no"?>')
      ..writeln(
        '<!DOCTYPE score-partwise PUBLIC "-//Recordare//DTD MusicXML 4.0 Partwise//EN" "http://www.musicxml.org/dtds/partwise.dtd">',
      )
      ..writeln('<score-partwise version="4.0">')
      ..writeln('  <work><work-title>$safeTitle</work-title></work>')
      ..writeln(
        '  <part-list><score-part id="P1"><part-name>Acordeón (${state.tuning1.name})</part-name></score-part></part-list>',
      )
      ..writeln('  <part id="P1">');

    var prevSym = '';
    for (var bar = 0; bar < totalBars; bar++) {
      buf.writeln('    <measure number="${bar + 1}">');
      if (bar == 0) {
        buf.writeln(
          '      <attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>',
        );
      }
      for (var beat = 0; beat < 4; beat++) {
        final t = startOffset + (bar * 4 + beat) * spb + spb * 0.5;
        final ch = grid_metrics.findChordForTime(report.chords, t);
        if (ch.isNotEmpty && ch != 'N.C.' && ch != prevSym) {
          prevSym = ch;
          final rootStep = ch[0].toUpperCase();
          buf.writeln(
            '      <harmony><root><root-step>$rootStep</root-step></root><kind>major</kind></harmony>',
          );
        }
        buf.writeln(
          '      <note><rest/><duration>4</duration><voice>1</voice><type>quarter</type></note>',
        );
      }
      buf.writeln('    </measure>');
    }
    buf.writeln('  </part>\n</score-partwise>');
    return buf.toString();
  }

  // Controles Diapasón 1
  // Controles unificados de Diapasón (1 o 2)

  /// Expone el slice de estado por acordeón (A1/A2).
  AccordionPanelState panelFor(int accordionNumber) =>
      state.panelFor(accordionNumber);

  /// Actualiza el slice de estado de un acordeón (split por panel).
  /// Mantiene compatibilidad con el estado global legacy.
  void updatePanel(
    int accordionNumber,
    AccordionPanelState Function(AccordionPanelState) update,
  ) {
    final current = state.panelFor(accordionNumber);
    state = state.copyWithPanel(update(current));
  }

  /// Reemplaza el slice completo de un acordeón.
  void setPanel(AccordionPanelState panel) {
    state = state.copyWithPanel(panel);
  }

  void setTuning(int accordionNumber, TuningDefinition t) {
    final d = state.diapason(accordionNumber).copyWith(tuning: t);
    state = state.copyWithDiapason(accordionNumber, d);
    if (state.isSecondVoiceActive) _recalculateActiveSecondVoices();
  }

  void setBellows(int accordionNumber, BellowsMode m) {
    final d = state.diapason(accordionNumber).copyWith(bellows: m);
    state = state.copyWithDiapason(accordionNumber, d);
    if (state.detectorSelectedButtons.isNotEmpty) {
      _recalculateDetectedChord();
    }
    if (accordionNumber == 1 &&
        (state.isTransposeA2Active || state.isReplicaA2Active)) {
      state = state.copyWith(bellows2: m);
    }
    if (accordionNumber == 1 && state.isSecondVoiceActive) {
      if (state.activeSecondVoices.isNotEmpty) {
        _recalculateActiveSecondVoices();
      } else if (state.secondVoiceBellowsPreference ==
          SecondVoiceBellowsPreference.matchBellows) {
        state = state.copyWith(bellows2: m);
      }
    }
  }

  void toggleBass(int accordionNumber) {
    final d = state.diapason(accordionNumber);
    state = state.copyWithDiapason(
      accordionNumber,
      d.copyWith(isBassCollapsed: !d.isBassCollapsed),
    );
  }

  void toggleMirror(int accordionNumber) {
    final d = state.diapason(accordionNumber);
    state = state.copyWithDiapason(
      accordionNumber,
      d.copyWith(mirror: !d.mirror),
    );
  }

  void setVolume(int accordionNumber, double vol) {
    final clamped = vol.clamp(0.0, 1.0);
    final d = state.diapason(accordionNumber).copyWith(volume: clamped);
    state = state.copyWithDiapason(accordionNumber, d);
    _setPanelVolume(
      accordionNumber,
      d.isMuted ? 0.0 : clamped,
    );
    if (state.syncVolume) {
      final other = accordionNumber == 1 ? 2 : 1;
      final otherState = state.diapason(other).copyWith(volume: clamped);
      state = state.copyWithDiapason(
        other,
        otherState,
      );
      _setPanelVolume(
        other,
        otherState.isMuted ? 0.0 : clamped,
      );
    }
  }

  void toggleMute(int accordionNumber) {
    final d = state.diapason(accordionNumber);
    final next = d.copyWith(isMuted: !d.isMuted);
    state = state.copyWithDiapason(
      accordionNumber,
      next,
    );
    _setPanelVolume(
      accordionNumber,
      next.isMuted ? 0.0 : next.volume,
    );
  }

  void _setPanelVolume(int accordionNumber, double volume) {
    final engine = _audioBridge;
    if (engine is PanelAudioEngine) {
      engine.setPanelVolume(accordionNumber, volume);
    } else {
      engine.setVolume(volume);
    }
  }

  void _noteOnForPanel(
    int accordionNumber,
    int midiNote, {
    double velocity = 0.8,
  }) {
    final engine = _audioBridge;
    if (engine is PanelAudioEngine) {
      engine.noteOnForPanel(
        accordionNumber,
        midiNote,
        velocity: velocity,
      );
    } else {
      engine.noteOn(midiNote, velocity: velocity);
    }
  }

  void _noteOffForPanel(int accordionNumber, int midiNote) {
    final engine = _audioBridge;
    if (engine is PanelAudioEngine) {
      engine.noteOffForPanel(accordionNumber, midiNote);
    } else {
      engine.noteOff(midiNote);
    }
  }

  void _allNotesOffForPanel(int accordionNumber) {
    final engine = _audioBridge;
    if (engine is PanelAudioEngine) {
      engine.allNotesOffForPanel(accordionNumber);
    } else {
      engine.allNotesOff();
    }
  }

  // Controles Diapasón 1 (compatibilidad)
  void setTuning1(TuningDefinition t) => setTuning(1, t);
  void setBellows1(BellowsMode m) => setBellows(1, m);
  void toggleBass1() => toggleBass(1);
  void toggleMirror1() => toggleMirror(1);
  void setVolume1(double vol) => setVolume(1, vol);

  /// Volumen independiente de la sección Compás: controla la pista cargada y
  /// la intensidad de los acordes sintetizados que marca la cuadrícula.
  void setCompasVolume(double vol) {
    final clamped = vol.clamp(0.0, 1.0);
    state = state.copyWith(compasVolume: clamped);
    _audioPlayer.setVolume(clamped);
  }

  void toggleMute1() => toggleMute(1);

  // Controles Diapasón 2 (compatibilidad)
  void setTuning2(TuningDefinition t) => setTuning(2, t);
  void setBellows2(BellowsMode m) => setBellows(2, m);
  void toggleBass2() => toggleBass(2);
  void toggleMirror2() => toggleMirror(2);
  void setVolume2(double vol) => setVolume(2, vol);
  void toggleMute2() => toggleMute(2);
  void toggleSyncVolume() =>
      state = state.copyWith(syncVolume: !state.syncVolume);

  final Map<String, int> _transposedPressedMidis = {};

  /// Teclas `a2_` agregadas por réplica/traslación al presionar en A1.
  final Set<String> _transposedA2Keys = {};

  /// Mapa fuente(A1 buttonId) -> tecla A2 resaltada (traslación puede cambiar id).
  final Map<String, String> _transposedA2KeyBySource = {};

  TrebleButtonModel? _findTrebleButton(
    Map<String, List<TrebleButtonModel>> trebleData,
    String buttonId,
  ) {
    for (final row in trebleData.values) {
      for (final btn in row) {
        if (btn.id == buttonId) return btn;
      }
    }
    return null;
  }

  // Interacción táctil / audio
  void pressButton(String buttonId, int midiNote, {int? accordionNumber}) {
    if (state.detectorMode) {
      toggleDetectorButton(buttonId, midiNote);
      return;
    }
    final key = accordionNumber != null
        ? 'a${accordionNumber}_$buttonId'
        : buttonId;
    final next = Set<String>.from(state.activeButtons)..add(key);

    final nextSecondVoices = Map<String, SecondVoiceResolution>.from(
      state.activeSecondVoices,
    );
    SecondVoiceResolution? resolvedSecondVoice;
    TrebleButtonModel? nextLastSecondVoiceBtn;
    BellowsMode? syncedBellows2;

    if ((accordionNumber == null || accordionNumber == 1) &&
        state.isReplicaA2Active) {
      // Réplica: mismos botones físicos en A2; el sonido depende de la afinación de A2.
      final srcBtn1 = _findTrebleButton(state.trebleData1, buttonId);
      final dstBtn2 = _findTrebleButton(state.trebleData2, buttonId);
      final effectiveBellows = state.bellows1 == BellowsMode.both
          ? (srcBtn1?.pull == midiNote ? BellowsMode.pull : BellowsMode.push)
          : state.bellows1;
      syncedBellows2 = effectiveBellows;
      if (dstBtn2 != null) {
        final a2Key = 'a2_$buttonId';
        next.add(a2Key);
        _transposedA2Keys.add(a2Key);
        _transposedA2KeyBySource[buttonId] = a2Key;
        final candidateMidi2 = effectiveBellows == BellowsMode.pull
            ? dstBtn2.pull
            : dstBtn2.push;
        if (!state.isMuted2) {
          _transposedPressedMidis[buttonId] = candidateMidi2;
          _noteOnForPanel(2, candidateMidi2, velocity: 0.72);
        }
      }
    } else if ((accordionNumber == null || accordionNumber == 1) &&
        state.isTransposeA2Active) {
      // Traslación musical: misma nota (pitch class) adaptada a la afinación de A2.
      final srcBtn1 = _findTrebleButton(state.trebleData1, buttonId);
      final effectiveBellows = state.bellows1 == BellowsMode.both
          ? (srcBtn1?.pull == midiNote ? BellowsMode.pull : BellowsMode.push)
          : state.bellows1;
      syncedBellows2 = effectiveBellows;
      final mapped = AccordionNoteMapper.translateNote(
        sourceMidi: midiNote,
        sourceButtonId: buttonId,
        sourceTreble: state.trebleData1,
        targetTreble: state.trebleData2,
        preferredBellows: effectiveBellows,
      );
      if (mapped != null) {
        syncedBellows2 = mapped.bellows;
        final a2Key = 'a2_${mapped.buttonId}';
        next.add(a2Key);
        _transposedA2Keys.add(a2Key);
        _transposedA2KeyBySource[buttonId] = a2Key;
        if (!state.isMuted2) {
          final tm = mapped.midi;
          _transposedPressedMidis[buttonId] = tm;
          _noteOnForPanel(2, tm, velocity: 0.72);
        }
      }
    } else if ((accordionNumber == null || accordionNumber == 1) &&
        state.isSecondVoiceActive) {
      final srcBtn = _findTrebleButton(state.trebleData1, buttonId);
      if (srcBtn != null) {
        final previous = nextSecondVoices[buttonId];
        if (previous != null) {
          next.remove('a2_${previous.targetButton.id}');
          _noteOffForPanel(2, previous.targetMidi);
        }
        resolvedSecondVoice = SecondVoiceEngine.resolve(
          sourceButton: srcBtn,
          sourceBellows: state.bellows1,
          sourceMidi: midiNote,
          trebleData2: state.trebleData2,
          keyRootPc: state.effectiveSecondVoiceKeyRoot,
          intervalMode: state.secondVoiceIntervalMode,
          bellowsPreference: state.secondVoiceBellowsPreference,
          sameTuning: state.tuning1.offset == state.tuning2.offset,
          lastTargetButton: state.lastSecondVoiceButton,
        );
        if (resolvedSecondVoice != null) {
          nextSecondVoices[buttonId] = resolvedSecondVoice;
          next.add('a2_${resolvedSecondVoice.targetButton.id}');
          nextLastSecondVoiceBtn = resolvedSecondVoice.targetButton;
        }
      }
    }

    state = state.copyWith(
      activeButtons: next,
      activeSecondVoices: nextSecondVoices,
      lastSecondVoiceButton: nextLastSecondVoiceBtn,
      bellows2:
          syncedBellows2 ??
          resolvedSecondVoice?.targetBellows ??
          state.bellows2,
    );

    final isMuted = accordionNumber == 2 ? state.isMuted2 : state.isMuted1;
    if (!isMuted) {
      _noteOnForPanel(
        accordionNumber == 2 ? 2 : 1,
        midiNote,
        velocity: 0.8,
      );
    }
    if (resolvedSecondVoice != null && !state.isMuted2) {
      _noteOnForPanel(
        2,
        resolvedSecondVoice.targetMidi,
        velocity: 0.8,
      );
    }
  }

  void releaseButton(String buttonId, int midiNote, {int? accordionNumber}) {
    if (state.detectorMode) return;
    final key = accordionNumber != null
        ? 'a${accordionNumber}_$buttonId'
        : buttonId;
    final next = Set<String>.from(state.activeButtons)
      ..remove(key)
      ..remove(buttonId);

    final nextSecondVoices = Map<String, SecondVoiceResolution>.from(
      state.activeSecondVoices,
    );
    if ((accordionNumber == null || accordionNumber == 1) &&
        (state.isReplicaA2Active || state.isTransposeA2Active)) {
      final mappedKey = _transposedA2KeyBySource.remove(buttonId);
      final keyToRemove = mappedKey ?? 'a2_$buttonId';
      next.remove(keyToRemove);
      next.remove('a2_$buttonId');
      _transposedA2Keys.remove(keyToRemove);
      _transposedA2Keys.remove('a2_$buttonId');
      final transposedMidi2 = _transposedPressedMidis.remove(buttonId);
      if (transposedMidi2 != null) {
        _noteOffForPanel(2, transposedMidi2);
      }
      if (_transposedPressedMidis.isEmpty) {
        next.removeWhere((k) => _transposedA2Keys.contains(k));
        _transposedA2Keys.clear();
        _transposedA2KeyBySource.clear();
      }
    } else if ((accordionNumber == null || accordionNumber == 1) &&
        state.isSecondVoiceActive) {
      final active2nd = nextSecondVoices.remove(buttonId);
      if (active2nd != null) {
        final stillUsedByOther = nextSecondVoices.values.any(
          (r) => r.targetButton.id == active2nd.targetButton.id,
        );
        if (!stillUsedByOther) {
          next.remove('a2_${active2nd.targetButton.id}');
        }
        _noteOffForPanel(2, active2nd.targetMidi);
      }
    }

    state = state.copyWith(
      activeButtons: next,
      activeSecondVoices: nextSecondVoices,
    );
    _noteOffForPanel(accordionNumber == 2 ? 2 : 1, midiNote);
  }

  // Reproductor y Cuadrícula
  int? _lastPlayedBar;
  int? _lastPlayedBeat;
  String? _lastPlaybackDetectedChord;

  /// Convierte un símbolo de acorde textual en notas MIDI (octava 4, base 60=Do4)
  List<int> _chordSymbolToMidi(String chord) {
    final trimmed = chord.trim();
    if (trimmed.isEmpty) return [];

    final root = ChordCatalog.rootPitchClassForChordSymbol(trimmed);
    final pitchClasses = ChordCatalog.pitchClassesForChordSymbol(trimmed);
    if (root == null || pitchClasses.isEmpty) return [];

    final intervals =
        pitchClasses.map((pitchClass) => (pitchClass - root + 12) % 12).toList()
          ..sort();
    return intervals.map((interval) => 60 + root + interval).toList();
  }

  List<int> _currentBeatNotes = [];
  List<int> _currentBeatNotes2 = [];
  Timer? _beatChordReleaseTimer;
  Timer? _beatChordReleaseTimer2;
  double? _lastSyncedMetronomeBpm;
  double? _lastSyncedMetronomeOffset;

  void nextCompasVoicing(int totalVoicings, {int accordionNumber = 1}) {
    if (totalVoicings <= 1) return;
    final curr = state.compasVoicingIndexFor(accordionNumber);
    final nextIdx = (curr + 1) % totalVoicings;
    state = accordionNumber == 1 || state.isReplicaA2Active
        ? state.copyWith(compasVoicingIndex: nextIdx)
        : state.copyWith(compasVoicingIndex2: nextIdx);
  }

  void previousCompasVoicing(int totalVoicings, {int accordionNumber = 1}) {
    if (totalVoicings <= 1) return;
    final curr = state.compasVoicingIndexFor(accordionNumber);
    final prevIdx = (curr - 1 + totalVoicings) % totalVoicings;
    state = accordionNumber == 1 || state.isReplicaA2Active
        ? state.copyWith(compasVoicingIndex: prevIdx)
        : state.copyWith(compasVoicingIndex2: prevIdx);
  }

  void _playBeatChord(int barIndex, int beatIndex, {int accordionNumber = 1}) {
    final isA2 = accordionNumber == 2;
    final grid = state.compasGridFor(accordionNumber);
    if (isA2) {
      _beatChordReleaseTimer2?.cancel();
    } else {
      _beatChordReleaseTimer?.cancel();
    }
    final previousNotes = List<int>.from(
      isA2 ? _currentBeatNotes2 : _currentBeatNotes,
    );

    void silencePrevious() {
      for (final n in previousNotes) {
        _noteOffForPanel(accordionNumber, n);
      }
      if (isA2) {
        _currentBeatNotes2 = [];
      } else {
        _currentBeatNotes = [];
      }
    }

    if (barIndex < 0 || barIndex >= grid.measures.length) {
      silencePrevious();
      state = isA2
          ? state.copyWith(
              playingChordNotes2: const {},
              sustainedVisualChord2: '',
            )
          : state.copyWith(
              playingChordNotes: const {},
              sustainedVisualChord: '',
            );
      return;
    }
    final row = grid.measures[barIndex];
    if (beatIndex < 0 || beatIndex >= row.beats.length) {
      silencePrevious();
      state = isA2
          ? state.copyWith(
              playingChordNotes2: const {},
              sustainedVisualChord2: '',
            )
          : state.copyWith(
              playingChordNotes: const {},
              sustainedVisualChord: '',
            );
      return;
    }

    if (grid.mutedMeasures.contains(barIndex)) {
      silencePrevious();
      state = isA2
          ? state.copyWith(
              playingChordNotes2: const {},
              sustainedVisualChord2: '',
              compasVoicingIndex2: 0,
            )
          : state.copyWith(
              playingChordNotes: const {},
              sustainedVisualChord: '',
              compasVoicingIndex: 0,
            );
      return;
    }

    final beat = row.beats[beatIndex];
    final markedBeats = grid.selection.markedBeats;
    final isMarkedGate =
        markedBeats.isNotEmpty &&
        !markedBeats.contains(beatKey(barIndex, beatIndex));

    final explicitChord = beat.chord.trim();
    // Fallback armónico: si la casilla está vacía y el Compás va acoplado al
    // audio, suena el acorde detectado por el analizador en este instante.
    final coupledChord =
        (explicitChord.isEmpty &&
            state.isAudioCoupled &&
            !(isA2 && state.isIndependentA2Active) &&
            !isMarkedGate)
        ? _findChordForTime(
            state.audioReport?.chords ?? const [],
            state.currentAudioTime,
          )
        : '';
    final chord = explicitChord.isNotEmpty ? explicitChord : coupledChord;

    // Si es un beat vacío de prolongación y ya hay un acorde visualizado, mantener su visualización
    // y sonido sostenido sin volver a disparar audio hasta que aparezca un nuevo acorde.
    if (chord.isEmpty) {
      final sustained = isA2
          ? state.sustainedVisualChord2
          : state.sustainedVisualChord;
      if (sustained.isNotEmpty) {
        return;
      }
      silencePrevious();
      state = isA2
          ? state.copyWith(
              playingChordNotes2: const {},
              sustainedVisualChord2: '',
            )
          : state.copyWith(
              playingChordNotes: const {},
              sustainedVisualChord: '',
            );
      return;
    }

    if (chord == 'N.C.') {
      silencePrevious();
      state = isA2
          ? state.copyWith(
              playingChordNotes2: const {},
              sustainedVisualChord2: '',
              compasVoicingIndex2: 0,
            )
          : state.copyWith(
              playingChordNotes: const {},
              sustainedVisualChord: '',
              compasVoicingIndex: 0,
            );
      return;
    }

    if (isMarkedGate && explicitChord.isNotEmpty) {
      return;
    }

    final notes = _chordSymbolToMidi(chord);
    final velocity = (0.65 * state.compasVolume).clamp(0.0, 1.0);
    final isMuted = state.diapason(accordionNumber).isMuted;
    final sustained = isA2
        ? state.sustainedVisualChord2
        : state.sustainedVisualChord;
    final isNewChord = chord != sustained;

    // Cambio de acorde inmediato y preciso (0 ms de retardo)
    silencePrevious();
    if (!isMuted) {
      for (final n in notes) {
        _noteOnForPanel(accordionNumber, n, velocity: velocity);
      }
    }
    if (isA2) {
      _currentBeatNotes2 = notes;
      state = state.copyWith(
        playingChordNotes2: notes.toSet(),
        sustainedVisualChord2: chord,
        compasVoicingIndex2: isNewChord ? 0 : state.compasVoicingIndex2,
        bellows2: beat.bellows,
      );
    } else {
      _currentBeatNotes = notes;
      state = state.copyWith(
        playingChordNotes: notes.toSet(),
        sustainedVisualChord: chord,
        compasVoicingIndex: isNewChord ? 0 : state.compasVoicingIndex,
        bellows1: beat.bellows,
      );
    }
  }

  /// Inicia o pausa el archivo aunque no exista análisis armónico.
  ///
  /// {P}: existe un archivo cargado o el Compás puede funcionar con su metrónomo.
  /// {Q}: el transporte se reproduce; `isAudioCoupled` solo decide si el reloj
  /// del Compás sigue la posición del archivo o avanza de manera independiente.
  void togglePlayAudio({bool syncPartner = true}) {
    final nextPlaying = !state.isPlayingAudio;
    _playbackTimer?.cancel();

    if (!nextPlaying) {
      // Al pausar: pausar la pista y apagar notas activas (ambos acordeones)
      state = state.copyWith(
        isPlayingAudio: false,
        playingChordNotes: const {},
        playingChordNotes2: const {},
        sustainedVisualChord: '',
        sustainedVisualChord2: '',
      );
      _audioPlayer.pause();
      if (syncPartner && state.isDualAudioSynced && state.isPlayingAudio2) {
        toggleAudio2PlayPause(syncPartner: false);
      }
      for (final n in _currentBeatNotes) {
        _noteOffForPanel(1, n);
      }
      for (final n in _currentBeatNotes2) {
        _noteOffForPanel(2, n);
      }
      _currentBeatNotes = [];
      _currentBeatNotes2 = [];
      _audioBridge.noteOff(84);
      _audioBridge.noteOff(76);
      _stopMainMetronome();
      if (AcordeonEngineFFI.instance.isAvailable) {
        AcordeonEngineFFI.instance.setMetronome(
          active: false,
          bpm: _standaloneMetronomeBpm,
          volume: state.metronomeVolume,
        );
      }
      _syncStandaloneMetronome();
      return;
    }

    _stopMainMetronome();
    _stopStandaloneMetronome();
    _fixedChordTimer?.cancel();
    _fixedChordTimer = null;
    state = state.copyWith(
      isPlayingAudio: true,
      isFreeChordFixed: false,
      isFreeChordBeingEdited: false,
      isManualBeatSelection: false,
    );
    _lastPlayedBar = null;
    _lastPlayedBeat = null;
    _lastPlaybackRhythmPosition = 0;
    final startingPattern = state.selectedBassRhythmPattern;
    if (startingPattern != null &&
        state.isBassBpmSyncedWithCompas &&
        state.isBassMetronomeActive) {
      _playBassRhythmHitsBetween(0, 0, startingPattern, includeStart: true);
    }

    // El archivo siempre se reproduce si está cargado; el acoplamiento solo
    // decide si su posición gobierna también el compás.
    if (_audioPlayer.isLoaded) {
      _audioPlayer.seek(state.currentAudioTime);
      _audioPlayer.play();
    } else {
      _audioPlayer.pause();
    }
    if (syncPartner &&
        state.isDualAudioSynced &&
        _audioPlayer2.isLoaded &&
        !state.isPlayingAudio2) {
      state = state.copyWith(currentAudioTime2: state.currentAudioTime);
      toggleAudio2PlayPause(syncPartner: false);
    }
    if (state.isAudioCoupled) {
      state = state.copyWith(currentCompasTime: state.currentAudioTime);
    }

    final bpm =
        state.audioReport?.bpm.toDouble() ??
        state.selectedBassRhythmPattern?.quarterNotesPerMinute ??
        120.0;
    final rhythmClockStep = _rhythmClockStep(state.selectedBassRhythmPattern);
    final timerQuarterStep = math.min(0.5, rhythmClockStep);
    final intervalMs = ((60.0 / bpm * timerQuarterStep) * 1000).round().clamp(
      50,
      1000,
    );

    _playbackTimer = Timer.periodic(Duration(milliseconds: intervalMs), (
      timer,
    ) {
      if (!state.isPlayingAudio) {
        timer.cancel();
        return;
      }

      final fileLoaded = _audioPlayer.isLoaded;
      final fileDrivesCompas = fileLoaded && state.isAudioCoupled;
      final audioDur = _audioPlayer.durationSeconds;
      final totalDur = fileLoaded && audioDur > 0
          ? audioDur
          : (state.totalAudioDuration > 0 ? state.totalAudioDuration : 16.0);

      // Si la pista terminó (y ya avanzó más allá del inicio > 0.5s), detener y volver al inicio.
      if (fileLoaded &&
          _audioPlayer.positionSeconds > 0.5 &&
          _audioPlayer.positionSeconds >= totalDur - 0.1) {
        timer.cancel();
        _audioPlayer.stop();
        _allNotesOffForPanel(1);
        _currentBeatNotes = [];
        state = state.copyWith(
          isPlayingAudio: false,
          currentAudioTime: 0.0,
          currentCompasTime: 0.0,
          selectedBarIndex: 0,
          selectedBeatIndex: 0,
          playingChordNotes: const {},
        );
        _syncStandaloneMetronome();
        return;
      }

      final nextAudioTime = fileLoaded
          ? _audioPlayer.positionSeconds
          : state.currentAudioTime + (intervalMs / 1000.0);
      var wrappedAudioTime = !fileLoaded && nextAudioTime >= totalDur
          ? 0.0
          : nextAudioTime;
      var nextCompasTime = fileDrivesCompas
          ? wrappedAudioTime
          : state.compasTime + (intervalMs / 1000.0);
      final compasDuration = state.measures.length * 4 * (60.0 / bpm);
      var wrappedCompasTime =
          !fileDrivesCompas && nextCompasTime >= compasDuration
          ? 0.0
          : nextCompasTime;

      // Bucle A-B: si está activo y el cabezal alcanza B, regresar a A de forma continua.
      final loopA = state.loopStartSec;
      final loopB = state.loopEndSec;
      if (state.isLoopAbEnabled &&
          loopA != null &&
          loopB != null &&
          loopB > loopA + 0.05) {
        final activePos = fileDrivesCompas
            ? wrappedAudioTime
            : wrappedCompasTime;
        if (activePos >= loopB) {
          final clampedA = loopA.clamp(0.0, totalDur);
          if (fileLoaded) {
            _audioPlayer.seek(clampedA);
          }
          wrappedAudioTime = clampedA;
          wrappedCompasTime = clampedA;
          _lastPlayedBar = null;
          _lastPlayedBeat = null;
          _lastPlaybackDetectedChord = null;
        }
      }

      final beatDuration = 60.0 / bpm;
      final effectiveOffset = state.effectiveAudioStartOffset;
      final effectiveTime = math.max(0.0, wrappedCompasTime - effectiveOffset);
      final totalBeats = (effectiveTime / beatDuration).floor();
      final currentBar = wrappedCompasTime >= effectiveOffset
          ? (totalBeats ~/ 4) %
                (state.measures.isNotEmpty ? state.measures.length : 8)
          : 0;
      final currentBeat = wrappedCompasTime >= effectiveOffset
          ? totalBeats % 4
          : 0;

      state = state.copyWith(
        currentAudioTime: wrappedAudioTime,
        currentCompasTime: wrappedCompasTime,
        totalAudioDuration: audioDur > 0 ? audioDur : null,
        selectedBarIndex: currentBar,
        selectedBeatIndex: currentBeat,
        isManualBeatSelection: false,
      );

      // Variación dinámica del beat del metrónomo si el BPM/offset del audio cambia
      if (state.isAudioMetronomeAutoSync &&
          state.isMetronomeActive &&
          AcordeonEngineFFI.instance.isAvailable) {
        final targetBpm =
            state.audioReport?.effectiveBpm ?? state.manualMetronomeBpm;
        if (_lastSyncedMetronomeBpm == null ||
            (_lastSyncedMetronomeBpm! - targetBpm).abs() > 0.005 ||
            _lastSyncedMetronomeOffset == null ||
            (_lastSyncedMetronomeOffset! - effectiveOffset).abs() > 0.001) {
          _lastSyncedMetronomeBpm = targetBpm;
          _lastSyncedMetronomeOffset = effectiveOffset;
          AcordeonEngineFFI.instance.setMetronomeOffset(effectiveOffset);
          AcordeonEngineFFI.instance.setMetronome(
            active: true,
            bpm: targetBpm,
            volume: state.metronomeVolume,
          );
        }
      }

      // Detección automática en reproducción: ÚNICAMENTE cuando ocurre una transición armónica
      if (state.isAudioCoupled && state.isPlaybackAutoChordDetectEnabled) {
        _checkPlaybackAutoChordChange(wrappedAudioTime);
      }

      // Reproducir acorde al entrar en un nuevo beat
      if (currentBar != _lastPlayedBar || currentBeat != _lastPlayedBeat) {
        _lastPlayedBar = currentBar;
        _lastPlayedBeat = currentBeat;
        // A1 usa selección global de compás.
        if (!state.isMuted1) {
          _playBeatChord(currentBar, currentBeat, accordionNumber: 1);
        }
        // A2: en independencia usa su propia selección; en modos enlazados sigue al compás.
        final a2Bar = state.isIndependentA2Active
            ? (state.selectedBarIndex2 ?? currentBar)
            : currentBar;
        final a2Beat = state.isIndependentA2Active
            ? (state.selectedBeatIndex2 ?? currentBeat)
            : currentBeat;
        if (!state.isMuted2 &&
            (state.isIndependentA2Active ||
                state.isA2LinkedToA1 ||
                state.isDualAudioSynced ||
                state.showDiapason2)) {
          _playBeatChord(a2Bar, a2Beat, accordionNumber: 2);
        }
        if (state.isMetronomeActive &&
            !AcordeonEngineFFI.instance.isAvailable) {
          final beatsPerBar = state.measures.isNotEmpty
              ? state.measures.first.beats.length
              : 4;
          playMetronomeTick(currentBeat, beatsPerMeasure: beatsPerBar);
        }
      }
      if (state.selectedBassRhythmPattern != null &&
          state.isBassBpmSyncedWithCompas &&
          state.isBassMetronomeActive) {
        final pattern = state.selectedBassRhythmPattern!;
        final currentRhythmPosition = effectiveTime * bpm / 60.0;
        final previousRhythmPosition =
            _lastPlaybackRhythmPosition ?? currentRhythmPosition;
        if (currentRhythmPosition < previousRhythmPosition) {
          _playBassRhythmHitsBetween(
            0,
            currentRhythmPosition,
            pattern,
            includeStart: true,
          );
        } else {
          _playBassRhythmHitsBetween(
            previousRhythmPosition,
            currentRhythmPosition,
            pattern,
          );
        }
        _lastPlaybackRhythmPosition = currentRhythmPosition;
      }
    });
  }

  void stopAudio({bool syncPartner = true}) {
    _playbackTimer?.cancel();
    _audioPlayer.stop();
    if (syncPartner && state.isDualAudioSynced) {
      stopAudio2(syncPartner: false);
    }
    _currentBeatNotes = [];
    _audioBridge.noteOff(84);
    _audioBridge.noteOff(76);
    _stopActiveBassNotes();
    _lastPlaybackDetectedChord = null;
    state = state.copyWith(
      isPlayingAudio: false,
      currentAudioTime: 0.0,
      currentCompasTime: 0.0,
      selectedBarIndex: 0,
      selectedBeatIndex: 0,
      playingChordNotes: const {},
    );
    _allNotesOffForPanel(1);
    _syncStandaloneMetronome();
  }

  /// Inicia reproducción solo si está pausada.
  void playAudio() {
    if (!state.isPlayingAudio) {
      togglePlayAudio();
    }
  }

  /// Pausa reproducción solo si está reproduciéndose.
  void pauseAudio() {
    if (state.isPlayingAudio) {
      togglePlayAudio();
    }
  }

  /// Retrocede exactamente [seconds] segundos (por defecto 5s), haciendo clamp a 0.0s.
  void rewindAudioSeconds([double seconds = 5.0]) {
    final current = state.isAudioCoupled
        ? state.currentAudioTime
        : state.compasTime;
    final target = math.max(0.0, current - seconds);
    if (state.isAudioCoupled) {
      seekAudio(target);
    } else {
      _seekCompas(target);
    }
  }

  /// Fija el punto inicial A del bucle sobre la línea de tiempo.
  void setLoopPointA(double timeSec) {
    final clamped = math.max(0.0, timeSec);
    final currentB = state.loopEndSec;
    final nextB = (currentB != null && currentB <= clamped) ? null : currentB;
    state = state.copyWith(
      transport: state.transport.copyWith(
        loopStartSec: clamped,
        loopEndSec: nextB,
        isLoopAbEnabled: nextB != null
            ? state.transport.isLoopAbEnabled
            : false,
      ),
    );
  }

  /// Fija el punto final B del bucle sobre la línea de tiempo.
  void setLoopPointB(double timeSec) {
    final clamped = math.max(0.0, timeSec);
    final currentA = state.loopStartSec ?? 0.0;
    if (clamped <= currentA + 0.05) {
      // Si B queda antes que A, intercambiamos para mantener A < B
      state = state.copyWith(
        transport: state.transport.copyWith(
          loopStartSec: clamped,
          loopEndSec: currentA > clamped + 0.05 ? currentA : null,
        ),
      );
      return;
    }
    state = state.copyWith(
      transport: state.transport.copyWith(
        loopStartSec: state.loopStartSec ?? 0.0,
        loopEndSec: clamped,
      ),
    );
  }

  /// Activa o desactiva la repetición continua del intervalo A-B.
  void toggleLoopAb() {
    if (!state.hasValidLoopAb) return;
    final nextEnabled = !state.isLoopAbEnabled;
    state = state.copyWith(
      transport: state.transport.copyWith(isLoopAbEnabled: nextEnabled),
    );
    if (nextEnabled && state.isPlayingAudio && state.loopStartSec != null) {
      final pos = state.isAudioCoupled
          ? state.currentAudioTime
          : state.compasTime;
      if (pos < state.loopStartSec! || pos >= state.loopEndSec!) {
        seekAudio(state.loopStartSec!);
      }
    }
  }

  /// Limpia el intervalo de bucle A-B.
  void clearLoopAb() {
    state = state.copyWith(
      transport: state.transport.copyWith(clearLoopAb: true),
    );
  }

  /// Actualiza el acorde y el fuelle exacto de un cuadro de compás en una sola operación.
  void updateBeatChordAndBellows({
    required int barIndex,
    required int beatIndex,
    required String chord,
    required BellowsMode bellows,
  }) {
    if (barIndex < 0 || barIndex >= state.measures.length) return;
    final row = state.measures[barIndex];
    if (beatIndex < 0 || beatIndex >= row.beats.length) return;

    saveGridSnapshot();
    final updatedBeats = List<MeasureBeat>.from(row.beats);
    updatedBeats[beatIndex] = updatedBeats[beatIndex].copyWith(
      chord: chord.trim(),
      bellows: bellows,
    );
    final updatedMeasures = List<MeasureRow>.from(state.measures);
    updatedMeasures[barIndex] = MeasureRow(
      barNumber: row.barNumber,
      beats: updatedBeats,
    );

    final chordSelection = ChordCatalog.constructorSelectionForSymbol(chord);
    final shouldSyncConstructor =
        !state.isFreeChordBeingEdited && chordSelection != null;

    final nextMarked = _syncMarkedBeatOnChordEdit(
      state.markedBeats,
      barIndex,
      beatIndex,
      chord,
    );

    state = state.copyWith(
      measures: updatedMeasures,
      markedBeats: nextMarked,
      selectedBarIndex: barIndex,
      selectedBeatIndex: beatIndex,
      bellows1: bellows,
      canUndoGrid: _gridHistory.canUndo,
      canRedoGrid: _gridHistory.canRedo,
      freeChordRoot: shouldSyncConstructor
          ? chordSelection.root
          : state.freeChordRoot,
      freeChordType: shouldSyncConstructor
          ? chordSelection.type
          : state.freeChordType,
      freeChordFourth: shouldSyncConstructor
          ? chordSelection.extension
          : state.freeChordFourth,
      freeChordBass: shouldSyncConstructor
          ? chordSelection.bass
          : state.freeChordBass,
      freeChordScaleHarmonicMode: shouldSyncConstructor
          ? chordSelection.structure
          : state.freeChordScaleHarmonicMode,
    );
    _persistMeasuresState();
  }

  /// Optimiza y detecta acordes exclusivamente dentro del rango `[startSec, endSec]`
  /// y actualiza los cuadros de compás correspondientes en esa posición.
  Future<int> optimizeChordsInInterval(double startSec, double endSec) async {
    if (endSec <= startSec + 0.05 || state.measures.isEmpty) return 0;

    final bpm = (state.audioReport?.effectiveBpm ?? state.manualMetronomeBpm)
        .clamp(30.0, 300.0);
    final spb = 60.0 / bpm;
    final firstOffset = state.effectiveAudioStartOffset;

    final bytes = _loadedAudioBytes;
    List<DetectedChordSegment> localSegments = const [];

    if (bytes != null && bytes.isNotEmpty) {
      Float32List samples;
      double sampleRate = 44100.0;
      final decoded = await createAudioDecoder().decode(bytes);
      if (decoded != null && decoded.samples.isNotEmpty) {
        samples = decoded.samples;
        sampleRate = decoded.sampleRate;
      } else {
        samples = const StandardPcmDecoder().decodePcmOrSimulate(bytes);
      }

      if (samples.isNotEmpty) {
        final sIdx = (startSec * sampleRate).floor().clamp(
          0,
          samples.length - 1,
        );
        final eIdx = (endSec * sampleRate).ceil().clamp(
          sIdx + 1,
          samples.length,
        );
        final slice = Float32List.sublistView(samples, sIdx, eIdx);

        const windowSize = 4096;
        const hopSize = 1024; // Alta resolución temporal para segmento acotado
        if (slice.length >= windowSize) {
          const fft = FftProcessor();
          const chroma = ChromaExtractor();
          const segmenter = HarmonicChordSegmenter();
          final filterbank = chroma.buildFilterbank(windowSize, sampleRate);
          final hann = fft.generateHannWindow(windowSize);

          final totalFrames = math.max(
            1,
            (slice.length - windowSize) ~/ hopSize,
          );
          final rawComb = <List<double>>[];
          final rawBass = <List<double>>[];
          final rawHarm = <List<double>>[];
          final real = Float32List(windowSize);
          final imag = Float32List(windowSize);

          for (var f = 0; f < totalFrames; f++) {
            final off = f * hopSize;
            for (var i = 0; i < windowSize; i++) {
              final idx = off + i;
              real[i] = (idx < slice.length ? slice[idx] : 0.0) * hann[i];
              imag[i] = 0.0;
            }
            fft.fftRadix2(real, imag);
            final fb = List<double>.filled(12, 0.0);
            final fh = List<double>.filled(12, 0.0);
            final fc = List<double>.filled(12, 0.0);
            chroma.processChromaFrame(real, imag, filterbank, fb, fh, fc);
            rawComb.add(fc);
            rawBass.add(fb);
            rawHarm.add(fh);
          }

          final key =
              state.audioReport?.mainKey ??
              KeyDetectionResult(
                rootMod: state.tuning1.offset % 12,
                mode: 'major',
                keyNameLat: state.tuning1.name,
                keyNameAle: state.tuning1.name,
                correlation: 1.0,
                recommendedTuning: state.tuning1.name,
                recommendedOffset: state.tuning1.offset,
                recommendedRow: 'Medio',
              );

          localSegments = segmenter
              .segmentChords(
                rawComb,
                rawBass,
                rawHarm,
                hopSize,
                sampleRate,
                key,
              )
              .map(
                (seg) => DetectedChordSegment(
                  startTime: startSec + seg.startTime,
                  endTime: startSec + seg.endTime,
                  rootMod: seg.rootMod,
                  quality: seg.quality,
                  chordName: seg.chordName,
                  chordSymbol: seg.chordSymbol,
                  noteMods: seg.noteMods,
                  playbackMidis: seg.playbackMidis,
                  confidence: seg.confidence,
                ),
              )
              .toList();
        }
      }
    }

    // Respaldo si el segmento era muy corto o no había bytes cargados: usar el reporte existente en ese rango
    if (localSegments.isEmpty && state.audioReport != null) {
      localSegments = state.audioReport!.chords
          .where((c) => c.endTime >= startSec && c.startTime <= endSec)
          .toList();
    }
    if (localSegments.isEmpty) return 0;

    saveGridSnapshot();
    final updatedMeasures = List<MeasureRow>.from(state.measures);
    var updatedCount = 0;
    String prevSymbol = '';

    for (var bIdx = 0; bIdx < updatedMeasures.length; bIdx++) {
      final row = updatedMeasures[bIdx];
      var rowChanged = false;
      final newBeats = List<MeasureBeat>.from(row.beats);

      for (var sIdx = 0; sIdx < 4; sIdx++) {
        final beatStart = firstOffset + (bIdx * 4 + sIdx) * spb;
        final beatMid = beatStart + spb * 0.5;
        if (beatMid < startSec || beatMid > endSec) continue;

        final match = localSegments.firstWhere(
          (seg) => beatMid >= seg.startTime && beatMid <= seg.endTime,
          orElse: () => localSegments.first,
        );
        final sym = match.chordSymbol.trim();
        if (sym.isEmpty || sym == 'N.C.') continue;
        final formatted = ChordCatalog.formatChordForNotation(
          sym,
          state.notation,
        );
        final nextChord = formatted == prevSymbol ? '' : formatted;
        prevSymbol = formatted;
        newBeats[sIdx] = newBeats[sIdx].copyWith(chord: nextChord);
        rowChanged = true;
        if (nextChord.isNotEmpty) updatedCount++;
      }

      if (rowChanged) {
        updatedMeasures[bIdx] = MeasureRow(
          barNumber: row.barNumber,
          beats: newBeats,
        );
      }
    }

    if (updatedCount > 0) {
      final nextMarked = Set<int>.from(state.markedBeats);
      if (nextMarked.isNotEmpty) {
        for (var bIdx = 0; bIdx < updatedMeasures.length; bIdx++) {
          for (var sIdx = 0; sIdx < 4; sIdx++) {
            final beatMid = firstOffset + (bIdx * 4 + sIdx) * spb + spb * 0.5;
            if (beatMid < startSec || beatMid > endSec) continue;
            if (updatedMeasures[bIdx].beats[sIdx].chord.trim().isNotEmpty) {
              nextMarked.add(beatKey(bIdx, sIdx));
            }
          }
        }
      }
      state = state.copyWith(
        measures: updatedMeasures,
        markedBeats: nextMarked,
        canUndoGrid: _gridHistory.canUndo,
        canRedoGrid: _gridHistory.canRedo,
      );
      _persistMeasuresState();
    }
    return updatedCount;
  }

  // ─── Escaneo completo de acordes (banda del Centro de Audio) ────────────────

  /// Escanea **toda** la pista cargada, detecta los acordes con el mismo
  /// pipeline de análisis (Rust/Fallback Dart) y los vuelca en la cuadrícula de
  /// compases, además de dejar el reporte disponible para el modo auto-acorde.
  ///
  /// Tripla de Hoare:
  /// - {P}: hay una pista cargada (`_loadedAudioBytes != null`) y no hay un
  ///   análisis en curso.
  /// - {C}: se ejecuta `analyzeAudio` sobre todos los bytes y luego
  ///   `applyChordsToMeasures` con los segmentos detectados.
  /// - {Q}: `audioReport != null`, `isScanningChords == false` y la cuadrícula
  ///   contiene los acordes detectados (marcados para resaltado).
  Future<AudioLoadResult> scanAllChords() async {
    final bytes = _loadedAudioBytes;
    final fileName = state.loadedAudioFileName;
    if (bytes == null || fileName == null) {
      return const AudioLoadFailure('Primero carga un archivo de audio.');
    }
    if (state.isAnalyzingAudio || state.isScanningChords) {
      return const AudioLoadFailure('Ya hay un análisis de audio en curso.');
    }

    final previousReport = state.audioReport;
    state = state.copyWith(isScanningChords: true, isAnalyzingAudio: true);
    try {
      final report = await _analyzer.analyzeAudio(bytes, fileName);
      final playerDuration = state.totalAudioDuration;
      final effectiveDuration =
          (playerDuration > report.duration && report.duration <= 15.0)
          ? playerDuration
          : report.duration;

      final mergedReport = AudioAnalysisReport(
        duration: effectiveDuration,
        bpm: report.bpm,
        bpmExact: report.bpmExact,
        firstBeatOffset: report.firstBeatOffset,
        mainKey: report.keyResult,
        chords: report.chords,
      );

      state = state.copyWith(
        isScanningChords: false,
        isAnalyzingAudio: false,
        audioReport: mergedReport,
        totalAudioDuration: effectiveDuration,
        audioStartOffset: report.firstBeatOffset,
        beatNudgeOffset: 0.0,
        currentAudioTime: 0.0,
        currentCompasTime: 0.0,
      );
      applyDetectedTuning(mergedReport.keyResult);
      generateMeasuresForAudio(
        durationSeconds: effectiveDuration,
        bpm: mergedReport.bpm,
        startOffset: report.firstBeatOffset,
      );

      // Aplica todos los acordes detectados de una sola vez a la cuadrícula.
      _lastPlaybackDetectedChord = null;
      applyChordsToMeasures(mergedReport.chords);
      state = state.copyWith(
        isScanAllActive: true,
        scannedChordCount: mergedReport.chords.length,
      );
      _syncMainMetronome();

      ensure(
        'scanAllChords',
        'el escaneo termina sin estados pendientes',
        !state.isScanningChords && !state.isAnalyzingAudio,
      );
      return AudioAnalysisSuccess(mergedReport, fileName);
    } catch (e) {
      state = state.copyWith(
        isScanningChords: false,
        isAnalyzingAudio: false,
        audioReport: previousReport,
      );
      return AudioLoadFailure('Error al escanear acordes: $e');
    }
  }

  /// Activa/desactiva la detección automática de acordes al cargar/emitir audio.
  /// Cuando se desactiva, borra los resultados del escaneo automático anterior.
  Future<AudioLoadResult> toggleAutoChordScanOnLoad() async {
    final next = !state.isAutoChordScanOnLoadEnabled;
    if (!next) {
      state = state.copyWith(isAutoChordScanOnLoadEnabled: false);
      if (state.isScanAllActive || state.scannedChordCount > 0) {
        clearScannedChords();
      }
      return const AudioLoadCancelled();
    }
    state = state.copyWith(isAutoChordScanOnLoadEnabled: true);
    if (_loadedAudioBytes != null &&
        !state.isScanAllActive &&
        !state.isScanningChords) {
      return scanAllChords();
    }
    return const AudioLoadCancelled();
  }

  /// Toggle de "Escanear todo":
  /// - {P}: `hasAudio` (pista cargada) y sin escaneo en curso.
  /// - {C}: si estaba activo → borra los acordes escaneados y se desactiva;
  ///   si estaba inactivo → escanea la pista completa y se activa.
  /// - {Q}: `isScanAllActive` refleja la acción; al desactivar no quedan
  ///   acordes escaneados en la cuadrícula (`scannedChordCount == 0`).
  Future<AudioLoadResult> toggleScanAll() async {
    if (state.isScanAllActive) {
      clearScannedChords();
      return const AudioLoadCancelled();
    }
    return scanAllChords();
  }

  /// Borra todo el resultado del escaneo: reporte de análisis, acordes
  /// volcados en la cuadrícula y marcas, y desactiva el modo escaneo.
  ///
  /// {P}: True (idempotente; puede invocarse sin resultados).
  /// {Q}: `measures[*].chord == ''`, `markedBeats == {}`, `audioReport == null`,
  /// `isScanAllActive == false`, `isScanningChords == false`.
  void clearScannedChords() {
    _lastPlaybackDetectedChord = null;
    if (state.measures.isNotEmpty) {
      saveGridSnapshot();
      final cleared = state.measures
          .map(
            (row) => MeasureRow(
              barNumber: row.barNumber,
              beats: row.beats
                  .map(
                    (b) => b.chord.trim().isEmpty ? b : b.copyWith(chord: ''),
                  )
                  .toList(growable: false),
            ),
          )
          .toList(growable: false);
      state = state.copyWith(
        measures: cleared,
        markedBeats: const {},
        canUndoGrid: _gridHistory.canUndo,
        canRedoGrid: _gridHistory.canRedo,
      );
    } else {
      state = state.copyWith(markedBeats: const {});
    }
    // Conserva la pista cargada y sus bytes: solo se borra el resultado del escaneo.
    state = state.copyWith(
      clearAudioReport: true,
      isScanAllActive: false,
      isScanningChords: false,
      scannedChordCount: 0,
      isPlaybackAutoChordDetectEnabled: false,
    );
    _persistMeasuresState();
  }

  ///
  /// {P}: `report.chords` no vacío.
  /// {Q}: la cuadrícula refleja los acordes del reporte y quedan marcados.
  int applyReportChordsToMeasures(AudioAnalysisReport report) {
    require(
      'applyReportChordsToMeasures',
      'el reporte debe traer acordes',
      report.chords.isNotEmpty,
    );
    _lastPlaybackDetectedChord = null;
    applyChordsToMeasures(report.chords);
    return report.chords.length;
  }

  /// Aplica los acordes de la pista cargada analizándola con el pipeline
  /// puro de Dart (FFT + cromagrama + segmentador), independiente del motor
  /// nativo, y los vuelca en la cuadrícula.
  ///
  /// {P}: hay bytes cargados.
  /// {Q}: devuelve el número de segmentos detectados y la cuadrícula queda
  ///      actualizada. Si no hay audio, devuelve 0 sin alterar el estado.
  Future<int> scanChordsDartOnly() async {
    final bytes = _loadedAudioBytes;
    final fileName = state.loadedAudioFileName;
    if (bytes == null || fileName == null) return 0;
    final report = await AudioAnalyzerService().analyzeAudio(bytes, fileName);
    if (report.chords.isEmpty) return 0;
    state = state.copyWith(audioReport: report);
    applyChordsToMeasures(report.chords);
    return report.chords.length;
  }

  Timer? _standaloneMetronomeTimer;
  int _standaloneBeat = 0;
  double? _lastPlaybackRhythmPosition;
  final MusicXmlRhythmImporter _rhythmImporter = MusicXmlRhythmImporter();

  /// {P}: el selector de archivos puede devolver un MusicXML de texto o cancelar.
  /// {Q}: al importar, las pistas disponibles reemplazan las anteriores y la
  /// primera queda seleccionada; cancelar conserva el estado actual.
  Future<BassRhythmImportSummary?> importBassRhythmPatterns() async {
    final content = await ref
        .read(fileStorageProvider)
        .pickTextFile(allowedExtensions: const ['musicxml', 'xml']);
    if (content == null) return null;

    final summary = _rhythmImporter.importPatterns(content);
    final builtInPatterns = state.bassRhythmPatterns.where(
      (pattern) => pattern.id.startsWith('builtin:'),
    );
    state = state.copyWith(
      bassRhythmPatterns: [...builtInPatterns, ...summary.patterns],
      selectedBassRhythmPatternId: summary.patterns.first.id,
      bassRhythmElapsedSeconds: 0,
    );
    _syncStandaloneMetronome();
    return summary;
  }

  /// {P}: el identificador es nulo o pertenece a un patrón importado.
  /// {Q}: el reloj del patrón inicia en cero y el metrónomo conserva el BPM correcto.
  void selectBassRhythmPattern(String? patternId) {
    if (patternId != null &&
        !state.bassRhythmPatterns.any((pattern) => pattern.id == patternId)) {
      throw ArgumentError.value(
        patternId,
        'patternId',
        'No corresponde a un patrón rítmico importado.',
      );
    }
    state = state.copyWith(
      selectedBassRhythmPatternId: patternId,
      clearSelectedBassRhythmPattern: patternId == null,
      bassRhythmElapsedSeconds: 0,
    );
    _syncStandaloneMetronome();
  }

  /// Selecciona un archivo de audio (MP3/WAV) y lo carga como base rítmica de
  /// bajos, detectando su BPM y asociándolo a los bajos de la hilera.
  Future<void> pickAndLoadBassRhythmAudio() async {
    final picked = await ref.read(audioFileLoaderProvider).pickAudioFile();
    if (picked == null) return;
    await loadBassRhythmFromAudioBytes(picked.name, picked.bytes);
  }

  /// Carga una base rítmica de bajos desde bytes de audio, detecta su BPM
  /// y la asocia como patrón activo de la hilera.
  Future<void> loadBassRhythmFromAudioBytes(
    String fileName,
    Uint8List bytes,
  ) async {
    if (bytes.isEmpty) return;
    int detectedBpm = 100;
    try {
      final report = await ref
          .read(audioAnalyzerProvider)
          .analyzeAudio(bytes, fileName);
      if (report.bpm > 0) {
        detectedBpm = report.bpm;
      }
    } catch (_) {
      // Si el decodificador nativo no está disponible, se conserva el BPM base.
    }

    final baseName = fileName.replaceAll(RegExp(r'\.[^.]+$'), '');
    final patternId = 'audio:$fileName';
    final pattern = BassRhythmPattern(
      id: patternId,
      name: baseName,
      partName: 'Bajos',
      measureNumber: 1,
      beatsPerMeasure: 4,
      beatType: 4,
      durationQuarterBeats: 4.0,
      quarterNotesPerMinute: detectedBpm.toDouble(),
      hits: const [
        BassRhythmHit(
          buttonIndex: 0,
          onsetQuarterBeats: 0.0,
          durationQuarterBeats: 0.75,
          buttonType: BassRhythmButtonType.fundamental,
        ),
        BassRhythmHit(
          buttonIndex: 1,
          onsetQuarterBeats: 1.0,
          durationQuarterBeats: 0.75,
          buttonType: BassRhythmButtonType.chord,
        ),
        BassRhythmHit(
          buttonIndex: 0,
          onsetQuarterBeats: 2.0,
          durationQuarterBeats: 0.75,
          buttonType: BassRhythmButtonType.fundamental,
        ),
        BassRhythmHit(
          buttonIndex: 1,
          onsetQuarterBeats: 3.0,
          durationQuarterBeats: 0.75,
          buttonType: BassRhythmButtonType.chord,
        ),
      ],
    );

    final updatedPatterns = [
      ...state.bassRhythmPatterns.where((p) => p.id != patternId),
      pattern,
    ];
    state = state.copyWith(
      bassRhythmPatterns: updatedPatterns,
      selectedBassRhythmPatternId: patternId,
      bassBpm: detectedBpm.toDouble(),
      bassRhythmElapsedSeconds: 0,
    );
    _syncStandaloneMetronome();
  }

  /// Selecciona la hilera melódica objetivo (Externa, Media, Interna) para el patrón de bajos.
  ///
  /// {P}: `target` no nulo.
  /// {Q}: `state.selectedBassRowTarget == target`.
  void selectBassRowTarget(AccordionRowTarget target) {
    if (state.selectedBassRowTarget == target) return;
    state = state.copyWith(selectedBassRowTarget: target);
  }

  /// Selecciona el filtro de columnas de bajos (Todos, Externos, Internos).
  ///
  /// {P}: `filter` no nulo.
  /// {Q}: `state.bassColumnFilter == filter`.
  void selectBassColumnFilter(BassColumnFilter filter) {
    if (state.bassColumnFilter == filter) return;
    state = state.copyWith(bassColumnFilter: filter);
  }

  /// Selecciona un ritmo del catálogo y comienza a ejecutarlo inmediatamente.
  void playBassRhythmPattern(String patternId) {
    if (!state.bassRhythmPatterns.any((pattern) => pattern.id == patternId)) {
      throw ArgumentError.value(
        patternId,
        'patternId',
        'No corresponde a un patrón rítmico disponible.',
      );
    }
    state = state.copyWith(
      selectedBassRhythmPatternId: patternId,
      isBassMetronomeActive: true,
      bassRhythmElapsedSeconds: 0,
    );
    _syncStandaloneMetronome();
  }

  /// Detiene la ejecución del ritmo de bajos sin borrar el patrón elegido.
  void stopBassRhythm() {
    _stopActiveBassNotes();
    if (!state.isBassMetronomeActive) return;
    state = state.copyWith(
      isBassMetronomeActive: false,
      bassRhythmElapsedSeconds: 0,
    );
    _syncStandaloneMetronome();
  }

  /// Alterna la reproducción del patrón indicado: si ya suena, lo detiene;
  /// si no, lo selecciona y arranca el metrónomo de bajos.
  ///
  /// {P}: `patternId` pertenece a `bassRhythmPatterns`.
  /// {Q}: tras la llamada `isBassMetronomeActive == false` (si sonaba ese
  ///      patrón) o `selectedBassRhythmPatternId == patternId ∧
  ///      isBassMetronomeActive == true` (si no sonaba).
  void toggleBassRhythmPatternPlayback(String patternId) {
    require(
      'toggleBassRhythmPatternPlayback',
      'el patrón existe en la biblioteca',
      state.bassRhythmPatterns.any((pattern) => pattern.id == patternId),
    );
    final isCurrent = state.selectedBassRhythmPatternId == patternId;
    if (isCurrent && state.isBassMetronomeActive) {
      stopBassRhythm();
      return;
    }
    playBassRhythmPattern(patternId);
    ensure(
      'toggleBassRhythmPatternPlayback',
      'el patrón queda seleccionado y sonando',
      state.selectedBassRhythmPatternId == patternId &&
          state.isBassMetronomeActive,
    );
  }

  /// Reproduce el patrón seleccionado, o el primero disponible si no hay
  /// selección. Si ya está sonando, lo detiene.
  ///
  /// {Q}: si hay patrones, el transporte de bajos queda en reproducción o
  ///      detenido de forma consistente con su estado previo.
  void toggleSelectedBassRhythmPlayback() {
    final selectedId = state.selectedBassRhythmPatternId;
    final targetId =
        selectedId ??
        (state.bassRhythmPatterns.isNotEmpty
            ? state.bassRhythmPatterns.first.id
            : null);
    if (targetId == null) return;
    toggleBassRhythmPatternPlayback(targetId);
  }

  /// Elimina un patrón capturado o importado de la biblioteca.
  ///
  /// Los patrones del catálogo (`builtin:`) son inmutables y no se eliminan.
  ///
  /// {P}: `patternId` existe y no es del catálogo integrado.
  /// {Q}: el patrón desaparece de `bassRhythmPatterns`; si era el
  ///      seleccionado, la selección pasa al primero restante o se limpia;
  ///      si estaba sonando, la reproducción se detiene.
  void deleteBassRhythmPattern(String patternId) {
    require(
      'deleteBassRhythmPattern',
      'el patrón existe en la biblioteca',
      state.bassRhythmPatterns.any((pattern) => pattern.id == patternId),
    );
    require(
      'deleteBassRhythmPattern',
      'los patrones integrados del catálogo no se eliminan',
      !patternId.startsWith('builtin:'),
    );
    final wasSelected = state.selectedBassRhythmPatternId == patternId;
    final remaining = state.bassRhythmPatterns
        .where((pattern) => pattern.id != patternId)
        .toList(growable: false);

    if (wasSelected && state.isBassMetronomeActive) {
      _stopStandaloneMetronome();
    }

    state = state.copyWith(
      bassRhythmPatterns: remaining,
      clearSelectedBassRhythmPattern: wasSelected && remaining.isEmpty,
      selectedBassRhythmPatternId: wasSelected && remaining.isNotEmpty
          ? remaining.first.id
          : null,
      isBassMetronomeActive: wasSelected ? false : state.isBassMetronomeActive,
      bassRhythmElapsedSeconds: wasSelected
          ? 0
          : state.bassRhythmElapsedSeconds,
    );
    ensure(
      'deleteBassRhythmPattern',
      'el patrón eliminado ya no está en la biblioteca',
      !state.bassRhythmPatterns.any((pattern) => pattern.id == patternId),
    );
  }

  /// Actualiza un patrón existente de bajos (Update en CRUD).
  ///
  /// {P}: `patternId` existe en la biblioteca y `name` no está vacío.
  /// {Q}: el patrón conserva su id pero refleja los nuevos campos actualizados.
  void updateBassRhythmPattern({
    required String patternId,
    String? newName,
    double? newQuarterNotesPerMinute,
    List<BassRhythmHit>? newHits,
  }) {
    require(
      'updateBassRhythmPattern',
      'el patrón existe en la biblioteca',
      state.bassRhythmPatterns.any((p) => p.id == patternId),
    );
    if (newName != null) {
      require(
        'updateBassRhythmPattern',
        'el nombre del patrón no puede estar vacío',
        newName.trim().isNotEmpty,
      );
    }
    if (newQuarterNotesPerMinute != null) {
      require(
        'updateBassRhythmPattern',
        'el tempo debe estar en el rango [30, 300] BPM',
        newQuarterNotesPerMinute >= 30 && newQuarterNotesPerMinute <= 300,
      );
    }

    final updatedList = state.bassRhythmPatterns
        .map((p) {
          if (p.id == patternId) {
            return p.copyWith(
              name: newName?.trim() ?? p.name,
              quarterNotesPerMinute:
                  newQuarterNotesPerMinute ?? p.quarterNotesPerMinute,
              hits: newHits ?? p.hits,
            );
          }
          return p;
        })
        .toList(growable: false);

    state = state.copyWith(bassRhythmPatterns: updatedList);
    _syncStandaloneMetronome();

    ensure(
      'updateBassRhythmPattern',
      'el patrón fue actualizado correctamente',
      state.bassRhythmPatterns.firstWhere((p) => p.id == patternId).name ==
          (newName?.trim() ??
              state.bassRhythmPatterns
                  .firstWhere((p) => p.id == patternId)
                  .name),
    );
  }

  /// Duplica un patrón existente (Create a partir de existente).
  ///
  /// {P}: `sourcePatternId` existe.
  /// {Q}: se añade un nuevo patrón con nuevo identificador al inicio de la lista.
  void duplicateBassRhythmPattern(String sourcePatternId) {
    require(
      'duplicateBassRhythmPattern',
      'el patrón origen existe en la biblioteca',
      state.bassRhythmPatterns.any((p) => p.id == sourcePatternId),
    );
    final source = state.bassRhythmPatterns.firstWhere(
      (p) => p.id == sourcePatternId,
    );
    final newId = 'custom:${DateTime.now().millisecondsSinceEpoch}';
    final duplicated = source.copyWith(
      id: newId,
      name: '${source.name} (Copia)',
    );

    state = state.copyWith(
      bassRhythmPatterns: [duplicated, ...state.bassRhythmPatterns],
      selectedBassRhythmPatternId: newId,
    );

    ensure(
      'duplicateBassRhythmPattern',
      'el nuevo patrón está presente en la biblioteca',
      state.bassRhythmPatterns.any((p) => p.id == newId),
    );
  }

  /// Asigna el tempo (BPM) del subsistema de bajos con influencia directa en la
  /// reproducción del patrón activo y la biblioteca.
  ///
  /// {P}: `bpm` en el rango musical [30.0, 300.0].
  /// {Q}: `state.effectiveBassBpm == bpm`. Si hay un patrón activo, su tempo se sincroniza.
  /// Alterna la sincronización entre el BPM de Bajos y el BPM del Compás.
  void toggleBassBpmSyncWithCompas() {
    final next = !state.isBassBpmSyncedWithCompas;
    state = state.copyWith(
      transport: state.transport.copyWith(isBassBpmSyncedWithCompas: next),
      bassBpm: next
          ? (state.audioReport?.bpm ?? 120).toDouble()
          : state.bassBpm,
    );
    _syncStandaloneMetronome();
  }

  void setBassBpm(double bpm) {
    require(
      'setBassBpm',
      'el BPM debe estar dentro de [30, 300]',
      bpm >= 30.0 && bpm <= 300.0,
    );
    final clamped = bpm.clamp(30.0, 300.0);
    final selectedPattern = state.selectedBassRhythmPattern;
    if (selectedPattern != null) {
      updateBassRhythmPattern(
        patternId: selectedPattern.id,
        newQuarterNotesPerMinute: clamped,
      );
    }
    state = state.copyWith(
      bassBpm: clamped,
      manualMetronomeBpm: state.isBassBpmSyncedWithCompas
          ? clamped
          : state.manualMetronomeBpm,
    );
    _syncStandaloneMetronome();
    ensure(
      'setBassBpm',
      'el BPM de los bajos coincide con el asignado',
      state.effectiveBassBpm == clamped,
    );
  }

  /// Establece o acopla el tempo del patrón seleccionado o manual del metrónomo principal.
  ///
  /// {P}: `bpm` en el rango musical [30, 300].
  /// {Q}: `state.manualMetronomeBpm == bpm`. Si hay un patrón seleccionado,
  ///      su tempo también se actualiza para sincronización perfecta.
  void setManualMetronomeBpm(double bpm) {
    require(
      'setManualMetronomeBpm',
      'el BPM debe estar dentro de [30, 300]',
      bpm >= 30.0 && bpm <= 300.0,
    );
    final selectedPattern = state.selectedBassRhythmPattern;
    if (selectedPattern != null) {
      updateBassRhythmPattern(
        patternId: selectedPattern.id,
        newQuarterNotesPerMinute: bpm,
      );
    }
    state = state.copyWith(manualMetronomeBpm: bpm, bassBpm: bpm);
    _syncStandaloneMetronome();
    ensure(
      'setManualMetronomeBpm',
      'el BPM manual coincide con el asignado',
      state.manualMetronomeBpm == bpm,
    );
  }

  /// Conmuta la sincronización entre el borrado del diapasón físico y el borrado armónico del compás.
  void toggleSyncClear() {
    state = state.copyWith(isClearSynced: !state.isClearSynced);
  }

  void _executeRawClearHarmonicSelections({int accordionNumber = 1}) {
    if (accordionNumber == 2) {
      state = state.copyWith(
        freeChord2: const FreeChordState(
          root: -1,
          type: '',
          fourth: '',
          octave: '',
          mode: 'harmonic',
          bass: '',
          scaleHarmonicMode: '',
          isFixed: false,
          isBeingEdited: false,
        ),
      );
      return;
    }
    ClearHarmonicSelectionsCommand(({
      required freeChordRoot,
      required freeChordType,
      required freeChordFourth,
      required freeChordOctave,
      required freeChordScaleHarmonicMode,
      required freeChordBass,
      required isFreeChordFixed,
      required isFreeChordBeingEdited,
    }) {
      state = state.copyWith(
        freeChordRoot: freeChordRoot,
        freeChordType: freeChordType,
        freeChordFourth: freeChordFourth,
        freeChordOctave: freeChordOctave,
        freeChordScaleHarmonicMode: freeChordScaleHarmonicMode,
        freeChordBass: freeChordBass,
        isFreeChordFixed: isFreeChordFixed,
        isFreeChordBeingEdited: isFreeChordBeingEdited,
      );
    }).execute();
  }

  void _executeRawClearDiapason({int? accordionNumber}) {
    _currentBeatNotes = [];
    if (accordionNumber == null) {
      _audioBridge.allNotesOff();
    } else {
      _allNotesOffForPanel(accordionNumber);
    }
    Set<String> nextButtons;
    if (accordionNumber == 1) {
      nextButtons = state.activeButtons
          .where((k) => k.startsWith('a2_'))
          .toSet();
    } else if (accordionNumber == 2) {
      nextButtons = state.activeButtons
          .where((k) => !k.startsWith('a2_'))
          .toSet();
    } else {
      nextButtons = state.isIndependentA2Active
          ? state.activeButtons.where((k) => k.startsWith('a2_')).toSet()
          : const {};
    }
    state = state.copyWith(
      activeButtons: nextButtons,
      detectorSelectedButtons: const [],
      detectedChord: null,
      clearDetectedChord: true,
      playingChordNotes: const {},
    );
  }

  /// Limpia todas las selecciones armónicas del constructor libre.
  /// En independencia, la sincronización de borrado no cruza acordeones.
  void clearHarmonicSelections({int accordionNumber = 1}) {
    ExecuteContextualClearCommand(
      origin: ClearActionOrigin.harmonic,
      isClearSynced: state.isClearSynced && !state.isIndependentA2Active,
      onClearDiapason: () =>
          _executeRawClearDiapason(accordionNumber: accordionNumber),
      onClearHarmonic: () =>
          _executeRawClearHarmonicSelections(accordionNumber: accordionNumber),
    ).execute();
  }

  /// Limpia el diapasón físico dejando 0 botones presionados.
  /// En independencia, la sincronización de borrado no cruza acordeones.
  void clearDiapason({int? accordionNumber}) {
    ExecuteContextualClearCommand(
      origin: ClearActionOrigin.diapason,
      isClearSynced: state.isClearSynced && !state.isIndependentA2Active,
      onClearDiapason: () =>
          _executeRawClearDiapason(accordionNumber: accordionNumber),
      onClearHarmonic: () => _executeRawClearHarmonicSelections(
        accordionNumber: accordionNumber ?? 1,
      ),
    ).execute();
  }

  /// Conmuta la reproducción del metrónomo principal independiente.
  ///
  /// Funciona aún sin archivo de audio cargado.
  void toggleStandaloneMetronome() {
    final nextState = !state.isMetronomeActive;
    state = state.copyWith(isMetronomeActive: nextState);
    _syncStandaloneMetronome();
  }

  void toggleBassMetronome() {
    state = state.copyWith(isBassMetronomeActive: !state.isBassMetronomeActive);
    _syncStandaloneMetronome();
  }

  /// Inicia la captura de un patrón rítmico tocado sobre la matriz 2×2
  /// (bajos 7, 8, 4 y 5).
  ///
  /// {P}: no hay captura activa y `selectedButtons` es subconjunto de
  ///      `{7, 8, 4, 5}`.
  /// {Q}: `isBassCaptureActive == true` y el reloj de captura parte de cero.
  void startBassRhythmCapture({
    required String name,
    required Set<int> selectedButtons,
  }) {
    require(
      'startBassRhythmCapture',
      'no debe haber una captura en curso',
      !state.isBassCaptureActive,
    );
    require(
      'startBassRhythmCapture',
      'selección dentro de la matriz 2×2',
      selectedButtons.every(BassMatrixLayout.buttonNumbers.contains),
    );
    final bpm = _standaloneMetronomeBpm;
    final recorder = BassRhythmRecorder()
      ..start(
        name: name,
        beatSeconds: 60.0 / bpm,
        quarterNotesPerMinute: bpm,
        beatsPerMeasure: _standaloneMetronomeBeatsPerMeasure,
        beatType: 4,
        selectedButtons: selectedButtons,
      );
    state = state.copyWith(
      bassRhythmRecorder: recorder,
      isBassMetronomeActive: false,
      bassRhythmElapsedSeconds: 0,
    );
    _startBassCaptureClock();
    ensure(
      'startBassRhythmCapture',
      'la captura queda activa',
      state.isBassCaptureActive,
    );
  }

  Timer? _bassCaptureTimer;

  /// Arranca el reloj de captura (25 Hz). Cada tick avanza el recorder y
  /// publica el tiempo transcurrido en `bassRhythmElapsedSeconds`.
  ///
  /// {P}: existe una captura activa.
  /// {Q}: hay un único `Timer` vivo mientras la captura esté activa.
  void _startBassCaptureClock() {
    _bassCaptureTimer?.cancel();
    _bassCaptureTimer = Timer.periodic(const Duration(milliseconds: 40), (
      timer,
    ) {
      final recorder = state.bassRhythmRecorder;
      if (recorder == null || !recorder.isRecording) {
        timer.cancel();
        _bassCaptureTimer = null;
        return;
      }
      // 40 ms ≈ 4 ticks de 10 ms del reloj del recorder.
      recorder.tick(ticks: 4);
      state = state.copyWith(
        bassRhythmRecorder: recorder,
        bassRhythmElapsedSeconds: recorder.elapsedSeconds,
      );
    });
  }

  void _stopBassCaptureClock() {
    _bassCaptureTimer?.cancel();
    _bassCaptureTimer = null;
  }

  /// Registra un golpe de la matriz en el instante actual de la captura.
  ///
  /// {P}: `buttonNumber` ∈ `{7, 8, 4, 5}`.
  /// {Q}: el golpe queda en el recorder sólo si la captura está activa y el
  ///      botón pertenece a la selección.
  void captureBassMatrixHit(int buttonNumber) {
    final recorder = state.bassRhythmRecorder;
    if (recorder == null || !recorder.isRecording) return;
    require(
      'captureBassMatrixHit',
      'botón dentro de la matriz 2×2',
      BassMatrixLayout.buttonNumbers.contains(buttonNumber),
    );
    // El reloj del recorder ya está al día gracias a _startBassCaptureClock.
    recorder.recordButton(buttonNumber);
    state = state.copyWith(bassRhythmRecorder: recorder);
  }

  /// Alterna la selección de una caja de la matriz durante la captura.
  void toggleBassCaptureSelection(int buttonNumber) {
    final recorder = state.bassRhythmRecorder;
    if (recorder == null) return;
    recorder.toggleSelection(buttonNumber);
    state = state.copyWith(bassRhythmRecorder: recorder);
  }

  /// Detiene la captura y registra el patrón resultante en la lista.
  ///
  /// {P}: existe una captura en curso.
  /// {Q}: el patrón aparece primero en `bassRhythmPatterns`, queda seleccionado
  ///      en modo reproducción (o no, si está vacío) y el recorder se libera.
  BassRhythmPattern? stopBassRhythmCapture() {
    final recorder = state.bassRhythmRecorder;
    if (recorder == null || !recorder.isRecording) return null;
    _stopBassCaptureClock();
    final totalSeconds = recorder.elapsedSeconds;
    recorder.stop();
    final pattern = recorder.buildPattern(totalSeconds: totalSeconds);

    state = state.copyWith(
      bassRhythmPatterns: [pattern, ...state.bassRhythmPatterns],
      selectedBassRhythmPatternId: pattern.id,
      // La captura termina SIN auto-reproducir: el usuario decide cuándo
      // lanzar el patrón guardado desde el panel. Esto además evita dejar
      // timers del metrónomo pendientes al cerrar el diálogo.
      isBassMetronomeActive: false,
      clearBassRhythmRecorder: true,
      bassRhythmElapsedSeconds: 0,
    );
    _stopStandaloneMetronome();
    ensure(
      'stopBassRhythmCapture',
      'el recorder se libera tras guardar el patrón',
      !state.isBassCaptureActive,
    );
    return pattern;
  }

  /// Cancela la captura sin registrar el patrón.
  void cancelBassRhythmCapture() {
    _stopBassCaptureClock();
    state = state.copyWith(
      clearBassRhythmRecorder: true,
      bassRhythmElapsedSeconds: 0,
    );
  }

  /// Muestra u oculta el panel inline de captura (no modal).
  ///
  /// {Q}: al abrirse con una captura ya activa el panel refleja su estado;
  ///      al cerrarse con captura en curso, la captura se cancela.
  void toggleBassCapturePanel() {
    final opening = !state.isBassCapturePanelOpen;
    if (!opening && state.isBassCaptureActive) {
      cancelBassRhythmCapture();
    }
    state = state.copyWith(isBassCapturePanelOpen: opening);
  }

  /// Alterna el estado del metrónomo (click rítmico de compás).
  void toggleMetronome() {
    state = state.copyWith(isMetronomeActive: !state.isMetronomeActive);
    _syncMainMetronome();
  }

  /// Alterna Play/Pause desde la ventana del Compás / Metrónomo.
  ///
  /// Si hay reproducción de audio/compás activa, la pausa; si el metrónomo
  /// independiente está activo, lo pausa; si ambos están detenidos, inicia el
  /// reproductor cuando hay audio cargado o el metrónomo cuando no hay audio.
  void toggleCompasMetronomePlayPause() {
    if (state.isPlayingAudio) {
      togglePlayAudio();
      if (state.isMetronomeActive) {
        state = state.copyWith(isMetronomeActive: false);
        _syncMainMetronome();
      }
      return;
    }
    if (state.isMetronomeActive) {
      toggleMetronome();
      return;
    }
    if (state.loadedAudioFileName != null) {
      togglePlayAudio();
    } else {
      toggleMetronome();
    }
  }

  /// Ajusta el volumen del click del metrónomo [0.0, 1.0].
  void setMetronomeVolume(double vol) {
    state = state.copyWith(metronomeVolume: vol.clamp(0.0, 1.0));
  }

  /// Alterna el modo de marcación de acordes en vivo con barra espaciadora.
  void toggleLiveChordMarker() {
    state = state.copyWith(
      isLiveChordMarkerActive: !state.isLiveChordMarkerActive,
    );
  }

  /// Ejecuta un chasquido de metrónomo (acento en beat 0, secundario en beats 1..3).
  void playMetronomeTick(
    int beatIndex, {
    int beatsPerMeasure = 4,
    bool? accented,
  }) {
    PlayMetronomeTickCommand(
      onPercussiveClick: ({bool isDownbeat = true, double volume = 0.8}) {
        _audioBridge.playPercussiveClick(
          isDownbeat: isDownbeat,
          volume: volume,
        );
      },
      onNoteOn: (note, {velocity = 0.8}) =>
          _audioBridge.noteOn(note, velocity: velocity),
      onNoteOff: (note) => _audioBridge.noteOff(note),
      beatIndex: beatIndex,
      volume: state.metronomeVolume,
      beatsPerMeasure: beatsPerMeasure,
      accented: accented,
    ).execute();
  }

  final Set<int> _activeBassRhythmNotes = {};
  Timer? _bassNoteOffTimer;

  /// Detiene y apaga todas las notas MIDI del patrón de bajos que se encuentren sonando.
  void _stopActiveBassNotes() {
    _bassNoteOffTimer?.cancel();
    _bassNoteOffTimer = null;
    for (final note in _activeBassRhythmNotes) {
      _noteOffForPanel(1, note);
    }
    _activeBassRhythmNotes.clear();
  }

  /// Retorna los 12 botones del panel de bajos ordenados físicamente por índice (0 a 11):
  /// - Columna Exterior (pares 1, 3, 5): 0 (acorde 1), 1 (bajo 1), 2 (acorde 3), 3 (bajo 3), 4 (acorde 5), 5 (bajo 5)
  /// - Columna Interior (pares 2, 4, 6): 6 (acorde 2), 7 (bajo 2), 8 (acorde 4), 9 (bajo 4), 10 (acorde 6), 11 (bajo 6)
  static List<BassButtonModel> orderedBassPanelButtons(
    List<BassButtonModel> bassData,
  ) {
    final funds = bassData
        .where((b) => b.type == ButtonType.fundamental)
        .toList();
    final chords = bassData.where((b) => b.type == ButtonType.chord).toList();
    if (funds.length < 6 || chords.length < 6) return bassData;
    return [
      chords[0], // 0: Acorde Par 1 (Bb/F)
      funds[0], // 1: Bajo Par 1 (Bb/F)
      chords[2], // 2: Acorde Par 3 (Eb/Bb)
      funds[2], // 3: Bajo Par 3 (Eb/Bb)
      chords[4], // 4: Acorde Par 5 (Ab/Eb)
      funds[4], // 5: Bajo Par 5 (Ab/Eb)
      chords[1], // 6: Acorde Par 2 (G/C)
      funds[1], // 7: Bajo Par 2 (G/C)
      chords[3], // 8: Acorde Par 4 (C/F)
      funds[3], // 9: Bajo Par 4 (C/F)
      chords[5], // 10: Acorde Par 6 (F/Bb)
      funds[5], // 11: Bajo Par 6 (F/Bb)
    ];
  }

  /// Reproduce las notas reales de los botones del bajo que contiene el golpe rítmico,
  /// según la dirección del fuelle (abierto o cerrado).
  void _playBassHitNotes(
    BassRhythmHit hit,
    BassRhythmPattern pattern,
    BellowsMode bellows,
  ) {
    _stopActiveBassNotes();

    final buttons = orderedBassPanelButtons(state.bassData1);
    final target = state.selectedBassRowTarget;
    final notesToPlay = <int>{};

    for (final rawIndex in hit.buttonIndexes) {
      final remapped = BassRowPairResolver.remapButtonIndex(rawIndex, target);
      if (remapped >= 0 && remapped < buttons.length) {
        final btn = buttons[remapped];
        final btnNotes = btn.notesForBellows(bellows);
        notesToPlay.addAll(btnNotes);
      }
    }

    if (notesToPlay.isEmpty) return;

    final velocity = hit.isAccented ? 0.95 : 0.8;
    for (final note in notesToPlay) {
      _noteOnForPanel(1, note, velocity: velocity);
      _activeBassRhythmNotes.add(note);
    }

    final clock = HighPrecisionRhythmClock(
      bpm: _standaloneMetronomeBpm,
      durationQuarterBeats: pattern.durationQuarterBeats,
    );
    final durationMs = clock.noteDurationMs(
      hit.durationQuarterBeats,
      isStaccato: hit.isStaccato,
    );

    _bassNoteOffTimer = Timer(Duration(milliseconds: durationMs), () {
      for (final note in notesToPlay) {
        _noteOffForPanel(1, note);
        _activeBassRhythmNotes.remove(note);
      }
    });
  }

  void _playBassRhythmHitsBetween(
    double previousPosition,
    double currentPosition,
    BassRhythmPattern pattern, {
    bool includeStart = false,
  }) {
    if (pattern.durationQuarterBeats <= 0 ||
        currentPosition < previousPosition) {
      return;
    }
    final firstCycle = (previousPosition / pattern.durationQuarterBeats)
        .floor();
    final lastCycle = (currentPosition / pattern.durationQuarterBeats).floor();
    final currentBellows = state.bellows1;

    for (var cycle = firstCycle; cycle <= lastCycle; cycle++) {
      for (final hit in pattern.hits) {
        final absoluteOnset =
            cycle * pattern.durationQuarterBeats + hit.onsetQuarterBeats;
        final isAfterPrevious = includeStart
            ? absoluteOnset >= previousPosition
            : absoluteOnset > previousPosition;
        if (isAfterPrevious && absoluteOnset <= currentPosition) {
          if (currentBellows == BellowsMode.both) {
            // Cuando está en ambos solo ejecuta el patrón con un chasquido
            playMetronomeTick(
              (hit.onsetQuarterBeats * 4).round(),
              beatsPerMeasure: pattern.beatsPerMeasureInQuarterNotes * 4,
              accented: hit.isAccented,
            );
          } else {
            // Solo cuando tiene el fuelle abierto o cerrado, lo ejecuta con
            // las notas que contiene cada botón del bajo.
            _playBassHitNotes(hit, pattern, currentBellows);
          }
        }
      }
    }
  }

  /// Tempo del metrónomo principal del Compás.
  ///
  /// - {P}: `state.audioPlaybackRate > 0`.
  /// - {Q}: retorna `(state.audioReport?.bpm ?? 120).toDouble() * state.audioPlaybackRate`
  ///        (120 BPM nominal por defecto, independiente de `effectiveBassBpm` y del patrón de bajos).
  /// - {I}: nunca depende de `state.selectedBassRhythmPattern` ni de `state.bassBpm`.
  double get _standaloneMetronomeBpm {
    final baseBpm = state.isAudioMetronomeAutoSync
        ? (state.audioReport?.effectiveBpm ?? state.manualMetronomeBpm)
        : state.manualMetronomeBpm;
    final rate = state.isAudioMetronomeAutoSync ? state.audioPlaybackRate : 1.0;
    assert(baseBpm > 0 && rate > 0, 'Precondición Hoare: baseBpm y rate > 0');
    return baseBpm * rate;
  }

  /// Pulsos por compás del metrónomo principal.
  ///
  /// - {Q}: retorna `4` (compás estándar 4/4 independiente del patrón de bajos).
  int get _standaloneMetronomeBeatsPerMeasure =>
      state.measures.isNotEmpty ? state.measures.first.beats.length : 4;

  double _rhythmClockStep(BassRhythmPattern? pattern) {
    if (pattern == null || pattern.hits.isEmpty) return 1;
    final onsets =
        pattern.hits.map((hit) => hit.onsetQuarterBeats).toSet().toList()
          ..sort();
    final intervals = <double>[
      for (final hit in pattern.hits)
        if (hit.durationQuarterBeats > 0) hit.durationQuarterBeats,
      for (var index = 1; index < onsets.length; index++)
        onsets[index] - onsets[index - 1],
    ]..removeWhere((interval) => interval <= 0);
    if (intervals.isEmpty) return 1;
    return intervals
        .reduce((first, second) => first < second ? first : second)
        .clamp(0.125, 1.0)
        .toDouble();
  }

  Timer? _mainMetronomeTimer;
  int _mainMetronomeBeat = 0;

  /// Activa o desactiva la sincronización automática del beat del audio con el metrónomo.
  /// Cuando está activa, ambos avanzan siempre a la misma velocidad y fase.
  void toggleAudioMetronomeAutoSync() {
    final next = !state.isAudioMetronomeAutoSync;
    final report = state.audioReport;
    state = state.copyWith(
      isAudioMetronomeAutoSync: next,
      isAudioCoupled: next ? true : state.isAudioCoupled,
      manualMetronomeBpm: next && report != null
          ? report.effectiveBpm
          : state.manualMetronomeBpm,
    );
    _syncMainMetronome();
  }

  void _syncMainMetronome() {
    if (AcordeonEngineFFI.instance.isAvailable) {
      final baseExactBpm = state.isAudioMetronomeAutoSync
          ? (state.audioReport?.effectiveBpm ?? state.manualMetronomeBpm)
          : state.manualMetronomeBpm;
      AcordeonEngineFFI.instance.setMetronomeOffset(
        state.isAudioMetronomeAutoSync ? state.effectiveAudioStartOffset : 0.0,
      );
      AcordeonEngineFFI.instance.setMetronome(
        active: state.isMetronomeActive,
        bpm: baseExactBpm,
        volume: state.metronomeVolume,
      );
    }
    if (state.isPlayingAudio || !state.isMetronomeActive) {
      _stopMainMetronome();
      return;
    }
    _startMainMetronome();
  }

  void _startMainMetronome() {
    _mainMetronomeTimer?.cancel();
    _mainMetronomeBeat = 0;
    final bpm = _standaloneMetronomeBpm;
    final beatsPerMeasure = _standaloneMetronomeBeatsPerMeasure;
    if (state.loadedAudioFileName == null) {
      state = state.copyWith(
        selectedBarIndex: 0,
        selectedBeatIndex: _mainMetronomeBeat,
        isManualBeatSelection: false,
      );
    }
    if (!AcordeonEngineFFI.instance.isAvailable) {
      playMetronomeTick(_mainMetronomeBeat, beatsPerMeasure: beatsPerMeasure);
    }

    final intervalMs = (60000.0 / bpm).round().clamp(100, 5000);
    _mainMetronomeTimer = Timer.periodic(Duration(milliseconds: intervalMs), (
      timer,
    ) {
      if (!state.isMetronomeActive || state.isPlayingAudio) {
        timer.cancel();
        return;
      }
      _mainMetronomeBeat = (_mainMetronomeBeat + 1) % beatsPerMeasure;
      if (state.loadedAudioFileName == null) {
        state = state.copyWith(
          selectedBarIndex: 0,
          selectedBeatIndex: _mainMetronomeBeat,
          isManualBeatSelection: false,
        );
      }
      if (!AcordeonEngineFFI.instance.isAvailable) {
        playMetronomeTick(_mainMetronomeBeat, beatsPerMeasure: beatsPerMeasure);
      }
    });
  }

  void _stopMainMetronome() {
    _mainMetronomeTimer?.cancel();
    _mainMetronomeTimer = null;
  }

  void _syncStandaloneMetronome() {
    if (state.isPlayingAudio || !state.isBassMetronomeActive) {
      _stopStandaloneMetronome();
      return;
    }
    _startStandaloneMetronome();
  }

  Stopwatch? _rhythmStopwatch;

  /// Inicia el temporizador de reproducción rítmica con anclaje de alta resolución
  /// (`Stopwatch`), garantizando que la temporización no acumule deriva (Zero Clock Drift).
  void _startStandaloneMetronome() {
    _standaloneMetronomeTimer?.cancel();
    _rhythmStopwatch?.stop();
    _rhythmStopwatch = Stopwatch()..start();

    final bpm = _standaloneMetronomeBpm;
    final beatsPerMeasure = _standaloneMetronomeBeatsPerMeasure;
    _standaloneBeat = 0;
    state = state.copyWith(bassRhythmElapsedSeconds: 0);
    final pattern = state.selectedBassRhythmPattern;
    final clock = HighPrecisionRhythmClock(
      bpm: bpm,
      durationQuarterBeats:
          pattern?.durationQuarterBeats ?? beatsPerMeasure.toDouble(),
    );

    if (pattern != null) {
      _playBassRhythmHitsBetween(0, 0, pattern, includeStart: true);
    }

    double lastProcessedQuarterBeats = 0.0;
    // Muestreo rítmico continuo de alta frecuencia (15 ms) libre de deriva acumulativa (zero clock drift)
    const tickInterval = Duration(milliseconds: 15);

    _standaloneMetronomeTimer = Timer.periodic(tickInterval, (timer) {
      if ((!state.isMetronomeActive && !state.isBassMetronomeActive) ||
          state.isPlayingAudio) {
        timer.cancel();
        _rhythmStopwatch?.stop();
        _rhythmStopwatch = null;
        return;
      }

      final elapsedMicros = _rhythmStopwatch?.elapsedMicroseconds ?? 0;
      final elapsedSec = elapsedMicros / 1000000.0;
      final currentTotalQuarterBeats = clock.totalQuarterBeatsAtMicroseconds(
        elapsedMicros,
      );

      state = state.copyWith(bassRhythmElapsedSeconds: elapsedSec);

      final currentPattern = state.selectedBassRhythmPattern;
      if (currentPattern != null) {
        _playBassRhythmHitsBetween(
          lastProcessedQuarterBeats,
          currentTotalQuarterBeats,
          currentPattern,
        );
        lastProcessedQuarterBeats = currentTotalQuarterBeats;
      } else {
        final previousBeat = lastProcessedQuarterBeats.floor();
        final currentBeat = currentTotalQuarterBeats.floor();
        if (currentBeat > previousBeat) {
          _standaloneBeat = currentBeat % beatsPerMeasure;
          playMetronomeTick(_standaloneBeat, beatsPerMeasure: beatsPerMeasure);
        }
        lastProcessedQuarterBeats = currentTotalQuarterBeats;
      }
    });
  }

  void _stopStandaloneMetronome() {
    _standaloneMetronomeTimer?.cancel();
    _standaloneMetronomeTimer = null;
    _rhythmStopwatch?.stop();
    _rhythmStopwatch = null;
    _audioBridge.noteOff(84);
    _audioBridge.noteOff(76);
    _stopActiveBassNotes();
  }

  /// Marca en vivo el cambio de acorde en el compás y tiempo exacto según el slider de audio.
  /// Aplica el acorde detectado en el archivo de audio tanto a la cuadrícula como a la selección del diapasón.
  /// Se ejecuta al presionar la Barra Espaciadora durante la reproducción (Command Pattern + Hoare Triples).
  LiveMarkerResult? markLiveChordChange({int accordionNumber = 1}) {
    final grid = state.compasGridFor(accordionNumber);
    final bpm = state.audioReport?.bpm.toDouble() ?? 120.0;

    // 1. Prioridad: Acorde detectado en el archivo de audio para la posición temporal actual
    String? audioDetectedChord;
    final report = state.audioReport;
    if (report != null && report.chords.isNotEmpty) {
      final t = state.currentAudioTime;
      final matchingSegment = report.chords.firstWhere(
        (seg) => t >= seg.startTime && t <= seg.endTime,
        orElse: () => report.chords.reduce((best, seg) {
          final bestMid = (best.startTime + best.endTime) / 2.0;
          final segMid = (seg.startTime + seg.endTime) / 2.0;
          return (segMid - t).abs() < (bestMid - t).abs() ? seg : best;
        }),
      );
      audioDetectedChord = state.notation == NotationMode.alemana
          ? matchingSegment.chordSymbol
          : (matchingSegment.chordName.isNotEmpty
                ? matchingSegment.chordName
                : matchingSegment.chordSymbol);
    }

    // 2. Acorde del constructor libre
    final freeChord = state.freeChordFor(accordionNumber);
    final constructorChord = ChordCatalog.symbolFor(
      root: freeChord.root,
      type: freeChord.type,
      extension: freeChord.fourth,
      bass: freeChord.bass,
      latin: state.notation != NotationMode.alemana,
    );

    // Jerarquía armónica: 1. Audio detectado, 2. Constructor libre, 3. Detector diapasón
    final activeChord =
        (audioDetectedChord != null && audioDetectedChord.trim().isNotEmpty)
        ? audioDetectedChord.trim()
        : (constructorChord.isNotEmpty
              ? constructorChord
              : state
                    .detectedChordFor(accordionNumber)
                    ?.formattedSymbol(state.notation));

    final command = MarkLiveChordChangeCommand(
      currentAudioTime: state.currentAudioTime,
      bpm: bpm,
      measures: grid.measures,
      markedBeats: grid.selection.markedBeats,
      activeChord: activeChord,
      startOffset: state.audioStartOffset,
    );

    if (!command.canExecute()) return null;

    saveGridSnapshot(accordionNumber: accordionNumber);

    final result = command.execute();

    _replaceGrid(
      accordionNumber,
      grid.copyWith(
        measures: result.updatedMeasures,
        selection: grid.selection.copyWith(
          markedBeats: result.updatedMarkedBeats,
        ),
      ),
    );
    if (_gridOwnerFor(accordionNumber) == 2) {
      state = state.copyWith(
        selectedBarIndex2: result.targetBar,
        selectedBeatIndex2: result.targetBeat,
      );
    } else {
      state = state.copyWith(
        selectedBarIndex: result.targetBar,
        selectedBeatIndex: result.targetBeat,
      );
    }

    return result;
  }

  /// Retrocede al compás anterior y sincroniza la posición del audio y de la cuadrícula.
  void previousBar() {
    final bpm = state.audioReport?.effectiveBpm ?? state.manualMetronomeBpm;
    final secondsPerBar = (60.0 / bpm) * 4.0;
    final maxBar = state.measures.isNotEmpty ? state.measures.length - 1 : 0;
    final currentBar =
        state.selectedBarIndex ??
        ((state.currentAudioTime - state.effectiveAudioStartOffset).clamp(
                  0.0,
                  double.infinity,
                ) /
                secondsPerBar)
            .floor();
    final targetBar = (currentBar - 1).clamp(0, maxBar);
    final targetTime = targetBar == 0
        ? state.effectiveAudioStartOffset
        : (state.effectiveAudioStartOffset + targetBar * secondsPerBar + 0.001);
    if (state.isAudioCoupled) {
      seekAudio(targetTime, audition: true);
    } else {
      _seekCompas(targetTime, audition: true);
    }
  }

  /// Avanza al siguiente compás y sincroniza la posición del audio y de la cuadrícula.
  void nextBar() {
    final bpm = state.audioReport?.effectiveBpm ?? state.manualMetronomeBpm;
    final secondsPerBar = (60.0 / bpm) * 4.0;
    final maxBar = state.measures.isNotEmpty ? state.measures.length - 1 : 0;
    final currentBar =
        state.selectedBarIndex ??
        ((state.currentAudioTime - state.effectiveAudioStartOffset).clamp(
                  0.0,
                  double.infinity,
                ) /
                secondsPerBar)
            .floor();
    final targetBar = (currentBar + 1).clamp(0, maxBar);
    final targetTime =
        state.effectiveAudioStartOffset + targetBar * secondsPerBar + 0.001;
    if (state.isAudioCoupled) {
      seekAudio(targetTime, audition: true);
    } else {
      _seekCompas(targetTime, audition: true);
    }
  }

  /// Posiciona la reproducción de audio en el segundo indicado y sincroniza la cuadrícula de compases.
  ///
  /// # Tripla de Hoare:
  /// - {P}: `time.isFinite`.
  /// Ajusta la velocidad de reproducción del audio.
  ///
  /// - {P}: [rate] finito.
  /// - {Q}: `AudioTransportConstants.isValidPlaybackRate(state.audioPlaybackRate)`.
  void setAudioPlaybackRate(double rate) {
    final clamped = AudioTransportConstants.clampPlaybackRate(rate);
    _audioPlayer.setPlaybackRate(clamped);
    state = state.copyWith(
      transport: state.transport.copyWith(playbackRate: clamped),
    );
    // La métrica temporal del Compás depende de la velocidad efectiva del audio:
    // al cambiar la velocidad, los tiempos por pulso deben recalcularse.
    if (state.audioReport != null && state.measures.isNotEmpty) {
      _updateMeasuresTimeCodes();
    }
    if (state.isAudioMetronomeAutoSync && state.isMetronomeActive) {
      _syncMainMetronome();
    } else if (!state.isPlayingAudio &&
        (state.isMetronomeActive || state.isBassMetronomeActive)) {
      _syncStandaloneMetronome();
    }
  }

  /// Avanza o retrocede la velocidad de reproducción entre los pasos predefinidos
  /// (`playbackRatePresets`), garantizando límites sin hardcodear.
  ///
  /// - {P}: `delta != 0`.
  /// - {Q}: `AudioTransportConstants.isValidPlaybackRate(state.audioPlaybackRate)`.
  void stepAudioPlaybackRate(int delta) {
    if (delta == 0) return;
    const presets = AudioTransportConstants.playbackRatePresets;
    final current = state.audioPlaybackRate;
    if (delta > 0) {
      for (final p in presets) {
        if (p > current + 0.001) {
          setAudioPlaybackRate(p);
          return;
        }
      }
      setAudioPlaybackRate(presets.last);
    } else {
      for (int i = presets.length - 1; i >= 0; i--) {
        if (presets[i] < current - 0.001) {
          setAudioPlaybackRate(presets[i]);
          return;
        }
      }
      setAudioPlaybackRate(presets.first);
    }
  }

  /// Ajusta el desplazamiento tonal del audio en semitonos.
  ///
  /// - {P}: [semitones] entero.
  /// - {Q}: `AudioTransportConstants.isValidPitchSemitones(state.audioPitchSemitones)`.
  void setAudioPitchSemitones(int semitones) {
    final clamped = AudioTransportConstants.clampPitchSemitones(semitones);
    final delta = clamped - state.audioPitchSemitones;
    _audioPlayer.setPitchSemitones(clamped);

    List<MeasureRow>? updatedMeasures;
    if (delta != 0 && state.measures.isNotEmpty) {
      final hasAnyChord = state.measures.any(
        (m) => m.beats.any((b) => b.chord.trim().isNotEmpty),
      );
      if (hasAnyChord) {
        saveGridSnapshot();
        final baseRoot =
            state.audioReport?.keyResult.rootMod ??
            HileraScaleQuantizer.rootModForHilera(
              state.tuning1,
              state.selectedHilera,
            );
        final targetRoot = ((baseRoot + clamped) % 12 + 12) % 12;
        updatedMeasures = _transposeAndQuantizeMeasures(
          state.measures,
          semitones: delta,
          hileraRootMod: targetRoot,
          preferFlats: state.tuning1.preferFlats,
        );
      }
    }

    state = state.copyWith(
      transport: state.transport.copyWith(pitchSemitones: clamped),
      measures: updatedMeasures,
      canUndoGrid: updatedMeasures != null ? _gridHistory.canUndo : null,
      canRedoGrid: updatedMeasures != null ? _gridHistory.canRedo : null,
    );
  }

  /// Selecciona la hilera objetivo del acordeón (`Afuera` / `Medio` / `Adentro`):
  /// 1. Calcula el salto mínimo de semitonos (`[-6, +5]`) desde la tonalidad del audio hacia la hilera.
  /// 2. Aplica el pitch-shifting WSOLA en Rust sin cambiar la duración ni el BPM.
  /// 3. Transpone y cuantiza todos los acordes del compás para garantizar que pertenezcan
  ///    a la escala diatónica de la hilera seleccionada.
  void setTargetHilera2(AccordionHilera hilera) {
    state = state.copyWith(selectedHilera2: hilera);
  }

  Future<AudioLoadResult> pickAndLoadAudio2() async {
    try {
      final picked = await _fileLoader.pickAudioFile();
      if (picked == null) return const AudioLoadCancelled();
      return loadAudioBytes2(picked.bytes, picked.name);
    } catch (e) {
      return AudioLoadFailure('Error al cargar audio 2: $e');
    }
  }

  AudioLoadResult loadAudioBytes2(Uint8List bytes, String fileName) {
    if (bytes.isEmpty) {
      return const AudioLoadFailure('Archivo de audio vacío.');
    }
    _audio2Timer?.cancel();
    _audioPlayer2.stop();
    try {
      _audioPlayer2.load(bytes, _mimeTypeFor(fileName));
      _audioPlayer2.setVolume(state.audioVolume2);
      if (state.isSecondVoiceActive) {
        final pitch = _secondVoiceAudioPitchSemitones(
          state.secondVoiceIntervalMode,
        );
        _audioPlayer2.setPitchSemitones(pitch);
      }
    } catch (e) {
      return AudioLoadFailure('No se pudo inicializar audio 2: $e');
    }
    final dur = _audioPlayer2.durationSeconds;
    state = state.copyWith(
      loadedAudioFileName2: fileName,
      isPlayingAudio2: false,
      currentAudioTime2: 0.0,
      totalAudioDuration2: dur > 0 ? dur : 0.0,
    );
    return AudioLoadSuccess(fileName);
  }

  void toggleAudio2PlayPause({bool syncPartner = true}) {
    if (!_audioPlayer2.isLoaded) return;
    final nextPlaying = !state.isPlayingAudio2;
    if (nextPlaying) {
      _audioPlayer2.seek(state.currentAudioTime2);
      _audioPlayer2.play();
      _startAudio2Ticker();
    } else {
      _audioPlayer2.pause();
      _audio2Timer?.cancel();
    }
    state = state.copyWith(isPlayingAudio2: nextPlaying);
    if (syncPartner && state.isDualAudioSynced) {
      if (nextPlaying && !state.isPlayingAudio) {
        togglePlayAudio(syncPartner: false);
      } else if (!nextPlaying && state.isPlayingAudio) {
        togglePlayAudio(syncPartner: false);
      }
    }
  }

  void stopAudio2({bool syncPartner = true}) {
    _audio2Timer?.cancel();
    _audioPlayer2.stop();
    state = state.copyWith(isPlayingAudio2: false, currentAudioTime2: 0.0);
    if (syncPartner && state.isDualAudioSynced && state.isPlayingAudio) {
      stopAudio(syncPartner: false);
    }
  }

  void seekAudio2(double seconds) {
    final maxDur = state.totalAudioDuration2 > 0
        ? state.totalAudioDuration2
        : _audioPlayer2.durationSeconds;
    final clamped = seconds.clamp(0.0, maxDur > 0 ? maxDur : 0.0);
    if (_audioPlayer2.isLoaded) {
      _audioPlayer2.seek(clamped);
    }
    state = state.copyWith(currentAudioTime2: clamped);
  }

  void setAudioPitchSemitones2(int semitones) {
    final clamped = semitones.clamp(-12, 12);
    _audioPlayer2.setPitchSemitones(clamped);
    state = state.copyWith(audioPitchSemitones2: clamped);
  }

  void setAudioVolume2(double vol) {
    final clamped = vol.clamp(0.0, 1.0);
    _audioPlayer2.setVolume(clamped);
    state = state.copyWith(audioVolume2: clamped);
  }

  void playBothAudioTracks() {
    if (_audioPlayer.isLoaded && !state.isPlayingAudio) {
      togglePlayAudio();
    }
    if (_audioPlayer2.isLoaded && !state.isPlayingAudio2) {
      toggleAudio2PlayPause();
    }
  }

  void pauseBothAudioTracks() {
    if (state.isPlayingAudio) togglePlayAudio();
    if (state.isPlayingAudio2) toggleAudio2PlayPause();
  }

  void stopBothAudioTracks() {
    stopAudio();
    stopAudio2();
  }

  void _startAudio2Ticker() {
    _audio2Timer?.cancel();
    _audio2Timer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (_disposed || !state.isPlayingAudio2) {
        _audio2Timer?.cancel();
        return;
      }
      final pos = _audioPlayer2.positionSeconds;
      final dur = _audioPlayer2.durationSeconds;
      if (dur > 0 && pos >= dur - 0.08) {
        _audio2Timer?.cancel();
        _audioPlayer2.stop();
        state = state.copyWith(isPlayingAudio2: false, currentAudioTime2: 0.0);
        return;
      }
      state = state.copyWith(
        currentAudioTime2: pos,
        totalAudioDuration2: dur > 0 ? dur : state.totalAudioDuration2,
      );
    });
  }

  void setTargetHilera(AccordionHilera hilera) {
    final targetRoot = HileraScaleQuantizer.rootModForHilera(
      state.tuning1,
      hilera,
    );
    final report = state.audioReport;
    var nextPitch = state.audioPitchSemitones;
    var delta = 0;

    if (report != null) {
      final desired = HileraScaleQuantizer.shortestPitchDelta(
        sourceRootMod: report.keyResult.rootMod,
        targetRootMod: targetRoot,
      );
      delta = desired - state.audioPitchSemitones;
      nextPitch = desired;
      _audioPlayer.setPitchSemitones(desired);
    }

    List<MeasureRow>? updatedMeasures;
    if (state.measures.isNotEmpty) {
      final hasAnyChord = state.measures.any(
        (m) => m.beats.any((b) => b.chord.trim().isNotEmpty),
      );
      if (hasAnyChord) {
        saveGridSnapshot();
        updatedMeasures = _transposeAndQuantizeMeasures(
          state.measures,
          semitones: delta,
          hileraRootMod: targetRoot,
          preferFlats: state.tuning1.preferFlats,
        );
      }
    }

    state = state.copyWith(
      selectedHilera: hilera,
      transport: state.transport.copyWith(pitchSemitones: nextPitch),
      measures: updatedMeasures,
      canUndoGrid: updatedMeasures != null ? _gridHistory.canUndo : null,
      canRedoGrid: updatedMeasures != null ? _gridHistory.canRedo : null,
    );
  }

  List<MeasureRow> _transposeAndQuantizeMeasures(
    List<MeasureRow> measures, {
    required int semitones,
    required int hileraRootMod,
    required bool preferFlats,
  }) {
    return measures.map((row) {
      final newBeats = row.beats.map((b) {
        if (b.chord.trim().isEmpty) return b;
        final quantized = HileraScaleQuantizer.transposeAndQuantizeChord(
          b.chord,
          semitones: semitones,
          hileraRootMod: hileraRootMod,
          preferFlats: preferFlats,
        );
        return b.copyWith(chord: quantized);
      }).toList();
      return MeasureRow(barNumber: row.barNumber, beats: newBeats);
    }).toList();
  }

  /// - {Q}: `0.0 <= state.currentAudioTime <= totalDur && 0 <= state.selectedBarIndex < measures.length && 0 <= state.selectedBeatIndex < 4`.
  /// - {I}: `_lastPlaybackDetectedChord == null` (garantiza re-detección limpia del acorde tras el salto temporal).
  void seekAudio(double time, {bool audition = false}) {
    final clamped = time.clamp(
      0.0,
      state.totalAudioDuration > 0
          ? state.totalAudioDuration
          : (_audioPlayer.durationSeconds > 0
                ? _audioPlayer.durationSeconds
                : time),
    );
    _audioPlayer.seek(clamped);
    if (!state.isAudioCoupled) {
      state = state.copyWith(currentAudioTime: clamped);
      return;
    }

    final bpm = state.audioReport?.effectiveBpm ?? state.manualMetronomeBpm;
    final beatDuration = 60.0 / bpm;
    final effectiveOffset = state.effectiveAudioStartOffset;
    final effectiveTime = math.max(0.0, clamped - effectiveOffset);
    final totalBeats = ((effectiveTime + 1e-6) / beatDuration).floor();
    final currentBar = clamped >= effectiveOffset
        ? (totalBeats ~/ 4) %
              (state.measures.isNotEmpty ? state.measures.length : 8)
        : 0;
    final currentBeat = clamped >= effectiveOffset ? totalBeats % 4 : 0;
    _lastPlayedBar = currentBar;
    _lastPlayedBeat = currentBeat;
    _lastPlaybackDetectedChord = null;

    state = state.copyWith(
      currentAudioTime: clamped,
      currentCompasTime: clamped,
      selectedBarIndex: currentBar,
      selectedBeatIndex: currentBeat,
      isManualBeatSelection: false,
    );
    if (audition || state.isPlayingAudio) {
      if (!state.isMuted1) {
        _playBeatChord(currentBar, currentBeat, accordionNumber: 1);
      }
      final a2Bar = state.isIndependentA2Active
          ? (state.selectedBarIndex2 ?? currentBar)
          : currentBar;
      final a2Beat = state.isIndependentA2Active
          ? (state.selectedBeatIndex2 ?? currentBeat)
          : currentBeat;
      if (!state.isMuted2 &&
          (state.isIndependentA2Active ||
              state.isA2LinkedToA1 ||
              state.isDualAudioSynced ||
              state.showDiapason2)) {
        _playBeatChord(a2Bar, a2Beat, accordionNumber: 2);
      }
    }
  }

  void _seekCompas(double time, {bool audition = false}) {
    final bpm = state.audioReport?.bpm ?? 120.0;
    final effectiveOffset = state.effectiveAudioStartOffset;
    final effectiveTime = math.max(0.0, time - effectiveOffset);
    final totalBeats = (effectiveTime / (60.0 / bpm)).floor();
    final currentBar = time >= effectiveOffset
        ? (totalBeats ~/ 4) %
              (state.measures.isNotEmpty ? state.measures.length : 8)
        : 0;
    final currentBeat = time >= effectiveOffset ? totalBeats % 4 : 0;
    _lastPlayedBar = currentBar;
    _lastPlayedBeat = currentBeat;
    state = state.copyWith(
      currentCompasTime: time,
      selectedBarIndex: currentBar,
      selectedBeatIndex: currentBeat,
      isManualBeatSelection: false,
    );
    if (audition || state.isPlayingAudio) {
      if (!state.isMuted1) {
        _playBeatChord(currentBar, currentBeat, accordionNumber: 1);
      }
      final a2Bar = state.isIndependentA2Active
          ? (state.selectedBarIndex2 ?? currentBar)
          : currentBar;
      final a2Beat = state.isIndependentA2Active
          ? (state.selectedBeatIndex2 ?? currentBeat)
          : currentBeat;
      if (!state.isMuted2 &&
          (state.isIndependentA2Active ||
              state.isA2LinkedToA1 ||
              state.isDualAudioSynced ||
              state.showDiapason2)) {
        _playBeatChord(a2Bar, a2Beat, accordionNumber: 2);
      }
    }
  }

  /// Conmuta la detección automática de acordes durante la reproducción de audio.
  /// Cuando está activa, se asignan y marcan acordes en la cuadrícula ÚNICAMENTE
  /// cuando el audio presenta un cambio armónico observable (transición).
  void togglePlaybackAutoChordDetect() {
    final next = !state.isPlaybackAutoChordDetectEnabled;
    _lastPlaybackDetectedChord = null;
    state = state.copyWith(isPlaybackAutoChordDetectEnabled: next);
    if (next && state.isPlayingAudio && state.audioReport != null) {
      _checkPlaybackAutoChordChange(state.currentAudioTime);
    }
  }

  /// Realiza un micro-ajuste temporal del desfase del pulso (Beat Nudge) en segundos.
  /// Positivo = adelanta el beat; Negativo = atrasa el beat.
  /// {P}: deltaSeconds.isFinite.
  /// {Q}: state.beatNudgeOffset actualizado y códigos de tiempo recalculados.
  void adjustBeatOffset(double deltaSeconds) {
    final cmd = AdjustBeatOffsetCommand(
      currentOffset: state.beatNudgeOffset,
      deltaSeconds: deltaSeconds,
    );
    if (!cmd.canExecute()) return;
    final newOffset = cmd.execute();
    state = state.copyWith(beatNudgeOffset: newOffset);
    if (state.audioReport != null) {
      _updateMeasuresTimeCodes();
    }
    _syncMainMetronome();
  }

  /// Restablece el desfase del pulso a 0.0 segundos.
  void resetBeatOffset() {
    state = state.copyWith(beatNudgeOffset: 0.0);
    if (state.audioReport != null) {
      _updateMeasuresTimeCodes();
    }
    _syncMainMetronome();
  }

  /// Sincroniza instantáneamente el pulso más próximo al tiempo actual del reproductor (Beat Sync).
  void syncBeatToCurrentAudioTime() {
    final bpm = state.audioReport?.effectiveBpm ?? state.manualMetronomeBpm;
    final cmd = SyncBeatToAudioCommand(
      currentAudioTime: state.currentAudioTime,
      audioStartOffset: state.audioStartOffset,
      bpm: bpm,
    );
    if (!cmd.canExecute()) return;
    final delta = cmd.execute();
    adjustBeatOffset(delta);
  }

  /// Evalúa si hay un cambio de acorde en el tiempo de reproducción actual y lo aplica
  /// atómicamente a la cuadrícula de compases solo si difiere del último acorde registrado.
  void _checkPlaybackAutoChordChange(double audioTime) {
    if (!state.isPlaybackAutoChordDetectEnabled) return;
    final report = state.audioReport;
    if (report == null || report.chords.isEmpty || state.measures.isEmpty) {
      return;
    }

    final bpm = report.effectiveBpm;
    final effectiveOffset = state.effectiveAudioStartOffset;

    final cmd = DetectPlaybackChordTransitionCommand(
      currentAudioTime: audioTime,
      bpm: bpm,
      startOffset: effectiveOffset,
      measures: state.measures,
      markedBeats: state.markedBeats,
      chords: report.chords,
      lastDetectedChordText: _lastPlaybackDetectedChord,
      notation: state.notation,
    );

    if (!cmd.canExecute()) return;
    final result = cmd.execute();

    if (result.hasTransition) {
      _lastPlaybackDetectedChord = result.detectedChordText;
      _gridHistory.saveSnapshot(
        measures: state.measures,
        markedBeats: state.markedBeats,
        yellowDecisionBeats: state.yellowDecisionBeats,
      );

      state = state.copyWith(
        measures: result.updatedMeasures,
        markedBeats: result.updatedMarkedBeats,
        selectedBarIndex: result.targetBar,
        selectedBeatIndex: result.targetBeat,
        isManualBeatSelection: false,
      );

      // Reproducir sonoramente el nuevo acorde en el sintetizador
      _playBeatChord(result.targetBar, result.targetBeat);
    }
  }

  /// Recalcula los textos de tiempo ($mins:$secs) de cada pulso según el offset acumulado
  /// y la velocidad efectiva del audio (`audioPlaybackRate`).
  ///
  /// {P}: `state.measures` puede ser vacía (no-op).
  /// {Q}: para cada pulso `startTime = offset + (bar*4 + beat) * (60/(bpm*rate))`
  ///      y `endTime = startTime + (60/(bpm*rate))`, con `timeText` coherente.
  void _updateMeasuresTimeCodes() {
    final baseBpm = state.audioReport?.effectiveBpm ?? state.manualMetronomeBpm;
    final rate = state.audioPlaybackRate > 0 ? state.audioPlaybackRate : 1.0;
    final secondsPerBeat = 60.0 / (baseBpm * rate);
    final totalOffset = state.effectiveAudioStartOffset;

    final updated = state.measures.map((row) {
      final updatedBeats = row.beats.map((b) {
        final timeSec =
            totalOffset + (b.barIndex * 4 + b.beatIndex) * secondsPerBeat;
        return b.copyWith(
          timeText: formatBeatTime(timeSec),
          startTime: timeSec,
          endTime: timeSec + secondsPerBeat,
        );
      }).toList();
      return MeasureRow(barNumber: row.barNumber, beats: updatedBeats);
    }).toList();

    state = state.copyWith(measures: updated);
  }

  /// Acopla o desacopla la pista de audio al transporte del Compás.
  ///
  /// {P}: el estado de sincronización puede cambiarse durante la reproducción.
  /// {Q}: al desacoplar, la pista sigue sonando y el Compás conserva su reloj;
  /// al acoplar, ambos continúan desde el tiempo actual del Compás.
  void toggleAudioCoupling() {
    final coupled = !state.isAudioCoupled;
    final syncedTime = coupled ? state.compasTime : state.currentAudioTime;
    state = state.copyWith(
      isAudioCoupled: coupled,
      isAudioMetronomeAutoSync: coupled,
      currentAudioTime: syncedTime,
      currentCompasTime: coupled ? syncedTime : state.compasTime,
    );

    if (coupled) {
      _audioPlayer.seek(syncedTime);
      if (state.isPlayingAudio && _audioPlayer.isLoaded) {
        _audioPlayer.play();
      }
    }
  }

  void toggleSyncDiapason() {
    state = state.copyWith(syncDiapason: !state.syncDiapason);
  }

  /// Activa o desactiva de una vez los 4 enlaces de sincronización unificados:
  /// 1) Canción ↔ Compás, 2) Compás ↔ Diapasón, 3) Bajos ↔ Compás/Canción, 4) Sincronizar Acordeones.
  void setAllSyncLinks(bool enabled) {
    // Vínculo entre diapasones: al activar todo se usa Traslación; al liberar
    // todo, A2 queda independiente.
    setAccordionSyncMode(
      enabled ? AccordionSyncMode.traslacion : AccordionSyncMode.independencia,
    );
    final syncedTime = enabled ? state.compasTime : state.currentAudioTime;
    state = state.copyWith(
      isAudioCoupled: enabled,
      isAudioMetronomeAutoSync: enabled,
      syncDiapason: enabled,
      transport: state.transport.copyWith(isBassBpmSyncedWithCompas: enabled),
      isDualAudioSynced: enabled,
      bellows2: enabled ? state.bellows1 : state.bellows2,
      bassBpm: enabled
          ? (state.audioReport?.bpm ?? state.manualMetronomeBpm).toDouble()
          : state.bassBpm,
      currentAudioTime: syncedTime,
      currentCompasTime: enabled ? syncedTime : state.compasTime,
    );
    if (enabled) {
      _audioPlayer.seek(syncedTime);
      if (state.isPlayingAudio && _audioPlayer.isLoaded) {
        _audioPlayer.play();
      }
    }
    _syncStandaloneMetronome();
  }

  void toggleSequenceMode({int accordionNumber = 1}) {
    state = state.copyWith(sequenceMode: !state.sequenceMode);
  }

  void selectBeat(int barIdx, int beatIdx, {int accordionNumber = 1}) {
    final grid = state.compasGridFor(accordionNumber);
    if (barIdx < 0 || barIdx >= grid.measures.length) {
      if (accordionNumber == 2) {
        state = state.copyWith(
          selectedBarIndex2: barIdx,
          selectedBeatIndex2: beatIdx,
          isManualBeatSelection2: false,
        );
      } else {
        state = state.copyWith(
          selectedBarIndex: barIdx,
          selectedBeatIndex: beatIdx,
          isManualBeatSelection: false,
          isFreeChordBeingEdited: false,
        );
      }
      return;
    }
    final beats = grid.measures[barIdx].beats;
    if (beatIdx < 0 || beatIdx >= beats.length) {
      if (accordionNumber == 2) {
        state = state.copyWith(
          selectedBarIndex2: barIdx,
          selectedBeatIndex2: beatIdx,
          isManualBeatSelection2: false,
        );
      } else {
        state = state.copyWith(
          selectedBarIndex: barIdx,
          selectedBeatIndex: beatIdx,
          isManualBeatSelection: false,
          isFreeChordBeingEdited: false,
        );
      }
      return;
    }

    final beat = beats[beatIdx];
    final chordSelection = ChordCatalog.constructorSelectionForSymbol(
      beat.chord,
    );
    BellowsMode nextBellows = beat.bellows;

    _currentBeatNotes = [];
    _allNotesOffForPanel(accordionNumber);

    final isPreparingConstructorChord =
        state.isFreeChordBeingEdited && state.freeChordRoot >= 0;

    // En independencia, no borrar los botones activos del otro acordeón.
    final nextActiveButtons = state.isIndependentA2Active
        ? state.activeButtons.where((k) => k.startsWith('a2_')).toSet()
        : const <String>{};

    if (accordionNumber == 2) {
      final isPreparing2 =
          state.freeChord2.isBeingEdited && state.freeChord2.root >= 0;
      final nextA2Active = state.activeButtons
          .where((k) => !k.startsWith('a2_'))
          .toSet();
      state = state.copyWith(
        // En independencia A2 tiene selección propia; en modos enlazados mantenemos legacy A1.
        selectedBarIndex: state.isIndependentA2Active
            ? state.selectedBarIndex
            : barIdx,
        selectedBeatIndex: state.isIndependentA2Active
            ? state.selectedBeatIndex
            : beatIdx,
        isManualBeatSelection: state.isIndependentA2Active
            ? state.isManualBeatSelection
            : true,
        selectedBarIndex2: barIdx,
        selectedBeatIndex2: beatIdx,
        isManualBeatSelection2: true,
        bellows2: nextBellows,
        activeButtons: state.isIndependentA2Active
            ? nextA2Active
            : nextActiveButtons,
        playingChordNotes2: const {},
        sustainedVisualChord2: '',
        playingChordNotes: state.isIndependentA2Active
            ? state.playingChordNotes
            : const {},
        sustainedVisualChord: state.isIndependentA2Active
            ? state.sustainedVisualChord
            : '',
        freeChord2: isPreparing2
            ? state.freeChord2
            : state.freeChord2.copyWith(
                root: chordSelection?.root ?? -1,
                type: chordSelection?.type ?? '',
                fourth: chordSelection?.extension ?? '',
                octave: chordSelection == null ? '' : 'all',
                mode: chordSelection == null ? 'harmonic' : 'harmonic',
                bellows: BellowsMode.both,
                bass: chordSelection?.bass ?? '',
                scaleHarmonicMode: chordSelection?.structure ?? '',
                isFixed: false,
                isBeingEdited: false,
              ),
      );
      return;
    }

    state = state.copyWith(
      selectedBarIndex: barIdx,
      selectedBeatIndex: beatIdx,
      isManualBeatSelection: true,
      bellows1: nextBellows,
      activeButtons: nextActiveButtons,
      playingChordNotes: const {},
      freeChordRoot: isPreparingConstructorChord
          ? state.freeChordRoot
          : (chordSelection?.root ?? -1),
      freeChordType: isPreparingConstructorChord
          ? state.freeChordType
          : (chordSelection?.type ?? ''),
      freeChordFourth: isPreparingConstructorChord
          ? state.freeChordFourth
          : (chordSelection?.extension ?? ''),
      freeChordOctave: isPreparingConstructorChord
          ? state.freeChordOctave
          : (chordSelection == null ? '' : 'all'),
      freeChordMode: isPreparingConstructorChord
          ? state.freeChordMode
          : (chordSelection == null ? '' : 'harmonic'),
      freeChordBellows: BellowsMode.both,
      freeChordBass: isPreparingConstructorChord
          ? state.freeChordBass
          : (chordSelection?.bass ?? ''),
      freeChordScaleHarmonicMode: isPreparingConstructorChord
          ? state.freeChordScaleHarmonicMode
          : (chordSelection?.structure ?? ''),
      isFreeChordFixed: false,
      isFreeChordBeingEdited: isPreparingConstructorChord,
      detectorMode: false,
      detectorSelectedButtons: const [],
      clearDetectedChord: true,
    );
  }

  /// Copia el acorde de una casilla válida al portapapeles interno.
  ///
  /// {P}: los índices apuntan a una casilla existente.
  /// {Q}: devuelve y conserva el acorde no vacío; para una casilla vacía,
  /// devuelve `null` y el portapapeles permanece intacto.
  String? copyChordFromBeat(
    int barIndex,
    int beatIndex, {
    int accordionNumber = 1,
  }) {
    final grid = state.compasGridFor(accordionNumber);
    if (barIndex < 0 || barIndex >= grid.measures.length) return null;
    final beats = grid.measures[barIndex].beats;
    if (beatIndex < 0 || beatIndex >= beats.length) return null;
    final chord = beats[beatIndex].chord.trim();
    if (chord.isEmpty) return null;
    state = state.copyWith(copiedChord: chord);
    return chord;
  }

  String? get copiedChord =>
      state.copiedChord.isEmpty ? null : state.copiedChord;

  /// Clave plana de un tiempo. La cuadrícula usa 4 tiempos por compás.
  static int beatKey(int barIndex, int beatIndex) => barIndex * 4 + beatIndex;

  bool isBeatMarked(int barIndex, int beatIndex, {int accordionNumber = 1}) =>
      state
          .compasGridFor(accordionNumber)
          .selection
          .markedBeats
          .contains(beatKey(barIndex, beatIndex));

  /// Marca o desmarca los 4 tiempos de un compás con el checkbox a la izquierda
  /// del número del compás. Si los 4 tiempos están marcados, los desmarca;
  /// en caso contrario (parcial o desmarcado) los marca a los 4, preservando
  /// las marcas de los demás compases.
  void toggleMeasureMark(int barIndex, {int accordionNumber = 1}) {
    final grid = state.compasGridFor(accordionNumber);
    if (barIndex < 0 || barIndex >= grid.measures.length) return;
    final measureKeys = {for (var i = 0; i < 4; i++) beatKey(barIndex, i)};
    final next = Set<int>.from(grid.selection.markedBeats);
    if (measureKeys.every(next.contains)) {
      next.removeAll(measureKeys);
    } else {
      next.addAll(measureKeys);
    }
    _replaceGrid(
      accordionNumber,
      grid.copyWith(selection: grid.selection.copyWith(markedBeats: next)),
    );
  }

  /// Indica si los 4 tiempos del compás [barIndex] están marcados.
  bool isMeasureMarked(int barIndex, {int accordionNumber = 1}) {
    final grid = state.compasGridFor(accordionNumber);
    if (barIndex < 0 || barIndex >= grid.measures.length) return false;
    return measureKeysOf(barIndex).every(grid.selection.markedBeats.contains);
  }

  /// Claves planas de los 4 tiempos del compás [barIndex].
  Set<int> measureKeysOf(int barIndex) => {
    for (var i = 0; i < 4; i++) beatKey(barIndex, i),
  };

  /// Marca o desmarca un tiempo individual. Los tiempos marcados reciben el
  /// acorde del Constructor de forma simultánea y son los únicos que se
  /// ejecutan durante la reproducción.
  void toggleBeatMark(int barIndex, int beatIndex, {int accordionNumber = 1}) {
    final grid = state.compasGridFor(accordionNumber);
    final key = beatKey(barIndex, beatIndex);
    final next = Set<int>.from(grid.selection.markedBeats);
    if (!next.remove(key)) next.add(key);
    _replaceGrid(
      accordionNumber,
      grid.copyWith(selection: grid.selection.copyWith(markedBeats: next)),
    );
  }

  void clearBeatMarks({int accordionNumber = 1}) {
    final grid = state.compasGridFor(accordionNumber);
    _replaceGrid(
      accordionNumber,
      grid.copyWith(selection: grid.selection.clear()),
    );
  }

  /// Limpia todo el cuadro de compás (acordes, marcas y selección).
  void clearAllMeasures({int accordionNumber = 1}) {
    final grid = state.compasGridFor(accordionNumber);
    _stopMainMetronome();
    final cleared = [
      for (final m in grid.measures)
        MeasureRow(
          barNumber: m.barNumber,
          beats: List.generate(
            4,
            (i) => MeasureBeat(barIndex: m.barNumber - 1, beatIndex: i),
          ),
        ),
    ];
    _replaceGrid(
      accordionNumber,
      grid.copyWith(measures: cleared, selection: grid.selection.clear()),
    );
    state = accordionNumber == 2 && state.isIndependentA2Active
        ? state.copyWith(
            selectedBarIndex2: 0,
            selectedBeatIndex2: 0,
            isManualBeatSelection2: false,
          )
        : state.copyWith(
            selectedBarIndex: 0,
            selectedBeatIndex: 0,
            markedBeats: const {},
            multiBeatAssignmentTargets: const {},
          );
  }

  List<MeasureRow>? _preOptimizeMeasuresBackup;
  Set<int>? _preOptimizeMarkedBackup;

  /// Activa o desactiva la optimización de acordes repetidos redundantes.
  /// - Al activar: respalda los compases actuales y optimiza las celdas/compases seleccionados
  ///   (o toda la cuadrícula si no hay selección).
  /// - Al desactivar: restaura los compases previos a la optimización.
  /// Retorna `(isNowActive, affectedCount, scopedToSelection)`.
  ({bool isActive, int count, bool scopedToSelection})
  toggleOptimizeRedundantChords() {
    if (state.isOptimizeChordsActive) {
      final backup = _preOptimizeMeasuresBackup;
      final markedBackup = _preOptimizeMarkedBackup;
      _preOptimizeMeasuresBackup = null;
      _preOptimizeMarkedBackup = null;
      if (backup != null) {
        saveGridSnapshot();
        state = state.copyWith(
          measures: backup,
          markedBeats: markedBackup ?? state.markedBeats,
          isOptimizeChordsActive: false,
          canUndoGrid: _gridHistory.canUndo,
          canRedoGrid: _gridHistory.canRedo,
        );
      } else {
        state = state.copyWith(isOptimizeChordsActive: false);
      }
      return (isActive: false, count: 0, scopedToSelection: false);
    }

    final scoped =
        state.multiBeatAssignmentTargets.isNotEmpty ||
        state.markedBeats.isNotEmpty;
    _preOptimizeMeasuresBackup = state.measures
        .map(
          (row) => MeasureRow(
            barNumber: row.barNumber,
            beats: List<MeasureBeat>.from(row.beats),
          ),
        )
        .toList();
    _preOptimizeMarkedBackup = Set<int>.from(state.markedBeats);

    final removed = optimizeRedundantChords();
    state = state.copyWith(isOptimizeChordsActive: true);
    return (isActive: true, count: removed, scopedToSelection: scoped);
  }

  /// Analiza los compases (o únicamente las celdas/compases seleccionados si existen)
  /// y elimina acordes repetidos consecutivamente que son redundantes hasta que aparece
  /// un acorde distinto (o silencio/compás anulado).
  /// Reconoce equivalencias enarmónicas y de notación (ej. `G` == `Sol` == `Gmaj`, `Bb` == `Si♭`).
  /// Devuelve la cantidad de acordes redundantes eliminados.
  int optimizeRedundantChords() {
    if (state.measures.isEmpty) return 0;

    final selectedScope =
        state.isMultiBeatAssignmentMode &&
            state.multiBeatAssignmentTargets.isNotEmpty
        ? state.multiBeatAssignmentTargets
        : (state.markedBeats.isNotEmpty
              ? state.markedBeats
              : (state.multiBeatAssignmentTargets.isNotEmpty
                    ? state.multiBeatAssignmentTargets
                    : null));

    var removedCount = 0;
    var lastCanonical = '';
    final updatedMarked = Set<int>.from(state.markedBeats);
    final updatedMeasures = <MeasureRow>[];

    for (var mIdx = 0; mIdx < state.measures.length; mIdx++) {
      final row = state.measures[mIdx];
      if (state.mutedMeasures.contains(mIdx)) {
        lastCanonical = '';
        updatedMeasures.add(row);
        continue;
      }

      final newBeats = <MeasureBeat>[];
      for (var bIdx = 0; bIdx < row.beats.length; bIdx++) {
        final beat = row.beats[bIdx];
        final key = beatKey(mIdx, bIdx);
        if (selectedScope != null && !selectedScope.contains(key)) {
          // Fuera de la selección: conservar intacto y reiniciar cadena
          lastCanonical = '';
          newBeats.add(beat);
          continue;
        }
        final trimmed = beat.chord.trim();
        if (trimmed.isEmpty) {
          newBeats.add(beat);
          continue;
        }
        if (trimmed.toUpperCase() == 'N.C.') {
          lastCanonical = '';
          newBeats.add(beat);
          continue;
        }
        final canonical = _canonicalChordIdentity(trimmed);
        if (lastCanonical.isNotEmpty && canonical == lastCanonical) {
          newBeats.add(beat.copyWith(chord: ''));
          updatedMarked.remove(key);
          removedCount++;
        } else {
          lastCanonical = canonical;
          newBeats.add(beat);
        }
      }
      updatedMeasures.add(
        MeasureRow(barNumber: row.barNumber, beats: newBeats),
      );
    }

    if (removedCount > 0) {
      saveGridSnapshot();
      state = state.copyWith(
        measures: updatedMeasures,
        markedBeats: updatedMarked,
        canUndoGrid: _gridHistory.canUndo,
        canRedoGrid: _gridHistory.canRedo,
      );
    }
    return removedCount;
  }

  /// Normaliza un símbolo de acorde a una clave armónica canónica (`rootMod:qual`)
  /// para detectar repeticiones aunque cambie la notación (`Sol` vs `G`, `Si♭` vs `Bb`, `Cmaj` vs `C`).
  String _canonicalChordIdentity(String symbol) {
    final clean = symbol
        .trim()
        .replaceAll('♯', '#')
        .replaceAll('♭', 'b')
        .split('/')
        .first
        .trim();

    int? rootMod;
    String rawQual = '';

    final latMatch = RegExp(
      r'^(Do|Re|Mi|Fa|Sol|La|Si)([#b]?)(.*)$',
      caseSensitive: false,
    ).firstMatch(clean);
    if (latMatch != null) {
      const latMap = {
        'do': 0,
        're': 2,
        'mi': 4,
        'fa': 5,
        'sol': 7,
        'la': 9,
        'si': 11,
      };
      var r = latMap[latMatch.group(1)!.toLowerCase()]!;
      if (latMatch.group(2) == '#') r = (r + 1) % 12;
      if (latMatch.group(2) == 'b') r = (r + 11) % 12;
      rootMod = r;
      rawQual = latMatch.group(3)!;
    } else {
      final amMatch = RegExp(r'^([A-G])([#b]?)(.*)$').firstMatch(clean);
      if (amMatch != null) {
        const amMap = {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11};
        var r = amMap[amMatch.group(1)!]!;
        if (amMatch.group(2) == '#') r = (r + 1) % 12;
        if (amMatch.group(2) == 'b') r = (r + 11) % 12;
        rootMod = r;
        rawQual = amMatch.group(3)!;
      }
    }

    if (rootMod == null) return clean.toLowerCase();
    final q = rawQual.trim().toLowerCase();
    final normQ = (q.isEmpty || q == 'maj' || q == 'major') ? '' : q;
    return '$rootMod:$normQ';
  }

  /// Anula o reactiva un compás completo de forma absoluta.
  /// Cuando un compás está anulado, no se ejecuta ningún acorde en ninguno de sus tiempos.
  void toggleMuteMeasure(int barIndex, {int accordionNumber = 1}) {
    final grid = state.compasGridFor(accordionNumber);
    if (barIndex < 0 || barIndex >= grid.measures.length) return;
    final next = Set<int>.from(grid.mutedMeasures);
    final mutedNow = next.add(barIndex);
    if (!mutedNow) {
      next.remove(barIndex);
    }
    final updatedGrid = grid.copyWith(mutedMeasures: next);
    _replaceGrid(accordionNumber, updatedGrid);
    if (mutedNow && state.selectedBarIndexFor(accordionNumber) == barIndex) {
      final isA2 = accordionNumber == 2;
      final playingNotes = isA2 ? _currentBeatNotes2 : _currentBeatNotes;
      for (final n in playingNotes) {
        _noteOffForPanel(accordionNumber, n);
      }
      playingNotes.clear();
      state = isA2
          ? state.copyWith(
              playingChordNotes2: const {},
              sustainedVisualChord2: '',
              compasVoicingIndex2: 0,
            )
          : state.copyWith(
              playingChordNotes: const {},
              sustainedVisualChord: '',
              compasVoicingIndex: 0,
            );
    }
  }

  /// Activa el modo de selección de destinos desde las cajas de texto.
  /// Al salir del modo, limpia los destinos sin modificar los checkbox.
  void toggleMultiBeatAssignmentMode({int accordionNumber = 1}) {
    final grid = state.compasGridFor(accordionNumber);
    final enabling = !grid.isMultiBeatAssignmentMode;
    _replaceGrid(
      accordionNumber,
      grid.copyWith(
        isMultiBeatAssignmentMode: enabling,
        selection: grid.selection.copyWith(
          targetBeats: const {},
          markedBeats: enabling ? const {} : grid.selection.markedBeats,
        ),
      ),
    );
  }

  /// Alterna una caja como destino de asignación masiva.
  void toggleMultiBeatAssignmentTarget(
    int barIndex,
    int beatIndex, {
    int accordionNumber = 1,
  }) {
    final grid = state.compasGridFor(accordionNumber);
    if (!grid.isMultiBeatAssignmentMode ||
        barIndex < 0 ||
        barIndex >= grid.measures.length ||
        beatIndex < 0 ||
        beatIndex >= grid.measures[barIndex].beats.length) {
      return;
    }

    final targets = Set<int>.from(grid.selection.targetBeats);
    final key = beatKey(barIndex, beatIndex);
    if (!targets.add(key)) targets.remove(key);
    _replaceGrid(
      accordionNumber,
      grid.copyWith(selection: grid.selection.copyWith(targetBeats: targets)),
    );
  }

  /// Marca o desmarca todos los tiempos de la cuadrícula. Si todos los
  /// checkboxes están marcados, los desmarca; si no, los marca a todos.
  void toggleAllBeatMarks({int accordionNumber = 1}) {
    final grid = state.compasGridFor(accordionNumber);
    final total = grid.measures.length * 4;
    if (grid.isMultiBeatAssignmentMode) {
      final allSelected =
          total > 0 && grid.selection.targetBeats.length >= total;
      _replaceGrid(
        accordionNumber,
        grid.copyWith(
          selection: grid.selection.copyWith(
            markedBeats: const {},
            targetBeats: allSelected
                ? const {}
                : {for (var i = 0; i < total; i++) i},
          ),
        ),
      );
      return;
    }
    final allMarked =
        total > 0 &&
        (grid.selection.markedBeats.length >= total ||
            grid.selection.targetBeats.length >= total);
    if (allMarked) {
      _replaceGrid(
        accordionNumber,
        grid.copyWith(selection: grid.selection.clear()),
      );
    } else {
      final allKeys = {for (var i = 0; i < total; i++) i};
      _replaceGrid(
        accordionNumber,
        grid.copyWith(
          selection: grid.selection.copyWith(
            markedBeats: allKeys,
            targetBeats: allKeys,
          ),
        ),
      );
    }
  }

  /// Borra los acordes de la cuadrícula aplicando [DeleteGridChordsCommand]
  /// (Triplas de Hoare {P} C {Q}).
  ///
  /// - Casilla de selección masiva marcada (`deleteAll == true`): limpia todos
  ///   los acordes de la cuadrícula y desmarca todas las casillas
  ///   {Q: forall k in [0, N): chord(k) == '' && markedBeats == {}}.
  /// - Casilla desactivada: borra únicamente los acordes de las casillas
  ///   marcadas directamente (tanto checkboxes como cajas seleccionadas)
  ///   {Q: chord vacía solo para k in targets; el resto permanece intacto}.
  /// Devuelve la cantidad de acordes borrados (0 si no hay nada que borrar).
  int deleteGridChords({required bool deleteAll, int accordionNumber = 1}) {
    final grid = state.compasGridFor(accordionNumber);
    final markedBeats = grid.selection.markedBeats;
    final targetBeats = grid.selection.targetBeats;
    saveGridSnapshot(accordionNumber: accordionNumber);
    final targets = deleteAll
        ? {
            // Casilla masiva activa: targets = todas las posiciones válidas,
            // más cualquier marca residual fuera de rango (la desmarca igual).
            for (var i = 0; i < grid.measures.length * 4; i++) i,
            ...markedBeats,
            ...targetBeats,
          }
        : (grid.isMultiBeatAssignmentMode && targetBeats.isNotEmpty
              ? Set<int>.from(targetBeats)
              : {...markedBeats, ...targetBeats});
    final deleted = _deleteGridChordsAt(
      targets,
      accordionNumber: accordionNumber,
    );
    final updatedGrid = state.compasGridFor(accordionNumber);
    _replaceGrid(
      accordionNumber,
      updatedGrid.copyWith(
        isMultiBeatAssignmentMode: deleteAll
            ? false
            : updatedGrid.isMultiBeatAssignmentMode,
        selection: updatedGrid.selection.copyWith(
          markedBeats: deleteAll || !updatedGrid.isMultiBeatAssignmentMode
              ? const {}
              : updatedGrid.selection.markedBeats,
          targetBeats: const {},
        ),
      ),
    );
    final owner = _gridOwnerFor(accordionNumber);
    state = state.copyWith(
      canUndoGrid: owner == 1 ? _gridHistory.canUndo : state.canUndoGrid,
      canRedoGrid: owner == 1 ? _gridHistory.canRedo : state.canRedoGrid,
      canUndoGrid2: owner == 2 ? _gridHistory2.canUndo : state.canUndoGrid2,
      canRedoGrid2: owner == 2 ? _gridHistory2.canRedo : state.canRedoGrid2,
    );
    if (deleteAll && state.isClearSynced) {
      clearDiapason();
      clearHarmonicSelections();
    }
    return deleted;
  }

  /// Atajo para el borrado total (retrocompatible con código y pruebas existentes).
  int deleteAllGridChords({int accordionNumber = 1}) =>
      deleteGridChords(deleteAll: true, accordionNumber: accordionNumber);

  /// Borra los acordes únicamente de las casillas actualmente marcadas.
  int deleteMarkedGridChords({int accordionNumber = 1}) =>
      deleteGridChords(deleteAll: false, accordionNumber: accordionNumber);

  /// Resetea el cuadro de texto del compás en [barIndex] y [beatIndex] a cadena vacía `''`
  /// para que no se ejecute ningún acorde en dicho pulso (silencio musical).
  ///
  /// Enfoque formal con Triplas de Hoare:
  /// - Precondición {P}: `0 <= barIndex < len(measures)` y `0 <= beatIndex < len(measures[barIndex].beats)`.
  /// - Comando {C}: Snapshot Memento en `_gridHistory`, ejecución de `DeleteGridChordsCommand` con clave objetivo.
  /// - Poscondición {Q}: `measures[barIndex].beats[beatIndex].chord == ''`, celda desmarcada, `canUndoGrid == true`.
  /// - Invariante {I}: Todos los demás pulsos de la cuadrícula conservan intactos sus acordes, fuelles y tiempos.
  bool resetMeasureBeatChord(
    int barIndex,
    int beatIndex, {
    int accordionNumber = 1,
  }) {
    final grid = state.compasGridFor(accordionNumber);
    if (barIndex < 0 || barIndex >= grid.measures.length) return false;
    final row = grid.measures[barIndex];
    if (beatIndex < 0 || beatIndex >= row.beats.length) return false;

    saveGridSnapshot(accordionNumber: accordionNumber);
    final key = barIndex * 4 + beatIndex;
    _deleteGridChordsAt({key}, accordionNumber: accordionNumber);
    return true;
  }

  /// Resetea el cuadro de texto actualmente seleccionado en el compás dejándolo en blanco (`''`)
  /// para asegurar que no se ejecute ningún acorde en ese tiempo musical.
  /// Retorna `true` si la posición era válida y fue reseteada con éxito.
  bool resetSelectedBeatChord({int accordionNumber = 1}) {
    final bar = state.selectedBarIndexFor(accordionNumber);
    final beat = state.selectedBeatIndexFor(accordionNumber);
    if (bar == null || beat == null) return false;
    return resetMeasureBeatChord(bar, beat, accordionNumber: accordionNumber);
  }

  /// Acción unificada de borrado y reseteo (SOLID / Command Pattern):
  /// - Si hay cuadros seleccionados/marcados: borra los acordes de dichos cuadros.
  /// - Si no hay casillas marcadas pero hay un cuadro de texto activo: lo resetea a silencio (`''`).
  /// Retorna la cantidad de acordes eliminados o reseteados.
  int deleteOrResetGridChords({int accordionNumber = 1}) {
    final grid = state.compasGridFor(accordionNumber);
    final hasMarks =
        grid.selection.markedBeats.isNotEmpty ||
        grid.selection.targetBeats.isNotEmpty;
    if (hasMarks) {
      final totalBeats = grid.measures.length * 4;
      final allMarked =
          totalBeats > 0 && grid.selection.markedBeats.length >= totalBeats;
      return deleteGridChords(
        deleteAll: allMarked,
        accordionNumber: accordionNumber,
      );
    }
    final bar = state.selectedBarIndexFor(accordionNumber);
    final beat = state.selectedBeatIndexFor(accordionNumber);
    if (bar != null && beat != null) {
      final hadChord =
          bar >= 0 &&
          bar < grid.measures.length &&
          beat >= 0 &&
          beat < grid.measures[bar].beats.length &&
          grid.measures[bar].beats[beat].chord.isNotEmpty;
      final ok = resetSelectedBeatChord(accordionNumber: accordionNumber);
      return (ok && hadChord) ? 1 : 0;
    }
    return 0;
  }

  /// Núcleo atómico de borrado: crea, verifica {P}, ejecuta {C} y publica
  /// {Q} del comando sin conocer la estrategia de selección de las claves.
  int _deleteGridChordsAt(Set<int> targetKeys, {int accordionNumber = 1}) {
    if (targetKeys.isEmpty) return 0;
    final grid = state.compasGridFor(accordionNumber);
    final command = DeleteGridChordsCommand(
      currentMeasures: grid.measures,
      currentMarkedBeats: grid.selection.markedBeats,
      targetKeys: targetKeys,
    );
    if (!command.canExecute()) return 0;
    final result = command.execute();
    _replaceGrid(
      accordionNumber,
      grid.copyWith(
        measures: result.updatedMeasures,
        selection: grid.selection.copyWith(
          markedBeats: result.updatedMarkedBeats,
          targetBeats: const {},
        ),
      ),
    );
    final owner = _gridOwnerFor(accordionNumber);
    state = state.copyWith(
      canUndoGrid: owner == 1 ? _gridHistory.canUndo : state.canUndoGrid,
      canRedoGrid: owner == 1 ? _gridHistory.canRedo : state.canRedoGrid,
      canUndoGrid2: owner == 2 ? _gridHistory2.canUndo : state.canUndoGrid2,
      canRedoGrid2: owner == 2 ? _gridHistory2.canRedo : state.canRedoGrid2,
    );
    return result.deletedCount;
  }

  void setBeatChord(int barIdx, int beatIdx, String chord) {
    saveGridSnapshot();
    final newMeasures = state.measures.map((m) {
      if (m.barNumber - 1 != barIdx) return m;
      final newBeats = m.beats.map((b) {
        if (b.beatIndex != beatIdx) return b;
        return b.copyWith(chord: chord);
      }).toList();
      return MeasureRow(barNumber: m.barNumber, beats: newBeats);
    }).toList();
    state = state.copyWith(
      measures: newMeasures,
      canUndoGrid: _gridHistory.canUndo,
      canRedoGrid: _gridHistory.canRedo,
    );
  }

  void addMeasure() {
    final nextBar = state.measures.length + 1;
    final newRow = MeasureRow(
      barNumber: nextBar,
      beats: List.generate(4, (beatIdx) {
        final timeSec = ((nextBar - 1) * 4 + beatIdx) * 0.5;
        final mins = (timeSec ~/ 60).toString().padLeft(2, '0');
        final secs = ((timeSec % 60).toInt()).toString().padLeft(2, '0');
        return MeasureBeat(
          barIndex: nextBar - 1,
          beatIndex: beatIdx,
          chord: '',
          timeText: '$mins:$secs',
        );
      }),
    );
    state = state.copyWith(measures: [...state.measures, newRow]);
  }

  void clearAllGridChords() {
    saveGridSnapshot();
    final cleared = state.measures.map((m) {
      return MeasureRow(
        barNumber: m.barNumber,
        beats: m.beats.map((b) => b.copyWith(chord: '')).toList(),
      );
    }).toList();
    state = state.copyWith(
      measures: cleared,
      canUndoGrid: _gridHistory.canUndo,
      canRedoGrid: _gridHistory.canRedo,
    );
  }

  void updateMeasureBeat(
    int barIndex,
    int beatIndex,
    String chord, {
    int accordionNumber = 1,
  }) {
    final grid = state.compasGridFor(accordionNumber);
    if (barIndex < 0 || barIndex >= grid.measures.length) return;
    final row = grid.measures[barIndex];
    if (beatIndex < 0 || beatIndex >= row.beats.length) return;

    saveGridSnapshot(accordionNumber: accordionNumber);
    final updatedBeats = List<MeasureBeat>.from(row.beats);
    updatedBeats[beatIndex] = updatedBeats[beatIndex].copyWith(chord: chord);

    final updatedMeasures = List<MeasureRow>.from(grid.measures);
    updatedMeasures[barIndex] = MeasureRow(
      barNumber: row.barNumber,
      beats: updatedBeats,
    );

    final beatBellows = updatedBeats[beatIndex].bellows;
    final nextBellows = beatBellows;

    // Sincronización bidireccional inmediata con el constructor armónico
    final chordSelection = ChordCatalog.constructorSelectionForSymbol(chord);
    final owner = _gridOwnerFor(accordionNumber);
    final isEditingConstructor = owner == 2
        ? state.freeChord2.isBeingEdited
        : state.isFreeChordBeingEdited;
    final shouldSyncConstructor =
        !isEditingConstructor && chordSelection != null;
    final resetTranslationVoicing =
        owner == 1 && state.isTransposeA2Active && shouldSyncConstructor;
    final translationVoicing2 = resetTranslationVoicing
        ? _initialTranslationVoicingSelection(
            chordSelection.root,
            chordSelection.type,
            extension: chordSelection.extension,
          )
        : null;

    final nextMarked = _syncMarkedBeatOnChordEdit(
      grid.selection.markedBeats,
      barIndex,
      beatIndex,
      chord,
    );
    final nextGrid = grid.copyWith(
      measures: updatedMeasures,
      selection: grid.selection.copyWith(markedBeats: nextMarked),
    );
    _replaceGrid(accordionNumber, nextGrid);

    if (owner == 2) {
      state = state.copyWith(
        selectedBarIndex2: barIndex,
        selectedBeatIndex2: beatIndex,
        isManualBeatSelection2: true,
        bellows2: nextBellows,
        canUndoGrid2: _gridHistory2.canUndo,
        canRedoGrid2: _gridHistory2.canRedo,
        freeChord2: shouldSyncConstructor
            ? state.freeChord2.copyWith(
                root: chordSelection.root,
                type: chordSelection.type,
                fourth: chordSelection.extension,
                bass: chordSelection.bass,
                scaleHarmonicMode: chordSelection.structure,
                isFixed: false,
                isBeingEdited: false,
              )
            : state.freeChord2,
      );
    } else {
      state = state.copyWith(
        measures: updatedMeasures,
        markedBeats: nextMarked,
        selectedBarIndex: barIndex,
        selectedBeatIndex: beatIndex,
        bellows1: nextBellows,
        canUndoGrid: _gridHistory.canUndo,
        canRedoGrid: _gridHistory.canRedo,
        freeChordRoot: shouldSyncConstructor
            ? chordSelection.root
            : state.freeChordRoot,
        freeChordType: shouldSyncConstructor
            ? chordSelection.type
            : state.freeChordType,
        freeChordFourth: shouldSyncConstructor
            ? chordSelection.extension
            : state.freeChordFourth,
        freeChordBass: shouldSyncConstructor
            ? chordSelection.bass
            : state.freeChordBass,
        freeChordScaleHarmonicMode: shouldSyncConstructor
            ? chordSelection.structure
            : state.freeChordScaleHarmonicMode,
        isFreeChordBeingEdited: state.isFreeChordBeingEdited,
        compasVoicingIndex2: resetTranslationVoicing
            ? (translationVoicing2?.index ?? 0)
            : state.compasVoicingIndex2,
        bellows2: translationVoicing2?.bellows ?? state.bellows2,
      );
    }
    _persistMeasuresState();
  }

  /// Edita y sincroniza formalmente los tiempos de inicio y fin de un compás/cuadro (Hoare Triples + SRP).
  ///
  /// {P}: `barIndex` y `beatIndex` válidos dentro de `measures`, y si se proveen ambos, `startTime <= endTime`.
  /// {Q}: el cuadro de compás actualiza su etiqueta `timeText`, `startTime` y `endTime`.
  void updateMeasureBeatTiming({
    required int barIndex,
    required int beatIndex,
    required double startTime,
    required double endTime,
    int accordionNumber = 1,
  }) {
    final grid = state.compasGridFor(accordionNumber);
    require(
      'updateMeasureBeatTiming',
      'índice de compás y tiempo dentro de rango',
      barIndex >= 0 &&
          barIndex < grid.measures.length &&
          beatIndex >= 0 &&
          beatIndex < grid.measures[barIndex].beats.length,
    );
    require(
      'updateMeasureBeatTiming',
      'startTime no negativo y menor o igual que endTime',
      startTime >= 0.0 && startTime <= endTime,
    );

    final row = grid.measures[barIndex];
    final updatedBeats = List<MeasureBeat>.from(row.beats);
    final minSecStr = _formatTimeSeconds(startTime);

    updatedBeats[beatIndex] = updatedBeats[beatIndex].copyWith(
      timeText: minSecStr,
      startTime: startTime,
      endTime: endTime,
    );

    final updatedMeasures = List<MeasureRow>.from(grid.measures);
    updatedMeasures[barIndex] = MeasureRow(
      barNumber: row.barNumber,
      beats: updatedBeats,
    );

    _replaceGrid(accordionNumber, grid.copyWith(measures: updatedMeasures));

    ensure(
      'updateMeasureBeatTiming',
      'el cuadro del compás refleja el tiempo actualizado',
      state
                  .compasGridFor(accordionNumber)
                  .measures[barIndex]
                  .beats[beatIndex]
                  .startTime ==
              startTime &&
          state
                  .compasGridFor(accordionNumber)
                  .measures[barIndex]
                  .beats[beatIndex]
                  .endTime ==
              endTime,
    );
  }

  static String _formatTimeSeconds(double seconds) {
    final totalSec = seconds.toInt();
    final mins = (totalSec ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSec % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  /// Alterna el modo de propagación de fuelle en cascada para todos los acordes idénticos.
  void toggleCascadeBellows() {
    state = state.copyWith(
      isCascadeBellowsActive: !state.isCascadeBellowsActive,
    );
  }

  /// Define el fuelle (Abre o Cierra) para un tiempo del compás.
  /// Solo es válido para cuadros que tengan un acorde registrado.
  /// Si [cascadeToSameChord] es true (o state.isCascadeBellowsActive está activo),
  /// aplica el mismo fuelle en cascada a todos los cuadros con ese mismo acorde.
  void setBeatBellows(
    int barIndex,
    int beatIndex,
    BellowsMode bellows, {
    bool? cascadeToSameChord,
    int accordionNumber = 1,
  }) {
    final grid = state.compasGridFor(accordionNumber);
    if (barIndex < 0 || barIndex >= grid.measures.length) return;
    final row = grid.measures[barIndex];
    if (beatIndex < 0 || beatIndex >= row.beats.length) return;

    final targetBeat = row.beats[beatIndex];
    if (targetBeat.chord.trim().isEmpty) return;

    final shouldCascade = cascadeToSameChord ?? state.isCascadeBellowsActive;
    final newBellows = targetBeat.bellows == bellows
        ? BellowsMode.both
        : bellows;

    saveGridSnapshot(accordionNumber: accordionNumber);

    List<MeasureRow> updatedMeasures;
    final key = beatKey(barIndex, beatIndex);

    if (shouldCascade) {
      final cmd = CascadeChordBellowsCommand(
        measures: grid.measures,
        targetBarIndex: barIndex,
        targetBeatIndex: beatIndex,
        newBellows: newBellows,
        cascade: true,
      );
      updatedMeasures = cmd.execute();
    } else if (grid.selection.markedBeats.contains(key)) {
      updatedMeasures = List<MeasureRow>.from(grid.measures);
      for (final markedKey in grid.selection.markedBeats) {
        final bIdx = markedKey ~/ 4;
        final tIdx = markedKey % 4;
        if (bIdx >= 0 && bIdx < updatedMeasures.length) {
          final r = updatedMeasures[bIdx];
          if (tIdx >= 0 && tIdx < r.beats.length) {
            final bts = List<MeasureBeat>.from(r.beats);
            if (bts[tIdx].chord.trim().isNotEmpty) {
              bts[tIdx] = bts[tIdx].copyWith(bellows: newBellows);
              updatedMeasures[bIdx] = MeasureRow(
                barNumber: r.barNumber,
                beats: bts,
              );
            }
          }
        }
      }
    } else {
      updatedMeasures = List<MeasureRow>.from(grid.measures);
      final beats = List<MeasureBeat>.from(row.beats);
      beats[beatIndex] = targetBeat.copyWith(bellows: newBellows);
      updatedMeasures[barIndex] = MeasureRow(
        barNumber: row.barNumber,
        beats: beats,
      );
    }

    final remainingYellow = Set<int>.from(grid.yellowDecisionBeats);
    if (shouldCascade) {
      final targetNormalized = targetBeat.chord.trim().toLowerCase();
      for (var b = 0; b < updatedMeasures.length; b++) {
        for (var t = 0; t < updatedMeasures[b].beats.length; t++) {
          if (updatedMeasures[b].beats[t].chord.trim().toLowerCase() ==
              targetNormalized) {
            remainingYellow.remove(beatKey(b, t));
          }
        }
      }
    } else if (grid.selection.markedBeats.contains(key)) {
      remainingYellow.removeAll(grid.selection.markedBeats);
    } else {
      remainingYellow.remove(key);
    }

    _replaceGrid(
      accordionNumber,
      grid.copyWith(
        measures: updatedMeasures,
        yellowDecisionBeats: remainingYellow,
      ),
    );
    if (_gridOwnerFor(accordionNumber) == 2) {
      state = state.copyWith(
        selectedBarIndex2: barIndex,
        selectedBeatIndex2: beatIndex,
        bellows2: newBellows,
        canUndoGrid2: _gridHistory2.canUndo,
        canRedoGrid2: _gridHistory2.canRedo,
      );
    } else {
      state = state.copyWith(
        selectedBarIndex: barIndex,
        selectedBeatIndex: beatIndex,
        bellows1: newBellows,
        canUndoGrid: _gridHistory.canUndo,
        canRedoGrid: _gridHistory.canRedo,
      );
    }
  }

  /// Analiza los acordes en la cuadrícula de compases según el diapasón del acordeón especificado.
  /// - Asigna automáticamente push a los que solo están completos cerrando.
  /// - Asigna automáticamente pull a los que solo están completos abriendo.
  /// - Marca en amarillo (yellowDecisionBeats) los acordes completos abriendo o cerrando para decidir y aplicar.
  Map<String, int> assignCompleteChordsBellows(int accordionNumber) {
    final isPrimary = accordionNumber == 1;
    final treble = isPrimary ? state.trebleData1 : state.trebleData2;
    final grid = state.compasGridFor(accordionNumber);

    final pullPcs = <int>{};
    final pushPcs = <int>{};
    for (final row in treble.values) {
      for (final btn in row) {
        pullPcs.add(btn.pull % 12);
        pushPcs.add(btn.push % 12);
      }
    }

    final newYellow = <int>{};
    int assignedCount = 0;
    int yellowCount = 0;
    int incompleteCount = 0;

    final updatedMeasures = grid.measures.map((measure) {
      final updatedBeats = measure.beats.map((beat) {
        final chord = beat.chord.trim();
        if (chord.isEmpty) return beat;

        final chordPcs = ChordCatalog.pitchClassesForChordSymbol(chord);
        if (chordPcs.isEmpty) return beat;

        final isCompletePush = chordPcs.difference(pushPcs).isEmpty;
        final isCompletePull = chordPcs.difference(pullPcs).isEmpty;
        final key = beat.barIndex * 4 + beat.beatIndex;

        if (isCompletePush && !isCompletePull) {
          assignedCount++;
          return beat.copyWith(bellows: BellowsMode.push);
        } else if (!isCompletePush && isCompletePull) {
          assignedCount++;
          return beat.copyWith(bellows: BellowsMode.pull);
        } else if (isCompletePush && isCompletePull) {
          yellowCount++;
          newYellow.add(key);
          return beat;
        } else {
          incompleteCount++;
          return beat;
        }
      }).toList();

      return MeasureRow(barNumber: measure.barNumber, beats: updatedBeats);
    }).toList();

    saveGridSnapshot(accordionNumber: accordionNumber);
    _replaceGrid(
      accordionNumber,
      grid.copyWith(measures: updatedMeasures, yellowDecisionBeats: newYellow),
    );

    return {
      'assigned': assignedCount,
      'yellow': yellowCount,
      'incomplete': incompleteCount,
    };
  }

  /// Selecciona (marca con checkbox) todos los tiempos cuyos acordes tienen notas completas.
  int selectCompleteChordsBeats(int accordionNumber) {
    final isPrimary = accordionNumber == 1;
    final treble = isPrimary ? state.trebleData1 : state.trebleData2;
    final grid = state.compasGridFor(accordionNumber);

    final pullPcs = <int>{};
    final pushPcs = <int>{};
    for (final row in treble.values) {
      for (final btn in row) {
        pullPcs.add(btn.pull % 12);
        pushPcs.add(btn.push % 12);
      }
    }

    final completeKeys = <int>{};
    for (final measure in grid.measures) {
      for (final beat in measure.beats) {
        final chord = beat.chord.trim();
        if (chord.isEmpty) continue;
        final chordPcs = ChordCatalog.pitchClassesForChordSymbol(chord);
        if (chordPcs.isEmpty) continue;
        final isCompletePush = chordPcs.difference(pushPcs).isEmpty;
        final isCompletePull = chordPcs.difference(pullPcs).isEmpty;
        if (isCompletePush || isCompletePull) {
          completeKeys.add(beat.barIndex * 4 + beat.beatIndex);
        }
      }
    }

    _replaceGrid(
      accordionNumber,
      grid.copyWith(
        selection: grid.selection.copyWith(markedBeats: completeKeys),
      ),
    );
    return completeKeys.length;
  }

  /// Marca en amarillo todos los tiempos cuyos acordes están completos tanto abriendo como cerrando
  /// (abriendo o cerrando) para que el usuario pueda decidir.
  int markYellowDecisionBeats(int accordionNumber) {
    final isPrimary = accordionNumber == 1;
    final treble = isPrimary ? state.trebleData1 : state.trebleData2;
    final grid = state.compasGridFor(accordionNumber);

    final pullPcs = <int>{};
    final pushPcs = <int>{};
    for (final row in treble.values) {
      for (final btn in row) {
        pullPcs.add(btn.pull % 12);
        pushPcs.add(btn.push % 12);
      }
    }

    final yellowKeys = <int>{};
    for (final measure in grid.measures) {
      for (final beat in measure.beats) {
        final chord = beat.chord.trim();
        if (chord.isEmpty) continue;
        final chordPcs = ChordCatalog.pitchClassesForChordSymbol(chord);
        if (chordPcs.isEmpty) continue;
        final isCompletePush = chordPcs.difference(pushPcs).isEmpty;
        final isCompletePull = chordPcs.difference(pullPcs).isEmpty;
        if (isCompletePush && isCompletePull) {
          yellowKeys.add(beat.barIndex * 4 + beat.beatIndex);
        }
      }
    }

    _replaceGrid(
      accordionNumber,
      grid.copyWith(yellowDecisionBeats: yellowKeys),
    );
    return yellowKeys.length;
  }

  /// Aplica la decisión de fuelle (Abre o Cierra) a todos los acordes resaltados en amarillo
  /// y limpia el resaltado de decisión (Command Pattern + Memento).
  int applyYellowDecision(BellowsMode mode, [Set<int>? specificKeys]) =>
      _applyYellowDecision(mode, specificKeys, 1);

  int applyYellowDecisionFor(
    BellowsMode mode, {
    required int accordionNumber,
    Set<int>? specificKeys,
  }) => _applyYellowDecision(mode, specificKeys, accordionNumber);

  int _applyYellowDecision(
    BellowsMode mode,
    Set<int>? specificKeys,
    int accordionNumber,
  ) {
    final grid = state.compasGridFor(accordionNumber);
    final targets = specificKeys ?? grid.yellowDecisionBeats;
    if (targets.isEmpty) return 0;

    saveGridSnapshot(accordionNumber: accordionNumber);

    final result = ApplyYellowDecisionCommand(
      measures: grid.measures,
      yellowDecisionBeats: grid.yellowDecisionBeats,
      mode: mode,
      specificTargets: specificKeys,
    ).execute();

    _replaceGrid(
      accordionNumber,
      grid.copyWith(
        measures: result.updatedMeasures,
        yellowDecisionBeats: result.remainingYellowBeats,
      ),
    );
    return result.appliedCount;
  }

  /// Limpia las marcas amarillas de decisión de fuelle.
  void clearYellowDecisionBeats({int accordionNumber = 1}) {
    final grid = state.compasGridFor(accordionNumber);
    _replaceGrid(accordionNumber, grid.copyWith(yellowDecisionBeats: const {}));
  }

  /// Asigna el acorde del constructor a todas las casillas marcadas.
  /// Devuelve el símbolo asignado, o `null` si no hay acorde o destinos válidos.
  String? assignFreeChordToMarkedBeats({int accordionNumber = 1}) {
    final grid = state.compasGridFor(accordionNumber);
    return _assignFreeChordToBeatKeys(
      grid.selection.markedBeats,
      accordionNumber: accordionNumber,
    );
  }

  /// Asigna el acorde del constructor a las cajas seleccionadas en modo múltiple.
  /// {P}: el modo está activo y existen destinos válidos.
  /// {Q}: los destinos reciben el acorde y la selección queda limpia.
  String? assignFreeChordToMultiBeatTargets({int accordionNumber = 1}) {
    final grid = state.compasGridFor(accordionNumber);
    if (!grid.isMultiBeatAssignmentMode) return null;
    final symbol = _assignFreeChordToBeatKeys(
      grid.selection.targetBeats,
      accordionNumber: accordionNumber,
    );
    if (symbol == null) return null;
    _replaceGrid(
      accordionNumber,
      grid.copyWith(
        isMultiBeatAssignmentMode: false,
        selection: grid.selection.copyWith(targetBeats: const {}),
      ),
    );
    return symbol;
  }

  /// Combina las celdas seleccionadas en modo múltiple usando el primer acorde no vacío.
  /// {P}: existen al menos 2 celdas seleccionadas y alguna contiene un acorde.
  /// {Q}: todas las celdas seleccionadas adoptan ese acorde y la selección queda limpia.
  String? combineMultiBeatTargets({int accordionNumber = 1}) {
    final grid = state.compasGridFor(accordionNumber);
    final targets = grid.selection.targetBeats;
    if (targets.length < 2) return null;

    final sortedKeys = targets.toList()..sort();
    String? sourceChord;
    BellowsMode? sourceBellows;

    for (final key in sortedKeys) {
      final m = key ~/ 4;
      final b = key % 4;
      if (m >= 0 &&
          m < grid.measures.length &&
          b >= 0 &&
          b < grid.measures[m].beats.length) {
        final beat = grid.measures[m].beats[b];
        if (beat.chord.trim().isNotEmpty) {
          sourceChord = beat.chord.trim();
          sourceBellows = beat.bellows;
          break;
        }
      }
    }

    if (sourceChord == null) return null;

    saveGridSnapshot(accordionNumber: accordionNumber);
    final updatedMeasures = List<MeasureRow>.from(grid.measures);
    for (final key in sortedKeys) {
      final m = key ~/ 4;
      final b = key % 4;
      if (m >= 0 &&
          m < updatedMeasures.length &&
          b >= 0 &&
          b < updatedMeasures[m].beats.length) {
        final row = updatedMeasures[m];
        final updatedBeats = List<MeasureBeat>.from(row.beats);
        updatedBeats[b] = updatedBeats[b].copyWith(
          chord: sourceChord,
          bellows: sourceBellows ?? updatedBeats[b].bellows,
        );
        updatedMeasures[m] = MeasureRow(
          barNumber: row.barNumber,
          beats: updatedBeats,
        );
      }
    }

    _replaceGrid(
      accordionNumber,
      grid.copyWith(
        measures: updatedMeasures,
        isMultiBeatAssignmentMode: false,
        selection: grid.selection.copyWith(targetBeats: const {}),
      ),
    );
    final owner = _gridOwnerFor(accordionNumber);
    state = state.copyWith(
      canUndoGrid: owner == 1 ? _gridHistory.canUndo : state.canUndoGrid,
      canRedoGrid: owner == 1 ? _gridHistory.canRedo : state.canRedoGrid,
      canUndoGrid2: owner == 2 ? _gridHistory2.canUndo : state.canUndoGrid2,
      canRedoGrid2: owner == 2 ? _gridHistory2.canRedo : state.canRedoGrid2,
    );
    return sourceChord;
  }

  String? _assignFreeChordToBeatKeys(
    Set<int> targetKeys, {
    int accordionNumber = 1,
  }) {
    final symbol = _freeChordSymbol(accordionNumber);
    if (symbol == null || targetKeys.isEmpty) return null;

    final grid = state.compasGridFor(accordionNumber);
    saveGridSnapshot(accordionNumber: accordionNumber);
    final updatedMeasures = List<MeasureRow>.from(grid.measures);
    var applied = false;
    for (final key in targetKeys) {
      final barIndex = key ~/ 4;
      final beatIndex = key % 4;
      if (barIndex < 0 || barIndex >= updatedMeasures.length) continue;

      final row = updatedMeasures[barIndex];
      if (beatIndex < 0 || beatIndex >= row.beats.length) continue;

      final beats = List<MeasureBeat>.from(row.beats);
      beats[beatIndex] = beats[beatIndex].copyWith(chord: symbol);
      updatedMeasures[barIndex] = MeasureRow(
        barNumber: row.barNumber,
        beats: beats,
      );
      applied = true;
    }

    if (!applied) return null;
    _replaceGrid(accordionNumber, grid.copyWith(measures: updatedMeasures));
    return symbol;
  }

  /// Inserta el acorde generado en el constructor en la casilla enfocada.
  /// Devuelve el símbolo insertado, o `null` si no hay acorde o destino válido.
  String? insertFreeChordIntoSelectedCell({int accordionNumber = 1}) {
    final symbol = _freeChordSymbol(accordionNumber);
    if (symbol == null) return null;

    final grid = state.compasGridFor(accordionNumber);
    final barIndex = state.selectedBarIndexFor(accordionNumber);
    final beatIndex = state.selectedBeatIndexFor(accordionNumber);
    if (barIndex == null || beatIndex == null) return null;
    if (barIndex < 0 || barIndex >= grid.measures.length) return null;
    final row = grid.measures[barIndex];
    if (beatIndex < 0 || beatIndex >= row.beats.length) return null;

    final key = beatKey(barIndex, beatIndex);
    updateMeasureBeat(
      barIndex,
      beatIndex,
      symbol,
      accordionNumber: accordionNumber,
    );
    final updatedGrid = state.compasGridFor(accordionNumber);
    _replaceGrid(
      accordionNumber,
      updatedGrid.copyWith(
        selection: updatedGrid.selection.copyWith(
          markedBeats: Set<int>.from(updatedGrid.selection.markedBeats)
            ..add(key),
        ),
      ),
    );
    return symbol;
  }

  /// Inserta el acorde del constructor en los tiempos marcados o, si no hay
  /// marcas, en la casilla enfocada. Conserva el comportamiento anterior para
  /// consumidores existentes; la interfaz ofrece acciones separadas.
  String? insertFreeChordIntoSelectedBeat({int accordionNumber = 1}) {
    if (state.compasGridFor(accordionNumber).selection.markedBeats.isNotEmpty) {
      return assignFreeChordToMarkedBeats(accordionNumber: accordionNumber);
    }
    return insertFreeChordIntoSelectedCell(accordionNumber: accordionNumber);
  }

  String? _freeChordSymbol([int accordionNumber = 1]) {
    final freeChord = state.freeChordFor(accordionNumber);
    final symbol = ChordCatalog.symbolFor(
      root: freeChord.root,
      type: freeChord.type,
      extension: freeChord.fourth,
      bass: freeChord.bass,
      latin: state.notation != NotationMode.alemana,
    );
    return symbol.isEmpty ? null : symbol;
  }

  /// Activa o desactiva la visibilidad del modal movible de asignación múltiple de acorde.
  void setShowMultiBeatModal(bool show) {
    if (show) {
      final symbol = (state.multiBeatChord?.trim().isNotEmpty == true)
          ? state.multiBeatChord!.trim()
          : ChordCatalog.symbolFor(
              root: state.freeChordRoot,
              type: state.freeChordType,
              extension: state.freeChordFourth,
              latin: state.notation != NotationMode.alemana,
            );
      // Recolectar todas las posiciones actuales de este acorde en todos los compases y cuadros
      final positions = <String>[];
      final chordMarkedBeats = <int>{};
      for (var m = 0; m < state.measures.length; m++) {
        for (var b = 0; b < state.measures[m].beats.length; b++) {
          if (state.measures[m].beats[b].chord.trim() == symbol) {
            positions.add('${m + 1}.${b + 1}');
            chordMarkedBeats.add(beatKey(m, b));
          }
        }
      }
      final pattern = positions.isNotEmpty
          ? positions.join(', ')
          : (state.multiBeatChord == symbol ? state.multiBeatPattern : '');

      state = state.copyWith(
        showMultiBeatModal: true,
        multiBeatChord: symbol,
        multiBeatPattern: pattern,
        markedBeats: chordMarkedBeats.isNotEmpty
            ? chordMarkedBeats
            : state.markedBeats,
      );
    } else {
      state = state.copyWith(showMultiBeatModal: false);
    }
  }

  /// Alterna el estado del modal movible para el acorde actual del constructor armónico.
  void toggleMultiBeatModal() {
    setShowMultiBeatModal(!state.showMultiBeatModal);
  }

  /// Abre el modal movible enfocado en un acorde específico y precarga sus posiciones.
  /// Además, deja seleccionados (marcados) todos los cuadros donde se encuentra este acorde.
  void openMultiBeatModalForChord(String chord, {String? pattern}) {
    final effectiveChord = chord.trim();
    String effectivePattern = pattern ?? '';
    final positions = <String>[];
    final chordMarkedBeats = <int>{};

    for (var m = 0; m < state.measures.length; m++) {
      for (var b = 0; b < state.measures[m].beats.length; b++) {
        if (state.measures[m].beats[b].chord.trim() == effectiveChord) {
          positions.add('${m + 1}.${b + 1}');
          chordMarkedBeats.add(beatKey(m, b));
        }
      }
    }

    if (pattern == null && effectiveChord.isNotEmpty) {
      effectivePattern = positions.join(', ');
    }

    state = state.copyWith(
      showMultiBeatModal: true,
      multiBeatChord: effectiveChord,
      multiBeatPattern: effectivePattern,
      markedBeats: chordMarkedBeats.isNotEmpty
          ? chordMarkedBeats
          : state.markedBeats,
      selectedBarIndex: positions.isNotEmpty
          ? int.parse(positions.first.split('.').first) - 1
          : state.selectedBarIndex,
      selectedBeatIndex: positions.isNotEmpty
          ? int.parse(positions.first.split('.').last) - 1
          : state.selectedBeatIndex,
    );
  }

  /// Aplica el acorde en múltiples compases según el patrón "Compás.Cuadro" (ej: "1.1, 2.3, 5.2").
  /// Expande automáticamente los compases de la cuadrícula si el patrón requiere compases adicionales.
  /// Si [replaceExisting] es true, limpia las asignaciones previas de este acorde para reflejar exactamente la edición.
  /// Todos los cuadros registrados quedan seleccionados en [markedBeats].
  int applyMultiBeatChord({
    required String chord,
    required String pattern,
    bool replaceExisting = true,
    double? startTime,
    double? endTime,
  }) {
    if (chord.trim().isEmpty) return 0;
    final positions = parseMultiBeatPositions(pattern);
    if (positions.isEmpty) return 0;

    _gridHistory.saveSnapshot(
      measures: state.measures,
      markedBeats: state.markedBeats,
      yellowDecisionBeats: state.yellowDecisionBeats,
    );

    final command = ApplyMultiBeatChordCommand(
      chord: chord,
      pattern: pattern,
      currentMeasures: state.measures,
      replaceExisting: replaceExisting,
      startTime: startTime,
      endTime: endTime,
    );
    final result = command.execute();
    if (result.appliedCount == 0) return 0;

    state = state.copyWith(
      measures: result.updatedMeasures,
      multiBeatChord: chord.trim(),
      multiBeatPattern: pattern,
      markedBeats: result.markedBeats,
      selectedBarIndex: positions.first.barNumber - 1,
      selectedBeatIndex: positions.first.beatNumber - 1,
    );

    return result.appliedCount;
  }

  /// Parsea tokens en formato "Compás.Cuadro" (1-indexed, ej: "1.1, 2.3, 5.2").
  static List<({int barNumber, int beatNumber})> parseMultiBeatPositions(
    String pattern,
  ) {
    final result = <({int barNumber, int beatNumber})>[];
    if (pattern.trim().isEmpty) return result;

    final tokens = pattern.split(',');
    for (final rawToken in tokens) {
      final token = rawToken.trim();
      if (token.isEmpty) continue;
      final parts = token.split(RegExp(r'[.:\-]'));
      if (parts.length >= 2) {
        final bar = int.tryParse(parts[0].trim());
        final beat = int.tryParse(parts[1].trim());
        if (bar != null && bar >= 1 && beat != null && beat >= 1 && beat <= 4) {
          result.add((barNumber: bar, beatNumber: beat));
        }
      }
    }
    return result;
  }

  /// Exporta los compases actuales a formato JSON (incluye 4 secciones por compás con sus acordes, fuelle, afinación y tiempos marcados).
  String exportMeasuresToJson({String? name}) {
    return MeasureJsonSerializer.exportToJson(
      state.measures,
      bpm: state.audioReport?.bpm,
      name: name,
      tuning: state.tuning1.name,
      markedBeats: state.markedBeats,
    );
  }

  /// Restaura los compases a partir de una cadena JSON y actualiza el estado.
  bool loadMeasuresFromJson(String jsonContent) {
    try {
      final parsed = MeasureJsonSerializer.parseJsonData(jsonContent);
      if (parsed.measures.isEmpty) return false;
      state = state.copyWith(
        measures: parsed.measures,
        markedBeats: parsed.markedBeats,
        selectedBarIndex: 0,
        selectedBeatIndex: 0,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Exporta los compases actuales a formato XML de AppCordeón, incluyendo
  /// el nombre del audio vinculado, versión, BPM, afinación y partitura MusicXML si existe.
  String exportMeasuresToXml({
    required String audioName,
    required String version,
  }) {
    String? embeddedScore;
    if (state.audioReport != null) {
      try {
        embeddedScore = generateAudioMelodyMusicXml(vocalSuppression: false);
      } catch (_) {
        embeddedScore = null;
      }
    }
    return CompasXmlSerializer.serialize(
      audioName: audioName,
      version: version,
      linkedAudioFile: state.loadedAudioFileName ?? '',
      bpm: (state.audioReport?.bpm ?? state.manualMetronomeBpm).toDouble(),
      tuningName: state.tuning1.name,
      measures: state.measures,
      embeddedScoreXml: embeddedScore,
    );
  }

  /// Restaura los compases a partir de un documento XML de AppCordeón.
  CompasXmlRecord? loadMeasuresFromXml(
    String xmlContent, {
    String fileName = '',
  }) {
    try {
      final parsed = CompasXmlSerializer.parse(xmlContent, fileName: fileName);
      if (parsed == null || parsed.measures.isEmpty) return null;
      saveGridSnapshot();
      state = state.copyWith(
        measures: parsed.measures,
        selectedBarIndex: 0,
        selectedBeatIndex: 0,
        manualMetronomeBpm: parsed.bpm.clamp(40.0, 240.0),
        canUndoGrid: _gridHistory.canUndo,
        canRedoGrid: _gridHistory.canRedo,
      );
      return parsed;
    } catch (_) {
      return null;
    }
  }

  // Sección 5: Acorde Libre
  // Al seleccionar una nota o sus modificaciones, limpia el estado actual del
  // diapasón (acorde previo, escala, botones activos) y actualiza el acorde.
  void setFreeChordRoot(
    int root, {
    bool noteOnly = false,
    int accordionNumber = 1,
  }) {
    _stopScaleIfAffected(accordionNumber);
    if (_targetsIndependentA2(accordionNumber)) {
      final fc2 = state.freeChord2;
      final isClearing = fc2.root == root;
      final nextType = (isClearing || noteOnly)
          ? ''
          : (fc2.type.isEmpty ? 'maj' : fc2.type);
      final defVoicing2 = (!isClearing && !noteOnly && root >= 0)
          ? _lookupDefaultFreeChordVoicing(2, root, nextType)
          : null;
      state = state.copyWith(
        freeChord2: fc2.copyWith(
          root: isClearing ? -1 : root,
          type: nextType,
          fourth: (isClearing || noteOnly) ? '' : fc2.fourth,
          bass: (isClearing || noteOnly) ? '' : fc2.bass,
          isBeingEdited: !isClearing,
        ),
        sustainedVisualChord: '',
        activeButtons: _activeButtonsAfterIndependentA2Edit(),
        playingChordNotes: const {},
        compasVoicingIndex2: defVoicing2?.index ?? 0,
        bellows2: defVoicing2?.bellows ?? BellowsMode.both,
        detectorMode: false,
        detectorSelectedButtons: const [],
        clearDetectedChord: true,
      );
      return;
    }
    final isClearing = state.freeChordRoot == root;
    final nextType = (isClearing || noteOnly)
        ? ''
        : (state.freeChordType.isEmpty ? 'maj' : state.freeChordType);
    final defVoicing1 = (!isClearing && !noteOnly && root >= 0)
        ? _lookupDefaultFreeChordVoicing(1, root, nextType)
        : null;
    final defVoicing2 =
        (!state.isIndependentA2Active && !isClearing && !noteOnly && root >= 0)
        ? _lookupDefaultFreeChordVoicing(2, root, nextType)
        : null;
    final translationVoicing2 =
        state.isTransposeA2Active && !isClearing && !noteOnly && root >= 0
        ? _initialTranslationVoicingSelection(
            root,
            nextType,
            extension: state.freeChordFourth,
          )
        : null;
    state = state.copyWith(
      freeChordRoot: isClearing ? -1 : root,
      freeChordType: nextType,
      freeChordFourth: (isClearing || noteOnly) ? '' : state.freeChordFourth,
      freeChordBass: (isClearing || noteOnly) ? '' : state.freeChordBass,
      isFreeChordBeingEdited: !isClearing,
      sustainedVisualChord: '',
      activeButtons: const {},
      playingChordNotes: const {},
      compasVoicingIndex: defVoicing1?.index ?? 0,
      compasVoicingIndex2: state.isIndependentA2Active
          ? state.compasVoicingIndex2
          : (translationVoicing2?.index ?? defVoicing2?.index ?? 0),
      bellows1: defVoicing1?.bellows ?? BellowsMode.both,
      bellows2: state.isReplicaA2Active
          ? (defVoicing1?.bellows ?? BellowsMode.both)
          : (state.isIndependentA2Active
                ? state.bellows2
                : (translationVoicing2?.bellows ??
                      defVoicing2?.bellows ??
                      BellowsMode.both)),
      detectorMode: false,
      detectorSelectedButtons: const [],
      clearDetectedChord: true,
    );
  }

  /// Sincroniza el modo Solo Nota / Acorde limpiando o restaurando cualidades y extensiones.
  ///
  /// Tripla de Hoare:
  /// - {P}: `accordionNumber` ∈ {1, 2}; en Nota, la tónica elegida existe en el diapasón.
  /// - {C}: `noteOnly == true` limpia cualidad, extensión y bajo; `noteOnly == false`
  ///   restaura `'maj'` si hay tónica. Si ya estaba en el modo pedido, no muta el estado.
  /// - {Q}: (1) en Nota, cualidad/extensión/bajo quedan vacíos; (2) la tónica se
  ///   conserva; (3) con tónica definida, el botón de resaltado es la tónica en su
  ///   octava más grave. Sin tónica no hay resaltado (evita el resaltado incoherente).
  void syncNoteOnlyMode(bool noteOnly, {int accordionNumber = 1}) {
    require(
      'syncNoteOnlyMode',
      'accordionNumber ∈ {1, 2}',
      accordionNumber == 1 || accordionNumber == 2,
    );

    final freeChordBefore = state.freeChordFor(accordionNumber);
    final trebleData = accordionNumber == 1
        ? state.trebleData1
        : state.trebleData2;

    // {P}: en modo Solo Nota la tónica elegida debe existir en el diapasón.
    require(
      'syncNoteOnlyMode',
      'la tónica elegida existe en el diapasón',
      !noteOnly ||
          freeChordBefore.root < 0 ||
          lowestScaleRootMidi(
                rootPc: freeChordBefore.root,
                trebleData: trebleData,
              ) !=
              null,
    );

    _syncNoteOnlyForAccordion(noteOnly, accordionNumber);

    final fc = state.freeChordFor(accordionNumber);
    ensure(
      'syncNoteOnlyMode',
      'en modo Solo Nota no hay cualidad, extensión ni bajo derivados',
      !noteOnly || (fc.type.isEmpty && fc.fourth.isEmpty && fc.bass.isEmpty),
    );
    ensure(
      'syncNoteOnlyMode',
      'la tónica se conserva intacta',
      fc.root == freeChordBefore.root,
    );
    if (!noteOnly) return;

    // {Q}: con tónica definida, el botón resaltado es la tónica más grave.
    if (fc.root >= 0) {
      final lowest = lowestScaleRootMidi(
        rootPc: fc.root,
        trebleData: trebleData,
      );
      final buttonId = lowestRootButtonFor(
        rootPc: fc.root,
        trebleData: trebleData,
      );
      ensure(
        'syncNoteOnlyMode',
        'existe botón para la tónica en la octava más grave',
        lowest != null && buttonId != null,
      );
      ensure(
        'syncNoteOnlyMode',
        'el botón resaltado es la tónica en la octava más grave',
        lowest != null && buttonId != null && buttonId.endsWith('_$lowest'),
      );
    }
  }

  void _syncNoteOnlyForAccordion(bool noteOnly, int accordionNumber) {
    if (_targetsIndependentA2(accordionNumber)) {
      final fc2 = state.freeChord2;
      if (noteOnly) {
        if (fc2.type.isEmpty && fc2.fourth.isEmpty && fc2.bass.isEmpty) {
          return;
        }
        state = state.copyWith(
          freeChord2: fc2.copyWith(type: '', fourth: '', bass: ''),
        );
      } else if (fc2.root >= 0 && fc2.type.isEmpty) {
        state = state.copyWith(freeChord2: fc2.copyWith(type: 'maj'));
      }
      return;
    }
    if (noteOnly) {
      if (state.freeChordType.isEmpty &&
          state.freeChordFourth.isEmpty &&
          state.freeChordBass.isEmpty) {
        return;
      }
      state = state.copyWith(
        freeChordType: '',
        freeChordFourth: '',
        freeChordBass: '',
      );
    } else if (state.freeChordRoot >= 0 && state.freeChordType.isEmpty) {
      state = state.copyWith(freeChordType: 'maj');
    }
  }

  void setFreeChordType(String type, {int accordionNumber = 1}) {
    _stopScaleIfAffected(accordionNumber);
    if (_targetsIndependentA2(accordionNumber)) {
      final fc2 = state.freeChord2;
      final nextType = fc2.type == type ? '' : type;
      final defVoicing2 = (fc2.root >= 0 && nextType.isNotEmpty)
          ? _lookupDefaultFreeChordVoicing(2, fc2.root, nextType)
          : null;
      state = state.copyWith(
        freeChord2: fc2.copyWith(type: nextType, isBeingEdited: true),
        sustainedVisualChord: '',
        activeButtons: _activeButtonsAfterIndependentA2Edit(),
        playingChordNotes: const {},
        compasVoicingIndex2: defVoicing2?.index ?? 0,
        bellows2: defVoicing2?.bellows ?? state.bellows2,
        detectorMode: false,
        detectorSelectedButtons: const [],
        clearDetectedChord: true,
      );
      return;
    }
    final nextType = state.freeChordType == type ? '' : type;
    final defVoicing1 = (state.freeChordRoot >= 0 && nextType.isNotEmpty)
        ? _lookupDefaultFreeChordVoicing(1, state.freeChordRoot, nextType)
        : null;
    final defVoicing2 =
        (!state.isIndependentA2Active &&
            state.freeChordRoot >= 0 &&
            nextType.isNotEmpty)
        ? _lookupDefaultFreeChordVoicing(2, state.freeChordRoot, nextType)
        : null;
    final translationVoicing2 =
        state.isTransposeA2Active &&
            state.freeChordRoot >= 0 &&
            nextType.isNotEmpty
        ? _initialTranslationVoicingSelection(
            state.freeChordRoot,
            nextType,
            extension: state.freeChordFourth,
          )
        : null;
    state = state.copyWith(
      freeChordType: nextType,
      isFreeChordBeingEdited: true,
      sustainedVisualChord: '',
      activeButtons: const {},
      playingChordNotes: const {},
      compasVoicingIndex: defVoicing1?.index ?? 0,
      compasVoicingIndex2: state.isIndependentA2Active
          ? state.compasVoicingIndex2
          : (translationVoicing2?.index ?? defVoicing2?.index ?? 0),
      bellows1: defVoicing1?.bellows ?? state.bellows1,
      bellows2: state.isReplicaA2Active
          ? (defVoicing1?.bellows ?? state.bellows1)
          : (state.isIndependentA2Active
                ? state.bellows2
                : (translationVoicing2?.bellows ??
                      defVoicing2?.bellows ??
                      state.bellows2)),
      detectorMode: false,
      detectorSelectedButtons: const [],
      clearDetectedChord: true,
    );
  }

  void setFreeChordFourth(String fourth, {int accordionNumber = 1}) {
    _stopScaleIfAffected(accordionNumber);
    if (_targetsIndependentA2(accordionNumber)) {
      final fc2 = state.freeChord2;
      state = state.copyWith(
        freeChord2: fc2.copyWith(
          fourth: fc2.fourth == fourth ? '' : fourth,
          isBeingEdited: true,
        ),
        sustainedVisualChord: '',
        activeButtons: _activeButtonsAfterIndependentA2Edit(),
        playingChordNotes: const {},
        compasVoicingIndex2: 0,
        detectorMode: false,
        detectorSelectedButtons: const [],
        clearDetectedChord: true,
      );
      return;
    }
    final nextFourth = state.freeChordFourth == fourth ? '' : fourth;
    final translationVoicing2 = state.isTransposeA2Active
        ? _initialTranslationVoicingSelection(
            state.freeChordRoot,
            state.freeChordType,
            extension: nextFourth,
          )
        : null;
    state = state.copyWith(
      freeChordFourth: nextFourth,
      isFreeChordBeingEdited: true,
      sustainedVisualChord: '',
      activeButtons: const {},
      playingChordNotes: const {},
      compasVoicingIndex: 0,
      compasVoicingIndex2: state.isIndependentA2Active
          ? state.compasVoicingIndex2
          : state.isTransposeA2Active
          ? (translationVoicing2?.index ?? 0)
          : 0,
      bellows2: state.isTransposeA2Active
          ? (translationVoicing2?.bellows ?? state.bellows2)
          : state.bellows2,
      detectorMode: false,
      detectorSelectedButtons: const [],
      clearDetectedChord: true,
    );
  }

  /// Calcula la secuencia de notas MIDI ejecutables en el diapasón actual para la tonalidad
  /// seleccionada (`freeChordRoot`):
  /// - `fullRange == false`: desde la nota base más grave hasta su octava (`base .. base + 12`).
  /// - `fullRange == true`: continúa subiendo por toda la escala hasta la nota más aguda disponible.
  int _scaleOwnerFor(int accordionNumber) =>
      accordionNumber == 2 && state.isIndependentA2Active ? 2 : 1;

  List<int> getScaleMidiSequence({bool? fullRange, int accordionNumber = 1}) {
    final owner = _scaleOwnerFor(accordionNumber);
    final freeChord = state.freeChordFor(owner);
    final rootMod = freeChord.root;
    if (rootMod < 0) return const [];

    final isMinor = freeChord.type == 'm' || freeChord.type == 'm7';
    final intervals = isMinor
        ? const {0, 2, 3, 5, 7, 8, 10}
        : const {0, 2, 4, 5, 7, 9, 11};

    final trebleRows = owner == 2 ? state.trebleData2 : state.trebleData1;
    final availableMidis = <int>{};
    for (final buttons in trebleRows.values) {
      for (final btn in buttons) {
        availableMidis.add(btn.pull);
        availableMidis.add(btn.push);
      }
    }

    final inScale =
        availableMidis
            .where((m) => intervals.contains(((m - rootMod) % 12 + 12) % 12))
            .toList()
          ..sort();

    final startIdx = inScale.indexWhere((m) => m % 12 == rootMod);
    if (startIdx < 0) return const [];

    final baseMidi = inScale[startIdx];
    final fromBase = inScale.sublist(startIdx);
    final useFull = fullRange ?? state.isScaleFullRangeFor(owner);
    final orderedIntervals = isMinor
        ? const [0, 2, 3, 5, 7, 8, 10]
        : const [0, 2, 4, 5, 7, 9, 11];
    final maxMidi = fromBase.isNotEmpty ? fromBase.last : baseMidi + 24;
    final octaves = useFull
        ? getMaxScaleOctaves(accordionNumber: owner)
        : state.scaleOctaveCountFor(owner);
    final limitMidi = math.min(maxMidi, baseMidi + octaves * 12);
    final result = <int>[];
    for (var octave = 0; ; octave++) {
      for (final iv in orderedIntervals) {
        final m = baseMidi + octave * 12 + iv;
        if (m > limitMidi) return result;
        result.add(m);
      }
    }
  }

  /// Devuelve la cantidad máxima de octavas posibles según el tono actual y el tope agudo del diapasón.
  int getMaxScaleOctaves({int accordionNumber = 1}) {
    final owner = _scaleOwnerFor(accordionNumber);
    final rootMod = state.freeChordFor(owner).root;
    if (rootMod < 0) return 1;
    final trebleRows = owner == 2 ? state.trebleData2 : state.trebleData1;
    final availableMidis = <int>{};
    for (final buttons in trebleRows.values) {
      for (final btn in buttons) {
        availableMidis.add(btn.pull);
        availableMidis.add(btn.push);
      }
    }
    if (availableMidis.isEmpty) return 1;
    final sorted = availableMidis.toList()..sort();
    final baseIdx = sorted.indexWhere((m) => m % 12 == rootMod);
    if (baseIdx < 0) return 1;
    final span = sorted.last - sorted[baseIdx];
    return (span / 12.0).ceil().clamp(1, 5);
  }

  void toggleCompasTimeSignature({int accordionNumber = 1}) {
    final signature = state.compasTimeSignatureFor(accordionNumber);
    setCompasTimeSignature(
      signature == '6/8' ? '4/4' : '6/8',
      accordionNumber: accordionNumber,
    );
  }

  void setCompasTimeSignature(String sig, {int accordionNumber = 1}) {
    final targetBeats = sig == '6/8' ? 6 : 4;
    final grid = state.compasGridFor(accordionNumber);
    final updated = grid.measures.map((row) {
      if (row.beats.length == targetBeats) return row;
      if (row.beats.length < targetBeats) {
        return MeasureRow(
          barNumber: row.barNumber,
          beats: [
            ...row.beats,
            for (int i = row.beats.length; i < targetBeats; i++)
              MeasureBeat(barIndex: row.barNumber - 1, beatIndex: i),
          ],
        );
      }
      return MeasureRow(
        barNumber: row.barNumber,
        beats: row.beats.sublist(0, targetBeats),
      );
    }).toList();
    _replaceGrid(
      accordionNumber,
      grid.copyWith(measures: updated, timeSignature: sig),
    );
  }

  void setScaleOctaveCount(int count, {int accordionNumber = 1}) {
    final owner = _scaleOwnerFor(accordionNumber);
    final maxOct = getMaxScaleOctaves(accordionNumber: owner);
    final clamped = count.clamp(1, maxOct);
    if (owner == 2) {
      state = state.copyWith(
        scaleOctaveCount2: clamped,
        panel2: state.panel2.copyWith(
          scaleOctaveCount: clamped,
          isScaleFullRange: clamped > 1,
        ),
      );
    } else {
      state = state.copyWith(
        scaleOctaveCount: clamped,
        isScaleFullRange: clamped > 1,
      );
    }
  }

  /// Devuelve `true` si la nota MIDI exacta (o su clase de altura en otra octava,
  /// ej. Si3 cuando falta Si4) existe en alguna hilera del diapasón actual.
  bool isMidiAvailableOnTreble(int midi, {int accordionNumber = 1}) {
    final owner = _scaleOwnerFor(accordionNumber);
    final trebleRows = owner == 2 ? state.trebleData2 : state.trebleData1;
    final pc = ((midi % 12) + 12) % 12;
    for (final buttons in trebleRows.values) {
      for (final btn in buttons) {
        if (btn.pull == midi || btn.push == midi) return true;
        if (btn.pull % 12 == pc || btn.push % 12 == pc) return true;
      }
    }
    return false;
  }

  /// Nota MIDI de la tónica (`rootPc`) en la octava más grave disponible en el diapasón.
  ///
  /// {P}: `rootPc` ∈ [0, 11] y `trebleData` no vacío.
  /// {Q}: devuelve la menor nota (Abre o Cierra) cuya clase de altura es `rootPc`,
  /// o `null` si la tónica no existe en el diapasón.
  int? lowestScaleRootMidi({
    required int rootPc,
    required Map<String, List<TrebleButtonModel>> trebleData,
  }) {
    int? lowest;
    for (final buttons in trebleData.values) {
      for (final btn in buttons) {
        for (final midi in [btn.pull, btn.push]) {
          if (((midi % 12) + 12) % 12 != rootPc) continue;
          if (lowest == null || midi < lowest) lowest = midi;
        }
      }
    }
    return lowest;
  }

  /// Id del botón que toca la tónica en su octava más grave (primero por hilera
  /// y luego por índice de botón), para que el resaltado sea determinista.
  ///
  /// {P}: `rootPc` ∈ [0, 11] y `trebleData` no vacío.
  /// {Q}: devuelve el `id` del botón (con sufijo MIDI) cuya nota es la tónica
  /// más grave, o `null` si la tónica no existe en el diapasón.
  String? lowestRootButtonFor({
    required int rootPc,
    required Map<String, List<TrebleButtonModel>> trebleData,
  }) {
    final lowest = lowestScaleRootMidi(rootPc: rootPc, trebleData: trebleData);
    if (lowest == null) return null;
    final rowKeys = trebleData.keys.toList()..sort();
    for (final rowKey in rowKeys) {
      final buttons = trebleData[rowKey] ?? const <TrebleButtonModel>[];
      for (final btn in buttons) {
        if (btn.pull == lowest || btn.push == lowest) {
          return '${btn.id}_$lowest';
        }
      }
    }
    return null;
  }

  /// Botón que debe teñirse en modo Solo Nota.
  ///
  /// Tripla de Hoare:
  /// - {P}: `noteOnlyPreview == true` solo si esta fila no tiene acorde propio
  ///   (extensión, detector, 2da voz, Tras, Compás) y hay tónica válida.
  /// - {C}: si la tónica existe en esta fila, devuelve el botón determinista de
  ///   `lowestRootButtonFor` (primer botón en hileras ordenadas), cuyo sufijo es
  ///   el MIDI de la tónica.
  /// - {Q}: el botón devuelto toca la tónica en la octava más grave de esta fila;
  ///   `null` si no aplica o la tónica no está en el diapasón.
  String? noteOnlyPreviewButton({
    int accordionNumber = 1,
    bool noteOnlyPreview = false,
  }) {
    if (!noteOnlyPreview) return null;
    final fc = state.freeChordFor(accordionNumber);
    if (fc.root < 0) return null;
    final trebleData = accordionNumber == 1
        ? state.trebleData1
        : state.trebleData2;
    return lowestRootButtonFor(rootPc: fc.root, trebleData: trebleData);
  }

  ({String buttonId, BellowsMode bellows, int midi})?
  _findButtonForMidiInTreble(
    int midi,
    Map<String, List<TrebleButtonModel>> trebleRows, {
    int accordionNumber = 1,
  }) {
    final hilera = accordionNumber == 2
        ? state.selectedHilera2
        : state.selectedHilera;
    final preferredRow = switch (hilera) {
      AccordionHilera.afuera => 'row1',
      AccordionHilera.medio => 'row2',
      AccordionHilera.adentro => 'row3',
    };
    final orderedKeys = [
      preferredRow,
      ...trebleRows.keys.where((k) => k != preferredRow),
    ];

    for (final rowKey in orderedKeys) {
      final buttons = trebleRows[rowKey];
      if (buttons == null) continue;
      for (final btn in buttons) {
        if (btn.push == midi) {
          return (buttonId: btn.id, bellows: BellowsMode.push, midi: btn.push);
        }
        if (btn.pull == midi) {
          return (buttonId: btn.id, bellows: BellowsMode.pull, midi: btn.pull);
        }
      }
    }

    // Respaldo por clase de altura (pc) en la octava más cercana disponible en el diapasón
    final pc = ((midi % 12) + 12) % 12;
    ({String buttonId, BellowsMode bellows, int midi})? bestMatch;
    var bestDist = 999;
    for (final rowKey in orderedKeys) {
      final buttons = trebleRows[rowKey];
      if (buttons == null) continue;
      for (final btn in buttons) {
        if (btn.push % 12 == pc) {
          final dist = (btn.push - midi).abs();
          if (dist < bestDist) {
            bestDist = dist;
            bestMatch = (
              buttonId: btn.id,
              bellows: BellowsMode.push,
              midi: btn.push,
            );
          }
        }
        if (btn.pull % 12 == pc) {
          final dist = (btn.pull - midi).abs();
          if (dist < bestDist) {
            bestDist = dist;
            bestMatch = (
              buttonId: btn.id,
              bellows: BellowsMode.pull,
              midi: btn.pull,
            );
          }
        }
      }
    }
    return bestMatch;
  }

  /// Ajusta la velocidad de la escala del panel (`0.3x` a `2.5x`).
  void setScaleSpeed(double speed, {int accordionNumber = 1}) {
    final owner = _scaleOwnerFor(accordionNumber);
    final clamped = speed.clamp(0.3, 2.5);
    if (owner == 2) {
      state = state.copyWith(
        panel2: state.panel2.copyWith(scaleSpeed: clamped),
      );
    } else {
      state = state.copyWith(scaleSpeed: clamped);
    }
  }

  final Map<int, Timer> _scaleSequenceTimers = {};
  final Map<int, int> _lastScaleMidiNotes = {};
  final Map<int, List<int>> _lastScaleAdditionalMidis = {};
  final Map<int, BellowsMode> _preScaleBellows = {};

  void _writeScalePanel(
    int owner, {
    bool? isScaleFullRange,
    bool? isPlayingScale,
    int? activeScaleStepIndex,
    bool clearActiveScaleStep = false,
    double? scaleSpeed,
    Set<String>? activeButtons,
    BellowsMode? bellows,
  }) {
    final current = state.panelFor(owner);
    final panelButtons = <String>{
      ...?activeButtons?.where(
        (buttonId) => owner == 2
            ? buttonId.startsWith('a2_')
            : !buttonId.startsWith('a2_'),
      ),
    };
    final nextPanel = current.copyWith(
      isScaleFullRange: isScaleFullRange,
      isPlayingScale: isPlayingScale,
      activeScaleStepIndex: activeScaleStepIndex,
      clearActiveScaleStep: clearActiveScaleStep,
      scaleSpeed: scaleSpeed,
      activeButtons: panelButtons,
      bellows: bellows,
      playingChordNotes: const {},
    );
    state = state.copyWithPanel(nextPanel);

    if (owner == 1 && activeButtons != null) {
      final mergedButtons = <String>{
        ...state.activeButtons.where((buttonId) {
          return state.isIndependentA2Active && buttonId.startsWith('a2_');
        }),
        ...activeButtons,
      };
      state = state.copyWith(activeButtons: mergedButtons);
    }
  }

  void _releaseScaleNotes(int owner) {
    final midi = _lastScaleMidiNotes.remove(owner);
    if (midi != null) _noteOffForPanel(owner, midi);
    final additional = _lastScaleAdditionalMidis.remove(owner) ?? const [];
    for (final note in additional) {
      _noteOffForPanel(owner == 1 ? 2 : owner, note);
    }
  }

  void playScaleSequence({
    required bool fullRange,
    bool asChords = false,
    int accordionNumber = 1,
  }) {
    final owner = _scaleOwnerFor(accordionNumber);
    stopScaleSequence(accordionNumber: owner);
    final seq = getScaleMidiSequence(
      fullRange: fullRange,
      accordionNumber: owner,
    );
    if (seq.isEmpty) {
      _writeScalePanel(owner, isScaleFullRange: fullRange);
      return;
    }

    final ownerPanel = state.panelFor(owner);
    final trebleData = owner == 2 ? state.trebleData2 : state.trebleData1;
    final freeChord = state.freeChordFor(owner);
    final projectToA2 = owner == 1 && state.isA2LinkedToA1 && !state.isMuted2;
    final replicaToA2 = projectToA2 && state.isReplicaA2Active;
    _preScaleBellows[owner] = ownerPanel.bellows;
    if (projectToA2) _preScaleBellows[2] = state.bellows2;

    const majorScaleTypes = ['maj', 'min', 'min', 'maj', 'maj', 'min', 'dim'];
    const minorScaleTypes = ['min', 'dim', 'maj', 'min', 'min', 'maj', 'maj'];

    void scheduleNext(int step) {
      if (_disposed) return;
      if (step >= seq.length) {
        stopScaleSequence(accordionNumber: owner);
        return;
      }

      _releaseScaleNotes(owner);
      final midi = seq[step];
      final btnIds = <String>{};
      BellowsMode? stepBellows;
      BellowsMode? stepBellows2;
      final chordMidis = <int>[];

      if (asChords) {
        final types = freeChord.type == 'min' || freeChord.type == 'm7'
            ? minorScaleTypes
            : majorScaleTypes;
        final pcs = ChordCatalog.notesFor(
          root: midi % 12,
          type: types[step % 7],
          extension: '',
        );
        final baseOctave = (midi ~/ 12) * 12;
        final translatedPcs = <int>{};
        for (final pc in pcs) {
          final targetMidi = baseOctave + (pc % 12);
          final match = _findButtonForMidiInTreble(
            targetMidi,
            trebleData,
            accordionNumber: owner,
          );
          final playMidi = match?.midi ?? targetMidi;
          _noteOnForPanel(owner, playMidi, velocity: 0.72);
          chordMidis.add(playMidi);
          if (match != null) {
            btnIds.add(owner == 2 ? 'a2_${match.buttonId}' : match.buttonId);
            stepBellows ??= match.bellows;
          }
          translatedPcs.add(pc % 12);
        }

        if (projectToA2) {
          if (replicaToA2) {
            for (final buttonId in btnIds.toList()) {
              final sourceId = buttonId.startsWith('a2_')
                  ? buttonId.substring(3)
                  : buttonId;
              for (final row in state.trebleData2.values) {
                for (final button in row) {
                  if (button.id != sourceId) continue;
                  final direction = stepBellows ?? state.bellows1;
                  final projectedMidi = direction == BellowsMode.pull
                      ? button.pull
                      : button.push;
                  _noteOnForPanel(2, projectedMidi, velocity: 0.72);
                  _lastScaleAdditionalMidis
                      .putIfAbsent(owner, () => [])
                      .add(projectedMidi);
                  btnIds.add('a2_${button.id}');
                }
              }
            }
          } else {
            final voicings = ChordVoicingFinder.findVoicings(
              pitchClasses: translatedPcs,
              trebleData: state.trebleData2,
              bellows: BellowsMode.both,
              maxButtons: translatedPcs.length == 1 ? 1 : 5,
            );
            final complete = voicings
                .where(
                  (voicing) =>
                      voicing.coveredPitchClasses == translatedPcs.length,
                )
                .toList();
            if (complete.isNotEmpty || voicings.isNotEmpty) {
              final voicing = complete.isNotEmpty
                  ? complete.first
                  : voicings.first;
              stepBellows2 = voicing.bellows;
              for (final row in state.trebleData2.values) {
                for (final button in row) {
                  if (!voicing.buttonIds.contains(button.id)) continue;
                  final projectedMidi = voicing.bellows == BellowsMode.pull
                      ? button.pull
                      : button.push;
                  _noteOnForPanel(2, projectedMidi, velocity: 0.72);
                  _lastScaleAdditionalMidis
                      .putIfAbsent(owner, () => [])
                      .add(projectedMidi);
                  btnIds.add('a2_${button.id}');
                }
              }
            }
          }
        }
        _lastScaleAdditionalMidis
            .putIfAbsent(owner, () => [])
            .addAll(chordMidis);
      } else {
        final match = _findButtonForMidiInTreble(
          midi,
          trebleData,
          accordionNumber: owner,
        );
        final playMidi = match?.midi ?? midi;
        _noteOnForPanel(owner, playMidi, velocity: 0.78);
        _lastScaleMidiNotes[owner] = playMidi;
        if (match != null) {
          btnIds.add(owner == 2 ? 'a2_${match.buttonId}' : match.buttonId);
          stepBellows = match.bellows;
        }

        if (projectToA2 && match != null) {
          final translatedMatch = replicaToA2
              ? _findButtonForMidiInTreble(
                  match.midi,
                  state.trebleData2,
                  accordionNumber: 2,
                )
              : _findButtonForMidiInTreble(
                  midi,
                  state.trebleData2,
                  accordionNumber: 2,
                );
          if (translatedMatch != null) {
            _noteOnForPanel(2, translatedMatch.midi, velocity: 0.78);
            _lastScaleAdditionalMidis
                .putIfAbsent(owner, () => [])
                .add(translatedMatch.midi);
            btnIds.add('a2_${translatedMatch.buttonId}');
            stepBellows2 = translatedMatch.bellows;
          }
        }
      }

      _writeScalePanel(
        owner,
        isScaleFullRange: fullRange,
        isPlayingScale: true,
        activeScaleStepIndex: step,
        activeButtons: btnIds,
        bellows: stepBellows,
      );
      if (owner == 1 && stepBellows2 != null) {
        state = state.copyWith(bellows2: stepBellows2);
      }

      final stepMs = (340.0 / state.scaleSpeedFor(owner)).round().clamp(
        110,
        1100,
      );
      _scaleSequenceTimers[owner] = Timer(
        Duration(milliseconds: stepMs),
        () => scheduleNext(step + 1),
      );
    }

    scheduleNext(0);
  }

  void stopScaleSequence({int accordionNumber = 1}) {
    final owner = _scaleOwnerFor(accordionNumber);
    _scaleSequenceTimers.remove(owner)?.cancel();
    _releaseScaleNotes(owner);

    final panel = state.panelFor(owner);
    if (panel.isPlayingScale || panel.activeScaleStepIndex != null) {
      final restoredBellows = _preScaleBellows.remove(owner) ?? panel.bellows;
      final nextButtons = state.activeButtons.where((buttonId) {
        if (owner == 2) return !buttonId.startsWith('a2_');
        return state.isIndependentA2Active && buttonId.startsWith('a2_');
      }).toSet();
      _writeScalePanel(
        owner,
        isPlayingScale: false,
        clearActiveScaleStep: true,
        activeButtons: nextButtons,
        bellows: restoredBellows,
      );
      if (owner == 1 && state.isA2LinkedToA1) {
        final restoredA2Bellows = _preScaleBellows.remove(2);
        if (restoredA2Bellows != null) {
          state = state.copyWith(bellows2: restoredA2Bellows);
        }
      }
    } else {
      _preScaleBellows.remove(owner);
    }
  }

  void previewScaleNote(int midi, int stepIndex, {int accordionNumber = 1}) {
    final owner = _scaleOwnerFor(accordionNumber);
    stopScaleSequence(accordionNumber: owner);
    final trebleData = owner == 2 ? state.trebleData2 : state.trebleData1;
    final match = _findButtonForMidiInTreble(
      midi,
      trebleData,
      accordionNumber: owner,
    );
    final playMidi = match?.midi ?? midi;
    _noteOnForPanel(owner, playMidi, velocity: 0.8);
    _lastScaleMidiNotes[owner] = playMidi;
    _preScaleBellows[owner] = state.panelFor(owner).bellows;
    final buttonId = match == null
        ? null
        : (owner == 2 ? 'a2_${match.buttonId}' : match.buttonId);
    _writeScalePanel(
      owner,
      isPlayingScale: true,
      activeScaleStepIndex: stepIndex,
      activeButtons: buttonId == null ? const {} : {buttonId},
      bellows: match?.bellows,
    );
    _scaleSequenceTimers[owner] = Timer(const Duration(milliseconds: 350), () {
      if (_disposed) return;
      stopScaleSequence(accordionNumber: owner);
    });
  }

  void setFreeChordOctave(String oct, {int accordionNumber = 1}) {
    if (accordionNumber == 2) {
      final fc2 = state.freeChord2;
      state = state.copyWith(
        freeChord2: fc2.copyWith(
          octave: fc2.octave == oct ? '' : oct,
          isBeingEdited: true,
        ),
      );
      if (state.isFreeChordFixedFor(2) &&
          state.freeChord2.root >= 0 &&
          state.freeChord2.type.isNotEmpty) {
        playFreeChord(accordionNumber: 2);
      }
      return;
    }
    state = state.copyWith(
      freeChordOctave: state.freeChordOctave == oct ? '' : oct,
      isFreeChordBeingEdited: true,
    );
    if (state.isFreeChordFixed &&
        state.freeChordRoot >= 0 &&
        state.freeChordType.isNotEmpty) {
      playFreeChord(accordionNumber: 1);
    }
  }

  void setFreeChordMode(String mode, {int accordionNumber = 1}) {
    if (accordionNumber == 2) {
      state = state.copyWith(freeChordMode2: mode);
    } else {
      state = state.copyWith(freeChordMode: mode);
    }
  }

  /// Fija el modo de reproducción del Acorde Libre (`harmonic` = bloque / N,
  /// `melodic` = arpegio / A) para el acordeón indicado.
  ///
  /// {P}: `accordionNumber` ∈ {1, 2}; `mode` ∈ {'harmonic', 'melodic'}.
  /// {Q}: `freeChordModeFor(accordionNumber) == mode`.
  void setFreeChordModeFor(int accordionNumber, String mode) {
    require(
      'setFreeChordModeFor',
      'accordionNumber ∈ {1, 2}',
      accordionNumber == 1 || accordionNumber == 2,
    );
    require(
      'setFreeChordModeFor',
      'mode ∈ {harmonic, melodic}',
      mode == 'harmonic' || mode == 'melodic',
    );
    state = accordionNumber == 1
        ? state.copyWith(freeChordMode: mode)
        : state.copyWith(freeChordMode2: mode);
    ensure(
      'setFreeChordModeFor',
      'el modo queda fijado',
      state.freeChordModeFor(accordionNumber) == mode,
    );
  }

  void setArpeggioBellowsMode(int accordionNumber, ArpeggioBellowsMode mode) {
    require(
      'setArpeggioBellowsMode',
      'accordionNumber ∈ {1, 2}',
      accordionNumber == 1 || accordionNumber == 2,
    );
    updatePanel(
      accordionNumber,
      (panel) => panel.copyWith(arpeggioBellowsMode: mode),
    );
  }

  Timer? _fixedChordTimer;
  Timer? _fixedChordTimer2;
  int _arpeggioPlaybackEpoch = 0;
  int _arpeggioPlaybackEpoch2 = 0;
  final Set<int> _activeFreeChordMidis = {};
  final Set<int> _activeFreeChordMidis2 = {};
  final Map<int, BellowsMode> _arpeggioInitialBellows = {};

  int _arpeggioEpochFor(int accordionNumber) =>
      accordionNumber == 1 ? _arpeggioPlaybackEpoch : _arpeggioPlaybackEpoch2;

  void _cancelArpeggio({required int accordionNumber}) {
    if (accordionNumber == 1) {
      _arpeggioPlaybackEpoch++;
    } else {
      _arpeggioPlaybackEpoch2++;
    }
    _silenceFreeChordMidis(accordionNumber: accordionNumber);

    final initialBellows = _arpeggioInitialBellows.remove(accordionNumber);
    if (initialBellows == null) return;
    state = accordionNumber == 1
        ? state.copyWith(
            bellows1: initialBellows,
            clearArpeggioActiveButton: true,
          )
        : state.copyWith(
            bellows2: initialBellows,
            clearArpeggioActiveButton2: true,
          );
  }

  void _silenceFreeChordMidis({int accordionNumber = 1}) {
    final activeSet = accordionNumber == 1
        ? _activeFreeChordMidis
        : _activeFreeChordMidis2;
    if (activeSet.isEmpty) return;
    for (final midi in activeSet) {
      _noteOffForPanel(accordionNumber, midi);
    }
    activeSet.clear();
  }

  void _restartFixedChordTimer({
    required int accordionNumber,
    required bool melodic,
    required int noteCount,
  }) {
    if (accordionNumber == 1) {
      _fixedChordTimer?.cancel();
      _fixedChordTimer = null;
    } else {
      _fixedChordTimer2?.cancel();
      _fixedChordTimer2 = null;
    }
    if (!state.isFreeChordFixedFor(accordionNumber)) return;
    final intervalMs = melodic ? (noteCount * 220 + 250).clamp(600, 4000) : 950;
    final timer = Timer.periodic(Duration(milliseconds: intervalMs), (_) {
      if (_disposed || !state.isFreeChordFixedFor(accordionNumber)) {
        if (accordionNumber == 1) {
          _fixedChordTimer?.cancel();
          _fixedChordTimer = null;
        } else {
          _fixedChordTimer2?.cancel();
          _fixedChordTimer2 = null;
        }
        return;
      }
      if (melodic) {
        unawaited(arpeggioFreeChord(accordionNumber: accordionNumber));
      } else {
        playFreeChord(accordionNumber: accordionNumber);
      }
    });
    if (accordionNumber == 1) {
      _fixedChordTimer = timer;
    } else {
      _fixedChordTimer2 = timer;
    }
  }

  void toggleFreeChordFixed({int accordionNumber = 1}) {
    final nextFixed = !state.isFreeChordFixedFor(accordionNumber);
    state = accordionNumber == 1
        ? state.copyWith(isFreeChordFixed: nextFixed)
        : state.copyWith(isFreeChordFixed2: nextFixed);
    if (accordionNumber == 1) {
      _fixedChordTimer?.cancel();
      _fixedChordTimer = null;
    } else {
      _fixedChordTimer2?.cancel();
      _fixedChordTimer2 = null;
    }
    if (nextFixed) {
      if (state.freeChordModeFor(accordionNumber) == 'melodic') {
        unawaited(arpeggioFreeChord(accordionNumber: accordionNumber));
      } else {
        playFreeChord(accordionNumber: accordionNumber);
      }
    } else {
      _cancelArpeggio(accordionNumber: accordionNumber);
      if (accordionNumber == 1 && !state.isFreeChordFixed2) {
        state = state.copyWith(
          playingChordNotes: const {},
          activeButtons: const {},
        );
      }
    }
  }

  /// Reproduce una lista de notas MIDI con su altura exacta en octava.
  void playExactMidiNotes(List<int> midis, {int accordionNumber = 1}) {
    if (midis.isEmpty) return;
    final isMuted = accordionNumber == 2 ? state.isMuted2 : state.isMuted1;
    if (isMuted) return;
    final activeSet = accordionNumber == 1
        ? _activeFreeChordMidis
        : _activeFreeChordMidis2;
    activeSet.addAll(midis);
    for (final midi in midis) {
      _noteOnForPanel(accordionNumber, midi, velocity: 0.8);
    }
    Future.delayed(const Duration(milliseconds: 650), () {
      if (_disposed) return;
      for (final midi in midis) {
        _noteOffForPanel(accordionNumber, midi);
        activeSet.remove(midi);
      }
    });
  }

  static const _kSavedAnalysesKey = 'saved_audio_analyses_v1';
  final List<Map<String, dynamic>> _savedAnalyses = [];
  bool _analysesLoaded = false;
  String? activeSavedAnalysisId;

  Future<void> _loadSavedAnalyses() async {
    if (_analysesLoaded) return;
    _analysesLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kSavedAnalysesKey);
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw) as List<dynamic>;
        _savedAnalyses
          ..clear()
          ..addAll(list.cast<Map<String, dynamic>>());
      }
    } catch (_) {}
  }

  Future<void> _persistSavedAnalyses() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kSavedAnalysesKey, jsonEncode(_savedAnalyses));
    } catch (_) {}
  }

  List<Map<String, dynamic>> getSavedAnalysesForAudio(String? audioFileName) {
    _loadSavedAnalyses();
    if (audioFileName == null || audioFileName.isEmpty) return const [];
    return _savedAnalyses
        .where((a) => a['audioFileName'] == audioFileName)
        .toList();
  }

  Future<void> saveCurrentAnalysis({
    required String name,
    bool saveAsNew = false,
  }) async {
    await _loadSavedAnalyses();
    final audioName = state.loadedAudioFileName ?? '';
    if (audioName.isEmpty) return;
    final nowIso = DateTime.now().toIso8601String();
    final measuresData = state.measures
        .map((bar) => bar.beats.map((b) => b.chord).toList())
        .toList();

    if (!saveAsNew && activeSavedAnalysisId != null) {
      final idx = _savedAnalyses.indexWhere(
        (a) => a['id'] == activeSavedAnalysisId,
      );
      if (idx >= 0) {
        _savedAnalyses[idx] = {
          ..._savedAnalyses[idx],
          'name': name.trim().isEmpty
              ? _savedAnalyses[idx]['name']
              : name.trim(),
          'savedAt': nowIso,
          'bpm': state.audioReport?.bpm ?? state.manualMetronomeBpm.round(),
          'measures': measuresData,
        };
        await _persistSavedAnalyses();
        return;
      }
    }

    final newId = DateTime.now().microsecondsSinceEpoch.toString();
    activeSavedAnalysisId = newId;
    _savedAnalyses.insert(0, {
      'id': newId,
      'audioFileName': audioName,
      'name': name.trim().isEmpty ? 'Análisis' : name.trim(),
      'savedAt': nowIso,
      'bpm': state.audioReport?.bpm ?? state.manualMetronomeBpm.round(),
      'measures': measuresData,
    });
    await _persistSavedAnalyses();
  }

  static const _kDefaultVoicingsKey = 'voicings_defaults_v1';
  static const _kCustomVoicingsKey = 'voicings_custom_v1';
  static const _kVoicingDifficultyKey = 'voicings_difficulty_v1';
  bool _voicingsLoaded = false;

  final Map<String, String> _voicingDifficulties = {};

  String? getVoicingDifficulty({
    required int accordionNumber,
    required String chordSymbol,
    required int voicingIndex,
  }) =>
      _voicingDifficulties['${_voicingKey(accordionNumber, chordSymbol)}_$voicingIndex'];

  Future<void> setVoicingDifficulty({
    required int accordionNumber,
    required String chordSymbol,
    required int voicingIndex,
    required String? difficultyName,
  }) async {
    final k = '${_voicingKey(accordionNumber, chordSymbol)}_$voicingIndex';
    if (difficultyName == null) {
      _voicingDifficulties.remove(k);
    } else {
      _voicingDifficulties[k] = difficultyName;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _kVoicingDifficultyKey,
        jsonEncode(_voicingDifficulties),
      );
    } catch (_) {}
  }

  String _voicingKey(int accordionNumber, String chordSymbol) {
    final tuningName =
        (accordionNumber == 1 ? state.tuning1 : state.tuning2).name;
    return 'a${accordionNumber}_${tuningName}_$chordSymbol';
  }

  String _legacyVoicingKey(int accordionNumber, String chordSymbol) {
    final tuningName =
        (accordionNumber == 1 ? state.tuning1 : state.tuning2).name;
    return '${tuningName}_$chordSymbol';
  }

  String _freeChordVoicingKey(int accordionNumber, int root, String type) {
    final tuningName =
        (accordionNumber == 1 ? state.tuning1 : state.tuning2).name;
    return 'a${accordionNumber}_${tuningName}_${root}_$type';
  }

  ({int index, BellowsMode bellows})? _lookupDefaultFreeChordVoicing(
    int accordionNumber,
    int root,
    String type, {
    String? extension,
  }) {
    if (root < 0 || type.isEmpty) return null;
    _loadPersistedVoicings();
    final key = _freeChordVoicingKey(accordionNumber, root, type);
    final found = _defaultChordVoicings[key];
    if (found != null) return found;

    for (final latin in const [false, true]) {
      final symbol = ChordCatalog.symbolFor(
        root: root,
        type: type,
        extension: extension ?? state.freeChordFourth,
        latin: latin,
      );
      if (symbol.isNotEmpty) {
        final bySymbol =
            _defaultChordVoicings[_voicingKey(accordionNumber, symbol)];
        if (bySymbol != null) return bySymbol;
        if (accordionNumber == 1) {
          final legacySymbol =
              _defaultChordVoicings[_legacyVoicingKey(1, symbol)];
          if (legacySymbol != null) return legacySymbol;
        }
      }
    }

    if (accordionNumber == 1) {
      final legacy = '${state.tuning1.name}_${root}_$type';
      return _defaultChordVoicings[legacy];
    }
    return null;
  }

  ({int index, BellowsMode bellows})? _initialTranslationVoicingSelection(
    int root,
    String type, {
    String extension = '',
  }) {
    if (root < 0 || type.isEmpty) return null;
    final predefined = _lookupDefaultFreeChordVoicing(
      2,
      root,
      type,
      extension: extension,
    );
    if (predefined != null) return predefined;

    final pitchClasses = ChordCatalog.notesFor(
      root: root,
      type: type,
      extension: extension,
    ).map((midi) => midi % 12).toSet();
    if (pitchClasses.isEmpty) return null;
    final voicings = ChordVoicingFinder.findVoicings(
      pitchClasses: pitchClasses,
      trebleData: state.trebleData2,
      bellows: BellowsMode.both,
      maxButtons: pitchClasses.length == 1 ? 1 : 5,
    );
    final firstComplete = voicings.indexWhere(
      (voicing) => voicing.coveredPitchClasses == pitchClasses.length,
    );
    if (firstComplete < 0) return null;
    return (index: firstComplete, bellows: voicings[firstComplete].bellows);
  }

  Future<void> _loadPersistedVoicings() async {
    if (_voicingsLoaded) return;
    _voicingsLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final defRaw = prefs.getString(_kDefaultVoicingsKey);
      if (defRaw != null && defRaw.isNotEmpty) {
        final decoded = jsonDecode(defRaw) as Map<String, dynamic>;
        for (final e in decoded.entries) {
          final m = e.value as Map<String, dynamic>;
          _defaultChordVoicings[e.key] = (
            index: (m['index'] as num).toInt(),
            bellows: BellowsMode.values.firstWhere(
              (b) => b.name == m['bellows'],
              orElse: () => BellowsMode.pull,
            ),
          );
        }
      }
      final custRaw = prefs.getString(_kCustomVoicingsKey);
      if (custRaw != null && custRaw.isNotEmpty) {
        final decoded = jsonDecode(custRaw) as Map<String, dynamic>;
        for (final e in decoded.entries) {
          final list = (e.value as List<dynamic>).map((item) {
            final m = item as Map<String, dynamic>;
            return (
              id: m['id'] as String,
              name: m['name'] as String,
              bellows: BellowsMode.values.firstWhere(
                (b) => b.name == m['bellows'],
                orElse: () => BellowsMode.pull,
              ),
              buttonIds: Set<String>.from(m['buttonIds'] as List<dynamic>),
            );
          }).toList();
          _customChordVoicings[e.key] = list;
        }
      }
      if (!_disposed &&
          state.freeChordRoot >= 0 &&
          state.freeChordType.isNotEmpty) {
        final def1 = _lookupDefaultFreeChordVoicing(
          1,
          state.freeChordRoot,
          state.freeChordType,
        );
        final def2 = _lookupDefaultFreeChordVoicing(
          2,
          state.freeChordRoot,
          state.freeChordType,
        );
        if (def1 != null || def2 != null) {
          state = state.copyWith(
            compasVoicingIndex: def1?.index ?? state.compasVoicingIndex,
            bellows1: def1?.bellows ?? state.bellows1,
            compasVoicingIndex2: def2?.index ?? state.compasVoicingIndex2,
            bellows2: def2?.bellows ?? state.bellows2,
          );
        }
      }
    } catch (_) {
      // Ignorar errores de lectura corrupta o en entorno de test sin binding
    }
  }

  Future<void> _saveDefaultVoicings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = _defaultChordVoicings.map(
        (k, v) => MapEntry(k, {'index': v.index, 'bellows': v.bellows.name}),
      );
      await prefs.setString(_kDefaultVoicingsKey, jsonEncode(payload));
    } catch (_) {}
  }

  Future<void> _saveCustomVoicings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = _customChordVoicings.map(
        (k, list) => MapEntry(
          k,
          list
              .map(
                (v) => {
                  'id': v.id,
                  'name': v.name,
                  'bellows': v.bellows.name,
                  'buttonIds': v.buttonIds.toList(),
                },
              )
              .toList(),
        ),
      );
      await prefs.setString(_kCustomVoicingsKey, jsonEncode(payload));
    } catch (_) {}
  }

  final Map<String, ({int index, BellowsMode bellows})> _defaultChordVoicings =
      {};
  final Map<
    String,
    List<({String id, String name, BellowsMode bellows, Set<String> buttonIds})>
  >
  _customChordVoicings = {};

  List<({String id, String name, BellowsMode bellows, Set<String> buttonIds})>
  getCustomVoicings(String chordSymbol, {int accordionNumber = 1}) {
    _loadPersistedVoicings();
    final key = _voicingKey(accordionNumber, chordSymbol);
    final list = _customChordVoicings[key];
    if (list != null) return List.unmodifiable(list);
    if (accordionNumber == 1) {
      final legacy = _customChordVoicings[_legacyVoicingKey(1, chordSymbol)];
      if (legacy != null) return List.unmodifiable(legacy);
    }
    return const [];
  }

  void addCustomVoicing({
    required String chordSymbol,
    required String name,
    required BellowsMode bellows,
    required Set<String> buttonIds,
    int accordionNumber = 1,
  }) {
    if (chordSymbol.isEmpty || buttonIds.isEmpty) return;
    final key = _voicingKey(accordionNumber, chordSymbol);
    final list = _customChordVoicings.putIfAbsent(key, () => []);
    list.add((
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: name.trim(),
      bellows: bellows,
      buttonIds: Set<String>.from(buttonIds),
    ));
    _saveCustomVoicings();
    state = state.copyWith(
      customVoicingsRevision: state.customVoicingsRevision + 1,
    );
  }

  void updateCustomVoicing({
    required String chordSymbol,
    required String id,
    required String name,
    required BellowsMode bellows,
    required Set<String> buttonIds,
    int accordionNumber = 1,
  }) {
    final key = _voicingKey(accordionNumber, chordSymbol);
    final list = _customChordVoicings[key];
    if (list == null) return;
    final idx = list.indexWhere((v) => v.id == id);
    if (idx < 0) return;
    list[idx] = (
      id: id,
      name: name.trim(),
      bellows: bellows,
      buttonIds: Set<String>.from(buttonIds),
    );
    _saveCustomVoicings();
    state = state.copyWith(
      customVoicingsRevision: state.customVoicingsRevision + 1,
    );
  }

  void deleteCustomVoicing({
    required String chordSymbol,
    required String id,
    int accordionNumber = 1,
  }) {
    final key = _voicingKey(accordionNumber, chordSymbol);
    _customChordVoicings[key]?.removeWhere((v) => v.id == id);
    _saveCustomVoicings();
    state = state.copyWith(
      customVoicingsRevision: state.customVoicingsRevision + 1,
    );
  }

  ({int index, BellowsMode bellows})? getDefaultChordVoicing(
    String chordSymbol, {
    int accordionNumber = 1,
  }) {
    _loadPersistedVoicings();
    final key = _voicingKey(accordionNumber, chordSymbol);
    final found = _defaultChordVoicings[key];
    if (found != null) return found;
    if (accordionNumber == 1) {
      return _defaultChordVoicings[_legacyVoicingKey(1, chordSymbol)];
    }
    return null;
  }

  /// Ajusta la métrica de los compases del grid a 2/4, 3/4 o 4/4 (2, 3 o 4 tiempos por compás).
  void setCompasBeatsPerBar(int beatsPerBar) {
    final target = beatsPerBar.clamp(2, 4);
    final updated = state.measures.map((row) {
      final current = row.beats;
      if (current.length == target) return row;
      final nextBeats = List<MeasureBeat>.generate(target, (i) {
        if (i < current.length) return current[i];
        return MeasureBeat(barIndex: row.barNumber - 1, beatIndex: i);
      });
      return MeasureRow(barNumber: row.barNumber, beats: nextBeats);
    }).toList();
    state = state.copyWith(measures: updated);
  }

  /// Aplica un voicing seleccionado o personalizado desde el modal carrusel.
  void applyVoicingSelection({
    required int voicingIndex,
    required BellowsMode bellows,
    required int accordionNumber,
    String chordSymbol = '',
    bool setAsDefault = false,
    bool applyToAllMatching = false,
  }) {
    if (applyToAllMatching && chordSymbol.isNotEmpty) {
      final entry = (index: voicingIndex, bellows: bellows);
      _defaultChordVoicings[_voicingKey(accordionNumber, chordSymbol)] = entry;
    }
    if (setAsDefault && chordSymbol.isNotEmpty) {
      final entry = (index: voicingIndex, bellows: bellows);
      _defaultChordVoicings[_voicingKey(accordionNumber, chordSymbol)] = entry;
      if (state.freeChordRoot >= 0) {
        _defaultChordVoicings[_freeChordVoicingKey(
              accordionNumber,
              state.freeChordRoot,
              state.freeChordType,
            )] =
            entry;
      }
      _saveDefaultVoicings();
    }
    state = state.copyWith(
      compasVoicingIndex: accordionNumber == 1
          ? voicingIndex
          : state.compasVoicingIndex,
      compasVoicingIndex2: accordionNumber == 2
          ? voicingIndex
          : state.compasVoicingIndex2,
      freeChordOctave: 'all',
      bellows1: accordionNumber == 1 ? bellows : state.bellows1,
      bellows2: accordionNumber == 2 ? bellows : state.bellows2,
    );
  }

  void setFreeChordBellows(BellowsMode m, {int accordionNumber = 1}) {
    if (_targetsIndependentA2(accordionNumber)) {
      state = state.copyWith(freeChord2: state.freeChord2.copyWith(bellows: m));
      return;
    }
    state = state.copyWith(freeChordBellows: m);
  }

  void setFreeChordScaleHarmonicMode(String mode, {int accordionNumber = 1}) {
    if (_targetsIndependentA2(accordionNumber)) {
      final fc2 = state.freeChord2;
      if (fc2.scaleHarmonicMode == mode) {
        if (mode == 'five') return;
        state = state.copyWith(
          freeChord2: fc2.copyWith(scaleHarmonicMode: '', isBeingEdited: true),
        );
        return;
      }
      String updatedFourth = fc2.fourth;
      if (mode == 'triad') {
        if (['dom7', 'maj7', 'min7', 'dim7', 'five'].contains(updatedFourth)) {
          updatedFourth = '';
        }
      } else if (mode == 'seventh') {
        if (updatedFourth.isEmpty ||
            updatedFourth == 'none' ||
            updatedFourth == 'octave' ||
            updatedFourth == 'five') {
          updatedFourth = switch (fc2.type) {
            'min' => 'min7',
            'dim' => 'dim7',
            _ => 'dom7',
          };
        }
      } else if (mode == 'five') {
        updatedFourth = 'five';
      }
      state = state.copyWith(
        freeChord2: fc2.copyWith(
          scaleHarmonicMode: mode,
          fourth: updatedFourth,
          isBeingEdited: true,
        ),
      );
      return;
    }
    if (state.freeChordScaleHarmonicMode == mode) {
      if (mode == 'five') return;
      state = state.copyWith(
        freeChordScaleHarmonicMode: '',
        isFreeChordBeingEdited: true,
      );
      return;
    }
    // Si selecciona 'triad', se limpia la 7ma/extensión.
    // Si selecciona 'seventh', se activa la 7ma según la cualidad si no hay extensión.
    String updatedFourth = state.freeChordFourth;
    if (mode == 'triad') {
      if (['dom7', 'maj7', 'min7', 'dim7', 'five'].contains(updatedFourth)) {
        updatedFourth = '';
      }
    } else if (mode == 'seventh') {
      if (updatedFourth.isEmpty ||
          updatedFourth == 'none' ||
          updatedFourth == 'octave' ||
          updatedFourth == 'five') {
        updatedFourth = switch (state.freeChordType) {
          'min' => 'min7',
          'dim' => 'dim7',
          _ => 'dom7',
        };
      }
    } else if (mode == 'five') {
      updatedFourth = 'five';
    }
    state = state.copyWith(
      freeChordScaleHarmonicMode: mode,
      freeChordFourth: updatedFourth,
      isFreeChordBeingEdited: true,
    );
  }

  void selectFreeChordDegree(
    int semitones,
    String quality, {
    int accordionNumber = 1,
  }) {
    final fc = state.freeChordFor(accordionNumber);
    final baseRoot = fc.root < 0 ? 0 : fc.root;
    final newRoot = (baseRoot + semitones) % 12;
    String newType = 'maj';
    if (quality.toLowerCase().contains('menor')) newType = 'min';
    if (quality.toLowerCase().contains('disminuido')) newType = 'dim';
    if (accordionNumber == 2) {
      state = state.copyWith(
        freeChord2: state.freeChord2.copyWith(
          root: newRoot,
          type: newType,
          bellows: BellowsMode.push,
          isBeingEdited: true,
        ),
      );
    } else {
      state = state.copyWith(
        freeChordRoot: newRoot,
        freeChordType: newType,
        freeChordBellows: BellowsMode.push,
        isFreeChordBeingEdited: true,
      );
    }
    playFreeChord(accordionNumber: accordionNumber);
  }

  ChordVoicing? _resolveActiveVoicingFromState(
    int accordionNumber, {
    BellowsMode bellows = BellowsMode.both,
  }) {
    if (state.detectorModeFor(accordionNumber) ||
        state.isPlayingScaleFor(accordionNumber)) {
      return null;
    }
    if (accordionNumber == 2 && state.isReplicaA2Active) {
      final sourceVoicing = _resolveActiveVoicingFromState(
        1,
        bellows: BellowsMode.both,
      );
      if (sourceVoicing == null || bellows == BellowsMode.both) {
        return sourceVoicing;
      }
      return ChordVoicing(
        buttonIds: sourceVoicing.buttonIds,
        bellows: bellows,
        coveredPitchClasses: sourceVoicing.coveredPitchClasses,
        averageButtonIndex: sourceVoicing.averageButtonIndex,
      );
    }
    final bool useTransposeFromA1 =
        accordionNumber == 2 && state.isTransposeA2Active;
    final sourceAcc = useTransposeFromA1 ? 1 : accordionNumber;
    final voicingAccordion = accordionNumber;
    final fc = state.freeChordFor(sourceAcc);
    final isIndA2 = sourceAcc == 2 && state.isIndependentA2Active;
    final isFixed = state.isFreeChordFixedFor(sourceAcc);
    final compasChord = state.compasChordFor(sourceAcc);
    final Set<int> pcs;
    final usesCompasChord =
        (isIndA2 || state.syncDiapason) &&
        !isFixed &&
        !fc.isBeingEdited &&
        compasChord.isNotEmpty;
    if (usesCompasChord) {
      pcs = ChordCatalog.pitchClassesForChordSymbol(compasChord);
    } else if (fc.root >= 0) {
      pcs = ChordCatalog.notesFor(
        root: fc.root,
        type: fc.type,
        extension: fc.fourth,
      ).map((n) => n % 12).toSet();
    } else if (compasChord.isNotEmpty) {
      pcs = ChordCatalog.pitchClassesForChordSymbol(compasChord);
    } else {
      return null;
    }
    if (pcs.isEmpty) return null;

    final trebleData = voicingAccordion == 1
        ? state.trebleData1
        : state.trebleData2;
    final calculated = ChordVoicingFinder.findVoicings(
      pitchClasses: pcs,
      trebleData: trebleData,
      bellows: bellows,
      maxButtons: pcs.length == 1 ? 1 : 5,
    );
    final customKey = usesCompasChord || fc.root < 0
        ? compasChord
        : '${ChordCatalog.latinRootNames[fc.root]}${fc.type == 'maj' || fc.type.isEmpty ? '' : ' ${fc.type}'}';
    final custom = customKey.isNotEmpty
        ? getCustomVoicings(
            customKey,
            accordionNumber: voicingAccordion,
          ).whereType<ChordVoicing>()
        : const <ChordVoicing>[];
    final voicings = <ChordVoicing>[
      ...calculated,
      ...custom.where(
        (voicing) => bellows == BellowsMode.both || voicing.bellows == bellows,
      ),
    ];
    if (voicings.isEmpty) return null;
    final idx = state.compasVoicingIndexFor(voicingAccordion);
    return voicings[idx % voicings.length];
  }

  List<int> _resolveActiveChordMidiNotes({
    int accordionNumber = 1,
    BellowsMode? requiredBellows,
  }) {
    final bool useTransposeFromA1 =
        accordionNumber == 2 &&
        (state.isTransposeA2Active || state.isReplicaA2Active);
    final sourceAcc = useTransposeFromA1 ? 1 : accordionNumber;
    final sourceFc = state.freeChordFor(sourceAcc);
    final isIndA2 = sourceAcc == 2 && state.isIndependentA2Active;
    final isFixed = state.isFreeChordFixedFor(sourceAcc);
    final compasOverrides =
        (state.syncDiapason || isIndA2) &&
        !isFixed &&
        !sourceFc.isBeingEdited &&
        state.compasChordFor(sourceAcc).isNotEmpty;
    if (requiredBellows == null &&
        !state.detectorModeFor(accordionNumber) &&
        !state.isPlayingScaleFor(accordionNumber) &&
        !compasOverrides &&
        sourceFc.root >= 0 &&
        sourceFc.type.isEmpty &&
        sourceFc.fourth.isEmpty &&
        sourceFc.bass.isEmpty) {
      if (accordionNumber == 2 && state.isTransposeA2Active) {
        final translatedRoot = lowestScaleRootMidi(
          rootPc: sourceFc.root,
          trebleData: state.trebleData2,
        );
        if (translatedRoot != null) return [translatedRoot];
      }
      if (useTransposeFromA1) {
        final btnStr = lowestRootButtonFor(
          rootPc: sourceFc.root,
          trebleData: state.trebleData1,
        );
        if (btnStr != null) {
          final parts = btnStr.split('_');
          final baseId = parts.first;
          final midiA1 = int.tryParse(parts.last);
          BellowsMode? dir;
          for (final row in state.trebleData1.values) {
            for (final b in row) {
              if (b.id == baseId && midiA1 != null) {
                dir = b.pull == midiA1 ? BellowsMode.pull : BellowsMode.push;
                break;
              }
            }
          }
          if (dir != null) {
            for (final row in state.trebleData2.values) {
              for (final b in row) {
                if (b.id == baseId) {
                  return [dir == BellowsMode.push ? b.push : b.pull];
                }
              }
            }
          }
        }
      } else {
        final trebleData = accordionNumber == 1
            ? state.trebleData1
            : state.trebleData2;
        final lowest = lowestScaleRootMidi(
          rootPc: sourceFc.root,
          trebleData: trebleData,
        );
        if (lowest != null) return [lowest];
      }
    }
    final activeVoicing = _resolveActiveVoicingFromState(
      accordionNumber,
      bellows: requiredBellows ?? BellowsMode.both,
    );
    if (activeVoicing != null && activeVoicing.buttonIds.isNotEmpty) {
      final trebleData = accordionNumber == 1
          ? state.trebleData1
          : state.trebleData2;
      final midis = <int>[];
      final matchedButtonIds = <String>{};
      for (final row in trebleData.values) {
        for (final btn in row) {
          if (activeVoicing.buttonIds.contains(btn.id)) {
            matchedButtonIds.add(btn.id);
            midis.add(
              activeVoicing.bellows == BellowsMode.push ? btn.push : btn.pull,
            );
          }
        }
      }
      if (accordionNumber == 2 &&
          state.isReplicaA2Active &&
          !matchedButtonIds.containsAll(activeVoicing.buttonIds)) {
        return const [];
      }
      if (midis.isNotEmpty) {
        midis.sort();
        return midis;
      }
    }
    if (accordionNumber == 2 && state.isReplicaA2Active) {
      return const [];
    }
    if (requiredBellows != null) return const [];
    final fc = state.freeChordFor(accordionNumber);
    if (fc.root >= 0) {
      final notes = _freeChordCoordinator.calculateNotes(fc);
      if (notes.isNotEmpty) {
        final sorted = List<int>.from(notes)..sort();
        return sorted;
      }
    }
    return const [];
  }

  List<_ArpeggioStep> _resolveArpeggioSteps({
    required int accordionNumber,
    required ArpeggioBellowsMode mode,
    required ChordVoicing? voicing,
    required List<int> midis,
  }) {
    final treble = accordionNumber == 1 ? state.trebleData1 : state.trebleData2;
    final allButtons = treble.values.expand((row) => row).toList();
    final buttonById = <String, TrebleButtonModel>{
      for (final button in allButtons)
        if (voicing?.buttonIds.contains(button.id) ?? false) button.id: button,
    };

    if (mode != ArpeggioBellowsMode.anyDirection ||
        voicing == null ||
        buttonById.isEmpty) {
      final bellows = mode.requiredBellows ?? voicing?.bellows;
      return midis
          .map(
            (midi) => (
              midi: midi,
              bellows: bellows,
              buttonId: bellows == null
                  ? null
                  : buttonById.entries
                        .where(
                          (entry) =>
                              (bellows == BellowsMode.push
                                  ? entry.value.push
                                  : entry.value.pull) ==
                              midi,
                        )
                        .map((entry) => entry.key)
                        .firstOrNull,
            ),
          )
          .toList();
    }

    final steps = <_ArpeggioStep>[];
    BellowsMode? previousBellows;

    for (final midi in midis) {
      final candidates = <_ArpeggioStep>[];
      for (final button in allButtons) {
        if (button.pull == midi) {
          candidates.add((
            midi: midi,
            bellows: BellowsMode.pull,
            buttonId: button.id,
          ));
        }
        if (button.push == midi) {
          candidates.add((
            midi: midi,
            bellows: BellowsMode.push,
            buttonId: button.id,
          ));
        }
      }
      if (candidates.isEmpty) {
        steps.add((
          midi: midi,
          bellows: voicing.bellows,
          buttonId: buttonById.entries
              .where(
                (entry) =>
                    (voicing.bellows == BellowsMode.push
                        ? entry.value.push
                        : entry.value.pull) ==
                    midi,
              )
              .map((entry) => entry.key)
              .firstOrNull,
        ));
        previousBellows = voicing.bellows;
        continue;
      }

      candidates.sort((a, b) {
        final aDirectionPenalty = previousBellows == null
            ? (a.bellows == voicing.bellows ? 0 : 1)
            : (a.bellows == previousBellows ? 1 : 0);
        final bDirectionPenalty = previousBellows == null
            ? (b.bellows == voicing.bellows ? 0 : 1)
            : (b.bellows == previousBellows ? 1 : 0);
        final directionComparison = aDirectionPenalty.compareTo(
          bDirectionPenalty,
        );
        if (directionComparison != 0) return directionComparison;
        final aButtonPenalty = voicing.buttonIds.contains(a.buttonId) ? 0 : 1;
        final bButtonPenalty = voicing.buttonIds.contains(b.buttonId) ? 0 : 1;
        return aButtonPenalty.compareTo(bButtonPenalty);
      });

      final selected = candidates.first;
      steps.add(selected);
      previousBellows = selected.bellows;
    }
    return steps;
  }

  void playFreeChord({int accordionNumber = 1}) {
    _cancelArpeggio(accordionNumber: accordionNumber);
    // Play fuerza modo bloque (armónico) — mutuamente excluyente con arpegio.
    if (accordionNumber == 2) {
      state = state.copyWith(freeChordMode2: 'harmonic');
    } else {
      state = state.copyWith(freeChordMode: 'harmonic');
    }
    final midis = _resolveActiveChordMidiNotes(
      accordionNumber: accordionNumber,
    );
    if (midis.isEmpty) return;
    playExactMidiNotes(midis, accordionNumber: accordionNumber);
    // Resalta el acorde en el diapasón y los bajos acompañantes (fuelle activo).
    _freeChordCoordinator.highlightDiapasonButtons(
      midis,
      const Duration(milliseconds: 900),
    );
    if (state.isFreeChordFixedFor(accordionNumber)) {
      _restartFixedChordTimer(
        accordionNumber: accordionNumber,
        melodic: false,
        noteCount: midis.length,
      );
    }
  }

  Future<ArpeggioPlaybackResult> arpeggioFreeChord({
    int accordionNumber = 1,
  }) async {
    _cancelArpeggio(accordionNumber: accordionNumber);
    final epoch = accordionNumber == 1
        ? ++_arpeggioPlaybackEpoch
        : ++_arpeggioPlaybackEpoch2;
    final initialBellows = state.diapason(accordionNumber).bellows;
    _arpeggioInitialBellows[accordionNumber] = initialBellows;
    // Arpegio fuerza modo melódico — mutuamente excluyente con Play/bloque.
    if (accordionNumber == 2) {
      state = state.copyWith(freeChordMode2: 'melodic');
    } else {
      state = state.copyWith(freeChordMode: 'melodic');
    }
    final mode = state.panelFor(accordionNumber).arpeggioBellowsMode;
    final selectedVoicing = _resolveActiveVoicingFromState(
      accordionNumber,
      bellows: mode.requiredBellows ?? BellowsMode.both,
    );
    final midis = _resolveActiveChordMidiNotes(
      accordionNumber: accordionNumber,
      requiredBellows: mode.requiredBellows,
    );
    if (midis.isEmpty) {
      _arpeggioInitialBellows.remove(accordionNumber);
      if (!_hasArpeggiableChord(accordionNumber)) {
        return ArpeggioPlaybackResult.noChord;
      }
      return mode.requiredBellows == null
          ? ArpeggioPlaybackResult.noVoicing
          : ArpeggioPlaybackResult.directionUnavailable;
    }
    final steps = _resolveArpeggioSteps(
      accordionNumber: accordionNumber,
      mode: mode,
      voicing: selectedVoicing,
      midis: midis,
    );
    // Resalta el acorde completo y los bajos al iniciar el arpegio.
    _freeChordCoordinator.highlightDiapasonButtons(
      midis,
      const Duration(milliseconds: 900),
    );
    if (state.isFreeChordFixedFor(accordionNumber)) {
      _restartFixedChordTimer(
        accordionNumber: accordionNumber,
        melodic: true,
        noteCount: midis.length,
      );
    }
    final activeSet = accordionNumber == 1
        ? _activeFreeChordMidis
        : _activeFreeChordMidis2;
    try {
      for (final step in steps) {
        final midi = step.midi;
        if (_disposed || _arpeggioEpochFor(accordionNumber) != epoch) break;
        activeSet.add(midi);
        try {
          // Resalta el botón de la secuencia con el fuelle que produce esa nota.
          _highlightArpeggioStep(
            midi,
            accordionNumber,
            step.bellows,
            step.buttonId,
          );
          _noteOnForPanel(accordionNumber, midi, velocity: 0.8);
          await Future<void>.delayed(const Duration(milliseconds: 220));
        } finally {
          if (_arpeggioEpochFor(accordionNumber) == epoch &&
              activeSet.remove(midi)) {
            _noteOffForPanel(accordionNumber, midi);
          }
        }
      }
    } finally {
      if (!_disposed && _arpeggioEpochFor(accordionNumber) == epoch) {
        _arpeggioInitialBellows.remove(accordionNumber);
        state = accordionNumber == 1
            ? state.copyWith(
                bellows1: initialBellows,
                arpeggioActiveButtonId: null,
                clearArpeggioActiveButton: true,
              )
            : state.copyWith(
                bellows2: initialBellows,
                arpeggioActiveButtonId2: null,
                clearArpeggioActiveButton2: true,
              );
      }
    }
    return ArpeggioPlaybackResult.played;
  }

  bool _hasArpeggiableChord(int accordionNumber) {
    if (state.detectorModeFor(accordionNumber) ||
        state.isPlayingScaleFor(accordionNumber)) {
      return false;
    }
    final sourceAccordion = accordionNumber == 2 && state.isA2LinkedToA1
        ? 1
        : accordionNumber;
    return state.freeChordFor(sourceAccordion).root >= 0 ||
        state.compasChordFor(sourceAccordion).trim().isNotEmpty;
  }

  /// Marca el botón físico que toca `midi` durante la secuencia de arpegio y
  /// ajusta el fuelle mostrado para esa nota (`pull`/`push`).
  ///
  /// {P}: `midi` es una nota del acorde activo.
  /// {Q}: `arpeggioActiveButtonId` identifica el botón y el fuelle del acordeón
  ///      corresponde a la dirección que produce esa nota.
  void _highlightArpeggioStep(
    int midi,
    int accordionNumber,
    BellowsMode? requiredBellows,
    String? buttonId,
  ) {
    final treble = accordionNumber == 1 ? state.trebleData1 : state.trebleData2;
    for (final row in treble.values) {
      for (final btn in row) {
        if (buttonId != null && btn.id != buttonId) continue;
        if ((requiredBellows == null || requiredBellows == BellowsMode.pull) &&
            btn.pull == midi) {
          state = accordionNumber == 1
              ? state.copyWith(
                  arpeggioActiveButtonId: 'a${accordionNumber}_${btn.id}',
                  bellows1: BellowsMode.pull,
                )
              : state.copyWith(
                  arpeggioActiveButtonId2: 'a${accordionNumber}_${btn.id}',
                  bellows2: BellowsMode.pull,
                );
          return;
        }
        if ((requiredBellows == null || requiredBellows == BellowsMode.push) &&
            btn.push == midi) {
          state = accordionNumber == 1
              ? state.copyWith(
                  arpeggioActiveButtonId: 'a${accordionNumber}_${btn.id}',
                  bellows1: BellowsMode.push,
                )
              : state.copyWith(
                  arpeggioActiveButtonId2: 'a${accordionNumber}_${btn.id}',
                  bellows2: BellowsMode.push,
                );
          return;
        }
      }
    }
  }

  // Sección 3: Detector de Acordes
  void toggleDetectorMode({int accordionNumber = 1}) {
    if (accordionNumber == 2) {
      final nextButtons = state.activeButtons
          .where((k) => !k.startsWith('a2_'))
          .toSet();
      state = state.copyWith(
        detectorMode2: !state.detectorMode2,
        activeButtons: nextButtons,
      );
      return;
    }
    final nextButtons = state.activeButtons
        .where((k) => k.startsWith('a2_'))
        .toSet();
    state = state.copyWith(
      detectorMode: !state.detectorMode,
      activeButtons: (state.isIndependentA2Active
          ? nextButtons
          : const <String>{}),
    );
  }

  void setDetectorDirection(String dir) {
    state = state.copyWith(detectorDirection: dir);
  }

  void toggleDetectorButton(
    String buttonId,
    int midiNote, {
    int? accordionNumber,
  }) {
    final acc = accordionNumber ?? (buttonId.startsWith('a2_') ? 2 : 1);
    if (acc == 2 && state.isIndependentA2Active) {
      final list = List<String>.from(state.detectorSelectedButtons2);
      if (list.contains(buttonId)) {
        list.remove(buttonId);
      } else {
        list.add(buttonId);
      }
      state = state.copyWith(detectorSelectedButtons2: list);
      _recalculateDetectedChord(accordionNumber: 2);
      return;
    }
    final list = List<String>.from(state.detectorSelectedButtons);
    if (list.contains(buttonId)) {
      list.remove(buttonId);
    } else {
      list.add(buttonId);
    }
    state = state.copyWith(detectorSelectedButtons: list);
    _recalculateDetectedChord(accordionNumber: 1);
  }

  void clearDetector({int? accordionNumber}) {
    if (accordionNumber == 2) {
      state = state.copyWith(
        detectorSelectedButtons2: const [],
        detectedChord2: null,
        clearDetectedChord2: true,
        activeButtons: state.activeButtons
            .where((k) => !k.startsWith('a2_'))
            .toSet(),
      );
      return;
    }
    final nextButtons = (accordionNumber == 1)
        ? state.activeButtons.where((k) => k.startsWith('a2_')).toSet()
        : (state.isIndependentA2Active
              ? state.activeButtons.where((k) => k.startsWith('a2_')).toSet()
              : const <String>{});
    state = state.copyWith(
      detectorSelectedButtons: const [],
      detectedChord: null,
      clearDetectedChord: true,
      activeButtons: nextButtons,
    );
  }

  /// Inicia la edición del acorde actualmente activo (del compás, detector o constructor libre),
  /// cargándolo en el constructor y habilitando [isFreeChordBeingEdited].
  ///
  /// Tripla de Hoare:
  /// - {P}: Existe un acorde objetivo o selección activa.
  /// - {C}: Carga componentes en el constructor y activa modo edición.
  /// - {Q}: state.isFreeChordBeingEdited == true && state.isFreeChordFixed == true.
  void editCurrentChord({int accordionNumber = 1}) {
    String chord = '';
    // 1. Prioridad: Acorde de la casilla actualmente seleccionada en el Compás
    if (state.selectedBarIndex != null && state.selectedBeatIndex != null) {
      final bar = state.selectedBarIndex!;
      final beat = state.selectedBeatIndex!;
      if (bar >= 0 && bar < state.measures.length) {
        final beats = state.measures[bar].beats;
        if (beat >= 0 && beat < beats.length) {
          chord = beats[beat].chord.trim();
        }
      }
    }
    // 2. Prioridad: Acorde detectado en el detector
    if (chord.isEmpty &&
        state.detectedChord != null &&
        state.detectedChord!.name.isNotEmpty) {
      chord = state.detectedChord!.name;
    }
    // Si encontramos un acorde objetivo, lo descomponemos armónicamente
    if (chord.isNotEmpty) {
      final chordSelection = ChordCatalog.constructorSelectionForSymbol(chord);
      if (chordSelection != null) {
        if (accordionNumber == 2) {
          state = state.copyWith(
            freeChord2: state.freeChord2.copyWith(
              root: chordSelection.root,
              type: chordSelection.type,
              fourth: chordSelection.extension,
              bass: chordSelection.bass,
              scaleHarmonicMode: chordSelection.structure,
              isFixed: true,
              isBeingEdited: true,
            ),
          );
        } else {
          state = state.copyWith(
            freeChordRoot: chordSelection.root,
            freeChordType: chordSelection.type,
            freeChordFourth: chordSelection.extension,
            freeChordBass: chordSelection.bass,
            freeChordScaleHarmonicMode: chordSelection.structure,
            isFreeChordFixed: true,
            isFreeChordBeingEdited: true,
          );
        }
        return;
      }
    }
    // 3. Si ya existe un acorde en el constructor libre, lo activa en modo edición
    if (accordionNumber == 2) {
      state = state.copyWith(
        freeChord2: state.freeChord2.copyWith(
          isFixed: true,
          isBeingEdited: true,
        ),
      );
    } else {
      state = state.copyWith(
        isFreeChordFixed: true,
        isFreeChordBeingEdited: true,
      );
    }
  }

  void playDetectorChord({int accordionNumber = 1}) {
    final isA2 = accordionNumber == 2;
    final selected = isA2
        ? state.detectorSelectedButtons2
        : state.detectorSelectedButtons;
    final detected = isA2 ? state.detectedChord2 : state.detectedChord;
    if (selected.isEmpty && detected == null) return;
    final notes = <int>[];
    if (detected != null && detected.notes.isNotEmpty) {
      notes.addAll(detected.notes);
    } else {
      final data = isA2 ? state.trebleData2 : state.trebleData1;
      final bellows = isA2 ? state.bellows2 : state.bellows1;
      for (final btnId in selected) {
        for (final row in data.values) {
          for (final btn in row) {
            if (btn.id == btnId) {
              notes.add(bellows == BellowsMode.pull ? btn.pull : btn.push);
            }
          }
        }
      }
    }
    for (final note in notes) {
      _noteOnForPanel(accordionNumber, note);
    }
    Future.delayed(const Duration(milliseconds: 900), () {
      for (final note in notes) {
        _noteOffForPanel(accordionNumber, note);
      }
    });
  }

  void arpeggioDetectorChord({int accordionNumber = 1}) async {
    final isA2 = accordionNumber == 2;
    final selected = isA2
        ? state.detectorSelectedButtons2
        : state.detectorSelectedButtons;
    final detected = isA2 ? state.detectedChord2 : state.detectedChord;
    if (selected.isEmpty && detected == null) return;
    final notes = <int>[];
    if (detected != null && detected.notes.isNotEmpty) {
      notes.addAll(detected.notes);
    } else {
      final data = isA2 ? state.trebleData2 : state.trebleData1;
      final bellows = isA2 ? state.bellows2 : state.bellows1;
      for (final btnId in selected) {
        for (final row in data.values) {
          for (final btn in row) {
            if (btn.id == btnId) {
              notes.add(bellows == BellowsMode.pull ? btn.pull : btn.push);
            }
          }
        }
      }
    }
    for (final note in notes) {
      _noteOnForPanel(accordionNumber, note);
      await Future.delayed(const Duration(milliseconds: 220));
      _noteOffForPanel(accordionNumber, note);
    }
  }

  /// Asigna el acorde detectado al compás y tiempo seleccionado actualmente (Command Pattern).
  void assignDetectedChordToCompas([int accordionNumber = 1]) {
    final barIdx = state.selectedBarIndex ?? 0;
    final beatIdx = state.selectedBeatIndex ?? 0;
    final treble = accordionNumber == 1 ? state.trebleData1 : state.trebleData2;

    AssignDetectedChordCommand(
      chord: state.detectedChord,
      barIndex: barIdx,
      beatIndex: beatIdx,
      notation: state.notation,
      trebleData: treble,
      onUpdateBeat: updateMeasureBeat,
      onSetBellows: (bar, beat, bellows) => setBeatBellows(bar, beat, bellows),
    ).execute();
  }

  /// Transfiere de forma persistente y armónicamente completa el acorde detectado al Constructor Libre.
  void transferDetectedChordToConstructor({int accordionNumber = 1}) {
    final detected = accordionNumber == 2
        ? state.detectedChord2
        : state.detectedChord;
    final params = TransferDetectedChordCommand(detected).execute();
    if (params == null) return;
    if (accordionNumber == 2) {
      state = state.copyWith(
        freeChord2: state.freeChord2.copyWith(
          root: params.root,
          type: params.type,
          fourth: params.fourth,
          bass: params.bass,
          isFixed: params.isFixed,
          isBeingEdited: true,
        ),
      );
    } else {
      state = state.copyWith(
        freeChordRoot: params.root,
        freeChordType: params.type,
        freeChordFourth: params.fourth,
        freeChordBass: params.bass,
        isFreeChordFixed: params.isFixed,
        isFreeChordBeingEdited: true,
      );
    }
  }

  /// Muestra el acorde detectado en el diapasón principal fijando sus notas y sincronizando el constructor.
  void showDetectedChordOnDiapason({int accordionNumber = 1}) {
    final detected = accordionNumber == 2
        ? state.detectedChord2
        : state.detectedChord;
    if (detected == null) {
      transferDetectedChordToConstructor(accordionNumber: accordionNumber);
      return;
    }
    final parsed = ChordCatalog.constructorSelectionForSymbol(detected.name);
    if (parsed == null) {
      transferDetectedChordToConstructor(accordionNumber: accordionNumber);
      return;
    }
    if (accordionNumber == 2) {
      state = state.copyWith(
        freeChord2: state.freeChord2.copyWith(
          root: parsed.root,
          type: parsed.type,
          fourth: parsed.extension,
          bass: parsed.bass,
          scaleHarmonicMode: parsed.structure,
          isFixed: true,
          isBeingEdited: false,
        ),
        bellows2: BellowsMode.both,
        activeButtons: state.activeButtons
            .where((k) => !k.startsWith('a2_'))
            .toSet(),
        detectorMode2: false,
        detectorSelectedButtons2: const [],
        detectedChord2: null,
        clearDetectedChord2: true,
      );
      _autoSelectVoicingForCurrentFreeChord();
      return;
    }
    state = state.copyWith(
      freeChord: state.freeChord.copyWith(
        root: parsed.root,
        type: parsed.type,
        fourth: parsed.extension,
        bass: parsed.bass,
        scaleHarmonicMode: parsed.structure,
        isFixed: true,
        isBeingEdited: false,
      ),
      bellows1: BellowsMode.both,
      activeButtons: state.isIndependentA2Active
          ? state.activeButtons.where((k) => k.startsWith('a2_')).toSet()
          : const <String>{},
      detectorMode: false,
      detectorSelectedButtons: const [],
      detectedChord: null,
      clearDetectedChord: true,
    );
    _autoSelectVoicingForCurrentFreeChord();
  }

  void _autoSelectVoicingForCurrentFreeChord() {
    // Compat: el voicing se resuelve al reproducir; no-op para no romper flujo.
  }

  void _recalculateDetectedChord({int accordionNumber = 1}) {
    final isA2 = accordionNumber == 2;
    final selected = isA2
        ? state.detectorSelectedButtons2
        : state.detectorSelectedButtons;
    void clear() {
      if (isA2) {
        state = state.copyWith(detectedChord2: null, clearDetectedChord2: true);
      } else {
        state = state.copyWith(detectedChord: null, clearDetectedChord: true);
      }
    }

    if (selected.length < 2) {
      clear();
      return;
    }

    final selectedIds = selected.toSet();
    final pullNotes = <int>[];
    final pushNotes = <int>[];
    final data = isA2 ? state.trebleData2 : state.trebleData1;
    for (final row in data.values) {
      for (final btn in row) {
        if (selectedIds.contains(btn.id)) {
          if (!pullNotes.contains(btn.pull)) pullNotes.add(btn.pull);
          if (!pushNotes.contains(btn.push)) pushNotes.add(btn.push);
        }
      }
    }

    final bellows = isA2 ? state.bellows2 : state.bellows1;
    List<int> effectiveNotes;
    if (bellows == BellowsMode.pull) {
      effectiveNotes = pullNotes;
    } else if (bellows == BellowsMode.push) {
      effectiveNotes = pushNotes;
    } else {
      final pushDet = pushNotes.length >= 2
          ? ChordDetectorEngine.detect(
              midiNotes: pushNotes,
              notation: state.notation,
            )
          : null;
      final pullDet = pullNotes.length >= 2
          ? ChordDetectorEngine.detect(
              midiNotes: pullNotes,
              notation: state.notation,
            )
          : null;
      if (pushDet != null && pullDet == null) {
        if (isA2) {
          state = state.copyWith(detectedChord2: pushDet);
        } else {
          state = state.copyWith(detectedChord: pushDet);
        }
        return;
      } else if (pullDet != null && pushDet == null) {
        if (isA2) {
          state = state.copyWith(detectedChord2: pullDet);
        } else {
          state = state.copyWith(detectedChord: pullDet);
        }
        return;
      } else if (pushDet != null && pullDet != null) {
        final combinedAlts = List<String>.from(pushDet.alternatives);
        final pullSym = pullDet.formattedSymbol(state.notation);
        if (!combinedAlts.contains(pullSym) &&
            pullSym != pushDet.formattedSymbol(state.notation)) {
          combinedAlts.insert(0, 'Abre: $pullSym');
        }
        final merged = DetectedChordModel(
          name: pushDet.name,
          root: pushDet.root,
          bass: pushDet.bass,
          formula: pushDet.formula,
          type: pushDet.type,
          inversion: pushDet.inversion,
          alternatives: combinedAlts,
          chordSymbol: pushDet.chordSymbol,
          pitchClasses: pushDet.pitchClasses,
          rootPitchClass: pushDet.rootPitchClass,
          bassPitchClass: pushDet.bassPitchClass,
          notes: pushDet.notes,
        );
        if (isA2) {
          state = state.copyWith(detectedChord2: merged);
        } else {
          state = state.copyWith(detectedChord: merged);
        }
        return;
      }
      effectiveNotes = pushNotes;
    }

    if (effectiveNotes.length < 2) {
      clear();
      return;
    }
    final detected = ChordDetectorEngine.detect(
      midiNotes: effectiveNotes,
      notation: state.notation,
    );
    if (isA2) {
      state = state.copyWith(
        detectedChord2: detected,
        clearDetectedChord2: detected == null,
      );
    } else {
      state = state.copyWith(
        detectedChord: detected,
        clearDetectedChord: detected == null,
      );
    }
  }
}

/// Controlador por acordeón (A1/A2) que delega en [AccordionSimulatorNotifier]
/// aplicando mutaciones por `accordionNumber`.
///
/// Permite independencia 100%: cada acordeón opera sobre su propio slice
/// y solo comparte estado cuando el modo de sincronización lo indica.
class AccordionPanelController {
  final AccordionSimulatorNotifier _notifier;
  final int accordionNumber;

  const AccordionPanelController(this._notifier, this.accordionNumber);

  void setBellows(BellowsMode m) => _notifier.setBellows(accordionNumber, m);
  void setTuning(TuningDefinition t) => _notifier.setTuning(accordionNumber, t);
  void toggleBass() => _notifier.toggleBass(accordionNumber);
  void toggleMirror() => _notifier.toggleMirror(accordionNumber);
  void setVolume(double v) => _notifier.setVolume(accordionNumber, v);
  void toggleMute() => _notifier.toggleMute(accordionNumber);

  void pressButton(String buttonId, int midiNote) => _notifier.pressButton(
    buttonId,
    midiNote,
    accordionNumber: accordionNumber,
  );
  void releaseButton(String buttonId, int midiNote) => _notifier.releaseButton(
    buttonId,
    midiNote,
    accordionNumber: accordionNumber,
  );

  void setFreeChordRoot(int root, {bool noteOnly = false}) =>
      _notifier.setFreeChordRoot(
        root,
        noteOnly: noteOnly,
        accordionNumber: accordionNumber,
      );
  void setFreeChordType(String type) =>
      _notifier.setFreeChordType(type, accordionNumber: accordionNumber);
  void setFreeChordFourth(String fourth) =>
      _notifier.setFreeChordFourth(fourth, accordionNumber: accordionNumber);
  void setFreeChordBass(String bass) =>
      _notifier.setFreeChordBass(bass, accordionNumber: accordionNumber);
  void setFreeChordOctave(String oct) =>
      _notifier.setFreeChordOctave(oct, accordionNumber: accordionNumber);
  void setFreeChordMode(String mode) =>
      _notifier.setFreeChordMode(mode, accordionNumber: accordionNumber);
  void setFreeChordScaleHarmonicMode(String mode) => _notifier
      .setFreeChordScaleHarmonicMode(mode, accordionNumber: accordionNumber);
  void selectFreeChordDegree(int semitones, String quality) =>
      _notifier.selectFreeChordDegree(
        semitones,
        quality,
        accordionNumber: accordionNumber,
      );
  void clearHarmonicSelections() =>
      _notifier.clearHarmonicSelections(accordionNumber: accordionNumber);
  void clearDiapason() =>
      _notifier.clearDiapason(accordionNumber: accordionNumber);
  void editCurrentChord() =>
      _notifier.editCurrentChord(accordionNumber: accordionNumber);
  void playFreeChord() =>
      _notifier.playFreeChord(accordionNumber: accordionNumber);
  Future<ArpeggioPlaybackResult> arpeggioFreeChord() =>
      _notifier.arpeggioFreeChord(accordionNumber: accordionNumber);
  void showDetectedChordOnDiapason() =>
      _notifier.showDetectedChordOnDiapason(accordionNumber: accordionNumber);
  void toggleDetectorMode() =>
      _notifier.toggleDetectorMode(accordionNumber: accordionNumber);
  void clearDetector() =>
      _notifier.clearDetector(accordionNumber: accordionNumber);
  void selectBeat(int bar, int beat) =>
      _notifier.selectBeat(bar, beat, accordionNumber: accordionNumber);

  /// Vínculo/sincronización entre acordeones (delegado al coordinador global).
  void setSyncMode(AccordionSyncMode mode) =>
      _notifier.setAccordionSyncMode(mode);

  AccordionPanelState panelOf(AccordionSimulatorState s) =>
      s.panelFor(accordionNumber);
  void updatePanel(AccordionPanelState Function(AccordionPanelState) update) =>
      _notifier.updatePanel(accordionNumber, update);
  void setPanel(AccordionPanelState panel) => _notifier.setPanel(panel);
}

final accordionSimulatorProvider =
    NotifierProvider<AccordionSimulatorNotifier, AccordionSimulatorState>(() {
      return AccordionSimulatorNotifier();
    });

/// Controlador por acordeón (family): `accordionPanelControllerProvider(1|2)`.
final accordionPanelControllerProvider =
    Provider.family<AccordionPanelController, int>((ref, accordionNumber) {
      final notifier = ref.watch(accordionSimulatorProvider.notifier);
      return AccordionPanelController(notifier, accordionNumber);
    });

/// Estado (slice) por acordeón (family): `accordionPanelStateProvider(1|2)`.
/// Derivado del estado global para permitir observación independiente por panel.
final accordionPanelStateProvider = Provider.family<AccordionPanelState, int>((
  ref,
  accordionNumber,
) {
  return ref.watch(
    accordionSimulatorProvider.select((s) => s.panelFor(accordionNumber)),
  );
});

/// Selector memoizado para las clases de altura activas de un diapasón (1 o 2).
/// Evita recalculaciones en cada frame de reproducción.
final activeChordPitchClassesProvider = Provider.family<Set<int>, int>((
  ref,
  accordionNumber,
) {
  final isPrimary = accordionNumber == 1;
  final trebleData = ref.watch(
    accordionSimulatorProvider.select(
      (s) => isPrimary ? s.trebleData1 : s.trebleData2,
    ),
  );
  final isIndA2 = ref.watch(
    accordionSimulatorProvider.select(
      (s) => accordionNumber == 2 && s.isIndependentA2Active,
    ),
  );
  final isTransposeA2 = ref.watch(
    accordionSimulatorProvider.select(
      (s) => accordionNumber == 2 && s.isTransposeA2Active,
    ),
  );
  final isReplicaA2 = ref.watch(
    accordionSimulatorProvider.select(
      (s) => accordionNumber == 2 && s.isReplicaA2Active,
    ),
  );
  final sourceAcc = isTransposeA2 || isReplicaA2 ? 1 : accordionNumber;
  final freeChord = ref.watch(
    accordionSimulatorProvider.select((s) => s.freeChordFor(sourceAcc)),
  );
  final freeChordRoot = freeChord.root;
  final freeChordType = freeChord.type;
  final freeChordFourth = freeChord.fourth;
  final detectorMode = ref.watch(
    accordionSimulatorProvider.select((s) => s.detectorModeFor(sourceAcc)),
  );
  final detectorSelected = ref.watch(
    accordionSimulatorProvider.select(
      (s) => s.detectorSelectedButtonsFor(sourceAcc),
    ),
  );
  final detectedChord = ref.watch(
    accordionSimulatorProvider.select((s) => s.detectedChordFor(sourceAcc)),
  );
  final syncDiapason = ref.watch(
    accordionSimulatorProvider.select((s) => s.syncDiapason),
  );
  final isPlaying = ref.watch(
    accordionSimulatorProvider.select((s) => s.isPlayingAudio),
  );
  final playingChordNotes = ref.watch(
    accordionSimulatorProvider.select((s) => s.playingChordNotes),
  );

  final isFreeChordFixed = ref.watch(
    accordionSimulatorProvider.select((s) => s.isFreeChordFixedFor(sourceAcc)),
  );
  final isFreeChordBeingEdited = freeChord.isBeingEdited;

  final generated = freeChordRoot >= 0
      ? ChordCatalog.notesFor(
          root: freeChordRoot,
          type: freeChordType,
          extension: freeChordFourth,
        )
      : const <int>[];

  // Acorde activo en el Compás (seleccionado o reproduciéndose). En modo
  // Independencia el A2 no hereda nada del Compás de A1.
  final compasChord = ref.watch(
    accordionSimulatorProvider.select((s) => s.compasChordFor(sourceAcc)),
  );

  // Clases de altura del acorde del Compás
  final compasPcs = compasChord.isNotEmpty
      ? ChordCatalog.pitchClassesForChordSymbol(compasChord)
      : const <int>{};
  final replicaVoicing = isReplicaA2
      ? ref.watch(activeCompasVoicingProvider(1))
      : null;
  final replicaPitchClasses = <int>{};
  if (replicaVoicing != null) {
    final replicaBellows = replicaVoicing.bellows == BellowsMode.both
        ? ref.watch(accordionSimulatorProvider.select((s) => s.bellows1))
        : replicaVoicing.bellows;
    for (final row in trebleData.values) {
      for (final button in row) {
        if (!replicaVoicing.buttonIds.contains(button.id)) continue;
        final midi = replicaBellows == BellowsMode.push
            ? button.push
            : button.pull;
        replicaPitchClasses.add(midi % 12);
      }
    }
  }

  final selectedChordNotes = <int>[];
  if (detectorSelected.isNotEmpty) {
    final selectedIds = detectorSelected.toSet();
    for (final row in trebleData.values) {
      for (final btn in row) {
        if (selectedIds.contains(btn.id)) {
          selectedChordNotes
            ..add(btn.pull)
            ..add(btn.push);
        }
      }
    }
  }

  // Si estamos en modo detector, el diapasón no debe arrastrar el acorde
  // del constructor libre (ej. Do Mayor). Debe mantenerse limpio o mostrar
  // únicamente los botones del detector.
  final Set<int> baseChordPcs;
  if (detectorMode) {
    baseChordPcs = const <int>{};
  } else if (isReplicaA2) {
    baseChordPcs = replicaPitchClasses;
  } else if ((!isPrimary || syncDiapason) &&
      !isFreeChordFixed &&
      !isFreeChordBeingEdited &&
      compasPcs.isNotEmpty) {
    // Incluye Traslación: A2 muestra el mismo acorde que A1, pero con digitación propia de A2.
    baseChordPcs = compasPcs;
  } else {
    baseChordPcs =
        (freeChordRoot >= 0 &&
            (isFreeChordFixed || !isPlaying || !syncDiapason || isIndA2))
        ? generated.map((n) => n % 12).toSet()
        : const <int>{};
  }

  final playingPcs = (accordionNumber == 1 && syncDiapason && isPlaying)
      ? playingChordNotes.map((n) => n % 12).toSet()
      : const <int>{};

  return <int>{
    ...baseChordPcs,
    ...playingPcs,
    ...selectedChordNotes.map((n) => n % 12),
    if (detectedChord != null) ...detectedChord.pitchClasses,
  };
});

/// Selector atómico memoizado que indica si el diapasón está en reposo limpio (sin notas activas).
final isDiapasonCleanProvider = Provider<bool>((ref) {
  final activeButtons = ref.watch(
    accordionSimulatorProvider.select((s) => s.activeButtons),
  );
  final detectorMode = ref.watch(
    accordionSimulatorProvider.select((s) => s.detectorMode),
  );
  final detectorButtons = ref.watch(
    accordionSimulatorProvider.select((s) => s.detectorSelectedButtons),
  );
  final playingNotes = ref.watch(
    accordionSimulatorProvider.select((s) => s.playingChordNotes),
  );
  final isPlaying = ref.watch(
    accordionSimulatorProvider.select((s) => s.isPlayingAudio),
  );

  if (activeButtons.isNotEmpty || isPlaying || playingNotes.isNotEmpty) {
    return false;
  }
  if (detectorMode) return detectorButtons.isEmpty;
  return true;
});

/// Lista de digitaciones ergonómicas para el acorde o nota activa en el diapasón
/// (tanto del Compás como del constructor de Acorde Libre).
final compasVoicingsProvider = Provider.family<List<ChordVoicing>, int>((
  ref,
  accordionNumber,
) {
  final detectorMode =
      accordionNumber == 1 &&
      ref.watch(accordionSimulatorProvider.select((s) => s.detectorMode));
  final isPlayingScale = ref.watch(
    accordionSimulatorProvider.select(
      (s) => s.isPlayingScaleFor(accordionNumber),
    ),
  );
  if (detectorMode || isPlayingScale) return const [];

  final isTransposeA2 =
      accordionNumber == 2 &&
      ref.watch(
        accordionSimulatorProvider.select((s) => s.isTransposeA2Active),
      );
  final isReplicaA2 =
      accordionNumber == 2 &&
      ref.watch(accordionSimulatorProvider.select((s) => s.isReplicaA2Active));
  final sourceAcc = (isTransposeA2 || isReplicaA2) ? 1 : accordionNumber;

  final compasChord = ref.watch(
    accordionSimulatorProvider.select((s) => s.compasChordFor(sourceAcc)),
  );
  final syncDiapason = ref.watch(
    accordionSimulatorProvider.select((s) => s.syncDiapason),
  );
  final isIndependentA2 = ref.watch(
    accordionSimulatorProvider.select(
      (s) => sourceAcc == 2 && s.isIndependentA2Active,
    ),
  );
  final isFreeChordFixed = ref.watch(
    accordionSimulatorProvider.select((s) => s.isFreeChordFixedFor(sourceAcc)),
  );
  final freeChord = ref.watch(
    accordionSimulatorProvider.select((s) => s.freeChordFor(sourceAcc)),
  );
  final isFreeChordBeingEdited = freeChord.isBeingEdited;
  final freeChordRoot = freeChord.root;
  final freeChordType = freeChord.type;
  final freeChordFourth = freeChord.fourth;

  Set<int> pcs;
  if ((sourceAcc == 1 || isIndependentA2 || syncDiapason) &&
      !isFreeChordFixed &&
      !isFreeChordBeingEdited &&
      compasChord.isNotEmpty) {
    pcs = ChordCatalog.pitchClassesForChordSymbol(compasChord);
  } else if (freeChordRoot >= 0) {
    pcs = ChordCatalog.notesFor(
      root: freeChordRoot,
      type: freeChordType,
      extension: freeChordFourth,
    ).map((n) => n % 12).toSet();
  } else if (compasChord.isNotEmpty) {
    pcs = ChordCatalog.pitchClassesForChordSymbol(compasChord);
  } else {
    pcs = const <int>{};
  }
  if (pcs.isEmpty) return const [];

  final useSourceFingering = isReplicaA2;
  final fingeringAccordion = useSourceFingering ? 1 : accordionNumber;
  final trebleData = ref.watch(
    accordionSimulatorProvider.select(
      (s) => fingeringAccordion == 1 ? s.trebleData1 : s.trebleData2,
    ),
  );
  final bellows = ref.watch(
    accordionSimulatorProvider.select(
      (s) => isTransposeA2
          ? BellowsMode.both
          : fingeringAccordion == 1
          ? s.bellows1
          : s.bellows2,
    ),
  );

  return ChordVoicingFinder.findVoicings(
    pitchClasses: pcs,
    trebleData: trebleData,
    bellows: bellows,
    maxButtons: pcs.length == 1 ? 1 : 5,
  );
});

/// Todas las digitaciones ergonómicas (Abre + Cierra) sin filtrar por el fuelle del diapasón.
final allChordVoicingsProvider = Provider.family<List<ChordVoicing>, int>((
  ref,
  accordionNumber,
) {
  final isIndA2 = ref.watch(
    accordionSimulatorProvider.select(
      (s) => accordionNumber == 2 && s.isIndependentA2Active,
    ),
  );
  final isTransposeA2 =
      accordionNumber == 2 &&
      ref.watch(
        accordionSimulatorProvider.select((s) => s.isTransposeA2Active),
      );
  final isReplicaA2 =
      accordionNumber == 2 &&
      ref.watch(accordionSimulatorProvider.select((s) => s.isReplicaA2Active));
  final sourceAcc = (isTransposeA2 || isReplicaA2) ? 1 : accordionNumber;
  final syncDiapason = ref.watch(
    accordionSimulatorProvider.select((s) => s.syncDiapason),
  );
  final isFreeChordFixed = ref.watch(
    accordionSimulatorProvider.select((s) => s.isFreeChordFixedFor(sourceAcc)),
  );
  final freeChord = ref.watch(
    accordionSimulatorProvider.select((s) => s.freeChordFor(sourceAcc)),
  );
  final isFreeChordBeingEdited = freeChord.isBeingEdited;
  final compasChord = ref.watch(
    accordionSimulatorProvider.select((s) => s.compasChordFor(sourceAcc)),
  );
  final freeChordRoot = freeChord.root;
  final freeChordType = freeChord.type;
  final freeChordFourth = freeChord.fourth;

  Set<int> pcs;
  final usesCompasChord =
      (sourceAcc == 1 || isIndA2 || syncDiapason) &&
      !isFreeChordFixed &&
      !isFreeChordBeingEdited &&
      compasChord.isNotEmpty;
  if (usesCompasChord) {
    pcs = ChordCatalog.pitchClassesForChordSymbol(compasChord);
  } else if (freeChordRoot >= 0) {
    pcs = ChordCatalog.notesFor(
      root: freeChordRoot,
      type: freeChordType,
      extension: freeChordFourth,
    ).map((n) => n % 12).toSet();
  } else if ((sourceAcc == 1 || isIndA2 || syncDiapason) &&
      compasChord.isNotEmpty) {
    pcs = ChordCatalog.pitchClassesForChordSymbol(compasChord);
  } else {
    pcs = const <int>{};
  }
  if (pcs.isEmpty) return const [];

  final fingeringAccordion = isReplicaA2 ? 1 : accordionNumber;
  final trebleData = ref.watch(
    accordionSimulatorProvider.select(
      (s) => fingeringAccordion == 1 ? s.trebleData1 : s.trebleData2,
    ),
  );

  final calculated = ChordVoicingFinder.findVoicings(
    pitchClasses: pcs,
    trebleData: trebleData,
    bellows: BellowsMode.both,
    maxButtons: pcs.length == 1 ? 1 : 5,
  );

  ref.watch(accordionSimulatorProvider.select((s) => s.customVoicingsRevision));
  final chordSymbol = usesCompasChord || freeChordRoot < 0
      ? compasChord
      : '${ChordCatalog.latinRootNames[freeChordRoot]}${freeChordType == 'maj' || freeChordType.isEmpty ? '' : ' $freeChordType'}';
  final custom = ref
      .read(accordionSimulatorProvider.notifier)
      .getCustomVoicings(chordSymbol, accordionNumber: fingeringAccordion)
      .map(
        (c) => ChordVoicing(
          bellows: c.bellows,
          buttonIds: c.buttonIds,
          averageButtonIndex: 0.0,
          coveredPitchClasses: pcs.length,
        ),
      );

  return [...calculated, ...custom];
});

/// Digitación ergonómica actualmente seleccionada (≤ 5 botones) para el diapasón.
final activeCompasVoicingProvider = Provider.family<ChordVoicing?, int>((
  ref,
  accordionNumber,
) {
  final voicings = ref.watch(allChordVoicingsProvider(accordionNumber));
  if (voicings.isEmpty) return null;

  final idx = ref.watch(
    accordionSimulatorProvider.select(
      (s) => s.compasVoicingIndexFor(accordionNumber),
    ),
  );
  return voicings[idx % voicings.length];
});

/// Acorde que resulta de las posiciones activas en el Diapasón 2 en modos
/// vinculados, usando la afinación propia de A2.
final Provider<DetectedChordModel?> transposedA2ChordResultProvider =
    Provider<DetectedChordModel?>((ref) {
      final isLinked = ref.watch(
        accordionSimulatorProvider.select(
          (s) => s.isTransposeA2Active || s.isReplicaA2Active,
        ),
      );
      if (!isLinked) return null;

      final detectorMode = ref.watch(
        accordionSimulatorProvider.select((s) => s.detectorMode),
      );
      final detectorSelected = ref.watch(
        accordionSimulatorProvider.select((s) => s.detectorSelectedButtons),
      );
      final activeButtons = ref.watch(
        accordionSimulatorProvider.select((s) => s.activeButtons),
      );
      final bellows2 = ref.watch(
        accordionSimulatorProvider.select((s) => s.bellows2),
      );
      final voicing2 = ref.watch(activeCompasVoicingProvider(2));

      final Set<String> targetButtonIds;
      final BellowsMode targetBellows;

      if (detectorMode && detectorSelected.isNotEmpty) {
        targetButtonIds = detectorSelected.toSet();
        targetBellows = bellows2;
      } else {
        final pressedA2 = <String>{};
        for (final id in activeButtons) {
          if (id.startsWith('a2_')) pressedA2.add(id.substring(3));
        }
        if (pressedA2.isNotEmpty) {
          targetButtonIds = pressedA2;
          targetBellows = bellows2;
        } else if (voicing2 != null && voicing2.buttonIds.isNotEmpty) {
          targetButtonIds = voicing2.buttonIds;
          targetBellows = voicing2.bellows == BellowsMode.both
              ? bellows2
              : voicing2.bellows;
        } else {
          return null;
        }
      }

      final treble2 = ref.watch(
        accordionSimulatorProvider.select((s) => s.trebleData2),
      );
      final notation = ref.watch(
        accordionSimulatorProvider.select((s) => s.notation),
      );

      final midis = <int>[];
      for (final row in treble2.values) {
        for (final btn in row) {
          if (targetButtonIds.contains(btn.id)) {
            midis.add(targetBellows == BellowsMode.push ? btn.push : btn.pull);
          }
        }
      }
      if (midis.length < 2) return null;
      return ChordDetectorEngine.detect(midiNotes: midis, notation: notation);
    });

/// Resoluciones activas de Segunda Voz en el Diapasón 2 (por pulsación directa
/// o proyectadas desde el voicing/nota activa del Diapasón 1).
final Provider<List<SecondVoiceResolution>> secondVoiceResolutionsProvider =
    Provider<List<SecondVoiceResolution>>((ref) {
      final isSecondVoice = ref.watch(
        accordionSimulatorProvider.select((s) => s.isSecondVoiceActive),
      );
      if (!isSecondVoice) return const [];

      final liveMap = ref.watch(
        accordionSimulatorProvider.select((s) => s.activeSecondVoices),
      );
      if (liveMap.isNotEmpty) {
        return liveMap.values.toList(growable: false);
      }

      final voicing1 = ref.watch(activeCompasVoicingProvider(1));
      if (voicing1 == null || voicing1.buttonIds.isEmpty) return const [];

      final treble1 = ref.watch(
        accordionSimulatorProvider.select((s) => s.trebleData1),
      );
      final treble2 = ref.watch(
        accordionSimulatorProvider.select((s) => s.trebleData2),
      );
      final keyRoot = ref.watch(
        accordionSimulatorProvider.select((s) => s.effectiveSecondVoiceKeyRoot),
      );
      final intervalMode = ref.watch(
        accordionSimulatorProvider.select((s) => s.secondVoiceIntervalMode),
      );
      final bellowsPref = ref.watch(
        accordionSimulatorProvider.select(
          (s) => s.secondVoiceBellowsPreference,
        ),
      );
      final sameTuning = ref.watch(
        accordionSimulatorProvider.select(
          (s) => s.tuning1.offset == s.tuning2.offset,
        ),
      );

      final results = <SecondVoiceResolution>[];
      TrebleButtonModel? lastTarget;
      for (final row in treble1.values) {
        for (final btn in row) {
          if (!voicing1.buttonIds.contains(btn.id)) continue;
          final srcMidi = voicing1.bellows == BellowsMode.pull
              ? btn.pull
              : btn.push;
          final res = SecondVoiceEngine.resolve(
            sourceButton: btn,
            sourceBellows: voicing1.bellows,
            sourceMidi: srcMidi,
            trebleData2: treble2,
            keyRootPc: keyRoot,
            intervalMode: intervalMode,
            bellowsPreference: bellowsPref,
            sameTuning: sameTuning,
            lastTargetButton: lastTarget,
          );
          if (res != null) {
            results.add(res);
            lastTarget = res.targetButton;
          }
        }
      }
      return results;
    });

/// Selector atómico memoizado de la dirección del fuelle de un acordeón específico (ISP).
final bellowsModeProvider = Provider.family<BellowsMode, int>((ref, accNumber) {
  return ref.watch(
    accordionSimulatorProvider.select(
      (s) => accNumber == 1 ? s.bellows1 : s.bellows2,
    ),
  );
});

/// Selector atómico del estado del detector de acordes para widgets especializados (ISP).
final detectorStatusSliceProvider =
    Provider<({bool active, int count, bool hasChord})>((ref) {
      final mode = ref.watch(
        accordionSimulatorProvider.select((s) => s.detectorMode),
      );
      final count = ref.watch(
        accordionSimulatorProvider.select(
          (s) => s.detectorSelectedButtons.length,
        ),
      );
      final hasChord = ref.watch(
        accordionSimulatorProvider.select((s) => s.detectedChord != null),
      );
      return (active: mode, count: count, hasChord: hasChord);
    });

/// ─── Selectores finos (ISP + menor reconstrucción de widgets) ───────────────
///
/// Selectores atómicos por campo que aíslan a cada widget de los cambios del
/// resto del estado global. Un widget que solo necesita `isPlayingAudio` no
/// debe reconstruirse cuando cambia `measures`.

/// Transporte: está reproduciendo el archivo cargado.
final isPlayingAudioProvider = Provider<bool>((ref) {
  return ref.watch(accordionSimulatorProvider.select((s) => s.isPlayingAudio));
});

/// Transporte: posición actual del archivo (se actualiza cada tick).
final currentAudioTimeProvider = Provider<double>((ref) {
  return ref.watch(
    accordionSimulatorProvider.select((s) => s.currentAudioTime),
  );
});

/// Transporte: duración total conocida del archivo cargado.
final totalAudioDurationProvider = Provider<double>((ref) {
  return ref.watch(
    accordionSimulatorProvider.select((s) => s.totalAudioDuration),
  );
});

/// Transporte: acoplamiento del Compás con el archivo.
final isAudioCoupledProvider = Provider<bool>((ref) {
  return ref.watch(accordionSimulatorProvider.select((s) => s.isAudioCoupled));
});

/// Cuadrícula: número de compases (para scrollbars/contadores).
final measuresCountProvider = Provider<int>((ref) {
  return ref.watch(accordionSimulatorProvider.select((s) => s.measures.length));
});

/// Cuadrícula: acordes visibles por compás, memoizados por identidad de lista.
/// Útil para widgets que sólo necesitan re-dibujar los textos de acorde.
final measuresProvider = Provider<List<MeasureRow>>((ref) {
  return ref.watch(accordionSimulatorProvider.select((s) => s.measures));
});

/// Análisis: reporte completo de la pista cargada (o null si no hay).
final audioReportProvider = Provider<AudioAnalysisReport?>((ref) {
  return ref.watch(accordionSimulatorProvider.select((s) => s.audioReport));
});

/// Análisis: BPM detectado/calibrado, con valor por defecto 120.
final audioBpmProvider = Provider<int>((ref) {
  return ref.watch(
    accordionSimulatorProvider.select((s) => s.audioReport?.bpm ?? 120),
  );
});

/// Análisis: pista cargada actualmente (nombre) o null.
final loadedAudioFileNameProvider = Provider<String?>((ref) {
  return ref.watch(
    accordionSimulatorProvider.select((s) => s.loadedAudioFileName),
  );
});

/// Análisis: hay un análisis en curso (spinner/botón deshabilitado).
final isAnalyzingAudioProvider = Provider<bool>((ref) {
  return ref.watch(
    accordionSimulatorProvider.select((s) => s.isAnalyzingAudio),
  );
});

/// Metrónomo: activación y volumen, empaquetados para widgets del panel.
final metronomeStateProvider = Provider<({bool active, double volume})>((ref) {
  final active = ref.watch(
    accordionSimulatorProvider.select((s) => s.isMetronomeActive),
  );
  final volume = ref.watch(
    accordionSimulatorProvider.select((s) => s.metronomeVolume),
  );
  return (active: active, volume: volume);
});

/// Barra de canción: estado de acople y posición (widgets flotantes).
final songBarDockProvider = Provider<({bool undocked, Offset position})>((ref) {
  final undocked = ref.watch(
    accordionSimulatorProvider.select((s) => s.isSongBarUndocked),
  );
  final position = ref.watch(
    accordionSimulatorProvider.select((s) => s.songBarPosition),
  );
  return (undocked: undocked, position: position);
});

/// Calibración de BPM: en curso con marca temporal inicial (-1 = inactiva).
final bpmCalibrationProvider = Provider<({bool calibrating, double start})>((
  ref,
) {
  final start = ref.watch(
    accordionSimulatorProvider.select((s) => s.bpmCalibrationStart),
  );
  return (calibrating: start >= 0.0, start: start);
});

/// Notación activa (latina/alemana) para widgets de texto de acordes.
final notationModeProvider = Provider<NotationMode>((ref) {
  return ref.watch(accordionSimulatorProvider.select((s) => s.notation));
});

/// Volúmenes de ambos acordeones, empaquetados para el mezclador.
final mixerVolumesProvider = Provider<({double v1, double v2, bool sync})>((
  ref,
) {
  final v1 = ref.watch(accordionSimulatorProvider.select((s) => s.volume1));
  final v2 = ref.watch(accordionSimulatorProvider.select((s) => s.volume2));
  final sync = ref.watch(
    accordionSimulatorProvider.select((s) => s.syncVolume),
  );
  return (v1: v1, v2: v2, sync: sync);
});

/// Selector atómico para consultar si es posible deshacer una acción en la cuadrícula de compases (ISP).
final canUndoGridProvider = Provider<bool>((ref) {
  return ref.watch(accordionSimulatorProvider.select((s) => s.canUndoGrid));
});

/// Selector atómico para consultar si es posible rehacer una acción en la cuadrícula de compases (ISP).
final canRedoGridProvider = Provider<bool>((ref) {
  return ref.watch(accordionSimulatorProvider.select((s) => s.canRedoGrid));
});

/// Selector atómico para consultar si el borrado de diapasón y selecciones armónicas está sincronizado (ISP).
final isClearSyncedProvider = Provider<bool>((ref) {
  return ref.watch(accordionSimulatorProvider.select((s) => s.isClearSynced));
});
