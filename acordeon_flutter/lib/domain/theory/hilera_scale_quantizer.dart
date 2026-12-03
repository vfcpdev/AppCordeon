import '../models/tuning.dart';

/// Hilera física del acordeón diatónico de 3 hileras.
enum AccordionHilera {
  afuera('Afuera', 0),
  medio('Medio', 5),
  adentro('Adentro', 10);

  final String label;
  final int semitoneStepFromOuter;

  const AccordionHilera(this.label, this.semitoneStepFromOuter);

  static AccordionHilera fromRowId(String rowId) {
    switch (rowId) {
      case 'row1':
        return AccordionHilera.afuera;
      case 'row3':
        return AccordionHilera.adentro;
      case 'row2':
      default:
        return AccordionHilera.medio;
    }
  }
}

/// Servicio puro de teoría acordeonística que:
/// 1. Determina la tónica exacta (`0..11`) de cada hilera de una afinación.
/// 2. Calcula el salto mínimo de pitch (`[-6, +5]` semitonos) para alinear un audio a la hilera.
/// 3. Transpone y cuantiza cualquier acorde para garantizar que pertenezca a la escala
///    diatónica ejecutable de la hilera seleccionada.
class HileraScaleQuantizer {
  static const List<String> _sharpRoots = [
    'C',
    'C#',
    'D',
    'D#',
    'E',
    'F',
    'F#',
    'G',
    'G#',
    'A',
    'A#',
    'B',
  ];

  static const List<String> _flatRoots = [
    'C',
    'Db',
    'D',
    'Eb',
    'E',
    'F',
    'Gb',
    'G',
    'Ab',
    'A',
    'Bb',
    'B',
  ];

  static const List<String> _latSharpRoots = [
    'Do',
    'Do#',
    'Re',
    'Re#',
    'Mi',
    'Fa',
    'Fa#',
    'Sol',
    'Sol#',
    'La',
    'La#',
    'Si',
  ];

  static const List<String> _latFlatRoots = [
    'Do',
    'Reb',
    'Re',
    'Mib',
    'Mi',
    'Fa',
    'Solb',
    'Sol',
    'Lab',
    'La',
    'Sib',
    'Si',
  ];

  /// Tónica (`0..11`, C=0) de la hilera seleccionada en [tuning].
  /// En Cinco Letras (`offset = 0`): Afuera = Bb (10), Medio = Eb (3), Adentro = Ab (8).
  static int rootModForHilera(TuningDefinition tuning, AccordionHilera hilera) {
    return ((10 + tuning.offset + hilera.semitoneStepFromOuter) % 12 + 12) % 12;
  }

  /// Nombre legible de la tonalidad de la hilera (ej. `Sol Mayor`).
  static String hileraScaleLabel(
    TuningDefinition tuning,
    AccordionHilera hilera,
  ) {
    final mod = rootModForHilera(tuning, hilera);
    final name = tuning.preferFlats ? _latFlatRoots[mod] : _latSharpRoots[mod];
    return '$name Mayor';
  }

  /// Salto mínimo en semitonos en el rango `[-6, +5]` desde [sourceRootMod] hasta [targetRootMod].
  static int shortestPitchDelta({
    required int sourceRootMod,
    required int targetRootMod,
  }) {
    final raw = ((targetRootMod - sourceRootMod) % 12 + 12) % 12;
    return raw > 6 ? raw - 12 : raw;
  }

  /// Transpone [chordSymbol] por [semitones] y garantiza que el acorde resultante
  /// pertenezca a la escala diatónica de [hileraRootMod].
  static String transposeAndQuantizeChord(
    String chordSymbol, {
    required int semitones,
    required int hileraRootMod,
    bool preferFlats = true,
  }) {
    final trimmed = chordSymbol.trim();
    if (trimmed.isEmpty || trimmed.toUpperCase() == 'N.C.') return trimmed;

    final parsed = _parseChord(trimmed);
    if (parsed == null) return trimmed;

    final transposedRoot = ((parsed.rootMod + semitones) % 12 + 12) % 12;
    return _quantizeParsed(
      rootMod: transposedRoot,
      quality: parsed.quality,
      hileraRootMod: hileraRootMod,
      preferFlats: preferFlats,
    );
  }

  /// Proyecta un acorde ya transpuesto a la escala diatónica de [hileraRootMod].
  static String quantizeChordToHileraScale(
    String chordSymbol, {
    required int hileraRootMod,
    bool preferFlats = true,
  }) {
    return transposeAndQuantizeChord(
      chordSymbol,
      semitones: 0,
      hileraRootMod: hileraRootMod,
      preferFlats: preferFlats,
    );
  }

