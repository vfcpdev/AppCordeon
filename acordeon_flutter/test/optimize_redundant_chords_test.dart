import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
import 'package:acordeon_flutter/presentation/widgets/measure_grid_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Botón y función Optimizar (activar/desactivar + selección)', () {
    test('elimina acordes repetidos dentro y entre compases, y restaura al desactivar', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);

      notifier.setBeatChord(0, 0, 'G');
      notifier.setBeatChord(0, 1, 'G');
      notifier.setBeatChord(0, 2, 'Sol');
      notifier.setBeatChord(1, 0, 'Gmaj');
      notifier.setBeatChord(1, 1, 'D7');
      notifier.setBeatChord(1, 2, 'D7');
      notifier.setBeatChord(2, 0, 'N.C.');
      notifier.setBeatChord(2, 1, 'D7');
      notifier.setBeatChord(2, 2, 'D7');
      notifier.setBeatChord(2, 3, 'C');

      // Activar optimización
      final onRes = notifier.toggleOptimizeRedundantChords();
      expect(onRes.isActive, isTrue);
      expect(onRes.count, 5);
      expect(container.read(accordionSimulatorProvider).isOptimizeChordsActive, isTrue);

      final m = container.read(accordionSimulatorProvider).measures;
      expect(m[0].beats.map((b) => b.chord).toList(), ['G', '', '', '']);
      expect(m[1].beats.map((b) => b.chord).toList(), ['', 'D7', '', '']);
      expect(m[2].beats.map((b) => b.chord).toList(), ['N.C.', 'D7', '', 'C']);

      // Desactivar optimización -> restaura los acordes originales
      final offRes = notifier.toggleOptimizeRedundantChords();
      expect(offRes.isActive, isFalse);
      expect(container.read(accordionSimulatorProvider).isOptimizeChordsActive, isFalse);

      final restored = container.read(accordionSimulatorProvider).measures;
      expect(restored[0].beats.map((b) => b.chord).toList(), ['G', 'G', 'Sol', '']);
      expect(restored[1].beats.map((b) => b.chord).toList(), ['Gmaj', 'D7', 'D7', '']);
    });

    test('aplica únicamente a las celdas/compases seleccionados cuando hay selección', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);

      // Compás 1 (seleccionado): C, C, C, G
      notifier.setBeatChord(0, 0, 'C');
      notifier.setBeatChord(0, 1, 'C');
      notifier.setBeatChord(0, 2, 'C');
      notifier.setBeatChord(0, 3, 'G');
      // Compás 2 (NO seleccionado): F, F, F, F -> debe quedar intacto
      notifier.setBeatChord(1, 0, 'F');
      notifier.setBeatChord(1, 1, 'F');
      notifier.setBeatChord(1, 2, 'F');
      notifier.setBeatChord(1, 3, 'F');

      // Seleccionar solo el Compás 1
      notifier.toggleMeasureMark(0);

      final res = notifier.toggleOptimizeRedundantChords();
      expect(res.isActive, isTrue);
      expect(res.scopedToSelection, isTrue);
      expect(res.count, 2);

      final m = container.read(accordionSimulatorProvider).measures;
      expect(m[0].beats.map((b) => b.chord).toList(), ['C', '', '', 'G']);
      expect(m[1].beats.map((b) => b.chord).toList(), ['F', 'F', 'F', 'F']);
    });

    testWidgets('el botón Optimizar en MeasureGridWidget se activa y desactiva al pulsarlo', (tester) async {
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

      // Activar
      await tester.tap(btn);
      await tester.pumpAndSettle();
      expect(container.read(accordionSimulatorProvider).isOptimizeChordsActive, isTrue);
      expect(
        container.read(accordionSimulatorProvider).measures[0].beats.map((b) => b.chord).toList(),
        ['C', '', '', 'G'],
      );

      // Desactivar -> restaura
      await tester.tap(btn);
      await tester.pumpAndSettle();
      expect(container.read(accordionSimulatorProvider).isOptimizeChordsActive, isFalse);
      expect(
        container.read(accordionSimulatorProvider).measures[0].beats.map((b) => b.chord).toList(),
        ['C', 'C', 'C', 'G'],
      );
    });
  });
}
