import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:acordeon_flutter/core/constants/enums.dart';
import 'package:acordeon_flutter/domain/models/tuning.dart';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';

void main() {
  group('Asignación y Decisión de Acordes Completos en Fuelle', () {
    test(
      'assignCompleteChordsBellows asigna push/pull y marca amarillos para decisión',
      () {
        final container = ProviderContainer();
        final notifier = container.read(accordionSimulatorProvider.notifier);

        // Usar afinación Cinco Letras (Bb-Eb-Ab)
        notifier.setTuning1(TuningRegistry.defaultTunings.first);

        // Configurar compás 0 con acordes de prueba
        notifier.updateMeasureBeat(0, 0, 'Bb');
        notifier.updateMeasureBeat(0, 1, 'Eb');
        notifier.updateMeasureBeat(0, 2, 'F');
        notifier.updateMeasureBeat(0, 3, 'C');

        final result = notifier.assignCompleteChordsBellows(1);
        final state = container.read(accordionSimulatorProvider);

        // Verificamos que se detectaron asignados o amarillos
        expect(result['assigned']! + result['yellow']!, greaterThan(0));

        // Si hay amarillos, probar applyYellowDecision
        if (state.yellowDecisionBeats.isNotEmpty) {
          final yellowCount = state.yellowDecisionBeats.length;
          final applied = notifier.applyYellowDecision(BellowsMode.push);
          expect(applied, yellowCount);
          expect(
            container.read(accordionSimulatorProvider).yellowDecisionBeats,
            isEmpty,
          );
        }
      },
    );

    test(
      'selectCompleteChordsBeats marca las casillas de los tiempos con acordes completos',
      () {
        final container = ProviderContainer();
        final notifier = container.read(accordionSimulatorProvider.notifier);
        notifier.setTuning1(TuningRegistry.defaultTunings.first);

        notifier.updateMeasureBeat(0, 0, 'Bb');
        notifier.updateMeasureBeat(0, 1, 'Eb');

        final selectedCount = notifier.selectCompleteChordsBeats(1);
        final state = container.read(accordionSimulatorProvider);

        expect(selectedCount, greaterThan(0));
        expect(
          state.markedBeats.contains(0),
          isTrue,
        ); // Beat 0 (Bb) está seleccionado
      },
    );

    testWidgets(
      'Seleccionar fuelle individual en un beat amarillo limpia su marca amarilla',
      (tester) async {
        final container = ProviderContainer();
        final notifier = container.read(accordionSimulatorProvider.notifier);
        notifier.setTuning1(TuningRegistry.defaultTunings.first);

        notifier.updateMeasureBeat(0, 0, 'Bb');
        notifier.updateMeasureBeat(0, 1, 'Eb');
        notifier.updateMeasureBeat(0, 2, 'F');
        notifier.updateMeasureBeat(0, 3, 'C');

        // Marcar manualmente los tiempos en amarillo para decidir
        notifier.markYellowDecisionBeats(1);
        final initialYellow = container
            .read(accordionSimulatorProvider)
            .yellowDecisionBeats;

        if (initialYellow.isNotEmpty) {
          final firstYellowKey = initialYellow.first;
          final barIdx = firstYellowKey ~/ 4;
          final beatIdx = firstYellowKey % 4;

          // Establecer fuelle para ese beat
          notifier.setBeatBellows(barIdx, beatIdx, BellowsMode.pull);

          // El beat ya no debe estar en yellowDecisionBeats
          expect(
            container
                .read(accordionSimulatorProvider)
                .yellowDecisionBeats
                .contains(firstYellowKey),
            isFalse,
          );
        }
      },
    );
  });
}
