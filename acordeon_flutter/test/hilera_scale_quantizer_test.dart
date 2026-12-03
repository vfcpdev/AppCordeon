import 'package:acordeon_flutter/domain/models/tuning.dart';
import 'package:acordeon_flutter/domain/theory/hilera_scale_quantizer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('HileraScaleQuantizer', () {
    test('calcula tónica exacta por hilera para Cinco Letras y Rey Vallenato', () {
      final cincoLetras = TuningRegistry.defaultTunings.firstWhere(
        (t) => t.id == 'cinco_letras',
      );
      expect(
        HileraScaleQuantizer.rootModForHilera(
          cincoLetras,
          AccordionHilera.afuera,
        ),
        10, // Bb
      );
      expect(
        HileraScaleQuantizer.rootModForHilera(
          cincoLetras,
          AccordionHilera.medio,
        ),
        3, // Eb
      );
      expect(
        HileraScaleQuantizer.rootModForHilera(
          cincoLetras,
          AccordionHilera.adentro,
        ),
        8, // Ab
      );

      final reyVallenato = TuningRegistry.defaultTunings.firstWhere(
        (t) => t.id == 'rey_vallenato',
      );
      expect(
        HileraScaleQuantizer.rootModForHilera(
          reyVallenato,
          AccordionHilera.afuera,
        ),
        7, // G
      );
      expect(
        HileraScaleQuantizer.rootModForHilera(
          reyVallenato,
          AccordionHilera.medio,
        ),
        0, // C
      );
      expect(
        HileraScaleQuantizer.rootModForHilera(
          reyVallenato,
          AccordionHilera.adentro,
        ),
        5, // F
      );
    });

    test('shortestPitchDelta elige el camino mínimo en [-6, +5]', () {
      expect(
        HileraScaleQuantizer.shortestPitchDelta(
          sourceRootMod: 0, // C
          targetRootMod: 10, // Bb
        ),
        -2,
      );
      expect(
        HileraScaleQuantizer.shortestPitchDelta(
          sourceRootMod: 10, // Bb
          targetRootMod: 0, // C
        ),
        2,
      );
      expect(
        HileraScaleQuantizer.shortestPitchDelta(
          sourceRootMod: 7, // G
          targetRootMod: 3, // Eb
        ),
        -4,
      );
    });

    test('transpone y proyecta acordes fuera de escala a la escala de la hilera', () {
      // Escala de Sol Mayor (root = 7): I=G, ii=Am, iii=Bm, IV=C, V=D/D7, vi=Em
      expect(
        HileraScaleQuantizer.quantizeChordToHileraScale(
          'G',
          hileraRootMod: 7,
          preferFlats: false,
        ),
        'G',
      );
      expect(
        HileraScaleQuantizer.quantizeChordToHileraScale(
          'D7',
          hileraRootMod: 7,
          preferFlats: false,
        ),
        'D7',
      );
      // Un acorde cromático fuera de Sol Mayor (ej. F#) se proyecta a un grado válido de Sol Mayor
      final projected = HileraScaleQuantizer.quantizeChordToHileraScale(
        'F#',
        hileraRootMod: 7,
        preferFlats: false,
      );
      expect(['G', 'Am', 'Bm', 'C', 'D', 'D7', 'Em', 'G7', 'A7'], contains(projected));

      // Transposición de C -> G (+7 / -5 st) mantiene la función armónica (I, IV, V)
      expect(
        HileraScaleQuantizer.transposeAndQuantizeChord(
          'C',
          semitones: -5,
          hileraRootMod: 7,
          preferFlats: false,
        ),
        'G',
      );
      expect(
        HileraScaleQuantizer.transposeAndQuantizeChord(
          'F',
          semitones: -5,
          hileraRootMod: 7,
          preferFlats: false,
        ),
        'C',
      );
      expect(
        HileraScaleQuantizer.transposeAndQuantizeChord(
          'G7',
          semitones: -5,
          hileraRootMod: 7,
          preferFlats: false,
        ),
        'D7',
      );
    });
  });
}
