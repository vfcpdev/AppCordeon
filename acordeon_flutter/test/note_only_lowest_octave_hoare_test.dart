import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
import 'package:acordeon_flutter/presentation/widgets/active_chord_banner_widget.dart';
import 'package:acordeon_flutter/presentation/widgets/diapason_button_widget.dart';
import 'package:acordeon_flutter/presentation/widgets/diapason_widget.dart';

/// Verifica el contrato del modo "Solo Nota":
///
/// Tripla de Hoare {P} C {Q}
/// - {P}: existe una tónica seleccionada (`freeChordRoot >= 0`) en el diapasón.
/// - {C}: el usuario selecciona la opción "Nota" en el banner (`syncNoteOnlyMode`).
/// - {Q}: el diapasón resalta **una sola** nota, la tónica, en su **octava más
///   grave** disponible, y el resultado es determinista (se repite igual al
///   alternar Nota → Acorde → Nota y al repintar el widget).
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

  test('{P} C {Q} syncNoteOnlyMode(Do): la tónica queda en la octava más grave', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(accordionSimulatorProvider.notifier);

    notifier.setFreeChordRoot(0); // Do Mayor
    notifier.setFreeChordType('maj');

    // {P}: la tónica existe en el diapasón.
    final state0 = container.read(accordionSimulatorProvider);
    expect(
      notifier.lowestScaleRootMidi(
        rootPc: 0,
        trebleData: state0.trebleData1,
      ),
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

  test('{Q} determinista: alternar Nota → Acorde → Nota da el mismo botón (sin incoherencia)', () {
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

    // Repintar / releer el estado no debe cambiar el botón resaltado.
    final repeated = notifier.noteOnlyPreviewButton(
      noteOnlyPreview: true,
      accordionNumber: 1,
    );
    expect(repeated, first);

    // Cambiar la digitura/cualidad en Solo Nota (vuelve a limpiar) mantiene la
    // misma nota de la escala.
    notifier.syncNoteOnlyMode(false);
    notifier.setFreeChordType('min');
    notifier.syncNoteOnlyMode(true);
    final whileEdited = notifier.noteOnlyPreviewButton(
      noteOnlyPreview: true,
      accordionNumber: 1,
    );
    expect(whileEdited, first);

    // Volver a Acorde restaura la cualidad y, al regresar a Nota, el mismo botón.
    notifier.setFreeChordFourth('dom7');
    notifier.syncNoteOnlyMode(false);
    expect(container.read(accordionSimulatorProvider).freeChordType, isNotEmpty);
    notifier.syncNoteOnlyMode(true);
    final again = notifier.noteOnlyPreviewButton(
      noteOnlyPreview: true,
      accordionNumber: 1,
    );
    expect(again, first);
  });

  test('{Q} determinista entre repeticiones: 6 tónicas distintas, botón único de octava grave', () {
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
      expect(
        buttonId,
        isNotNull,
        reason: 'La tónica $rootPc debe tener botón en el diapasón',
      );

      // {Q}: el MIDI del botón es exactamente la tónica más grave, no otra
      // octava; el resultardo no depende de repintar el widget.
      final midi = int.parse(buttonId!.split('_').last);
      expect(midi, expected, reason: 'Tónica $rootPc debe resaltarse en su octava más grave');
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
    '{P⊆ estado tónico} C seleccionar Nota {Q: exactamente un botón teñido, la tónica grave, sin repintado incoherente}',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => DiapasonWidget(
                  currentTuning: ref.watch(
                    accordionSimulatorProvider.select((s) => s.tuning1),
                  ),
                  onTuningChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiapasonWidget)),
      );
      final notifier = container.read(accordionSimulatorProvider.notifier);

      notifier.setFreeChordRoot(2); // Re (Mayor por defecto)
      await tester.pumpAndSettle();

      // En modo Acorde se tiñen varias posiciones de la tríada (Re - Fa# - La).
      final chordButtonsBefore = tester
          .widgetList<DiapasonButtonWidget>(find.byType(DiapasonButtonWidget))
          .where((b) => b.isChordPull || b.isChordPush)
          .toList();
      expect(chordButtonsBefore.length, greaterThan(1));

      // {C}: activar el modo Nota (mismo estado que fija el SegmentedButton del banner).
      container.read(noteOnlyModeProvider.notifier).setNoteOnly(true);
      notifier.syncNoteOnlyMode(true);
      await tester.pumpAndSettle();

      final expectedLowest = lowestRootMidi(
        container.read(accordionSimulatorProvider),
        2,
      );
      List<DiapasonButtonWidget> tinted() => tester
          .widgetList<DiapasonButtonWidget>(find.byType(DiapasonButtonWidget))
          .where((b) => b.isChordPull || b.isChordPush)
          .toList();

      // {Q}: un único botón teñido, siempre la tónica en la octava más grave.
      // (Algunas posiciones comparten el mismo MIDI: el botón es el mismo.)
      final tinted1 = tinted();
      expect(
        tinted1.map(tintedMidi).toSet(),
        {expectedLowest},
        reason: 'Solo debe resaltarse la primera nota de la escala, en su octava grave',
      );
      expect(expectedLowest % 12, 2);

      // {Q}: repintar/releer el estado no cambia el botón (evita la incoherencia).
      await tester.pump();
      await tester.pumpAndSettle();
      final tinted2 = tinted();
      expect(tinted2.map(tintedMidi).toSet(), tinted1.map(tintedMidi).toSet());

      // Volver a Acorde restaura el resaltado armónico completo.
      container.read(noteOnlyModeProvider.notifier).setNoteOnly(false);
      notifier.syncNoteOnlyMode(false);
      await tester.pumpAndSettle();
      expect(tinted().length, greaterThan(1));
    },
  );
}
