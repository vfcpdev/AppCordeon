import 'package:acordeon_flutter/core/audio/audio_engine_bridge.dart';
import 'package:acordeon_flutter/core/constants/enums.dart';
import 'package:acordeon_flutter/core/di/providers.dart';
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
}
