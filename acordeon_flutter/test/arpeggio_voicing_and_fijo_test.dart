import 'package:acordeon_flutter/core/audio/audio_engine_bridge.dart';
import 'package:acordeon_flutter/core/constants/enums.dart';
import 'package:acordeon_flutter/core/di/providers.dart';
import 'package:acordeon_flutter/domain/models/diapason_state.dart';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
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
  test(
    'el modo de fuelle se aplica por acordeón y restaura el fuelle original',
    () async {
      SharedPreferences.setMockInitialValues({});
      final spy = _SpyAudioEngine();
      final container = ProviderContainer(
        overrides: [audioEngineProvider.overrideWithValue(spy)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      notifier.setAccordionSyncMode(AccordionSyncMode.independencia);
      notifier.setFreeChordRoot(0);
      notifier.setBellows(1, BellowsMode.push);
      notifier.setBellows(2, BellowsMode.pull);
      notifier.setArpeggioBellowsMode(1, ArpeggioBellowsMode.opening);
      notifier.setArpeggioBellowsMode(2, ArpeggioBellowsMode.closing);

      final openingNotes = container
          .read(accordionSimulatorProvider)
          .trebleData1
          .values
          .expand((row) => row)
          .map((button) => button.pull)
          .toSet();

      expect(await notifier.arpeggioFreeChord(), ArpeggioPlaybackResult.played);
      expect(spy.notesOn, isNotEmpty);
      expect(spy.notesOn, everyElement(isIn(openingNotes)));

      spy.notesOn.clear();
      notifier.setFreeChordRoot(0, accordionNumber: 2);
      notifier.setBellows(2, BellowsMode.pull);
      final closingNotes = container
          .read(accordionSimulatorProvider)
          .trebleData2
          .values
          .expand((row) => row)
          .map((button) => button.push)
          .toSet();
      expect(
        await notifier.arpeggioFreeChord(accordionNumber: 2),
        ArpeggioPlaybackResult.played,
      );
      expect(spy.notesOn, isNotEmpty);
      expect(spy.notesOn, everyElement(isIn(closingNotes)));

      final state = container.read(accordionSimulatorProvider);
      expect(state.bellows1, BellowsMode.push);
      expect(state.bellows2, BellowsMode.pull);
      expect(state.panel1.arpeggioBellowsMode, ArpeggioBellowsMode.opening);
      expect(state.panel2.arpeggioBellowsMode, ArpeggioBellowsMode.closing);
    },
  );

  test('Libre elige digitación sin depender del fuelle inicial', () async {
    SharedPreferences.setMockInitialValues({});
    final spy = _SpyAudioEngine();
    final container = ProviderContainer(
      overrides: [audioEngineProvider.overrideWithValue(spy)],
    );
    addTearDown(container.dispose);

    final notifier = container.read(accordionSimulatorProvider.notifier);
    notifier.setFreeChordRoot(0);
    notifier.setArpeggioBellowsMode(1, ArpeggioBellowsMode.anyDirection);
    notifier.setBellows(1, BellowsMode.push);
    await notifier.arpeggioFreeChord();
    final fromPush = List<int>.from(spy.notesOn);

    spy.notesOn.clear();
    notifier.setBellows(1, BellowsMode.pull);
    await notifier.arpeggioFreeChord();
    expect(spy.notesOn, fromPush);
    expect(
      container.read(accordionSimulatorProvider).bellows1,
      BellowsMode.pull,
    );
  });

  test('Libre mantiene el voicing y resuelve el fuelle por nota', () async {
    SharedPreferences.setMockInitialValues({});
    final spy = _SpyAudioEngine();
    final container = ProviderContainer(
      overrides: [audioEngineProvider.overrideWithValue(spy)],
    );
    addTearDown(container.dispose);

    final notifier = container.read(accordionSimulatorProvider.notifier);
    notifier.setFreeChordRoot(0);
    notifier.setArpeggioBellowsMode(1, ArpeggioBellowsMode.anyDirection);
    final voicing = container.read(activeCompasVoicingProvider(1));
    expect(voicing, isNotNull);

    final steps = <({String buttonId, BellowsMode bellows})>[];
    final subscription = container.listen(accordionSimulatorProvider, (
      _,
      state,
    ) {
      final activeId = state.arpeggioActiveButtonId;
      if (activeId == null) return;
      steps.add((
        buttonId: activeId.substring('a1_'.length),
        bellows: state.bellows1,
      ));
    });
    addTearDown(subscription.close);

    expect(await notifier.arpeggioFreeChord(), ArpeggioPlaybackResult.played);
    expect(steps, isNotEmpty);
    expect(
      spy.notesOn.map((midi) => midi % 12).toSet(),
      voicing!.buttonIds
          .map((id) {
            for (final row
                in container
                    .read(accordionSimulatorProvider)
                    .trebleData1
                    .values) {
              for (final button in row) {
                if (button.id == id) {
                  return voicing.bellows == BellowsMode.push
                      ? button.push % 12
                      : button.pull % 12;
                }
              }
            }
            return -1;
          })
          .where((pitchClass) => pitchClass >= 0)
          .toSet(),
    );

    final treble = container.read(accordionSimulatorProvider).trebleData1;
    for (final step in steps) {
      expect(voicing.buttonIds, contains(step.buttonId));
      final button = treble.values
          .expand((row) => row)
          .firstWhere((candidate) => candidate.id == step.buttonId);
      expect(
        spy.notesOn,
        contains(step.bellows == BellowsMode.push ? button.push : button.pull),
      );
    }
  });

  test('no reproduce si no hay acorde para arpegiar', () async {
    SharedPreferences.setMockInitialValues({});
    final spy = _SpyAudioEngine();
    final container = ProviderContainer(
      overrides: [audioEngineProvider.overrideWithValue(spy)],
    );
    addTearDown(container.dispose);

    final notifier = container.read(accordionSimulatorProvider.notifier);
    notifier.setArpeggioBellowsMode(1, ArpeggioBellowsMode.closing);
    expect(await notifier.arpeggioFreeChord(), ArpeggioPlaybackResult.noChord);
    expect(spy.notesOn, isEmpty);
  });

  test('arpegia el acorde propio del Compás en A2 independiente', () async {
    SharedPreferences.setMockInitialValues({});
    final spy = _SpyAudioEngine();
    final container = ProviderContainer(
      overrides: [audioEngineProvider.overrideWithValue(spy)],
    );
    addTearDown(container.dispose);

    final notifier = container.read(accordionSimulatorProvider.notifier);
    notifier.setAccordionSyncMode(AccordionSyncMode.independencia);
    notifier.updateMeasureBeat(0, 0, 'Sol', accordionNumber: 2);
    notifier.selectBeat(0, 0, accordionNumber: 2);

    final state = container.read(accordionSimulatorProvider);
    expect(state.compasChordFor(2), 'Sol');
    expect(state.compasChordFor(1), isEmpty);
    expect(
      container.read(activeChordPitchClassesProvider(2)),
      containsAll([7, 11, 2]),
    );
    expect(container.read(allChordVoicingsProvider(2)), isNotEmpty);
    expect(container.read(compasVoicingsProvider(2)), isNotEmpty);

    expect(
      await notifier.arpeggioFreeChord(accordionNumber: 2),
      ArpeggioPlaybackResult.played,
    );
    expect(spy.notesOn, isNotEmpty);
  });

  test(
    'arpeggioFreeChord reproduce las notas reales según el voicing activo (distintas octavas)',
    () async {
      SharedPreferences.setMockInitialValues({});
      final spy = _SpyAudioEngine();
      final container = ProviderContainer(
        overrides: [audioEngineProvider.overrideWithValue(spy)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      notifier.setFreeChordRoot(0); // Do Mayor
      final voicings = container.read(allChordVoicingsProvider(1));
      expect(voicings.length, greaterThan(1));

      // Voicing 0 en arpegio
      await notifier.arpeggioFreeChord();
      final firstVoicingNotes = List<int>.from(spy.notesOn);
      expect(firstVoicingNotes, isNotEmpty);

      // Cambiar a otra posición/octava del voicing
      spy.notesOn.clear();
      notifier.nextCompasVoicing(voicings.length, accordionNumber: 1);
      notifier.nextCompasVoicing(voicings.length, accordionNumber: 1);
      await notifier.arpeggioFreeChord();
      final shiftedVoicingNotes = List<int>.from(spy.notesOn);
      expect(shiftedVoicingNotes, isNotEmpty);
      expect(shiftedVoicingNotes, isNot(equals(firstVoicingNotes)));
    },
  );

  // El toggle N/A ya no tiene botón ARP separado en la UI: en modo 'melodic'
  // (arpegio) y 'harmonic' (acorde) ambos obedecen a Fijo.
  test(
    'Play y arpegio son mutuamente excluyentes y ambos obedecen a Fijo',
    () async {
      SharedPreferences.setMockInitialValues({});
      final spy = _SpyAudioEngine();
      final container = ProviderContainer(
        overrides: [audioEngineProvider.overrideWithValue(spy)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      notifier.setFreeChordRoot(0);

      // Iniciar en modo arpegio (no bloqueante para poder interrumpir)
      final arpFuture = notifier.arpeggioFreeChord();
      expect(
        container.read(accordionSimulatorProvider).freeChordMode,
        'melodic',
      );

      // Al pulsar Play, cambia a 'harmonic' e interrumpe el arpegio
      notifier.playFreeChord();
      expect(
        container.read(accordionSimulatorProvider).freeChordMode,
        'harmonic',
      );
      await arpFuture;

      // Activar Fijo en modo 'melodic' repite arpegio y desactivarlo lo detiene
      spy.notesOn.clear();
      final arpFuture2 = notifier.arpeggioFreeChord();
      notifier.toggleFreeChordFixed();
      expect(
        container.read(accordionSimulatorProvider).isFreeChordFixed,
        isTrue,
      );
      expect(
        container.read(accordionSimulatorProvider).freeChordMode,
        'melodic',
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(spy.notesOn, isNotEmpty);

      notifier.toggleFreeChordFixed();
      expect(
        container.read(accordionSimulatorProvider).isFreeChordFixed,
        isFalse,
      );
      await arpFuture2;
    },
  );
}
