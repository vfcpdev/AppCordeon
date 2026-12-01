/// Modelos de dominio inmutables para representar y visualizar una partitura MusicXML 4.0
/// con soporte de doble cuerda, apoyaturas, cifrado en el beat y tablatura de acordeón diatónico.
class ScorePitch {
  final String step; // 'C', 'D', 'E', 'F', 'G', 'A', 'B'
  final int alter; // -1 (♭), 0, +1 (♯)
  final int octave;

  const ScorePitch({
    required this.step,
    this.alter = 0,
    required this.octave,
  });

  /// Índice diatónico absoluto (C4 = 28, D4 = 29, E4 = 30 [línea 1 clave de Sol], ..., F5 = 38 [línea 5]).
  int get diatonicStepIndex {
    const stepMap = {'C': 0, 'D': 1, 'E': 2, 'F': 3, 'G': 4, 'A': 5, 'B': 6};
    return octave * 7 + (stepMap[step] ?? 0);
  }

  /// Nota MIDI equivalente (C4 = 60).
  int get midiNote {
    const semitoneMap = {
      'C': 0,
      'D': 2,
      'E': 4,
      'F': 5,
      'G': 7,
      'A': 9,
      'B': 11,
    };
    return ((octave + 1) * 12 + (semitoneMap[step] ?? 0) + alter).clamp(0, 127);
  }
}

class ScoreHarmonySymbol {
  final int tickInMeasure;
  final String symbol;

  const ScoreHarmonySymbol({
    required this.tickInMeasure,
    required this.symbol,
  });
}

class ScoreEvent {
  final int startTickInMeasure;
  final int durationTicks;
  final double startTimeSec;
  final double endTimeSec;
  final bool isRest;
  final String noteType; // 'whole', 'half', 'quarter', 'eighth', '16th'
  final bool isDotted;
  final bool tieStart;
  final bool tieStop;
  final List<ScorePitch> pitches;
  final List<ScorePitch> graceNotes;
  final String? buttonTab;

  const ScoreEvent({
    required this.startTickInMeasure,
    required this.durationTicks,
    required this.startTimeSec,
    required this.endTimeSec,
    required this.isRest,
    required this.noteType,
    this.isDotted = false,
    this.tieStart = false,
    this.tieStop = false,
    this.pitches = const [],
    this.graceNotes = const [],
    this.buttonTab,
  });

  bool get isClosingBellows => buttonTab != null && buttonTab!.contains('▼');
  bool get isOpeningBellows => buttonTab != null && buttonTab!.contains('▲');
}

class ScoreMeasure {
  final int number;
  final double startTimeSec;
  final double endTimeSec;
  final int totalTicks;
  final List<ScoreHarmonySymbol> harmonies;
  final List<ScoreEvent> events;

  const ScoreMeasure({
    required this.number,
    required this.startTimeSec,
    required this.endTimeSec,
    required this.totalTicks,
    required this.harmonies,
    required this.events,
  });
}

class ScoreDocument {
  final String title;
  final String partName;
  final double bpm;
  final double startOffsetSec;
  final int fifths;
  final String mode;
  final int beatsPerBar;
  final int beatType;
  final int divisions;
  final List<ScoreMeasure> measures;

  const ScoreDocument({
    required this.title,
    required this.partName,
    required this.bpm,
    this.startOffsetSec = 0.0,
    this.fifths = 0,
    this.mode = 'major',
    this.beatsPerBar = 4,
    this.beatType = 4,
    this.divisions = 4,
    required this.measures,
  });

  int get totalNoteCount => measures.fold(
        0,
        (acc, m) => acc + m.events.where((e) => !e.isRest && !e.tieStop).length,
      );
}
