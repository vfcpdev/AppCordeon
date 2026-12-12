import '../../core/constants/enums.dart';
import '../models/accordion_data.dart';
import '../theory/chord_voicing_finder.dart';

/// Resultado de mapear una pulsación/selección de A1 hacia A2.
class MappedButton {
  final String buttonId; // id base (sin prefijo a2_)
  final int midi;
  final BellowsMode bellows;
  const MappedButton({
    required this.buttonId,
    required this.midi,
    required this.bellows,
  });
}

/// Mapea botones/notas entre dos diapasones.
///
/// - Réplica: mismo `buttonId` físico (misma posición), la nota sale según la
///   afinación del diapasón destino.
/// - Traslación: misma nota musical (pitch class / MIDI relativo) resuelta al
///   botón más cercano en el diapasón destino.
class AccordionNoteMapper {
  const AccordionNoteMapper._();

  static TrebleButtonModel? _findById(
    Map<String, List<TrebleButtonModel>> data,
    String buttonId,
  ) {
    for (final row in data.values) {
      for (final b in row) {
        if (b.id == buttonId) return b;
      }
    }
    return null;
  }

  static int _noteFor(BellowsMode bellows, TrebleButtonModel b) =>
      bellows == BellowsMode.pull ? b.pull : b.push;

  /// Réplica física: mismo botón, nota según afinación destino.
  static MappedButton? replicaButton({
    required String sourceButtonId,
    required Map<String, List<TrebleButtonModel>> targetTreble,
    required BellowsMode bellows,
  }) {
    final target = _findById(targetTreble, sourceButtonId);
    if (target == null) return null;
    return MappedButton(
      buttonId: target.id,
      midi: _noteFor(bellows, target),
      bellows: bellows,
    );
  }

  /// Traslación musical de una nota: conserva pitch class y busca el botón en
  /// el destino que produce esa pitch class en el mismo fuelle (o el otro),
  /// priorizando misma fila e índice cercano.
  static MappedButton? translateNote({
    required int sourceMidi,
    required String sourceButtonId,
    required Map<String, List<TrebleButtonModel>> sourceTreble,
    required Map<String, List<TrebleButtonModel>> targetTreble,
    required BellowsMode preferredBellows,
  }) {
    final pc = sourceMidi % 12;
    final source = _findById(sourceTreble, sourceButtonId);
    final srcRow = source?.rowKey;
    final srcIdx = source?.btnIndex ?? 0;

    TrebleButtonModel? best;
    BellowsMode? bestBellows;
    var bestScore = 1 << 30;

    for (final dir in [preferredBellows, preferredBellows == BellowsMode.push ? BellowsMode.pull : BellowsMode.push]) {
      for (final row in targetTreble.values) {
        for (final b in row) {
          final midi = _noteFor(dir, b);
          if (midi % 12 != pc) continue;
          var score = (b.btnIndex - srcIdx).abs();
          if (srcRow != null && b.rowKey != srcRow) score += 10;
          if (dir != preferredBellows) score += 5;
          // prefer closer absolute midi too (same register)
          score += ((midi - sourceMidi).abs() / 12).floor();
          if (score < bestScore) {
            bestScore = score;
            best = b;
            bestBellows = dir;
          }
        }
      }
    }
    if (best == null || bestBellows == null) return null;
    return MappedButton(buttonId: best.id, midi: _noteFor(bestBellows, best), bellows: bestBellows);
  }

  /// Traduce un conjunto de pitch classes a una digitación en el destino.
  static ChordVoicing? translateVoicing({
    required Set<int> pitchClasses,
    required Map<String, List<TrebleButtonModel>> targetTreble,
    required BellowsMode bellows,
    int maxButtons = 5,
  }) {
    final voicings = ChordVoicingFinder.findVoicings(
      pitchClasses: pitchClasses,
      trebleData: targetTreble,
      bellows: bellows,
      maxButtons: maxButtons,
    );
    if (voicings.isEmpty) return null;
    return voicings.first;
  }
}
