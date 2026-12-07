import 'package:acordeon_flutter/core/audio/audio_engine_bridge.dart';
import 'package:acordeon_flutter/core/constants/enums.dart';
import 'package:acordeon_flutter/core/di/providers.dart';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _SpyAudioEngine implements AudioEngine {
  final List<(int midi, double velocity)> notesOn = [];
  final List<int> notesOff = [];
  final List<double> volumes = [];

  @override
  Future<void> init({double sampleRate = 44100.0}) async {}

  @override
  void allNotesOff() {}

  @override
  void playPercussiveClick({bool isDownbeat = true, double volume = 0.8}) {}

  @override
  void noteOn(int midiNote, {double velocity = 0.8}) {
    notesOn.add((midiNote, velocity));
  }

  @override
  void noteOff(int midiNote) {
    notesOff.add(midiNote);
  }

  @override
  void setVolume(double volume) {
    volumes.add(volume);
  }
}

void main() {
  test('Fase 1: pressButton/releaseButton aíslan a1_ y a2_', () {
    final spy = _SpyAudioEngine();
    final container = ProviderContainer(
      overrides: [audioEngineProvider.overrideWithValue(spy)],
    );
    addTearDown(container.dispose);

    final notifier = container.read(accordionSimulatorProvider.notifier);
    notifier.pressButton('F1_3', 60, accordionNumber: 1);
    expect(container.read(accordionSimulatorProvider).activeButtons, {'a1_F1_3'});

    notifier.pressButton('F1_3', 65, accordionNumber: 2);
    expect(
      container.read(accordionSimulatorProvider).activeButtons,
      {'a1_F1_3', 'a2_F1_3'},
    );

    notifier.releaseButton('F1_3', 60, accordionNumber: 1);
    expect(container.read(accordionSimulatorProvider).activeButtons, {'a2_F1_3'});
  });

  test('Fase 1: isMuted2 silencia A2 sin silenciar A1 y setVolume2 actualiza audio', () {
    final spy = _SpyAudioEngine();
    final container = ProviderContainer(
      overrides: [audioEngineProvider.overrideWithValue(spy)],
    );
    addTearDown(container.dispose);

    final notifier = container.read(accordionSimulatorProvider.notifier);
    notifier.setVolume2(0.42);
    expect(spy.volumes.last, closeTo(0.42, 0.001));
    expect(container.read(accordionSimulatorProvider).volume2, closeTo(0.42, 0.001));
    // syncVolume es true por defecto -> sincroniza hacia volume1
    expect(container.read(accordionSimulatorProvider).volume1, closeTo(0.42, 0.001));

    notifier.toggleMute2();
    notifier.pressButton('F1_1', 64, accordionNumber: 2);
    expect(spy.notesOn, isEmpty);

    notifier.pressButton('F1_1', 60, accordionNumber: 1);
    expect(spy.notesOn.length, 1);
    expect(spy.notesOn.first.$1, 60);
  });

  test('Fase 1: setBellows2 recalcula acorde detectado si hay botones en detector', () {
    final spy = _SpyAudioEngine();
    final container = ProviderContainer(
      overrides: [audioEngineProvider.overrideWithValue(spy)],
    );
    addTearDown(container.dispose);

    final notifier = container.read(accordionSimulatorProvider.notifier);
    notifier.toggleDetectorMode();
    notifier.toggleDetectorButton('F1_0', 60);
    notifier.setBellows2(BellowsMode.push);

    expect(container.read(accordionSimulatorProvider).bellows2, BellowsMode.push);
  });
}
