import 'package:acordeon_flutter/core/audio/audio_engine_bridge.dart';
import 'package:acordeon_flutter/core/constants/enums.dart';
import 'package:acordeon_flutter/core/di/providers.dart';
import 'package:acordeon_flutter/domain/models/accordion_data.dart';
import 'package:acordeon_flutter/domain/models/tuning.dart';
import 'package:acordeon_flutter/domain/theory/second_voice_engine.dart';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
import 'package:acordeon_flutter/presentation/widgets/second_voice_panel.dart';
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
  void noteOn(int midiNote, {double velocity = 0.8}) => notesOn.add(midiNote);

  @override
  void noteOff(int midiNote) => notesOff.add(midiNote);
}

void main() {
  test('Tabla de mapeo de referencia en Mib Mayor (+3a y -6a)', () {
    // Escala Mib Mayor: Mib(3), Fa(5), Sol(7), Lab(8), Sib(10), Do(0), Re(2)
    const keyEb = 3;
    const expectedThirds = {
      63: 67, // Mib4 -> Sol4
      65: 68, // Fa4  -> Lab4
      67: 70, // Sol4 -> Sib4
      68: 72, // Lab4 -> Do5
      70: 74, // Sib4 -> Re5
      72: 75, // Do5  -> Mib5
      74: 77, // Re5  -> Fa5
    };

    for (final entry in expectedThirds.entries) {
      expect(
        SecondVoiceEngine.computeTargetMidi(
          sourceMidi: entry.key,
          keyRootPc: keyEb,
          intervalMode: SecondVoiceIntervalMode.thirdAbove,
        ),
        entry.value,
      );
      expect(
        SecondVoiceEngine.computeTargetMidi(
          sourceMidi: entry.key,
          keyRootPc: keyEb,
          intervalMode: SecondVoiceIntervalMode.sixthBelow,
        ),
        entry.value - 12,
      );
    }
  });

  test('Misma afinacion (Cinco Letras): cerrando elige boton inferior inmediato y matchBellows vs preferSameRow', () {
    final treble5L = AccordionData.getTransposedTreble(0);
    // Hilera medio (Mib): B3 cerrando es Mib4 (63), B4 cerrando es Sol4 (67)
    final row2 = treble5L['row2']!;
    final b3 = row2.firstWhere((b) => b.btnIndex == 3);
    expect(b3.push, 63);

    final resSameRowPush = SecondVoiceEngine.resolve(
      sourceButton: b3,
      sourceBellows: BellowsMode.push,
      sourceMidi: b3.push,
      trebleData2: treble5L,
      keyRootPc: 3, // Mib Mayor
      intervalMode: SecondVoiceIntervalMode.thirdAbove,
      bellowsPreference: SecondVoiceBellowsPreference.matchBellows,
      sameTuning: true,
    );
    expect(resSameRowPush, isNotNull);
    expect(resSameRowPush!.targetMidi, 67);
    expect(resSameRowPush.targetButton.rowKey, 'row2');
    expect(resSameRowPush.targetButton.btnIndex, 4);
    expect(resSameRowPush.targetBellows, BellowsMode.push);
    expect(resSameRowPush.bellowsInverted, isFalse);

    // Sib4 (70) cerrando en row2 (B5): 3ra es Re5 (74), que en row2 solo está abriendo,
    // mientras que en row1 (B5) o row3 está cerrando.
    final b5 = row2.firstWhere((b) => b.btnIndex == 5);
    expect(b5.push, 70);

    final resMatchBellows = SecondVoiceEngine.resolve(
      sourceButton: b5,
      sourceBellows: BellowsMode.push,
      sourceMidi: b5.push,
      trebleData2: treble5L,
      keyRootPc: 3,
      intervalMode: SecondVoiceIntervalMode.thirdAbove,
      bellowsPreference: SecondVoiceBellowsPreference.matchBellows,
      sameTuning: true,
    );
    expect(resMatchBellows, isNotNull);
    expect(resMatchBellows!.targetMidi, 74);
    expect(resMatchBellows.targetBellows, BellowsMode.push);
    expect(resMatchBellows.bellowsInverted, isFalse);

    final resPreferRow = SecondVoiceEngine.resolve(
      sourceButton: b5,
      sourceBellows: BellowsMode.push,
      sourceMidi: b5.push,
      trebleData2: treble5L,
      keyRootPc: 3,
      intervalMode: SecondVoiceIntervalMode.thirdAbove,
      bellowsPreference: SecondVoiceBellowsPreference.preferSameRow,
      sameTuning: true,
    );
    expect(resPreferRow, isNotNull);
    expect(resPreferRow!.targetMidi, 74);
    expect(resPreferRow.targetButton.rowKey, 'row2');
    expect(resPreferRow.bellowsInverted, isTrue);
  });

  test('Afinaciones distintas (5L Sib-Mib-Lab vs Brillante Si-Mi-La): resuelve por MIDI real', () {
    final treble5L = AccordionData.getTransposedTreble(0);
    final trebleSiMiLa = AccordionData.getTransposedTreble(1); // +1 semitono

    final b3 = treble5L['row2']!.firstWhere((b) => b.btnIndex == 3); // Mib4 = 63
    final res = SecondVoiceEngine.resolve(
      sourceButton: b3,
      sourceBellows: BellowsMode.push,
      sourceMidi: b3.push,
      trebleData2: trebleSiMiLa,
      keyRootPc: 3, // Mib Mayor
      intervalMode: SecondVoiceIntervalMode.thirdAbove,
      bellowsPreference: SecondVoiceBellowsPreference.matchBellows,
      sameTuning: false,
    );
    expect(res, isNotNull);
    // Sol4 = 67 debe coincidir exactamente en MIDI real dentro de Si-Mi-La
    expect(res!.targetMidi, 67);
    final actualMidi = res.targetBellows == BellowsMode.push
        ? res.targetButton.push
        : res.targetButton.pull;
    expect(actualMidi, 67);
  });

  test('AccordionController: 2da Voz activa Diapason 2, es excluyente y dispara nota armonica al pulsar D1', () {
    SharedPreferences.setMockInitialValues({});
    final spy = _SpyAudioEngine();
    final container = ProviderContainer(
      overrides: [audioEngineProvider.overrideWithValue(spy)],
    );
    addTearDown(container.dispose);

    final notifier = container.read(accordionSimulatorProvider.notifier);
    const siMiLa = TuningDefinition(
      id: 'si_mi_la',
      name: 'Brillante (B - E - A)',
      rowsDescription: 'Si - Mi - La',
      offset: 1,
      preferFlats: false,
    );
    notifier.setTuning(1, TuningRegistry.defaultTunings.first);
    notifier.setTuning(2, siMiLa);
    // Sin Sincronizar Audios no permite activar 2da Voz
    expect(notifier.toggleSecondVoice(), isFalse);
    expect(container.read(accordionSimulatorProvider).isSecondVoiceActive, isFalse);

    notifier.toggleDualAudioSync();
    expect(notifier.toggleSecondVoice(), isTrue);

    var state = container.read(accordionSimulatorProvider);
    expect(state.isSecondVoiceActive, isTrue);
    expect(state.showDiapason2, isTrue);
    expect(state.isTransposeA2Active, isFalse);
    expect(state.isIndependentA2Active, isFalse);

    // Fijar escala Mib Mayor (3) y fuelle cerrando (push) en A1
    notifier.setSecondVoiceKeyRoot(3);
    notifier.setBellows(1, BellowsMode.push);

    final b3 = state.trebleData1['row2']!.firstWhere((b) => b.btnIndex == 3);
    spy.notesOn.clear();
    notifier.pressButton(b3.id, b3.push, accordionNumber: 1);

    state = container.read(accordionSimulatorProvider);
    expect(state.activeSecondVoice, isNotNull);
    expect(state.activeSecondVoice!.sourceMidi, 63); // Mib4
    expect(state.activeSecondVoice!.targetMidi, 67); // Sol4
    final targetBtnId = state.activeSecondVoice!.targetButton.id;
    expect(
      state.activeButtons.contains('a2_$targetBtnId'),
      isTrue,
    );
    expect(spy.notesOn, containsAll([63, 67]));

    notifier.releaseButton(b3.id, b3.push, accordionNumber: 1);
    state = container.read(accordionSimulatorProvider);
    expect(
      state.activeButtons.contains('a2_$targetBtnId'),
      isFalse,
    );
    expect(state.activeSecondVoice, isNull);
    expect(spy.notesOff, containsAll([63, 67]));
  });

  test('Polifonia y recalculo en vivo al cambiar intervalo, fuelle o escala', () {
    SharedPreferences.setMockInitialValues({});
    final spy = _SpyAudioEngine();
    final container = ProviderContainer(
      overrides: [audioEngineProvider.overrideWithValue(spy)],
    );
    addTearDown(container.dispose);

    final notifier = container.read(accordionSimulatorProvider.notifier);
    notifier.toggleDualAudioSync();
    notifier.toggleSecondVoice();
    notifier.setSecondVoiceKeyRoot(3); // Mib Mayor
    notifier.setBellows(1, BellowsMode.push);

    final row2 = container.read(accordionSimulatorProvider).trebleData1['row2']!;
    final b3 = row2.firstWhere((b) => b.btnIndex == 3); // Mib4 (63) -> Sol4 (67)
    final b4 = row2.firstWhere((b) => b.btnIndex == 4); // Sol4 (67) -> Sib4 (70)

    notifier.pressButton(b3.id, b3.push, accordionNumber: 1);
    notifier.pressButton(b4.id, b4.push, accordionNumber: 1);

    var state = container.read(accordionSimulatorProvider);
    expect(state.activeSecondVoices.length, 2);

    // Cambiar en vivo a Sexta Inferior (-6a): debe recalcular ambos botones activos
    notifier.setSecondVoiceIntervalMode(SecondVoiceIntervalMode.sixthBelow);
    state = container.read(accordionSimulatorProvider);
    expect(state.activeSecondVoices[b3.id]!.targetMidi, 55); // Sol3
    final b4TargetMidi = state.activeSecondVoices[b4.id]!.targetMidi;
    expect(b4TargetMidi % 12, 10); // Sib

    // Soltar el primer botón (b3) mantiene b4 activo y libera solo b3
    spy.notesOff.clear();
    notifier.releaseButton(b3.id, b3.push, accordionNumber: 1);
    state = container.read(accordionSimulatorProvider);
    expect(state.activeSecondVoices.length, 1);
    expect(state.activeSecondVoices.containsKey(b4.id), isTrue);
    expect(spy.notesOff, contains(55));
    expect(spy.notesOff, isNot(contains(b4TargetMidi)));
  });

  testWidgets('SecondVoicePanel es no modal y su boton (i) abre la ventana modal explicativa', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final spy = _SpyAudioEngine();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [audioEngineProvider.overrideWithValue(spy)],
        child: MaterialApp(
          home: Scaffold(
            body: SecondVoicePanel(
              onClose: () {},
              onDragDelta: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('second_voice_panel')), findsOneWidget);
    expect(find.byKey(const ValueKey('second_voice_info_btn')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('second_voice_info_btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('second_voice_info_modal')), findsOneWidget);
    expect(find.text('¿Cómo se calcula la Segunda Voz?'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('second_voice_info_close_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('second_voice_info_modal')), findsNothing);
  });
}
