import 'dart:io';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Cumbia Celestial - Carga dinámica de base rítmica en Bajos', () {
    test('El archivo de prueba MP3 existe en assets/', () {
      final file = File(
        'assets/Cumbia Celestial_35fb9092-9562-44ec-92fe-bb9a0ed5d17e_mixed.mp3',
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(0));
    });

    test('loadBassRhythmFromAudioBytes carga el MP3 como patrón y asocia BPM', () async {
      final file = File(
        'assets/Cumbia Celestial_35fb9092-9562-44ec-92fe-bb9a0ed5d17e_mixed.mp3',
      );
      final bytes = await file.readAsBytes();

      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      await notifier.loadBassRhythmFromAudioBytes(
        'Cumbia Celestial_35fb9092-9562-44ec-92fe-bb9a0ed5d17e_mixed.mp3',
        bytes,
      );

      final state = container.read(accordionSimulatorProvider);
      expect(
        state.selectedBassRhythmPatternId,
        'audio:Cumbia Celestial_35fb9092-9562-44ec-92fe-bb9a0ed5d17e_mixed.mp3',
      );
      expect(state.effectiveBassBpm, greaterThan(0));
      expect(state.selectedBassRhythmPattern?.hits.length, 4);
    });
  });
}
