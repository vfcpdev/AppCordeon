import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:acordeon_flutter/domain/models/diapason_state.dart';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
import 'package:acordeon_flutter/presentation/widgets/diapason_button_widget.dart';
import 'package:acordeon_flutter/presentation/widgets/diapason_widget.dart';

/// - {P} diapasón limpio · {Q} el resaltado del acorde es solo color:
///   ningún botón se agranda (`isPressed`) ni pinta la nota en blanco.
/// - {Q} en Independencia cada Compás (A1 y A2) es independiente.
void main() {
  Future<ProviderContainer> pumpDiapason(WidgetTester tester, int acc) async {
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

  List<DiapasonButtonWidget> buttons(WidgetTester tester) =>
      tester.widgetList<DiapasonButtonWidget>(find.byType(DiapasonButtonWidget)).toList();

  group('Resaltado del acorde: solo color (sin crecer ni texto blanco)', () {
    testWidgets('{P} acorde construido {Q} se tiñe pero ningún botón está presionado',
        (tester) async {
      final container = await pumpDiapason(tester, 1);
      final notifier = container.read(accordionSimulatorProvider.notifier);
      notifier.setFreeChordRoot(0); // Do mayor
      await tester.pumpAndSettle();

      final btns = buttons(tester);
      expect(btns.any((b) => b.isChordPull || b.isChordPush), isTrue,
          reason: 'El acorde debe seguir teñido');
      expect(btns.every((b) => !b.isPressed), isTrue,
          reason: 'El resaltado no debe activar el efecto de presionado');
    });

    test('{P} reproducir acorde libre {C} resaltar {Q} activeButtons no gana botones',
        () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(accordionSimulatorProvider.notifier);
      notifier.setFreeChordRoot(0);
      notifier.playFreeChord();
      final state = container.read(accordionSimulatorProvider);
      expect(state.activeButtons, isEmpty,
          reason: 'El resaltado armónico es solo color, no presionado');
    });
  });

  group('Independencia: Compás propio en Acordeón 1 y 2', () {
    test('{C} Independencia {Q} A1 sigue mostrando su casilla del Compás', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(accordionSimulatorProvider.notifier);

      notifier.setAccordionSyncMode(AccordionSyncMode.independencia);
      notifier.updateMeasureBeat(0, 0, 'Sol');
      notifier.selectBeat(0, 0);

      final state = container.read(accordionSimulatorProvider);
      // A1 conserva el Compás (no quedó desvinculado por la independencia).
      expect(state.compasChordFor(1), 'Sol');
      expect(container.read(activeChordPitchClassesProvider(1)),
          containsAll([7, 11, 2]));
      // A2, en cambio, está aislado.
      expect(state.compasChordFor(2), isEmpty);
      expect(container.read(activeChordPitchClassesProvider(2)), isEmpty);
    });

    test('{C} Independencia {Q} los Voicings de A1 se derivan de su Compás', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(accordionSimulatorProvider.notifier);

      notifier.setAccordionSyncMode(AccordionSyncMode.independencia);
      notifier.updateMeasureBeat(0, 0, 'Sol');
      notifier.selectBeat(0, 0);

      final voicings1 = container.read(compasVoicingsProvider(1));
      expect(voicings1, isNotEmpty,
          reason: 'A1 debe calcular sus Voicings desde su propio Compás');
      expect(container.read(compasVoicingsProvider(2)), isEmpty);
    });
  });
}