  static String _quantizeParsed({
    required int rootMod,
    required String quality,
    required int hileraRootMod,
    required bool preferFlats,
  }) {
    final tonic = ((hileraRootMod % 12) + 12) % 12;
    final degree = ((rootMod - tonic) % 12 + 12) % 12;

    // Grados diatónicos + dominantes secundarios comunes en acordeón de 3 hileras:
    // (semitono desde tónica, sufijo de cualidad, intervalos, prioridad armónica)
    const allowed = <(int, String, List<int>, int)>[
      (0, '', [0, 4, 7], 10), // I
      (7, '', [0, 4, 7], 9), // V
      (7, '7', [0, 4, 7, 10], 9), // V7
      (5, '', [0, 4, 7], 8), // IV
      (9, 'm', [0, 3, 7], 7), // vi
      (2, 'm', [0, 3, 7], 6), // ii
      (4, 'm', [0, 3, 7], 5), // iii
      (0, '7', [0, 4, 7, 10], 4), // I7 (dominante hacia IV)
      (2, '7', [0, 4, 7, 10], 4), // II7 (dominante hacia V)
    ];

    final normQual = _normalizeQuality(quality);

    // Si ya es un grado válido exacto de la hilera, conservarlo intacto
    for (final cand in allowed) {
      if (cand.$1 == degree && cand.$2 == normQual) {
        return '${_rootName(rootMod, preferFlats)}$normQual';
      }
    }

    // Proyectar al acorde diatónico de la hilera con máxima superposición de pitch-classes
    final inputPcs = _chordPitchClasses(rootMod, normQual);
    var bestRoot = tonic;
    var bestSuffix = '';
    var bestScore = -1.0;

    for (final cand in allowed) {
      final candRoot = (tonic + cand.$1) % 12;
      final candPcs = cand.$3.map((iv) => (candRoot + iv) % 12).toSet();
      final overlap = inputPcs.intersection(candPcs).length.toDouble();
      final rootMatchBonus = candRoot == rootMod ? 0.6 : 0.0;
      final priorityBonus = cand.$4 * 0.02;
      final score = overlap + rootMatchBonus + priorityBonus;
      if (score > bestScore) {
        bestScore = score;
        bestRoot = candRoot;
        bestSuffix = cand.$2;
      }
    }

    return '${_rootName(bestRoot, preferFlats)}$bestSuffix';
  }

  static String _rootName(int rootMod, bool preferFlats) {
    final idx = ((rootMod % 12) + 12) % 12;
    return preferFlats ? _flatRoots[idx] : _sharpRoots[idx];
  }

  static String _normalizeQuality(String raw) {
    final q = raw.trim().toLowerCase();
    if (q.isEmpty || q == 'maj' || q == 'major' || q == 'majo') return '';
    if (q == '7' || q == 'dom7' || q == '9' || q == '13') return '7';
    if (q.startsWith('m') && !q.startsWith('maj')) return 'm';
    if (q.startsWith('min')) return 'm';
    if (q.startsWith('dim') || q.startsWith('°')) return 'm';
    return '';
  }

  static Set<int> _chordPitchClasses(int rootMod, String normQual) {
    final intervals = switch (normQual) {
      'm' => const [0, 3, 7],
      '7' => const [0, 4, 7, 10],
      _ => const [0, 4, 7],
    };
    return intervals.map((iv) => (rootMod + iv) % 12).toSet();
  }

  static ({int rootMod, String quality})? _parseChord(String symbol) {
    // Soporta notación americana (C, F#m, Bb7) y latina (Do, Fa#m, Sib7)
    final clean = symbol
        .trim()
        .replaceAll('♯', '#')
        .replaceAll('♭', 'b')
        .split('/')
        .first
        .trim();

    final latMatch = RegExp(
      r'^(Do|Re|Mi|Fa|Sol|La|Si)([#b]?)(.*)$',
      caseSensitive: false,
    ).firstMatch(clean);
    if (latMatch != null) {
      final baseName = latMatch.group(1)!.toLowerCase();
      final acc = latMatch.group(2)!;
      final qual = latMatch.group(3)!;
      const latMap = {
        'do': 0,
        're': 2,
        'mi': 4,
        'fa': 5,
        'sol': 7,
        'la': 9,
        'si': 11,
      };
      var root = latMap[baseName]!;
      if (acc == '#') root = (root + 1) % 12;
      if (acc == 'b') root = (root + 11) % 12;
      return (rootMod: root, quality: qual);
    }

    final amMatch = RegExp(
      r'^([A-G])([#b]?)(.*)$',
    ).firstMatch(clean);
    if (amMatch != null) {
      final letter = amMatch.group(1)!;
      final acc = amMatch.group(2)!;
      final qual = amMatch.group(3)!;
      const amMap = {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11};
      var root = amMap[letter]!;
      if (acc == '#') root = (root + 1) % 12;
      if (acc == 'b') root = (root + 11) % 12;
      return (rootMod: root, quality: qual);
    }
    return null;
  }
}
