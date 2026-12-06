import 'package:flutter/painting.dart';
import '../../core/constants/enums.dart';
import 'bass_matching_strategy.dart';

class ChordConstructorSelection {
  final int root;
  final String type;
  final String extension;
  final String bass;
  final String structure;

  const ChordConstructorSelection({
    required this.root,
    required this.type,
    required this.extension,
    required this.bass,
    required this.structure,
  });
}

/// Catálogo de intervalos de acordes (Open/Closed: añadir un tipo = añadir una entrada).
class ChordCatalog {
  ChordCatalog._();

  static const String powerChordExtension = 'power5';

  /// Intervalos (semitonos desde la raíz) por tipo de tríada.
  static const Map<String, List<int>> triadIntervals = {
    'maj': [0, 4, 7],
    'min': [0, 3, 7],
    'dim': [0, 3, 6],
    'aug': [0, 4, 8],
    'sus4': [0, 5, 7],
    'sus2': [0, 2, 7],
  };

  /// Intervalo adicional por extensión; la estructura de cinco notas añade séptima y novena.
  static const Map<String, int> extensionIntervals = {
    'octave': 12,
    'dom7': 10,
    'maj7': 11,
    'maj6': 9,
    'add9': 14,
    'min7': 10,
    'dim7': 9,
  };

  /// Convierte un símbolo de la cuadrícula en las opciones equivalentes del constructor.
  static ChordConstructorSelection? constructorSelectionForSymbol(
    String chord,
  ) {
    final trimmed = chord.trim();
    if (trimmed.isEmpty) return null;

    final chordParts = trimmed.split('/');
    if (chordParts.length > 2) return null;
    final chordBody = chordParts.first.trim();
    final sortedRoots = rootPitchClasses.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    String? matchedRoot;
    for (final rootName in sortedRoots) {
      if (chordBody.startsWith(rootName)) {
        matchedRoot = rootName;
        break;
      }
    }
    if (matchedRoot == null) return null;

    final root = rootPitchClasses[matchedRoot]!;
    var suffix = chordBody.substring(matchedRoot.length);
    var type = 'maj';
    if (suffix.startsWith('dim')) {
      type = 'dim';
      suffix = suffix.substring(3);
    } else if (suffix.startsWith('°')) {
      type = 'dim';
      suffix = suffix.substring(1);
    } else if (suffix.startsWith('aug')) {
      type = 'aug';
      suffix = suffix.substring(3);
    } else if (suffix.startsWith('+')) {
      type = 'aug';
      suffix = suffix.substring(1);
    } else if (suffix.startsWith('sus2')) {
      type = 'sus2';
      suffix = suffix.substring(4);
    } else if (suffix.startsWith('sus4')) {
      type = 'sus4';
      suffix = suffix.substring(4);
    } else if (suffix.startsWith('m') && !suffix.startsWith('maj')) {
      type = 'min';
      suffix = suffix.substring(1);
    }

    final String extension;
    if (suffix.startsWith('maj7')) {
      extension = 'maj7';
    } else if (suffix.startsWith('add9')) {
      extension = 'add9';
    } else if (suffix.startsWith('dim7') ||
        (type == 'dim' && suffix.startsWith('7'))) {
      extension = 'dim7';
    } else if (suffix.startsWith('7')) {
      extension = 'dom7';
    } else if (suffix.startsWith('9')) {
      extension = 'five';
    } else if (suffix.startsWith('6')) {
      extension = 'maj6';
    } else if (suffix.startsWith('8')) {
      extension = 'octave';
    } else if (suffix.startsWith('5')) {
      extension = powerChordExtension;
    } else if (suffix.isEmpty) {
      extension = 'none';
    } else {
      return null;
    }

    var bass = '';
    if (chordParts.length == 2) {
      final bassSymbol = chordParts[1].trim();
      final bassPitchClass = rootPitchClassForChordSymbol(bassSymbol);
      if (bassPitchClass == null) return null;

      final bassInterval = (bassPitchClass - root + 12) % 12;
      if (bassInterval != 0) {
        final thirdInterval = switch (type) {
          'min' || 'dim' => 3,
          'sus2' => 2,
          'sus4' => 5,
          _ => 4,
        };
        final fifthInterval = switch (type) {
          'dim' => 6,
          'aug' => 8,
          'sus2' || 'sus4' || 'maj' || 'min' => 7,
          _ => 7,
        };
        final seventhInterval = switch (extension) {
          'maj7' => 11,
          'dim7' => 9,
          'dom7' || 'five' => 10,
          _ => -1,
        };
        bass = switch (bassInterval) {
          _ when bassInterval == thirdInterval => '3',
          _ when bassInterval == fifthInterval => '5',
          _ when bassInterval == seventhInterval => '7',
          _ => bassSymbol,
        };
      }
    }

    final noteCount = notesFor(
      root: root,
      type: type,
      extension: extension,
    ).map((note) => note % 12).toSet().length;
    final structure = switch (noteCount) {
      3 => 'triad',
      4 => 'seventh',
      5 => 'five',
      _ => '',
    };

    return ChordConstructorSelection(
      root: root,
      type: type,
      extension: extension,
      bass: bass,
      structure: structure,
    );
  }

