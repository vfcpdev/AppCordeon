import '../../core/constants/enums.dart';
import '../../domain/theory/hilera_scale_quantizer.dart';
import 'compas_grid_state.dart';
import 'tuning.dart';
import 'free_chord_state.dart';

/// Estado por acordeón (A1/A2). Slice independiente para soportar
/// mutación por `accordionNumber` y sincronización explícita.
class AccordionPanelState {
  final int accordionNumber;
  final bool isVisible;
  final TuningDefinition tuning;
  final BellowsMode bellows;
  final bool isBassCollapsed;
  final bool mirror;
  final double volume;
  final bool isMuted;
  final int compasVoicingIndex;
  final FreeChordState freeChord;
  final CompasGridState compasGrid;
  final String freeChordMode; // 'harmonic' | 'melodic'
  final ArpeggioBellowsMode arpeggioBellowsMode;
  final bool isFreeChordFixed;
  final int scaleOctaveCount;
  final bool isScaleFullRange;
  final bool isPlayingScale;
  final int? activeScaleStepIndex;
  final double scaleSpeed;
  final String? arpeggioActiveButtonId;
  final AccordionHilera selectedHilera;
  // Selección/ejecución por acordeón (independencia real)
  final int? selectedBarIndex;
  final int? selectedBeatIndex;
  final bool isManualBeatSelection;
  final Set<String> activeButtons;
  final Set<int> playingChordNotes;
  final String sustainedVisualChord;
  // Detector por acordeón
  final bool detectorMode;
  final List<String> detectorSelectedButtons;

  const AccordionPanelState({
    required this.accordionNumber,
    required this.isVisible,
    required this.tuning,
    required this.bellows,
    required this.isBassCollapsed,
    required this.mirror,
    required this.volume,
    required this.isMuted,
    this.compasVoicingIndex = 0,
    this.freeChord = const FreeChordState(),
    this.compasGrid = const CompasGridState(),
    this.freeChordMode = 'harmonic',
    this.arpeggioBellowsMode = ArpeggioBellowsMode.anyDirection,
    this.isFreeChordFixed = false,
    this.scaleOctaveCount = 1,
    this.isScaleFullRange = false,
    this.isPlayingScale = false,
    this.activeScaleStepIndex,
    this.scaleSpeed = 1.0,
    this.arpeggioActiveButtonId,
    this.selectedHilera = AccordionHilera.medio,
    this.selectedBarIndex,
    this.selectedBeatIndex,
    this.isManualBeatSelection = false,
    this.activeButtons = const {},
    this.playingChordNotes = const {},
    this.sustainedVisualChord = '',
    this.detectorMode = false,
    this.detectorSelectedButtons = const [],
  });

  AccordionPanelState copyWith({
    bool? isVisible,
    TuningDefinition? tuning,
    BellowsMode? bellows,
    bool? isBassCollapsed,
    bool? mirror,
    double? volume,
    bool? isMuted,
    int? compasVoicingIndex,
    FreeChordState? freeChord,
    CompasGridState? compasGrid,
    String? freeChordMode,
    ArpeggioBellowsMode? arpeggioBellowsMode,
    bool? isFreeChordFixed,
    int? scaleOctaveCount,
    bool? isScaleFullRange,
    bool? isPlayingScale,
    int? activeScaleStepIndex,
    bool clearActiveScaleStep = false,
    double? scaleSpeed,
    String? arpeggioActiveButtonId,
    bool clearArpeggioActiveButtonId = false,
    AccordionHilera? selectedHilera,
    int? selectedBarIndex,
    bool clearSelectedBarIndex = false,
    int? selectedBeatIndex,
    bool clearSelectedBeatIndex = false,
    bool? isManualBeatSelection,
    Set<String>? activeButtons,
    Set<int>? playingChordNotes,
    String? sustainedVisualChord,
    bool? detectorMode,
    List<String>? detectorSelectedButtons,
  }) {
    return AccordionPanelState(
      accordionNumber: accordionNumber,
      isVisible: isVisible ?? this.isVisible,
      tuning: tuning ?? this.tuning,
      bellows: bellows ?? this.bellows,
      isBassCollapsed: isBassCollapsed ?? this.isBassCollapsed,
      mirror: mirror ?? this.mirror,
      volume: volume ?? this.volume,
      isMuted: isMuted ?? this.isMuted,
      compasVoicingIndex: compasVoicingIndex ?? this.compasVoicingIndex,
      freeChord: freeChord ?? this.freeChord,
      compasGrid: compasGrid ?? this.compasGrid,
      freeChordMode: freeChordMode ?? this.freeChordMode,
      arpeggioBellowsMode: arpeggioBellowsMode ?? this.arpeggioBellowsMode,
      isFreeChordFixed: isFreeChordFixed ?? this.isFreeChordFixed,
      scaleOctaveCount: scaleOctaveCount ?? this.scaleOctaveCount,
      isScaleFullRange: isScaleFullRange ?? this.isScaleFullRange,
      isPlayingScale: isPlayingScale ?? this.isPlayingScale,
      activeScaleStepIndex: clearActiveScaleStep
          ? null
          : (activeScaleStepIndex ?? this.activeScaleStepIndex),
      scaleSpeed: scaleSpeed ?? this.scaleSpeed,
      arpeggioActiveButtonId: clearArpeggioActiveButtonId
          ? null
          : (arpeggioActiveButtonId ?? this.arpeggioActiveButtonId),
      selectedHilera: selectedHilera ?? this.selectedHilera,
      selectedBarIndex: clearSelectedBarIndex
          ? null
          : (selectedBarIndex ?? this.selectedBarIndex),
      selectedBeatIndex: clearSelectedBeatIndex
          ? null
          : (selectedBeatIndex ?? this.selectedBeatIndex),
      isManualBeatSelection:
          isManualBeatSelection ?? this.isManualBeatSelection,
      activeButtons: activeButtons ?? this.activeButtons,
      playingChordNotes: playingChordNotes ?? this.playingChordNotes,
      sustainedVisualChord: sustainedVisualChord ?? this.sustainedVisualChord,
      detectorMode: detectorMode ?? this.detectorMode,
      detectorSelectedButtons:
          detectorSelectedButtons ?? this.detectorSelectedButtons,
    );
  }
}
