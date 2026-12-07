import 'package:acordeon_flutter/core/audio/audio_engine_bridge.dart';
import 'package:acordeon_flutter/core/constants/enums.dart';
import 'package:acordeon_flutter/core/di/providers.dart';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
import 'package:acordeon_flutter/presentation/widgets/active_chord_banner_widget.dart';
import 'package:acordeon_flutter/presentation/widgets/tonic_notes_matrix_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SpyAudioEngine implements AudioEngine {
  final List<int> notesOn = [];
  final List<int> notesOff = [];

  @override
  Future<void> init({double sampleRate = 44100.0}) async {}

  @override
  void allNotesOff() {}

  @override
  void playPercussiveClick({bool isDownbeat = true, double volume = 0.8}) {}

  @override
  void setVolume(double volume) {}

  @override
  void noteOn(int midiNote, {double velocity = 0.8}) {
    notesOn.add(midiNote);
  }

  @override
  void noteOff(int midiNote) {
    notesOff.add(midiNote);
  }
}

void main() {
  test('Tras activo proyecta botones de A1 en A2 y detecta el acorde resultante (Do en 5L -> La en Rey Vallenato)', () {
    SharedPreferences.setMockInitialValues({});
    final spy = _SpyAudioEngine();
    final container = ProviderContainer(
      overrides: [audioEngineProvider.overrideWithValue(spy)],
    );
    addTearDown(container.dispose);

    final notifier = container.read(accordionSimulatorProvider.notifier);
    // A1 = Cinco Letras (offset 0), A2 = Rey Vallenato (offset -3)
    notifier.setFreeChordRoot(0); // Do Mayor en A1

    expect(container.read(accordionSimulatorProvider).isTransposeA2Active, isFalse);

    notifier.toggleTransposeA2();
    expect(container.read(accordionSimulatorProvider).isTransposeA2Active, isTrue);

    final v1 = container.read(activeCompasVoicingProvider(1));
    final v2 = container.read(activeCompasVoicingProvider(2));
    expect(v1, isNotNull);
    expect(v2?.buttonIds, v1?.buttonIds);
    expect(v2?.bellows, v1?.bellows);

    final detectedA2 = container.read(transposedA2ChordResultProvider);
    expect(detectedA2, isNotNull);
    // Do (0) transpuesto -3 semitonos en Rey Vallenato = La (9) Mayor
    expect(detectedA2!.rootPitchClass, 9);
  });

  test('Play, ARP y Fijo son independientes entre Diapasón 1 y Diapasón 2', () async {
    SharedPreferences.setMockInitialValues({});
    final spy = _SpyAudioEngine();
    final container = ProviderContainer(
      overrides: [audioEngineProvider.overrideWithValue(spy)],
    );
    addTearDown(container.dispose);

    final notifier = container.read(accordionSimulatorProvider.notifier);
    notifier.setFreeChordRoot(0); // Do

    // A2 cambia a ARP y Fijo sin afectar a A1
    final arpA2 = notifier.arpeggioFreeChord(accordionNumber: 2);
    notifier.toggleFreeChordFixed(accordionNumber: 2);

    var state = container.read(accordionSimulatorProvider);
    expect(state.freeChordMode, 'harmonic');
    expect(state.isFreeChordFixed, isFalse);
    expect(state.freeChordMode2, 'melodic');
    expect(state.isFreeChordFixed2, isTrue);

    // A1 ejecuta Play sin alterar A2
    notifier.playFreeChord(accordionNumber: 1);
    state = container.read(accordionSimulatorProvider);
    expect(state.freeChordMode, 'harmonic');
    expect(state.freeChordMode2, 'melodic');

    notifier.toggleFreeChordFixed(accordionNumber: 2);
    await arpA2;
  });

  testWidgets('ActiveChordBannerWidget del Diapasón 2 muestra el acorde transpuesto y sus notas al activar Tras', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final spy = _SpyAudioEngine();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [audioEngineProvider.overrideWithValue(spy)],
        child: const MaterialApp(
          home: Scaffold(
            body: ActiveChordBannerWidget(
              accordionNumber: 2,
              showStructureSelector: true,
              labelKey: ValueKey('diapason_chord_label_2'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final element = tester.element(find.byType(ActiveChordBannerWidget));
    final container = ProviderScope.containerOf(element);
    final notifier = container.read(accordionSimulatorProvider.notifier);

    // A1 = Cinco Letras (Do Mayor), A2 = Rey Vallenato (-3 semitonos -> La Mayor)
    notifier.setFreeChordRoot(0);
    await tester.pumpAndSettle();

    // Sin Tras: muestra el acorde base (Do)
    final labelFinder = find.byKey(const ValueKey('diapason_chord_label_2'));
    expect(labelFinder, findsOneWidget);
    var richText = tester.widget<Text>(labelFinder).textSpan!.toPlainText();
    expect(richText, contains('Do'));

    // Al activar Tras: debe actualizarse a La (La - Do# - Mi)
    notifier.toggleTransposeA2();
    await tester.pumpAndSettle();

    richText = tester.widget<Text>(labelFinder).textSpan!.toPlainText();
    expect(richText, contains('La'));
    expect(richText, contains('Do#'));
    expect(richText, contains('Mi'));
  });

  testWidgets('TonicNotesMatrixWidget del Acordeón 2 actualiza su etiqueta al activar Tras', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final spy = _SpyAudioEngine();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [audioEngineProvider.overrideWithValue(spy)],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TonicNotesMatrixWidget(accordionNumber: 2),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final element = tester.element(find.byType(TonicNotesMatrixWidget));
    final container = ProviderScope.containerOf(element);
    final notifier = container.read(accordionSimulatorProvider.notifier);

    notifier.setFreeChordRoot(0);
    await tester.pumpAndSettle();

    final bannerFinder = find.byKey(const ValueKey('tonic_chord_header_banner_2'));
    expect(bannerFinder, findsOneWidget);
    expect(tester.widget<Text>(bannerFinder).textSpan!.toPlainText(), contains('Do'));

    notifier.toggleTransposeA2();
    await tester.pumpAndSettle();

    final updatedText = tester.widget<Text>(bannerFinder).textSpan!.toPlainText();
    expect(updatedText, contains('La'));
    expect(updatedText, contains('Do#'));
    expect(updatedText, contains('Mi'));
  });

  test('Ind es mutuamente excluyente con Tras y permite acordes independientes en A1 y A2', () {
    SharedPreferences.setMockInitialValues({});
    final spy = _SpyAudioEngine();
    final container = ProviderContainer(
      overrides: [audioEngineProvider.overrideWithValue(spy)],
    );
    addTearDown(container.dispose);

    final notifier = container.read(accordionSimulatorProvider.notifier);
    // A1 construye Do Mayor (0)
    notifier.setFreeChordRoot(0);
    // Activar Tras y luego Ind: Ind debe desactivar Tras y heredar Do si A2 estaba vacío
    notifier.toggleTransposeA2();
    expect(container.read(accordionSimulatorProvider).isTransposeA2Active, isTrue);

    notifier.toggleIndependentA2();
    var state = container.read(accordionSimulatorProvider);
    expect(state.isIndependentA2Active, isTrue);
    expect(state.isTransposeA2Active, isFalse);
    expect(state.freeChord2.root, 0);

    // En modo Ind, cambiar A2 a Sol menor (root 7, min) no altera A1 (Do Mayor)
    notifier.setFreeChordRoot(7, accordionNumber: 2);
    notifier.setFreeChordType('min', accordionNumber: 2);

    state = container.read(accordionSimulatorProvider);
    expect(state.freeChord.root, 0);
    expect(state.freeChord.type, 'maj');
    expect(state.freeChord2.root, 7);
    expect(state.freeChord2.type, 'min');

    // Pitch classes independientes por diapasón
    expect(container.read(activeChordPitchClassesProvider(1)), {0, 4, 7});
    expect(container.read(activeChordPitchClassesProvider(2)), {7, 10, 2});

    // Reproducir en A2 toca las notas de Sol menor, no de Do Mayor
    spy.notesOn.clear();
    notifier.playFreeChord(accordionNumber: 2);
    expect(spy.notesOn.map((m) => m % 12).toSet(), {7, 10, 2});
  });

  testWidgets('TonicNotesMatrixWidget del Acordeón 2 edita su propio acorde en modo Ind sin alterar A1', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final spy = _SpyAudioEngine();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [audioEngineProvider.overrideWithValue(spy)],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TonicNotesMatrixWidget(accordionNumber: 2),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final element = tester.element(find.byType(TonicNotesMatrixWidget));
    final container = ProviderScope.containerOf(element);
    final notifier = container.read(accordionSimulatorProvider.notifier);

    notifier.setFreeChordRoot(0); // Do Mayor en A1
    notifier.toggleIndependentA2();
    await tester.pumpAndSettle();

    // Tocar Fa (5) en la matriz de tónicas del Acordeón 2
    await tester.tap(find.byKey(const ValueKey('tonic_matrix_btn_5')));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    final state = container.read(accordionSimulatorProvider);
    expect(state.freeChord.root, 0); // A1 sigue en Do
    expect(state.freeChord2.root, 5); // A2 cambió a Fa

    final bannerText = tester
        .widget<Text>(find.byKey(const ValueKey('tonic_chord_header_banner_2')))
        .textSpan!
        .toPlainText();
    expect(bannerText, contains('Fa'));
    expect(bannerText, contains('La'));
    expect(bannerText, contains('Do'));
  });
}
