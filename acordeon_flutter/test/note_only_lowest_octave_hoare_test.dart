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

  Key scaleToggleKey(int n) => ValueKey('scale_mode_toggle_$n');
  Key playModeToggleKey(int n) => ValueKey('free_chord_mode_toggle_$n');
  Key playModeNKey(int n) => ValueKey('free_chord_mode_n_$n');
  Key playModeAKey(int n) => ValueKey('free_chord_mode_a_$n');
  Key scaleOctaveKey(int n) => ValueKey('scale_octave_dropdown_$n');
  Key playKey(int n) => ValueKey('free_chord_play_btn_$n');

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

        // {Q}: solo la tónica grave. Con el fuelle en "Ambos", el MISMO botón
        // toca la tónica en Abre y en Cierra (misma nota grave), así que se
        // aceptan ambas direcciones del botón, pero ninguna otra nota.
        final tinted1 = tinted();
        expect(tinted1, isNotEmpty);
        expect(
          tinted1.map((b) => b.isChordPull ? b.pullMidi : b.pushMidi).toSet(),
          {expectedLowest},
          reason: 'Solo la tónica grave debe quedar teñida',
        );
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

  group('Barra de escala en el diapasón (toggle, octavas y resaltado)', () {
    Future<void> pumpGrid(WidgetTester tester, ProviderContainer container) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: MeasureGridWidget()),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('El toggle Nota/Acorde (N/A) está dentro de Play y el combo de octavas a su izquierda', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await pumpGrid(tester, container);

      // Los controles duplicados de Nota/Acorde ya no existen.
      expect(find.byKey(scaleToggleKey(1)), findsNothing);
      expect(find.byType(SegmentedButton<bool>), findsNothing);

      final octaves = find.byKey(scaleOctaveKey(1));
      final play = find.byKey(playKey(1));
      final modeToggle = find.byKey(playModeToggleKey(1));
      final modeN = find.byKey(playModeNKey(1));
      final modeA = find.byKey(playModeAKey(1));
      expect(octaves, findsOneWidget);
      expect(play, findsOneWidget);
      expect(modeToggle, findsOneWidget);
      expect(modeN, findsOneWidget);
      expect(modeA, findsOneWidget);

      // {Q}: combo de octavas a la izquierda de Play.
      expect(
        tester.getTopLeft(octaves).dx,
        lessThan(tester.getTopLeft(play).dx),
      );
      // {Q}: toggle N/A dentro de Play (arriba de Play).
      expect(
        tester.getTopLeft(modeToggle).dy,
        lessThan(tester.getTopLeft(play).dy),
      );
    });

    testWidgets('{P} Acorde C tocar N/A en Play {Q} Nota y viceversa', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await pumpGrid(tester, container);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      notifier.setFreeChordRoot(0);
      await tester.pumpAndSettle();

      expect(container.read(noteOnlyModeProvider), isFalse);
      expect(container.read(accordionSimulatorProvider).freeChordType, 'maj');

      // Tocar N activa Solo Nota y limpia la cualidad del acorde.
      await tester.tap(find.byKey(playModeNKey(1)));
      await tester.pumpAndSettle();

      expect(container.read(noteOnlyModeProvider), isTrue);
      expect(container.read(accordionSimulatorProvider).freeChordType, isEmpty);

      // Tocar A restaura modo Acorde ('maj').
      await tester.tap(find.byKey(playModeAKey(1)));
      await tester.pumpAndSettle();

      expect(container.read(noteOnlyModeProvider), isFalse);
      expect(container.read(accordionSimulatorProvider).freeChordType, 'maj');

      // Tocar el toggle completo alterna entre Nota y Acorde.
      await tester.tap(find.byKey(playModeToggleKey(1)));
      await tester.pumpAndSettle();
      expect(container.read(noteOnlyModeProvider), isTrue);

      await tester.tap(find.byKey(playModeToggleKey(1)));
      await tester.pumpAndSettle();
      expect(container.read(noteOnlyModeProvider), isFalse);
    });

    testWidgets('Banner muestra solo la tónica entre paréntesis en modo Nota y la tríada en Acorde', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: ActiveChordBannerWidget(
                accordionNumber: 1,
                showStructureSelector: false,
              ),
            ),
          ),
        ),
      );
      final notifier = container.read(accordionSimulatorProvider.notifier);
      notifier.setFreeChordRoot(0);
      await tester.pumpAndSettle();

      // En Acorde (Do mayor), el banner incluye las notas de la tríada.
      final bannerFinder = find.byKey(const ValueKey('diapason_chord_label_1'));
      final acordeText = tester.widget<Text>(bannerFinder).textSpan!.toPlainText();
      expect(acordeText, contains('Do'));
      expect(acordeText, contains('Mi'));
      expect(acordeText, contains('Sol'));

      // Al pasar a Solo Nota, el banner muestra solo Do (Do) sin Mi ni Sol.
      container.read(noteOnlyModeProvider.notifier).setNoteOnly(true);
      notifier.syncNoteOnlyMode(true);
      await tester.pumpAndSettle();

      final notaText = tester.widget<Text>(bannerFinder).textSpan!.toPlainText();
      expect(notaText, contains('(Do)'));
      expect(notaText, isNot(contains('Mi')));
      expect(notaText, isNot(contains('Sol')));
    });

    test('{P} tónica Sol {C} combo octavas {Q} valor acotado a [1, max]', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(accordionSimulatorProvider.notifier);

      notifier.setFreeChordRoot(7);
      final maxOct = notifier.getMaxScaleOctaves();
      expect(maxOct, greaterThanOrEqualTo(1));

      notifier.setScaleOctaveCount(1);
      expect(container.read(accordionSimulatorProvider).scaleOctaveCount, 1);

      notifier.setScaleOctaveCount(maxOct);
      expect(container.read(accordionSimulatorProvider).scaleOctaveCount, maxOct);

      // Fuera de rango se acota.
      notifier.setScaleOctaveCount(99);
      expect(
        container.read(accordionSimulatorProvider).scaleOctaveCount,
        lessThanOrEqualTo(maxOct),
      );
    });

    testWidgets(
      '{P} escala en Nota {Q} el botón solo se resalta: sin agrandar ni flecha',
      (tester) async {
        await pumpDiapason(tester);
        final container = ProviderScope.containerOf(
          tester.element(find.byType(DiapasonWidget)),
        );
        final notifier = container.read(accordionSimulatorProvider.notifier);

        notifier.setFreeChordRoot(0);
        notifier.syncNoteOnlyMode(true); // escala por nota
        await tester.pumpAndSettle();

        notifier.previewScaleNote(60, 0);
        await tester.pump();

        final state = container.read(accordionSimulatorProvider);
        expect(state.isPlayingScale, isTrue);

        final buttons = tester
            .widgetList<DiapasonButtonWidget>(find.byType(DiapasonButtonWidget))
            .toList();
        // {Q}: ningún botón queda en estado "presionado" (ese estado es el que
        // agranda el botón y pinta el texto con glow).
        expect(buttons.every((b) => !b.isPressed), isTrue);
        // Aun así, el botón de la nota tocada queda teñido (solo resaltado).
        expect(buttons.any((b) => b.isChordPull || b.isChordPush), isTrue);

        notifier.stopScaleSequence();
        await tester.pump();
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

    testWidgets('El pin está debajo del indicador de Voicings en cada diapasón', (tester) async {
      // Acordeón 1
      await pumpDiapason(tester);
      expect(find.byKey(const ValueKey('voicing_counter_1')), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(fixedKey(1))).dy,
        greaterThan(
          tester.getBottomLeft(find.byKey(const ValueKey('voicing_counter_1'))).dy,
        ),
      );

      // Acordeón 2 (mismo layout, clave propia)
      await pumpDiapason(tester, acc: 2);
      expect(find.byKey(fixedKey(2)), findsOneWidget);
      expect(find.byKey(fixedKey(1)), findsNothing);
      expect(
        tester.getTopLeft(find.byKey(fixedKey(2))).dy,
        greaterThan(
          tester.getBottomLeft(find.byKey(const ValueKey('voicing_counter_2'))).dy,
        ),
      );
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