  /// Calcula las notas MIDI del acorde a partir de la raíz (0-11) en la octava 4.
  /// Si la raíz es negativa (sin tónica) devuelve una lista vacía.
  static List<int> notesFor({
    required int root,
    required String type,
    required String extension,
    int baseMidi = 60,
  }) {
    if (root < 0) return const [];
    final intervals = extension == powerChordExtension
        ? <int>[0, 7]
        : <int>[
            if (type.isEmpty)
              0
            else
              ...(triadIntervals[type] ?? triadIntervals['maj']!),
          ];
    if (extension == 'five') {
      intervals
        ..add(type == 'dim' ? 9 : 10)
        ..add(14);
    }
    final ext = extensionIntervals[extension];
    if (extension != powerChordExtension && ext != null) intervals.add(ext);
    final base = baseMidi + root;
    return intervals.map((i) => base + i).toList();
  }

  /// Clases de altura (0-11) del acorde que debe mostrarse en el diapasón.
  ///
  /// Une el acorde generado en el constructor, el que suena en el Compás
  /// (solo cuando la sincronización está activa) y los botones elegidos en
  /// el detector. Así cualquier contexto armónico activo conserva sus
  /// botones visibles al filtrar por la dirección del fuelle.
  static Set<int> activePitchClasses({
    Iterable<int> generated = const [],
    Iterable<int> playing = const [],
    Iterable<int> selected = const [],
  }) {
    return <int>{
      ...generated.map((n) => n % 12),
      ...playing.map((n) => n % 12),
      ...selected.map((n) => n % 12),
    };
  }

  /// Nombres de tónica en notación latina (Do, Re, Mi…) y alemana (C, D, E…).
  /// El índice corresponde a la clase de altura (0 = Do/C).
  static const List<String> latinRootNames = [
    'Do',
    'Do#',
    'Re',
    'Mi♭',
    'Mi',
    'Fa',
    'Fa#',
    'Sol',
    'Sol#',
    'La',
    'Si♭',
    'Si',
  ];
  static const List<String> germanRootNames = [
    'C',
    'C#',
    'D',
    'Eb',
    'E',
    'F',
    'F#',
    'G',
    'Ab',
    'A',
    'Bb',
    'B',
  ];

  /// Cadena de texto más larga que puede generarse para un nombre de acorde
  /// en el sistema ('Sol#' [4] + 'sus2' [4] + 'maj7' [4] = 'Sol#sus2maj7' [12 caracteres]).
  static const String maxChordName = 'Sol#sus2maj7';

