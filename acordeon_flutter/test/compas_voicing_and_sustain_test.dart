import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:acordeon_flutter/core/audio/audio_engine_bridge.dart';
import 'package:acordeon_flutter/core/constants/enums.dart';
import 'package:acordeon_flutter/core/di/providers.dart';
import 'package:acordeon_flutter/domain/models/accordion_data.dart';
import 'package:acordeon_flutter/domain/theory/chord_voicing_finder.dart';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';

class _RecordingEngine implements AudioEngine {
  final List<String> events = [];
  @override
  Future<void> init({double sampleRate = 44100.0}) async {}
  @override
  void noteOn(int midiNote, {double velocity = 0.8}) => events.add('on:$midiNote');
  @override
  void noteOff(int midiNote) => events.add('off:$midiNote');
  @override
  void allNotesOff() => events.add('allOff');
  @override
  void setVolume(double volume) {}
  @override
  void playPercussiveClick({bool isDownbeat = true, double volume = 0.8}) {}
}

void main() {
  group('ChordVoicingFinder (máximo 4-5 botones)', () {
    test('limita cada digitación a máximo 5 botones y entrega múltiples posiciones', () {
      final treble = AccordionData.getTransposedTreble(0); // Cinco Letras
      final voicings = ChordVoicingFinder.findVoicings(
        pitchClasses: const {3, 7, 10}, // Mi♭ Mayor
        trebleData: treble,
        bellows: BellowsMode.push,
        maxButtons: 5,
      );

      expect(voicings.length, greaterThan(1));
      for (final v in voicings) {
        expect(v.buttonIds.length, inInclusiveRange(1, 5));
        expect(v.bellows, BellowsMode.push);
      }
    });
  });

  group('Sustain vs 1 Vez y persistencia visual en Compás', () {
    test('por defecto (1 Vez) apaga audio tras el ataque pero mantiene visualización hasta el siguiente acorde',
        () async {
      final engine = _RecordingEngine();
      final container = ProviderContainer(
        overrides: [audioEngineProvider.overrideWithValue(engine)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      // Beat 0: Do | Beat 1: vacío (prolongación) | Beat 2: Sol
      notifier.updateMeasureBeat(0, 0, 'Do');
      notifier.updateMeasureBeat(0, 2, 'Sol');

      expect(container.read(accordionSimulatorProvider).sustainCompasChord, isFalse);

      // Disparar Beat 0 ('Do')
      notifier.seekAudio(0.0, audition: true);
      expect(engine.events.where((e) => e.startsWith('on:')), isNotEmpty);
      expect(container.read(accordionSimulatorProvider).activeCompasChord, 'Do');

      // Esperar > 280 ms: debe enviar noteOff pero mantener activeCompasChord == 'Do'
      await Future<void>.delayed(const Duration(milliseconds: 350));
      expect(engine.events.where((e) => e.startsWith('off:')), isNotEmpty);
      expect(container.read(accordionSimulatorProvider).activeCompasChord, 'Do');
      expect(container.read(accordionSimulatorProvider).playingChordNotes, isNotEmpty);

      // Avanzar al Beat 1 vacío (0.5s): sigue visualizando 'Do' sin volver a disparar noteOn
      engine.events.clear();
      notifier.seekAudio(0.5, audition: true);
      expect(engine.events.where((e) => e.startsWith('on:')), isEmpty);
      expect(container.read(accordionSimulatorProvider).activeCompasChord, 'Do');

      // Avanzar al Beat 2 ('Sol'): cambia a 'Sol'
      notifier.seekAudio(1.0, audition: true);
      expect(container.read(accordionSimulatorProvider).activeCompasChord, 'Sol');
    });

    test('modo Sostenido mantiene el acorde sonando sin noteOff automático', () async {
      final engine = _RecordingEngine();
      final container = ProviderContainer(
        overrides: [audioEngineProvider.overrideWithValue(engine)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      notifier.toggleSustainCompasChord();
      expect(container.read(accordionSimulatorProvider).sustainCompasChord, isTrue);

      notifier.updateMeasureBeat(0, 0, 'Do');
      notifier.seekAudio(0.0, audition: true);

      await Future<void>.delayed(const Duration(milliseconds: 350));
      expect(engine.events.where((e) => e.startsWith('on:')), isNotEmpty);
      expect(engine.events.where((e) => e.startsWith('off:')), isEmpty);
    });

    test('nextCompasVoicing y previousCompasVoicing navegan entre posiciones alternativas', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      notifier.updateMeasureBeat(0, 0, 'Eb');
      notifier.selectBeat(0, 0);

      final voicings = container.read(compasVoicingsProvider(1));
      expect(voicings.length, greaterThan(1));
      expect(container.read(accordionSimulatorProvider).compasVoicingIndex, 0);

      notifier.nextCompasVoicing(voicings.length);
      expect(container.read(accordionSimulatorProvider).compasVoicingIndex, 1);

      notifier.previousCompasVoicing(voicings.length);
      expect(container.read(accordionSimulatorProvider).compasVoicingIndex, 0);
    });
  });
}
