import 'dart:convert';

import 'package:acordeon_flutter/core/constants/enums.dart';
import 'package:acordeon_flutter/domain/models/diapason_state.dart';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
import 'package:acordeon_flutter/presentation/widgets/diapason_button_widget.dart';
import 'package:acordeon_flutter/presentation/widgets/diapason_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Indica los diagnósticos (en reseña, útiles al depurar).
const bool _verbose = false;
void _log(String s) {
  if (_verbose) debugPrint(s);
}

void main() {
  group('SYN → Independencia desvincula el Compás del Acordeón 2', () {
    test(
      'A2 conserva su propia progresión y vuelve a mostrarla al independizarse',
      () {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        final notifier = container.read(accordionSimulatorProvider.notifier);

        notifier.updateMeasureBeat(0, 0, 'Do');
        notifier.selectBeat(0, 0);
        notifier.setAccordionSyncMode(AccordionSyncMode.independencia);
        notifier.updateMeasureBeat(0, 1, 'Sol', accordionNumber: 2);
        notifier.selectBeat(0, 1, accordionNumber: 2);

        var state = container.read(accordionSimulatorProvider);
        expect(state.compasChordFor(1), 'Do');
        expect(state.compasChordFor(2), 'Sol');
        expect(state.panel2.compasGrid.getChord(0, 1), 'Sol');

        notifier.undoGrid(accordionNumber: 2);
        state = container.read(accordionSimulatorProvider);
        expect(state.compasChordFor(2), isEmpty);
        expect(state.compasChordFor(1), 'Do');
        notifier.redoGrid(accordionNumber: 2);
        expect(
          container.read(accordionSimulatorProvider).compasChordFor(2),
          'Sol',
        );

        notifier.setAccordionSyncMode(AccordionSyncMode.replica);
        expect(
          container.read(accordionSimulatorProvider).compasChordFor(2),
          'Do',
          reason: 'En modo sincronizado A2 debe proyectar el Compás de A1',
        );

        notifier.setAccordionSyncMode(AccordionSyncMode.independencia);
        expect(
          container.read(accordionSimulatorProvider).compasChordFor(2),
          'Sol',
          reason: 'Cambiar de modo no debe descartar el Compás propio de A2',
        );
      },
    );

    test(
      'las acciones de selección y asignación masiva de A2 quedan aisladas',
      () {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        final notifier = container.read(accordionSimulatorProvider.notifier);

        notifier.setAccordionSyncMode(AccordionSyncMode.independencia);
        notifier.updateMeasureBeat(0, 0, 'Do');
        notifier.setFreeChordRoot(7, accordionNumber: 2);
        notifier.toggleBeatMark(0, 0, accordionNumber: 2);

        expect(
          container
              .read(accordionSimulatorProvider)
              .compasGridFor(2)
              .selection
              .markedBeats,
          contains(0),
        );
        expect(
          notifier.assignFreeChordToMarkedBeats(accordionNumber: 2),
          isNotNull,
        );
        final state = container.read(accordionSimulatorProvider);
        expect(state.compasChordFor(1), 'Do');
        expect(state.compasGridFor(2).getChord(0, 0), isNotEmpty);
        expect(state.compasGridFor(2).selection.markedBeats, contains(0));
      },
    );

    test(
      '{P} modo sincronizado {C} seleccionar casilla con Do {Q} A2 comparte el Compás',
      () {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        final notifier = container.read(accordionSimulatorProvider.notifier);

        notifier.updateMeasureBeat(0, 0, 'Do');
        notifier.selectBeat(0, 0);

        final state = container.read(accordionSimulatorProvider);
        expect(state.isIndependentA2Active, isFalse);
        expect(state.compasChordFor(1), 'Do');
        expect(
          state.compasChordFor(2),
          'Do',
          reason: 'Sincronizado: ambos comparten el Compás de la casilla',
        );
      },
    );

    test(
      '{P} Independencia {C} casilla con Do en A1 {Q} A2 aislado del Compás',
      () {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        final notifier = container.read(accordionSimulatorProvider.notifier);

        notifier.setAccordionSyncMode(AccordionSyncMode.independencia);
        expect(
          container.read(accordionSimulatorProvider).isIndependentA2Active,
          isTrue,
        );

        notifier.updateMeasureBeat(0, 0, 'Do');
        notifier.selectBeat(0, 0);

        final state = container.read(accordionSimulatorProvider);
        expect(state.compasChordFor(1), 'Do');
        expect(
          state.compasChordFor(2),
          isEmpty,
          reason: 'En Independencia, lo del Compás de A1 no afecta a A2',
        );

        // Selector del diapasón: las clases de altura no contienen la tríada.
        expect(container.read(activeChordPitchClassesProvider(2)), isEmpty);
        expect(
          container.read(activeChordPitchClassesProvider(1)),
          containsAll([0, 4, 7]),
        );
        // Voicings de A2 tampoco se derivan del Compás de A1.
        expect(container.read(compasVoicingsProvider(2)), isEmpty);
      },
    );

    test(
      '{C} Independencia {Q} el propio constructor de A2 sí resalta en su diapasón',
      () {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        final notifier = container.read(accordionSimulatorProvider.notifier);

        notifier.setAccordionSyncMode(AccordionSyncMode.independencia);
        notifier.updateMeasureBeat(0, 0, 'Do');
        notifier.selectBeat(0, 0);
        // Al independizar, A2 arranca sin acorde propio (no hereda Do de A1).
        expect(container.read(activeChordPitchClassesProvider(2)), isEmpty);

        // El usuario construye Sol en el Acordeón 2.
        notifier.setFreeChordRoot(7, accordionNumber: 2);
        final pcs2 = container.read(activeChordPitchClassesProvider(2));
        expect(
          pcs2,
          containsAll([7, 11, 2]),
          reason: 'A2 debe mostrar su propio acorde (Sol mayor)',
        );
        expect(
          pcs2,
          isNot(containsAll([0, 4, 7])),
          reason: 'No debe mostrar Do del Compás de A1',
        );
      },
    );

    test('{C} salir de Independencia {Q} el Compás vuelve a compartirse', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(accordionSimulatorProvider.notifier);

      notifier.setAccordionSyncMode(AccordionSyncMode.independencia);
      notifier.updateMeasureBeat(0, 0, 'Do');
      notifier.selectBeat(0, 0);
      expect(
        container.read(accordionSimulatorProvider).compasChordFor(2),
        isEmpty,
      );

      notifier.setAccordionSyncMode(AccordionSyncMode.replica);
      final state = container.read(accordionSimulatorProvider);
      expect(state.isIndependentA2Active, isFalse);
      expect(state.compasChordFor(2), 'Do');
      final replicaVoicing = container.read(activeCompasVoicingProvider(1))!;
      final replicaPitchClasses = <int>{};
      for (final row in state.trebleData2.values) {
        for (final button in row) {
          if (!replicaVoicing.buttonIds.contains(button.id)) continue;
          final midi = replicaVoicing.bellows == BellowsMode.push
              ? button.push
              : button.pull;
          replicaPitchClasses.add(midi % 12);
        }
      }
      expect(
        container.read(activeChordPitchClassesProvider(2)),
        replicaPitchClasses,
      );
    });

    test(
      '{C} Independencia {Q} el detector global no altera el Compás de A2',
      () {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        final notifier = container.read(accordionSimulatorProvider.notifier);

        notifier.setAccordionSyncMode(AccordionSyncMode.independencia);
        notifier.toggleDetectorMode();
        notifier.toggleDetectorButton('row1_1', 60);
        notifier.toggleDetectorButton('row3_0', 64);
        notifier.toggleDetectorButton('row1_3', 67);

        expect(
          container.read(accordionSimulatorProvider).detectedChord,
          isNotNull,
        );
        // El Compás de A2 sigue aislado del A1 (el detector es otra fuente global).
        expect(
          container.read(accordionSimulatorProvider).compasChordFor(2),
          isEmpty,
        );
      },
    );
  });

  group(
    'Widget del diapasón: A2 sin resaltado por Compás en Independencia',
    () {
      Future<ProviderContainer> pumpDiapason(
        WidgetTester tester,
        int acc,
      ) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final container = ProviderContainer();
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => DiapasonWidget(
                    accordionNumber: acc,
                    currentTuning: ref.watch(
                      accordionSimulatorProvider.select(
                        (s) => acc == 1 ? s.tuning1 : s.tuning2,
                      ),
                    ),
                    onTuningChanged: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        return container;
      }

      List<int> tintedPcs(WidgetTester tester) => tester
          .widgetList<DiapasonButtonWidget>(find.byType(DiapasonButtonWidget))
          .where((b) => b.isChordPull || b.isChordPush)
          .map((b) => b.isChordPull ? b.pullMidi % 12 : b.pushMidi % 12)
          .toSet()
          .toList();

      testWidgets('{P} sincronizado {Q} A2 se tiñe con el Compás de A1', (
        tester,
      ) async {
        final container = await pumpDiapason(tester, 2);
        final notifier = container.read(accordionSimulatorProvider.notifier);
        notifier.updateMeasureBeat(0, 0, 'Do');
        notifier.selectBeat(0, 0);
        await tester.pumpAndSettle();

        final pcs = tintedPcs(tester);
        _log('sincronizado pcs=${jsonEncode(pcs)}');
        expect(pcs, containsAll([0, 4, 7]));
      });

      testWidgets('{P} Independencia {Q} A2 no se tiñe por el Compás de A1', (
        tester,
      ) async {
        final container = await pumpDiapason(tester, 2);
        final notifier = container.read(accordionSimulatorProvider.notifier);
        notifier.setAccordionSyncMode(AccordionSyncMode.independencia);
        notifier.updateMeasureBeat(0, 0, 'Do');
        notifier.selectBeat(0, 0);
        await tester.pumpAndSettle();

        final pcs = tintedPcs(tester);
        _log('independiente pcs=${jsonEncode(pcs)}');
        expect(
          pcs,
          isEmpty,
          reason: 'La independencia debe aplicarse también al Compás de A2',
        );
      });

      testWidgets('{P} Independencia {Q} A1 sigue resaltando su Compás', (
        tester,
      ) async {
        final container = await pumpDiapason(tester, 1);
        final notifier = container.read(accordionSimulatorProvider.notifier);
        notifier.setAccordionSyncMode(AccordionSyncMode.independencia);
        notifier.updateMeasureBeat(0, 0, 'Sol');
        notifier.selectBeat(0, 0);
        await tester.pumpAndSettle();

        expect(tintedPcs(tester), containsAll([7, 11, 2]));
      });
    },
  );
}