  /// Símbolo textual del acorde (p. ej. `Dom7`, `Sol°7`, `Cadd9`, `Do/Mi`) listo para
  /// guardarse en una celda del Compás. Devuelve vacío si no hay tónica.
  ///
  /// Se usan los sufijos que entiende el reproductor del Compás (`m`, `dim`,
  /// `aug`, `sus2`, `sus4`, `7`, `maj7`, `6`, `add9`), no las siglas abreviadas que
  /// muestra el constructor (° y +).
  static String symbolFor({
    required int root,
    required String type,
    required String extension,
    String bass = '',
    bool latin = true,
    bool display = false,
  }) {
    if (root < 0 || root > 11) return '';
    final rootNames = latin ? latinRootNames : germanRootNames;
    final rootName = rootNames[root];

    final typeSymbol = extension == powerChordExtension
        ? ''
        : switch (type) {
            'min' => 'm',
            'dim' => display ? '°' : 'dim',
            'aug' => display ? '+' : 'aug',
            'sus4' => 'sus4',
            'sus2' => 'sus2',
            _ => '',
          };

    final extensionSymbol = switch (extension) {
      powerChordExtension => '5',
      'five' => '9',
      'octave' => '8',
      'dom7' => '7',
      'maj7' => 'maj7',
      'maj6' => '6',
      'add9' => 'add9',
      'min7' => type == 'min' ? '7' : 'm7',
      'dim7' => type == 'dim' ? '7' : (display ? '°7' : 'dim7'),
      _ => '',
    };

    String bassPart = '';
    if (bass.isNotEmpty && bass != 'none') {
      int? bassPc;
      if (bass == '3' || bass == '/3') {
        bassPc = (root + (type == 'min' ? 3 : 4)) % 12;
      } else if (bass == '5' || bass == '/5') {
        bassPc = (root + (type == 'dim' ? 6 : (type == 'aug' ? 8 : 7))) % 12;
      } else if (bass == '7' || bass == '/7') {
        bassPc = (root + (extension == 'maj7' ? 11 : 10)) % 12;
      } else {
        bassPc = rootPitchClassForChordSymbol(bass);
      }
      if (bassPc != null) {
        bassPart = '/${rootNames[bassPc]}';
      }
    }

    return '$rootName$typeSymbol$extensionSymbol$bassPart';
  }

  /// Nombres de las notas que componen el acorde según la notación solicitada.
  static List<String> noteNamesFor({
    required int root,
    required String type,
    required String extension,
    bool latin = true,
  }) {
    if (root < 0 || root > 11) return const [];
    final midis = notesFor(root: root, type: type, extension: extension);
    final names = latin ? latinRootNames : germanRootNames;
    final result = <String>[];
    for (final m in midis) {
      final name = names[m % 12];
      if (!result.contains(name)) {
        result.add(name);
      }
    }
    return result;
  }

  static const Map<String, int> rootPitchClasses = {
    'Do#': 1,
    'Reb': 1,
    'Re♭': 1,
    'Re#': 3,
    'Mib': 3,
    'Mi♭': 3,
    'Fa#': 6,
    'Solb': 6,
    'Sol♭': 6,
    'Sol#': 8,
    'Lab': 8,
    'La♭': 8,
    'La#': 10,
    'Sib': 10,
    'Si♭': 10,
    'Do': 0,
    'Re': 2,
    'Mi': 4,
    'Fa': 5,
    'Sol': 7,
    'La': 9,
    'Si': 11,
    'C#': 1,
    'Db': 1,
    'D♭': 1,
    'D#': 3,
    'Eb': 3,
    'E♭': 3,
    'F#': 6,
    'Gb': 6,
    'G♭': 6,
    'G#': 8,
    'Ab': 8,
    'A♭': 8,
    'A#': 10,
    'Bb': 10,
    'B♭': 10,
    'C': 0,
    'D': 2,
    'E': 4,
    'F': 5,
    'G': 7,
    'A': 9,
    'B': 11,
  };

