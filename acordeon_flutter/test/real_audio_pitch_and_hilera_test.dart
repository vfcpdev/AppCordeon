import 'dart:io';

import 'package:acordeon_flutter/core/audio/acordeon_engine_ffi.dart';
import 'package:acordeon_flutter/core/audio/audio_file_player.dart';
import 'package:acordeon_flutter/core/di/providers.dart';
import 'package:acordeon_flutter/domain/theory/hilera_scale_quantizer.dart';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Prueba real end-to-end con MP3 cargado: Symphonia + WSOLA pitch + Hilera + Compás',
    () async {
      final mp3File = File(
        'assets/Cumbia Celestial_35fb9092-9562-44ec-92fe-bb9a0ed5d17e_mixed.mp3',
      );
      expect(mp3File.existsSync(), isTrue, reason: 'Debe existir el MP3 de prueba');
      final bytes = mp3File.readAsBytesSync();
      expect(bytes.length, greaterThan(10000));

      // 1. Verificar que la DLL nativa de Rust con Symphonia+WSOLA está cargada
      expect(
        AcordeonEngineFFI.instance.trackPlayerAvailable,
        isTrue,
        reason: 'acordeon_engine.dll debe exponer acordeon_track_load_encoded',
      );

      // 2. Cargar el MP3 real en RustAudioFilePlayer
      final player = getAudioFilePlayer();
      player.load(bytes, 'audio/mpeg');
      expect(player.isLoaded, isTrue);
      final origDur = player.durationSeconds;
      expect(origDur, greaterThan(10.0));

      // 3. Usar ProviderContainer con el player real de Rust
      final container = ProviderContainer(
        overrides: [
          audioFilePlayerProvider.overrideWithValue(player),
        ],
      );
      addTearDown(() {
        player.stop();
        container.dispose();
      });

      final notifier = container.read(accordionSimulatorProvider.notifier);
      final loadRes = await notifier.loadAudioBytes(
        bytes,
        mp3File.uri.pathSegments.last,
        mimeType: 'audio/mpeg',
      );
      expect(loadRes, isNotNull);

      // 4. Analizar BPM + Acordes del audio real
      final analysisRes = await notifier.analyzeLoadedAudio(
        analyzeBpm: true,
        analyzeChords: true,
      );
      expect(analysisRes, isA<AudioAnalysisSuccess>());
      final stAfterAnalysis = container.read(accordionSimulatorProvider);
      final report = stAfterAnalysis.audioReport!;
      expect(report.effectiveBpm, inInclusiveRange(60.0, 200.0));
      expect(report.chords, isNotEmpty);

      // Cargar acordes detectados en el compás
      notifier.applyChordsToMeasures(report.chords);

      // 5. Cambiar el tono original detectado (+2 semitonos) -> debe aplicar WSOLA automáticamente
      final newRoot = (report.keyResult.rootMod + 2) % 12;
      notifier.updateAudioKeyAndBpm(
        rootMod: newRoot,
        mode: report.keyResult.mode,
        bpm: report.bpm,
      );
      final stAfterKeyChange = container.read(accordionSimulatorProvider);
      expect(stAfterKeyChange.audioPitchSemitones, 2);
      // WSOLA preserva exactamente la duración del audio en Rust
      expect(
        (player.durationSeconds - origDur).abs(),
        lessThan(0.02),
        reason: 'WSOLA debe preservar la duración exacta del audio',
      );

      // 6. Cambiar de Hilera (Afuera) -> actualiza pitch y garantiza acordes en escala de la hilera
      notifier.setTargetHilera(AccordionHilera.afuera);
      final stAfterHilera = container.read(accordionSimulatorProvider);
      expect(stAfterHilera.selectedHilera, AccordionHilera.afuera);

      final hileraRoot = HileraScaleQuantizer.rootModForHilera(
        stAfterHilera.tuning1,
        AccordionHilera.afuera,
      );
      final nonEmptyChords = stAfterHilera.measures
          .expand((m) => m.beats)
          .map((b) => b.chord.trim())
          .where((c) => c.isNotEmpty && c != 'N.C.')
          .toList();
      expect(nonEmptyChords, isNotEmpty);
      for (final ch in nonEmptyChords) {
        final quantized = HileraScaleQuantizer.quantizeChordToHileraScale(
          ch,
          hileraRootMod: hileraRoot,
          preferFlats: stAfterHilera.tuning1.preferFlats,
        );
        expect(
          ch,
          quantized,
          reason: 'El acorde "$ch" debe pertenecer a la escala de la hilera seleccionada',
        );
      }
    },
  );
}
