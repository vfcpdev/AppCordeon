import '../../core/constants/enums.dart';
import '../../domain/models/accordion_data.dart';
import '../../domain/models/tuning.dart';

/// Vínculo entre el Diapasón 1 y el Diapasón 2.
///
/// - [traslacion]: replica los mismos botones y fuelle de D1 en D2, por lo que
///   D2 suena con su propia afinación (el acorde puede quedar transpuesto).
/// - [replica]: D2 reproduce el mismo acorde que D1 usando su propia digitación
///   y afinación (mismo sonido, botones equivalentes).
/// - [independencia]: cada diapasón construye y suena su propio acorde.
enum AccordionSyncMode { traslacion, replica, independencia }

/// Estado independiente de un diapasón de acordeón (Family: id 1 o 2).
/// Elimina la duplicación de 10 métodos y 10 campos entre Accordion 1 y Accordion 2.
class DiapasonState {
  final int id;
  final bool isVisible;
  final TuningDefinition tuning;
  final BellowsMode bellows;
  final bool isBassCollapsed;
  final bool mirror;
  final double volume;
  final bool isMuted;
  final int compasVoicingIndex;

  const DiapasonState({
    required this.id,
    required this.isVisible,
    required this.tuning,
    required this.bellows,
    required this.isBassCollapsed,
    required this.mirror,
    required this.volume,
    required this.isMuted,
    this.compasVoicingIndex = 0,
  });

  DiapasonState copyWith({
    bool? isVisible,
    TuningDefinition? tuning,
    BellowsMode? bellows,
    bool? isBassCollapsed,
    bool? mirror,
    double? volume,
    bool? isMuted,
    int? compasVoicingIndex,
  }) {
    return DiapasonState(
      id: id,
      isVisible: isVisible ?? this.isVisible,
      tuning: tuning ?? this.tuning,
      bellows: bellows ?? this.bellows,
      isBassCollapsed: isBassCollapsed ?? this.isBassCollapsed,
      mirror: mirror ?? this.mirror,
      volume: volume ?? this.volume,
      isMuted: isMuted ?? this.isMuted,
      compasVoicingIndex: compasVoicingIndex ?? this.compasVoicingIndex,
    );
  }

  Map<String, List<TrebleButtonModel>> get trebleData =>
      AccordionData.getTransposedTreble(tuning.offset);

  List<BassButtonModel> get bassData =>
      AccordionData.getTransposedBasses(tuning.offset);
}
