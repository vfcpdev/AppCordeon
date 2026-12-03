import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
import 'package:acordeon_flutter/presentation/widgets/measure_grid_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Botón y función Optimizar (optimizeRedundantChords)', () {
    test('elimina acordes repetidos dentro y entre compases, incluyendo equivalencias de notación', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);

      // Compás 1: G, G, Sol, ''  -> solo debe quedar G en beat 0
      notifier.setBeatChord(0, 0, 'G');
      notifier.setBeatChord(0, 1, 'G');
      notifier.setBeatChord(0, 2, 'Sol');
      // Compás 2: Gmaj, D7, D7, '' -> Gmaj es redundante con G; D7 en beat 2 es redundante con D7 en beat 1
      notifier.setBeatChord(1, 0, 'Gmaj');
      notifier.setBeatChord(1, 1, 'D7');
      notifier.setBeatChord(1, 2, 'D7');
      // Compás 3: N.C., D7, D7, C -> tras N.C. el primer D7 se conserva, el segundo se elimina
      notifier.setBeatChord(2, 0, 'N.C.');
      notifier.setBeatChord(2, 1, 'D7');
      notifier.setBeatChord(2, 2, 'D7');
      notifier.setBeatChord(2, 3, 'C');

      final removed = notifier.optimizeRedundantChords();
      expect(removed, 5);

      final m = container.read(accordionSimulatorProvider).measures;
      expect(m[0].beats.map((b) => b.chord).toList(), ['G', '', '', '']);
      expect(m[1].beats.map((b) => b.chord).toList(), ['', 'D7', '', '']);
      expect(m[2].beats.map((b) => b.chord).toList(), ['N.C.', 'D7', '', 'C']);

      // Segunda llamada: ya está optimizado, retorna 0
      expect(notifier.optimizeRedundantChords(), 0);
    });

    testWidgets('el botón Optimizar en MeasureGridWidget ejecuta la optimización y muestra SnackBar', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      notifier.setBeatChord(0, 0, 'C');
      notifier.setBeatChord(0, 1, 'C');
      notifier.setBeatChord(0, 2, 'C');
      notifier.setBeatChord(0, 3, 'G');

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 420,
                height: 600,
                child: MeasureGridWidget(accordionNumber: 1, width: 420),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final btn = find.byKey(const ValueKey('optimize_measures_btn_1'));
      expect(btn, findsOneWidget);

      await tester.tap(btn);
      await tester.pumpAndSettle();

      final m0 = container.read(accordionSimulatorProvider).measures[0];
      expect(m0.beats.map((b) => b.chord).toList(), ['C', '', '', 'G']);
      expect(
        find.text('Optimizado: se eliminaron 2 acordes redundantes.'),
        findsOneWidget,
      );
    });
  });
}
