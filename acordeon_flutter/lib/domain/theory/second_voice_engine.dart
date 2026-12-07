import '../../core/constants/enums.dart';
import '../models/accordion_data.dart';
import 'chord_catalog.dart';

/// Modo de intervalo armónico para el cálculo de la Segunda Voz en el Diapasón 2.
enum SecondVoiceIntervalMode {
  thirdAbove('+3ª', 'Tercera Superior (+3ª)'),
  sixthBelow('-6ª', 'Sexta Inferior (-6ª)'),
  octave('8ª', 'Octava (8ª)');

  final String shortLabel;
  final String label;

  const SecondVoiceIntervalMode(this.shortLabel, this.label);
}

/// Preferencia mecánica para resolver el botón de la Segunda Voz en el Diapasón 2.
enum SecondVoiceBellowsPreference {
  matchBellows('Mismo fuelle', 'Forzar mismo fuelle que Diapasón 1'),
  preferSameRow('Misma hilera', 'Priorizar misma hilera (permite invertir fuelle)');

  final String shortLabel;
  final String label;

  const SecondVoiceBellowsPreference(this.shortLabel, this.label);
}

/// Resultado completo de la resolución armónica y mecánica de la Segunda Voz.
class SecondVoiceResolution {
  final TrebleButtonModel sourceButton;
  final BellowsMode sourceBellows;
  final int sourceMidi;
  final TrebleButtonModel targetButton;
  final BellowsMode targetBellows;
  final int targetMidi;
  final SecondVoiceIntervalMode intervalMode;
  final bool bellowsInverted;

  const SecondVoiceResolution({
    required this.sourceButton,
    required this.sourceBellows,
    required this.sourceMidi,
    required this.targetButton,
    required this.targetBellows,
    required this.targetMidi,
    required this.intervalMode,
    required this.bellowsInverted,
  });

  String get intervalLabel => intervalMode.shortLabel;

  String get targetRowLabel => switch (targetButton.rowKey) {
        'row1' => 'H1',
        'row2' => 'H2',
        'row3' => 'H3',
        _ => targetButton.rowKey,
      };

  String formatNoteName(int midi, NotationMode notation) {
    final latin = notation != NotationMode.alemana;
    final names = latin ? ChordCatalog.latinRootNames : ChordCatalog.germanRootNames;
    final octave = (midi ~/ 12) - 1;
    return '${names[midi % 12]}$octave';
  }
}

/// Motor puro de teoría musical y mecánica del acordeón diatónico para calcular
/// la Segunda Voz (armonía paralela en terceras, sextas u octavas) sobre el Diapasón 2,
/// tanto con la misma afinación como con afinaciones distintas (por MIDI real).
class SecondVoiceEngine {
  static const List<int> _majorIntervals = [0, 2, 4, 5, 7, 9, 11];

  /// Devuelve las 7 clases de altura ordenadas (`0..11`) de la escala mayor de [keyRootPc].
  static List<int> majorScalePitchClasses(int keyRootPc) {
    final root = ((keyRootPc % 12) + 12) % 12;
    return _majorIntervals.map((step) => (root + step) % 12).toList();
  }

  /// Calcula la nota MIDI objetivo para [sourceMidi] dentro de la escala mayor [keyRootPc].
  static int computeTargetMidi({
    required int sourceMidi,
    required int keyRootPc,
    required SecondVoiceIntervalMode intervalMode,
  }) {
    if (intervalMode == SecondVoiceIntervalMode.octave) {
      return sourceMidi + 12;
    }

    final scalePcs = majorScalePitchClasses(keyRootPc);
    final sourcePc = ((sourceMidi % 12) + 12) % 12;
    final degreeIdx = scalePcs.indexOf(sourcePc);

    final int thirdAboveMidi;
    if (degreeIdx >= 0) {
      final targetPc = scalePcs[(degreeIdx + 2) % 7];
      final semitoneDelta = (targetPc - sourcePc + 12) % 12;
      thirdAboveMidi = sourceMidi + (semitoneDelta == 0 ? 12 : semitoneDelta);
    } else {
      // Nota cromática fuera de escala: tercera mayor por defecto (+4 st).
      thirdAboveMidi = sourceMidi + 4;
    }

    return intervalMode == SecondVoiceIntervalMode.sixthBelow
        ? thirdAboveMidi - 12
        : thirdAboveMidi;
  }

