import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:acordeon_flutter/core/constants/enums.dart';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';

/// Verifica el flujo completo del **detector de acordes** del diapasón:
///
/// Tripla de Hoare {P} C {Q}
/// - {P}: diapasón limpio y modo detector desactivado.
/// - {C}: activar detector y tocar 3 botones que forman Do mayor.
/// - {Q}: `state.detectedChord` es Do mayor (raíz 0) con tríada completa.
void main() {
  group('Detector de acordes del diapasón (flujo real)', () {
    test('{P} C {Q} tocar Do-Mi-Sol detecta Tríada Mayor de Do', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(accordionSimulatorProvider.notifier);

      notifier.setBellows1(BellowsMode.pull);
      notifier.toggleDetectorMode();
      expect(container.read(accordionSimulatorProvider).detectorMode, isTrue);

      notifier.toggleDetectorButton('row1_1', 60); // Do (pull 60)
      notifier.toggleDetectorButton('row3_0', 64); // Mi (pull 64)
      notifier.toggleDetectorButton('row1_3', 67); // Sol (pull 67)

      final after = container.read(accordionSimulatorProvider);
      expect(after.detectorSelectedButtons.length, 3);
      expect(after.detectedChord, isNotNull,
          reason: 'Con 2+ botones seleccionados debe detectarse un acorde');
      final chord = after.detectedChord!;
      expect(chord.rootPitchClass, 0,
          reason: 'Detectado: ${chord.name} / ${chord.chordSymbol}');
      expect(chord.pitchClasses.containsAll([0, 4, 7]), isTrue);
      expect(chord.type, isNotEmpty);
      expect(chord.name.toLowerCase(), contains('do'));
    });

    test('{P} C limpiar {Q} detector vacío y sin acorde detectado', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(accordionSimulatorProvider.notifier);

      notifier.toggleDetectorMode();
      notifier.toggleDetectorButton('row1_1', 60);
      notifier.toggleDetectorButton('row1_3', 64);

      notifier.clearDetector();
      final state = container.read(accordionSimulatorProvider);
      expect(state.detectorSelectedButtons, isEmpty);
      expect(state.detectedChord, isNull);
    });

    test('Un solo botón no produce acorde detectado', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(accordionSimulatorProvider.notifier);

      notifier.toggleDetectorMode();
      notifier.toggleDetectorButton('row1_1', 60);
      expect(container.read(accordionSimulatorProvider).detectedChord, isNull);
    });
  });
}
