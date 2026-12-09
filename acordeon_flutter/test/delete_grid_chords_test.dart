import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
import 'package:acordeon_flutter/presentation/widgets/measure_grid_widget.dart';

void main() {
  group('Botón de Borrado de la Minibarra - Comportamiento según Casilla Masiva', () {
    Future<ProviderContainer> pumpGrid(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: MeasureGridWidget()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('con casilla desmarcada borra solo los acordes de las casillas marcadas',
        (tester) async {
      final container = await pumpGrid(tester);
      final notifier = container.read(accordionSimulatorProvider.notifier);

      // Registrar acordes en (0, 0) y (0, 1); marcar únicamente (0, 0)
      notifier.updateMeasureBeat(0, 0, 'Do');
      notifier.updateMeasureBeat(0, 1, 'Sol');
      notifier.toggleBeatMark(0, 0);
      await tester.pumpAndSettle();

      // Presionar el botón de borrar con la casilla masiva desmarcada
      await tester.tap(find.byKey(const ValueKey('delete_grid_chords_btn')));
      await tester.pumpAndSettle();

      final state = container.read(accordionSimulatorProvider);
      // {Q}: la casilla marcada pierde el acorde
      expect(state.measures[0].beats[0].chord, isEmpty);
      // {Q} + Invariante {I}: la casilla no marcada conserva el acorde
      expect(state.measures[0].beats[1].chord, equals('Sol'));
      // {Q}: las casillas borradas quedan desmarcadas
      expect(state.markedBeats, isEmpty);
    });

    testWidgets('con casilla marcada borra todos los acordes de la cuadrícula',
        (tester) async {
      final container = await pumpGrid(tester);
      final notifier = container.read(accordionSimulatorProvider.notifier);

      notifier.updateMeasureBeat(0, 0, 'Do');
      notifier.updateMeasureBeat(0, 1, 'Sol');
      notifier.updateMeasureBeat(1, 2, 'La');

      // Marcar la casilla masiva (seleccionar todos)
      await tester.tap(find.byKey(const ValueKey('select_all_beats_btn')));
      await tester.pumpAndSettle();
      expect(container.read(accordionSimulatorProvider).markedBeats.length,
          equals(container.read(accordionSimulatorProvider).measures.length * 4));

      // Presionar el botón de borrar
      await tester.tap(find.byKey(const ValueKey('delete_grid_chords_btn')));
      await tester.pumpAndSettle();

      final state = container.read(accordionSimulatorProvider);
      for (final row in state.measures) {
        for (final beat in row.beats) {
          expect(beat.chord, isEmpty, reason: 'Compás ${row.barNumber} conservó acorde');
        }
      }
      expect(state.markedBeats, isEmpty);
    });

    testWidgets('matriz 2x2 cuadrada a la derecha de barra de reproducción y tiempo', (tester) async {
      await pumpGrid(tester);

      final saveFinder = find.byKey(const ValueKey('compas_save_bar_btn'));
      final importFinder = find.byKey(const ValueKey('compas_import_bar_btn'));
      final detectFinder = find.byKey(const ValueKey('auto_chord_detect_btn_1'));
      final deleteFinder = find.byKey(const ValueKey('delete_grid_chords_btn'));
      final sliderFinder = find.byKey(const ValueKey('compas_audio_progress_slider_1'));
      final timeFinder = find.text('00:00.000 / 03:00.000');

      expect(saveFinder, findsOneWidget);
      expect(importFinder, findsOneWidget);
      expect(detectFinder, findsOneWidget);
      expect(deleteFinder, findsOneWidget);
      expect(sliderFinder, findsOneWidget);
      expect(timeFinder, findsOneWidget);

      // Los 4 botones son cuadrados de igual tamaño (32x32).
      for (final f in [saveFinder, importFinder, detectFinder, deleteFinder]) {
        final sz = tester.getSize(f);
        expect(sz.width, equals(32.0));
        expect(sz.height, equals(32.0));
      }

      // Fila 1: Guardar (izq) e Importar (der).
      expect(tester.getTopLeft(saveFinder).dx, lessThan(tester.getTopLeft(importFinder).dx));
      expect((tester.getTopLeft(saveFinder).dy - tester.getTopLeft(importFinder).dy).abs(), lessThan(2.0));

      // Fila 2: Detector (izq) y Eliminar (der), debajo de la fila 1.
      expect(tester.getTopLeft(detectFinder).dx, lessThan(tester.getTopLeft(deleteFinder).dx));
      expect((tester.getTopLeft(detectFinder).dy - tester.getTopLeft(deleteFinder).dy).abs(), lessThan(2.0));
      expect(tester.getTopLeft(detectFinder).dy, greaterThan(tester.getBottomLeft(saveFinder).dy));
      expect(tester.getTopLeft(deleteFinder).dy, greaterThan(tester.getBottomLeft(importFinder).dy));

      // La barra de reproducción (Slider) y etiqueta de tiempo no cruzan sobre la matriz 2x2.
      expect(tester.getTopRight(sliderFinder).dx, lessThanOrEqualTo(tester.getTopLeft(saveFinder).dx));
      expect(tester.getTopRight(timeFinder).dx, lessThanOrEqualTo(tester.getTopLeft(saveFinder).dx));

      // Ambos contenedores hijos comparten el mismo padre y no se solapan.
      final parentBox = find.byKey(const ValueKey('compas_transport_parent_container_1'));
      final playbackBox = find.byKey(const ValueKey('compas_playback_bar_container_1'));
      final matrixBox = find.byKey(const ValueKey('compas_action_matrix_container_1'));
      expect(parentBox, findsOneWidget);
      expect(find.descendant(of: parentBox, matching: playbackBox), findsOneWidget);
      expect(find.descendant(of: parentBox, matching: matrixBox), findsOneWidget);
      expect(tester.getTopRight(playbackBox).dx, lessThanOrEqualTo(tester.getTopLeft(matrixBox).dx));
    });

    testWidgets('botón de engranaje reemplaza pitch/velocidad inline y abre modal de ajustes', (tester) async {
      final container = await pumpGrid(tester);

      // En línea ya no se muestran los controles numéricos ni texto de pitch/velocidad.
      expect(find.text('-- (+0st)'), findsNothing);
      expect(find.text('1.00x'), findsNothing);

      final gearBtn = find.byKey(const ValueKey('compas_audio_settings_btn_1'));
      expect(gearBtn, findsOneWidget);

      await tester.tap(gearBtn);
      await tester.pumpAndSettle();

      // El modal se abre con controles grandes de tono y velocidad.
      expect(find.text('Tono y velocidad del audio'), findsOneWidget);
      expect(find.byKey(const ValueKey('compas_modal_pitch_label_1')), findsOneWidget);
      expect(find.byKey(const ValueKey('compas_modal_speed_label_1')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('compas_modal_pitch_inc_btn_1')));
      await tester.tap(find.byKey(const ValueKey('compas_modal_speed_inc_btn_1')));
      await tester.pumpAndSettle();

      final state = container.read(accordionSimulatorProvider);
      expect(state.audioPitchSemitones, equals(1));
      expect(state.audioPlaybackRate, equals(1.2));
      expect(find.text('+1st'), findsOneWidget);
      expect(find.text('1.20x'), findsWidgets);

      await tester.tap(find.text('Listo'));
      await tester.pumpAndSettle();
      expect(find.text('Tono y velocidad del audio'), findsNothing);
    });
  });
}