  /// Resuelve el botón óptimo en [trebleData2] para armonizar [sourceButton] ([sourceMidi]).
  static SecondVoiceResolution? resolve({
    required TrebleButtonModel sourceButton,
    required BellowsMode sourceBellows,
    required int sourceMidi,
    required Map<String, List<TrebleButtonModel>> trebleData2,
    required int keyRootPc,
    required SecondVoiceIntervalMode intervalMode,
    required SecondVoiceBellowsPreference bellowsPreference,
    required bool sameTuning,
    TrebleButtonModel? lastTargetButton,
  }) {
    final targetMidi = computeTargetMidi(
      sourceMidi: sourceMidi,
      keyRootPc: keyRootPc,
      intervalMode: intervalMode,
    );

    final effectiveSourceBellows = sourceBellows == BellowsMode.both
        ? (sourceButton.pull == sourceMidi ? BellowsMode.pull : BellowsMode.push)
        : sourceBellows;

    final candidates = <_Candidate>[];
    final targetPc = ((targetMidi % 12) + 12) % 12;

    for (final row in trebleData2.values) {
      for (final btn in row) {
        for (final b in const [BellowsMode.push, BellowsMode.pull]) {
          final midi = b == BellowsMode.push ? btn.push : btn.pull;
          if (midi == targetMidi || (midi % 12) == targetPc) {
            final exactOctave = midi == targetMidi;
            final sameBellows = b == effectiveSourceBellows;
            final sameRow = btn.rowKey == sourceButton.rowKey;
            final octaveDistance = ((midi - targetMidi).abs() / 12).round();
            final isAdjacentLower =
                sameRow && btn.btnIndex == sourceButton.btnIndex + 1;

            // Distancia ergonómica respecto al último botón en D2 (o al botón origen)
            final refRow = _rowOrder(
              lastTargetButton?.rowKey ?? sourceButton.rowKey,
            );
            final refIdx =
                lastTargetButton?.btnIndex ?? sourceButton.btnIndex;
            final handDistance =
                (btn.btnIndex - refIdx).abs() +
                (_rowOrder(btn.rowKey) - refRow).abs() * 2;

            // Puntuación determinista de mayor a menor prioridad:
            // 1. Octava exacta vs octava alternativa
            // 2. Preferencia de fuelle vs misma hilera
            // 3. Mecánica ergonómica en misma hilera (botón inferior inmediato) y cercanía
            int score = 0;
            if (exactOctave) {
              score += 100000;
            } else {
              score += (10 - octaveDistance.clamp(0, 9)) * 5000;
            }

            if (bellowsPreference == SecondVoiceBellowsPreference.matchBellows) {
              if (sameBellows) score += 20000;
              if (sameRow) score += 2000;
            } else {
              if (sameRow) score += 20000;
              if (sameBellows) score += 2000;
            }

            if (sameTuning && isAdjacentLower && sameBellows) {
              score += 800;
            } else if (isAdjacentLower) {
              score += 300;
            }

            score -= handDistance * 20;

            candidates.add(
              _Candidate(
                button: btn,
                bellows: b,
                midi: midi,
                score: score,
              ),
            );
          }
        }
      }
    }

    if (candidates.isEmpty) return null;
    candidates.sort((a, b) => b.score.compareTo(a.score));
    final best = candidates.first;

    return SecondVoiceResolution(
      sourceButton: sourceButton,
      sourceBellows: effectiveSourceBellows,
      sourceMidi: sourceMidi,
      targetButton: best.button,
      targetBellows: best.bellows,
      targetMidi: best.midi,
      intervalMode: intervalMode,
      bellowsInverted: best.bellows != effectiveSourceBellows,
    );
  }

  static int _rowOrder(String rowKey) => switch (rowKey) {
        'row1' => 0,
        'row2' => 1,
        'row3' => 2,
        _ => 1,
      };
}

class _Candidate {
  final TrebleButtonModel button;
  final BellowsMode bellows;
  final int midi;
  final int score;

  const _Candidate({
    required this.button,
    required this.bellows,
    required this.midi,
    required this.score,
  });
}
