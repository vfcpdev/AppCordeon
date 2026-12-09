import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
import 'package:acordeon_flutter/presentation/widgets/active_chord_banner_widget.dart';
import 'package:acordeon_flutter/presentation/widgets/diapason_button_widget.dart';
import 'package:acordeon_flutter/presentation/widgets/diapason_widget.dart';
import 'package:acordeon_flutter/presentation/widgets/measure_grid_widget.dart';

/// Verifica los contratos del diapasón:
///
/// 1. Modo "Solo Nota": resalta una sola nota, la tónica, en su octava más grave.
/// 2. Botón "Fijar" (pin): vive en el diapasón, no en el Compás; es compacto
///    (solo el pin), gris desactivado y rojo activado.
void main() {
  int lowestRootMidi(AccordionSimulatorState state, int rootPc, {int accordion = 1}) {
    final treble = accordion == 1 ? state.trebleData1 : state.trebleData2;
    int? lowest;
    for (final buttons in treble.values) {
      for (final btn in buttons) {
        for (final midi in [btn.pull, btn.push]) {
          if (midi % 12 != rootPc) continue;
          if (lowest == null || midi < lowest) lowest = midi;
        }
      }
    }
    return lowest!;
  }

  /// MIDI que el botón teñido está tocando en la dirección resaltada.
  int tintedMidi(DiapasonButtonWidget b) =>
      b.isChordPull ? b.pullMidi : b.pushMidi;

  Key fixedKey(int n) => ValueKey(
    n == 1 ? 'free_chord_fixed_checkbox' : 'free_chord_fixed_checkbox_2',
  );

  Future<void> pumpDiapason(
    WidgetTester tester, {
    int acc = 1,
    ProviderContainer? container,
  }) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());
    final scope = ProviderScope(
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
    );
    await tester.pumpWidget(scope);
    await tester.pumpAndSettle();
  }

  group('Modo Solo Nota (Hoare)', () {
    test('{P} C {Q} syncNoteOnlyMode(Do): la tónica queda en la octava más grave', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(accordionSimulatorProvider.notifier);

      notifier.setFreeChordRoot(0); // Do Mayor
      notifier.setFreeChordType('maj');

      // {P}: la tónica existe en el diapasón.
      final state0 = container.read(accordionSimulatorProvider);
      expect(
        notifier.lowestScaleRootMidi(rootPc: 0, trebleData: state0.trebleData1),
        isNotNull,
      );

      // {C}: se selecciona la opción Nota.
      notifier.syncNoteOnlyMode(true);

      // {Q1}: no quedan cualidad, extensión ni bajo derivados del acorde.
      final state = container.read(accordionSimulatorProvider);
      expect(state.freeChordType, isEmpty);
      expect(state.freeChordFourth, isEmpty);
      expect(state.freeChordBass, isEmpty);
      expect(state.freeChordRoot, 0);

      // {Q2}: el botón resaltado es único y corresponde a la tónica más grave.
      final expectedLowest = lowestRootMidi(state, 0);
      final buttonId = notifier.noteOnlyPreviewButton(
        noteOnlyPreview: true,
        accordionNumber: 1,
      );
      expect(buttonId, isNotNull);
      expect(buttonId!.endsWith('_$expectedLowest'), isTrue);
      expect(int.parse(buttonId.split('_').last) % 12, 0);
    });

    test('{Q} determinista: alternar Nota → Acorde → Nota da el mismo botón', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(accordionSimulatorProvider.notifier);

      notifier.setFreeChordRoot(7); // Sol
      notifier.setFreeChordType('maj');

      notifier.syncNoteOnlyMode(true);
      final first = notifier.noteOnlyPreviewButton(
        noteOnlyPreview: true,
        accordionNumber: 1,
      );
      expect(first, isNotNull);

      // Releer el estado no debe cambiar el botón resaltado.
      expect(
        notifier.noteOnlyPreviewButton(
          noteOnlyPreview: true,
          accordionNumber: 1,
        ),
        first,
      );

      // Re-editar la cualidad en Solo Nota mantiene la misma nota grave.
      notifier.syncNoteOnlyMode(false);
      notifier.setFreeChordType('min');
      notifier.syncNoteOnlyMode(true);
      expect(
        notifier.noteOnlyPreviewButton(
          noteOnlyPreview: true,
          accordionNumber: 1,
        ),
        first,
      );

      // Volver a Acorde y regresar a Nota: mismo botón.
      notifier.syncNoteOnlyMode(false);
      expect(
        container.read(accordionSimulatorProvider).freeChordType,
        isNotEmpty,
      );
      notifier.syncNoteOnlyMode(true);
      expect(
        notifier.noteOnlyPreviewButton(
          noteOnlyPreview: true,
          accordionNumber: 1,
        ),
        first,
      );
    });

    test('{Q} 6 tónicas distintas: botón único en octava grave; sin tónica → null', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(accordionSimulatorProvider.notifier);

      for (final rootPc in [0, 2, 3, 5, 7, 9]) {
        notifier.setFreeChordRoot(rootPc);
        notifier.setFreeChordType('maj');
        notifier.syncNoteOnlyMode(true);

        final expected = lowestRootMidi(
          container.read(accordionSimulatorProvider),
          rootPc,
        );
        final buttonId = notifier.noteOnlyPreviewButton(
          noteOnlyPreview: true,
          accordionNumber: 1,
        );
        expect(buttonId, isNotNull, reason: 'La tónica $rootPc debe tener botón');

        final midi = int.parse(buttonId!.split('_').last);
        expect(midi, expected, reason: 'Tónica $rootPc en su octava más grave');
        expect(midi % 12, rootPc);

        // Sin tónica no hay resaltado incoherente.
        notifier.setFreeChordRoot(rootPc); // desactiva la tónica
        expect(
          notifier.noteOnlyPreviewButton(
            noteOnlyPreview: true,
            accordionNumber: 1,
          ),
          isNull,
        );
      }
    });

    testWidgets(
      '{P} C seleccionar Nota {Q: un botón teñido, la tónica grave, estable al repintar}',
      (tester) async {
        await pumpDiapason(tester);
        final container = ProviderScope.containerOf(
          tester.element(find.byType(DiapasonWidget)),
        );
        final notifier = container.read(accordionSimulatorProvider.notifier);

        notifier.setFreeChordRoot(2); // Re (Mayor por defecto)
        await tester.pumpAndSettle();

        List<DiapasonButtonWidget> tinted() => tester
            .widgetList<DiapasonButtonWidget>(find.byType(DiapasonButtonWidget))
            .where((b) => b.isChordPull || b.isChordPush)
            .toList();

        // En Acorde se resaltan las clases de altura de la tríada (Re - Fa# - La)
        // en todas las octavas disponibles de la afinación.
        expect(
          tinted().map((b) => tintedMidi(b) % 12).toSet(),
          containsAll([2, 6, 9]),
        );

        // {C}: activar Nota (mismo estado que fija el SegmentedButton del banner).
        container.read(noteOnlyModeProvider.notifier).setNoteOnly(true);
        notifier.syncNoteOnlyMode(true);
        await tester.pumpAndSettle();

        final expectedLowest = lowestRootMidi(
          container.read(accordionSimulatorProvider),
          2,
        );

        // {Q}: solo la tónica grave.
        final tinted1 = tinted();
        expect(tinted1.map(tintedMidi).toSet(), {expectedLowest});
        expect(expectedLowest % 12, 2);

        // {Q}: repintar no cambia el resultado.
        await tester.pump();
        await tester.pumpAndSettle();
        expect(tinted().map(tintedMidi).toSet(), tinted1.map(tintedMidi).toSet());

        // Volver a Acorde restaura el resaltado armónico completo.
        container.read(noteOnlyModeProvider.notifier).setNoteOnly(false);
        notifier.syncNoteOnlyMode(false);
        await tester.pumpAndSettle();
        expect(tinted().length, greaterThan(1));
      },
    );
  });

  group('Botón Fijar movido al diapasón (pin compacto)', () {
    testWidgets('El pin existe en el diapasón y ya no está en el Compás', (tester) async {
      // El Compás (MeasureGridWidget) no debe contener el botón Fijar.
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());
      final gridContainer = ProviderContainer();
      addTearDown(gridContainer.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: gridContainer,
          child: const MaterialApp(
            home: Scaffold(body: MeasureGridWidget()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(fixedKey(1)), findsNothing);
      expect(find.byKey(fixedKey(2)), findsNothing);
      expect(find.text('Fijo'), findsNothing);

      // El diapasón sí tiene el pin.
      await pumpDiapason(tester);
      expect(find.byKey(fixedKey(1)), findsOneWidget);
    });

    testWidgets('{P: desactivado} C tocar pin {Q: state fijo = true y pin gris→rojo}', (tester) async {
      await pumpDiapason(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiapasonWidget)),
      );
      final notifier = container.read(accordionSimulatorProvider.notifier);

      expect(container.read(accordionSimulatorProvider).isFreeChordFixedFor(1), isFalse);

      final iconBefore = tester.widget<FaIcon>(
        find.descendant(
          of: find.byKey(fixedKey(1)),
          matching: find.byType(FaIcon),
        ),
      );
      expect(iconBefore.color, const Color(0xFF94A3B8)); // gris desactivado

      await tester.tap(find.byKey(fixedKey(1)));
      await tester.pump();

      expect(container.read(accordionSimulatorProvider).isFreeChordFixedFor(1), isTrue);

      final iconAfter = tester.widget<FaIcon>(
        find.descendant(
          of: find.byKey(fixedKey(1)),
          matching: find.byType(FaIcon),
        ),
      );
      expect(iconAfter.color, const Color(0xFFDC2626)); // rojo activado

      // Limpieza: apagar el fijo para no dejar timers activos.
      notifier.toggleFreeChordFixed(accordionNumber: 1);
      await tester.pump();
    });

    testWidgets('El pin es compacto: solo el icono, sin el texto "Fijo"', (tester) async {
      await pumpDiapason(tester);
      final pinFinder = find.byKey(fixedKey(1));
      expect(pinFinder, findsOneWidget);

      expect(
        find.descendant(of: pinFinder, matching: find.byType(FaIcon)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: pinFinder, matching: find.text('Fijo')),
        findsNothing,
      );

      // Tamaño menor que los botones de acción de la barra (padding + icono ≈ 30px).
      final size = tester.getSize(pinFinder);
      expect(size.width, lessThanOrEqualTo(24.0));
      expect(size.height, lessThanOrEqualTo(24.0));
    });

    test('{P} toggleFreeChordFixed en A2 es independiente del A1 {Q}', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(accordionSimulatorProvider.notifier);

      notifier.toggleFreeChordFixed(accordionNumber: 2);
      final state = container.read(accordionSimulatorProvider);
      expect(state.isFreeChordFixedFor(2), isTrue);
      expect(state.isFreeChordFixedFor(1), isFalse);

      notifier.toggleFreeChordFixed(accordionNumber: 2);
      expect(
        container.read(accordionSimulatorProvider).isFreeChordFixedFor(2),
        isFalse,
      );
    });
  });
}
