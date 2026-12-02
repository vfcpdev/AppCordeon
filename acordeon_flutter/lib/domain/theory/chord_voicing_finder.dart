import '../../core/constants/enums.dart';
import '../models/accordion_data.dart';

/// Representa una digitación ergonómica concreta de un acorde en el diapasón
/// (máximo 4 o 5 botones alcanzables con una mano).
class ChordVoicing {
  final Set<String> buttonIds;
  final BellowsMode bellows;
  final int coveredPitchClasses;
  final double averageButtonIndex;

  const ChordVoicing({
    required this.buttonIds,
    required this.bellows,
    required this.coveredPitchClasses,
    required this.averageButtonIndex,
  });
}

/// Buscador de digitaciones ergonómicas (máximo 4–5 botones) para acordes del Compás
/// sobre el diapasón diatónico de 3 hileras.
class ChordVoicingFinder {
  const ChordVoicingFinder._();

  static List<ChordVoicing> findVoicings({
    required Set<int> pitchClasses,
    required Map<String, List<TrebleButtonModel>> trebleData,
    required BellowsMode bellows,
    int maxButtons = 5,
  }) {
    if (pitchClasses.isEmpty || trebleData.isEmpty || maxButtons <= 0) {
      return const [];
    }

    final directions = bellows == BellowsMode.both
        ? const [BellowsMode.push, BellowsMode.pull]
        : [bellows];

    final allButtons = <TrebleButtonModel>[
      ...?trebleData['row1'],
      ...?trebleData['row2'],
      ...?trebleData['row3'],
    ];
    if (allButtons.isEmpty) return const [];

    final seenSignatures = <String>{};
    final voicings = <ChordVoicing>[];

    for (final dir in directions) {
      // Ventana deslizante de mano: 4 botones de altura vertical (1..8)
      for (var startIdx = 1; startIdx <= 8; startIdx++) {
        final endIdx = startIdx + 3;
        final windowMatches = allButtons.where((btn) {
          if (btn.btnIndex < startIdx || btn.btnIndex > endIdx) return false;
          final midi = dir == BellowsMode.pull ? btn.pull : btn.push;
          return pitchClasses.contains(midi % 12);
        }).toList();

        if (windowMatches.isEmpty) continue;

        // Ordenar candidatos dentro de la ventana: hilera central primero, luego índice ascendente
        windowMatches.sort((a, b) {
          final rowCmp = _rowPriority(a.rowKey).compareTo(_rowPriority(b.rowKey));
          if (rowCmp != 0) return rowCmp;
          return a.btnIndex.compareTo(b.btnIndex);
        });

        final selected = <TrebleButtonModel>[];
        final coveredPcs = <int>{};

        // 1ª pasada: asegurar la mayor cobertura de clases de altura distintas
        for (final btn in windowMatches) {
          if (selected.length >= maxButtons) break;
          final pc = (dir == BellowsMode.pull ? btn.pull : btn.push) % 12;
          if (!coveredPcs.contains(pc)) {
            selected.add(btn);
            coveredPcs.add(pc);
          }
        }

        // 2ª pasada: completar hasta 4 botones (si el acorde tiene >= 3 notas) para dar cuerpo sin pasar de maxButtons
        final targetFill = maxButtons.clamp(1, 4);
        for (final btn in windowMatches) {
          if (selected.length >= targetFill) break;
          if (!selected.any((s) => s.id == btn.id)) {
            selected.add(btn);
          }
        }

        if (selected.isEmpty) continue;

        final ids = selected.map((b) => b.id).toSet();
        final sortedIds = ids.toList()..sort();
        final sig = '${dir.name}:${sortedIds.join(",")}';
        if (!seenSignatures.add(sig)) continue;

        final avgIdx =
            selected.fold<int>(0, (acc, b) => acc + b.btnIndex) / selected.length;

        voicings.add(
          ChordVoicing(
            buttonIds: ids,
            bellows: dir,
            coveredPitchClasses: coveredPcs.length,
            averageButtonIndex: avgIdx,
          ),
        );
      }
    }

    // Ordenar: mayor cobertura armónica primero, luego de grave a agudo
    voicings.sort((a, b) {
      final covCmp = b.coveredPitchClasses.compareTo(a.coveredPitchClasses);
      if (covCmp != 0) return covCmp;
      return a.averageButtonIndex.compareTo(b.averageButtonIndex);
    });

    return voicings;
  }

  static int _rowPriority(String rowKey) {
    switch (rowKey) {
      case 'row2':
        return 0;
      case 'row1':
        return 1;
      case 'row3':
      default:
        return 2;
    }
  }
}