  /// Convierte el símbolo de un acorde a la notación especificada (latina o alemana),
  /// preservando el tipo y las extensiones armónicas (p. ej. 'Do7' <-> 'C7', 'Solm' <-> 'Gm', 'Do/Mi' <-> 'C/E').
  static String formatChordForNotation(String chord, NotationMode notation) {
    final trimmed = chord.trim();
    if (trimmed.isEmpty || trimmed == '-') return trimmed;

    // Soporte para acordes con barra '/' (Slash Chords)
    if (trimmed.contains('/')) {
      final parts = trimmed.split('/');
      if (parts.length == 2) {
        final main = formatChordForNotation(parts[0], notation);
        final bass = formatChordForNotation(parts[1], notation);
        return '$main/$bass';
      }
    }

    String? matchedRoot;
    int? pitchClass;

    final sortedRoots = rootPitchClasses.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));

    for (final r in sortedRoots) {
      if (trimmed.startsWith(r)) {
        matchedRoot = r;
        pitchClass = rootPitchClasses[r];
        break;
      }
    }

    if (matchedRoot == null || pitchClass == null) {
      return trimmed;
    }

    final rest = trimmed.substring(matchedRoot.length);
    final bool isSharp = matchedRoot.contains('#');
    String targetRootName;

    if (notation == NotationMode.alemana) {
      if (isSharp) {
        targetRootName = switch (pitchClass) {
          1 => 'C#',
          3 => 'D#',
          6 => 'F#',
          8 => 'G#',
          10 => 'A#',
          _ => germanRootNames[pitchClass],
        };
      } else {
        targetRootName = germanRootNames[pitchClass];
      }
    } else {
      if (isSharp) {
        targetRootName = switch (pitchClass) {
          1 => 'Do#',
          3 => 'Re#',
          6 => 'Fa#',
          8 => 'Sol#',
          10 => 'La#',
          _ => latinRootNames[pitchClass],
        };
      } else {
        targetRootName = latinRootNames[pitchClass];
      }
    }

    return '$targetRootName$rest';
  }

  /// Transpone el símbolo de un acorde por una cantidad de semitonos (semitoneOffset).
  /// Soporta tanto notación alemana (p. ej. 'Bm' -> 'Cm') como latina ('Si Menor' -> 'Do Menor'),
  /// acordes con bajo invertido (slash chords 'C/E' -> 'D/F#') y extensiones.
  static String transposeChordSymbol(
    String chord,
    int semitoneOffset, {
    bool preferFlats = false,
  }) {
    final trimmed = chord.trim();
    if (trimmed.isEmpty || trimmed == '-') return trimmed;
    if (semitoneOffset % 12 == 0) return trimmed;

    // Acordes con bajo invertido (ej: C/E)
    if (trimmed.contains('/')) {
      final parts = trimmed.split('/');
      if (parts.length == 2) {
        final main = transposeChordSymbol(
          parts[0],
          semitoneOffset,
          preferFlats: preferFlats,
        );
        final bass = transposeChordSymbol(
          parts[1],
          semitoneOffset,
          preferFlats: preferFlats,
        );
        return '$main/$bass';
      }
    }

    String? matchedRoot;
    int? pitchClass;

    final sortedRoots = rootPitchClasses.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));

    for (final r in sortedRoots) {
      if (trimmed.startsWith(r)) {
        matchedRoot = r;
        pitchClass = rootPitchClasses[r];
        break;
      }
    }

    if (matchedRoot == null || pitchClass == null) {
      return trimmed;
    }

    final rest = trimmed.substring(matchedRoot.length);
    final isLatin =
        matchedRoot.startsWith('Do') ||
        matchedRoot.startsWith('Re') ||
        matchedRoot.startsWith('Mi') ||
        matchedRoot.startsWith('Fa') ||
        matchedRoot.startsWith('Sol') ||
        matchedRoot.startsWith('La') ||
        matchedRoot.startsWith('Si');

    final newPitchClass = ((pitchClass + semitoneOffset) % 12 + 12) % 12;

    final String newRootName;
    if (isLatin) {
      if (preferFlats) {
        newRootName = const [
          'Do',
          'Re♭',
          'Re',
          'Mi♭',
          'Mi',
          'Fa',
          'Sol♭',
          'Sol',
          'La♭',
          'La',
          'Si♭',
          'Si',
        ][newPitchClass];
      } else {
        newRootName = const [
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
        ][newPitchClass];
      }
    } else {
      if (preferFlats) {
        newRootName = const [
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
        ][newPitchClass];
      } else {
        newRootName = const [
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
        ][newPitchClass];
      }
    }

    return '$newRootName$rest';
  }

  /// Transpone la descripción textual de un acorde (ej: 'Si Menor' -> 'Do Menor', 'Mi Sus4' -> 'Fa Sus4').
  static String transposeChordName(
    String name,
    int semitoneOffset, {
    bool preferFlats = false,
  }) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return trimmed;
    if (semitoneOffset % 12 == 0) return trimmed;

    final sortedRoots = rootPitchClasses.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));

    String? matchedRoot;
    int? pitchClass;

    for (final r in sortedRoots) {
      if (trimmed.startsWith(r)) {
        matchedRoot = r;
        pitchClass = rootPitchClasses[r];
        break;
      }
    }

    if (matchedRoot == null || pitchClass == null) {
      return trimmed;
    }

    final rest = trimmed.substring(matchedRoot.length);
    final isLatin =
        matchedRoot.startsWith('Do') ||
        matchedRoot.startsWith('Re') ||
        matchedRoot.startsWith('Mi') ||
        matchedRoot.startsWith('Fa') ||
        matchedRoot.startsWith('Sol') ||
        matchedRoot.startsWith('La') ||
        matchedRoot.startsWith('Si');

    final newPitchClass = ((pitchClass + semitoneOffset) % 12 + 12) % 12;

    final String newRootName;
    if (isLatin) {
      if (preferFlats) {
        newRootName = const [
          'Do',
          'Re♭',
          'Re',
          'Mi♭',
          'Mi',
          'Fa',
          'Sol♭',
          'Sol',
          'La♭',
          'La',
          'Si♭',
          'Si',
        ][newPitchClass];
      } else {
        newRootName = const [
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
        ][newPitchClass];
      }
    } else {
      if (preferFlats) {
        newRootName = const [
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
        ][newPitchClass];
      } else {
        newRootName = const [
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
        ][newPitchClass];
      }
    }

    return '$newRootName$rest';
  }

  /// Extrae las clases de altura (0..11) a partir de una cadena de acorde (p. ej. 'Do', 'Sol7', 'Am', 'C/E', etc.)
  static Set<int> pitchClassesForChordSymbol(String chord) {
    final trimmed = chord.trim();
    if (trimmed.isEmpty) return const {};

    // Manejo de acordes con bajo alterado / slash chords (ej: C/E, Do/Sol)
    int? slashBassPc;
    String chordToParse = trimmed;
    if (trimmed.contains('/')) {
      final parts = trimmed.split('/');
      if (parts.length == 2) {
        chordToParse = parts[0].trim();
        slashBassPc = rootPitchClassForChordSymbol(parts[1].trim());
      }
    }

    int? rootPc;
    String rest = '';
    for (final entry in rootPitchClasses.entries) {
      if (chordToParse.startsWith(entry.key)) {
        if (rootPc == null ||
            entry.key.length > (chordToParse.length - rest.length)) {
          rootPc = entry.value;
          rest = chordToParse.substring(entry.key.length);
        }
      }
    }
    if (rootPc == null) return const {};

    final restLower = rest.toLowerCase();
    final isPowerChord = rest == '5';
    final isDim = restLower.contains('dim') || rest.contains('°') || restLower.contains('dism');
    final isAug = restLower.contains('aug') || rest.contains('+') || restLower.contains('aum');
    final isSus2 = restLower.contains('sus2');
    final isSus4 = restLower.contains('sus4') || (rest.contains('4') && !isSus2);
    final isMinor = (rest.contains('m') && !restLower.contains('maj') && !restLower.contains('dim')) ||
        restLower.contains('menor');
    final has7 = rest.contains('7') || rest.contains('9');
    final isMaj7 = restLower.contains('maj7') || restLower.contains('mayor 7');

    final pcs = <int>{rootPc};
    if (isPowerChord) {
      pcs.add((rootPc + 7) % 12);
    } else if (isDim) {
      pcs.add((rootPc + 3) % 12);
      pcs.add((rootPc + 6) % 12);
    } else if (isAug) {
      pcs.add((rootPc + 4) % 12);
      pcs.add((rootPc + 8) % 12);
    } else if (isSus2) {
      pcs.add((rootPc + 2) % 12);
      pcs.add((rootPc + 7) % 12);
    } else if (isSus4 || rest.contains('sus')) {
      pcs.add((rootPc + 5) % 12);
      pcs.add((rootPc + 7) % 12);
    } else if (isMinor) {
      pcs.add((rootPc + 3) % 12);
      pcs.add((rootPc + 7) % 12);
    } else {
      // Mayor
      pcs.add((rootPc + 4) % 12);
      pcs.add((rootPc + 7) % 12);
    }

    if (has7) {
      pcs.add((rootPc + (isDim ? 9 : (isMaj7 ? 11 : 10))) % 12);
    }
    if (rest.contains('6') && !rest.contains('add9')) {
      pcs.add((rootPc + 9) % 12);
    }
    if (rest.contains('add9')) {
      pcs.add((rootPc + 2) % 12);
    } else if (rest.contains('9')) {
      pcs.add((rootPc + 2) % 12);
    }

    if (slashBassPc != null) {
      pcs.add(slashBassPc);
    }

    return pcs;
  }

  /// Genera un TextSpan con el nombre del acorde y sus notas entre paréntesis para la etiqueta flotante.
  static TextSpan buildChordLabelSpans({
    required String chord,
    required NotationMode notation,
    double fontSize = 9.0,
    Color? chordColor,
    Color? notesColor,
  }) {
    final latin = notation != NotationMode.alemana;
    final formatted = formatChordForNotation(chord, notation);
    final pcs = pitchClassesForChordSymbol(chord);
    final rootNames = latin ? latinRootNames : germanRootNames;

    final notes = <String>[];
    for (final pc in pcs) {
      final name = rootNames[pc % 12];
      if (!notes.contains(name)) notes.add(name);
    }
    final notesStr = notes.isNotEmpty ? '   (${notes.join(' - ')})' : '';

    return TextSpan(
      children: [
        TextSpan(
          text: formatted,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w900,
            color: chordColor ?? const Color(0xFF0F172A),
            letterSpacing: 0.3,
          ),
        ),
        if (notesStr.isNotEmpty)
          TextSpan(
            text: notesStr,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w800,
              color: notesColor ?? const Color(0xFF047857),
            ),
          ),
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF047857),
              letterSpacing: 0.2,
            ),
          ),
      ],
    );
  }

  /// Obtiene la clase de altura de la raíz (0..11) a partir del símbolo del acorde.
  /// Si es un acorde con barra (ej: C/E, Do/Sol), analiza la raíz principal.
  static int? rootPitchClassForChordSymbol(String chord) {
    final trimmed = chord.trim();
    if (trimmed.isEmpty) return null;
    final chordToParse = trimmed.contains('/')
        ? trimmed.split('/')[0].trim()
        : trimmed;
    int? rootPc;
    int longestMatch = 0;
    for (final entry in rootPitchClasses.entries) {
      if (chordToParse.startsWith(entry.key)) {
        if (entry.key.length > longestMatch) {
          longestMatch = entry.key.length;
          rootPc = entry.value;
        }
      }
    }
    return rootPc;
  }

  /// Obtiene la clase de altura del bajo (0..11) a partir del símbolo del acorde.
  /// Si es un acorde con barra (ej: C/E, Do/Sol), devuelve la nota tras la barra;
  /// de lo contrario, devuelve la tónica principal.
  static int? bassPitchClassForChordSymbol(String chord) {
    final trimmed = chord.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.contains('/')) {
      final parts = trimmed.split('/');
      if (parts.length == 2) {
        final bass = rootPitchClassForChordSymbol(parts[1].trim());
        if (bass != null) return bass;
      }
    }
    return rootPitchClassForChordSymbol(trimmed);
  }

  /// Estrategia polimórfica configurable para evaluación de bajos (Strategy Pattern + OCP).
  static IBassMatchingStrategy bassMatchingStrategy =
      const StandardModalBassMatchingStrategy();

  /// Evalúa si las notas de un botón de bajo acompañan al acorde activo,
  /// delegando a la estrategia armónica configurada.
  static BassMatchType evaluateBassMatch({
    required List<int> notes,
    required ButtonType type,
    required int chordRoot,
    required Set<int> chordPitchClasses,
    int? btnIndex,
  }) {
    return bassMatchingStrategy.evaluate(
      notes: notes,
      type: type,
      chordRoot: chordRoot,
      chordPitchClasses: chordPitchClasses,
      btnIndex: btnIndex,
    );
  }
}

/// Resultado del análisis de completitud armónica según la dirección del fuelle.
class ChordBellowsAnalysis {
  final String chordName;
  final List<String> chordNotes;
  final Set<int> chordPitchClasses;
  final bool isCompletePush;
  final bool isCompletePull;
  final Set<int> missingPush;
  final Set<int> missingPull;
  final List<String> missingPushNames;
  final List<String> missingPullNames;

  const ChordBellowsAnalysis({
    required this.chordName,
    required this.chordNotes,
    required this.chordPitchClasses,
    required this.isCompletePush,
    required this.isCompletePull,
    required this.missingPush,
    required this.missingPull,
    required this.missingPushNames,
    required this.missingPullNames,
  });
}
