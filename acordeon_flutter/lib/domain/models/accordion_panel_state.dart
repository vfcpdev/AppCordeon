import '../../core/constants/enums.dart';
import '../../domain/theory/hilera_scale_quantizer.dart';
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
  final String freeChordMode; // 'harmonic' | 'melodic'
  final bool isFreeChordFixed;
  final int scaleOctaveCount;
  final String? arpeggioActiveButtonId;
  final AccordionHilera selectedHilera;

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
    this.freeChordMode = 'harmonic',
    this.isFreeChordFixed = false,
    this.scaleOctaveCount = 1,
    this.arpeggioActiveButtonId,
    this.selectedHilera = AccordionHilera.medio,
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
    String? freeChordMode,
    bool? isFreeChordFixed,
    int? scaleOctaveCount,
    String? arpeggioActiveButtonId,
    bool clearArpeggioActiveButtonId = false,
    AccordionHilera? selectedHilera,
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
      freeChordMode: freeChordMode ?? this.freeChordMode,
      isFreeChordFixed: isFreeChordFixed ?? this.isFreeChordFixed,
      scaleOctaveCount: scaleOctaveCount ?? this.scaleOctaveCount,
      arpeggioActiveButtonId: clearArpeggioActiveButtonId
          ? null
          : (arpeggioActiveButtonId ?? this.arpeggioActiveButtonId),
      selectedHilera: selectedHilera ?? this.selectedHilera,
    );
  }
}
