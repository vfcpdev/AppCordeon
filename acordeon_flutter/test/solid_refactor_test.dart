import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:acordeon_flutter/core/audio/audio_analyzer.dart';
import 'package:acordeon_flutter/core/audio/audio_engine_bridge.dart';
import 'package:acordeon_flutter/core/audio/audio_file_loader_interface.dart';
import 'package:acordeon_flutter/core/audio/audio_file_player_interface.dart';
import 'package:acordeon_flutter/core/audio/demo_track_generator.dart';
import 'package:acordeon_flutter/core/audio/file_picker_audio_loader.dart';
import 'package:acordeon_flutter/core/constants/enums.dart';
import 'package:acordeon_flutter/core/di/providers.dart';
import 'package:acordeon_flutter/domain/models/audio_analysis_models.dart';
import 'package:acordeon_flutter/domain/models/tuning.dart';
import 'package:acordeon_flutter/domain/theory/chord_catalog.dart';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
import 'package:acordeon_flutter/core/audio/audio_analyzer_service.dart';

class FakeAudioEngine implements AudioEngine {
  final List<String> calls = [];
  @override
  Future<void> init({double sampleRate = 44100.0}) async => calls.add('init');
  @override
  void noteOn(int midiNote, {double velocity = 0.8}) =>
      calls.add('on:$midiNote');
  @override
  void noteOff(int midiNote) => calls.add('off:$midiNote');
  @override
  void allNotesOff() => calls.add('allOff');
  @override
  void setVolume(double volume) => calls.add('vol:$volume');
  void setPlaybackRate(double rate) => calls.add('rate:$rate');
  void setPitchSemitones(int semitones) => calls.add('pitch:$semitones');
  @override
  void playPercussiveClick({bool isDownbeat = true, double volume = 0.8}) =>
      calls.add('click:$isDownbeat:$volume');
}

class FakeLoader implements AudioFileLoader {
  final PickedAudioData? result;
  int calls = 0;
  FakeLoader(this.result);
  @override
  Future<PickedAudioData?> pickAudioFile() async {
    calls++;
    return result;
  }
}

class ThrowingAnalyzer implements AudioAnalyzer {
  @override
  Future<AudioAnalysisReport> analyzeAudio(Uint8List bytes, String fileName) =>
      throw StateError('boom');
}

class FakeAudioFilePlayer implements AudioFilePlayer {
  final List<String> calls = [];
  bool loaded = false;
  double position = 0;
  double duration = 10;

  @override
  bool get isLoaded => loaded;

  @override
  double get positionSeconds => position;

  @override
  double get durationSeconds => duration;

  @override
  Future<double> waitForDuration({
    Duration timeout = const Duration(seconds: 10),
  }) async => duration;

  @override
  void load(Uint8List bytes, String mimeType) {
    loaded = true;
    calls.add('load:${bytes.length}:$mimeType');
  }

  @override
  void play() => calls.add('play');

  @override
  void pause() => calls.add('pause');

  @override
  void stop() => calls.add('stop');

  @override
  void seek(double seconds) {
    position = seconds;
    calls.add('seek:$seconds');
  }

  @override
  void setVolume(double volume) => calls.add('vol:$volume');
  @override
  void setPlaybackRate(double rate) => calls.add('rate:$rate');
  @override
  void setPitchSemitones(int semitones) => calls.add('pitch:$semitones');
}

void main() {
  late FakeAudioEngine engine;

  ProviderContainer makeContainer({
    AudioFileLoader? loader,
    AudioAnalyzer? analyzer,
    AudioFilePlayer? player,
  }) {
    engine = FakeAudioEngine();
    return ProviderContainer(
      overrides: [
        audioEngineProvider.overrideWithValue(engine),
        if (loader != null) audioFileLoaderProvider.overrideWithValue(loader),
        if (analyzer != null) audioAnalyzerProvider.overrideWithValue(analyzer),
        if (player != null) audioFilePlayerProvider.overrideWithValue(player),
      ],
    );
  }

  group('ChordCatalog (O/C: tabla de intervalos)', () {
    test(
      'tríadas y extensiones producen las mismas notas que el switch original',
      () {
        expect(ChordCatalog.notesFor(root: 0, type: 'maj', extension: 'none'), [
          60,
          64,
          67,
        ]);
        expect(ChordCatalog.notesFor(root: 0, type: 'min', extension: 'none'), [
          60,
          63,
          67,
        ]);
        expect(ChordCatalog.notesFor(root: 0, type: 'dim', extension: 'none'), [
          60,
          63,
          66,
        ]);
        expect(ChordCatalog.notesFor(root: 0, type: 'aug', extension: 'none'), [
          60,
          64,
          68,
        ]);
        expect(
          ChordCatalog.notesFor(root: 0, type: 'sus4', extension: 'none'),
          [60, 65, 67],
        );
        expect(ChordCatalog.notesFor(root: 2, type: 'maj', extension: 'dom7'), [
          62,
          66,
          69,
          72,
        ]);
        expect(
          ChordCatalog.notesFor(root: 0, type: 'maj', extension: 'octave').last,
          72,
        );
        expect(
          ChordCatalog.notesFor(root: 0, type: 'maj', extension: 'maj7').last,
          71,
        );
        expect(
          ChordCatalog.notesFor(root: 0, type: 'maj', extension: 'maj6').last,
          69,
        );
        expect(
          ChordCatalog.notesFor(root: 0, type: 'maj', extension: 'add9').last,
          74,
        );
        expect(ChordCatalog.notesFor(root: 0, type: '???', extension: 'none'), [
          60,
          64,
          67,
        ]);
      },
    );

    test(
      'activePitchClasses une generado, activo y seleccionado por clase de altura',
      () {
        final classes = ChordCatalog.activePitchClasses(
          generated: [60, 64, 67], // Do mayor
          playing: [62, 66, 69], // Re mayor
          selected: [70], // Si♭
        );
        expect(classes, {0, 4, 7, 2, 6, 9, 10});
      },
    );

    test('activePitchClasses devuelve vacío sin ningún acorde', () {
      expect(ChordCatalog.activePitchClasses(), isEmpty);
    });

    test(
      'symbolFor genera símbolos compatibles con la cuadrícula del Compás',
      () {
        expect(
          ChordCatalog.symbolFor(root: 0, type: 'maj', extension: 'none'),
          'Do',
        );
        expect(
          ChordCatalog.symbolFor(root: 1, type: 'min', extension: 'dom7'),
          'Do#m7',
        );
        expect(
          ChordCatalog.symbolFor(root: 6, type: 'dim', extension: 'dim7'),
          'Fa#dim7',
        );
        expect(
          ChordCatalog.symbolFor(root: 7, type: 'sus4', extension: 'none'),
          'Solsus4',
        );
        expect(
          ChordCatalog.symbolFor(
            root: 10,
            type: 'maj',
            extension: 'maj7',
            latin: false,
          ),
          'Bbmaj7',
        );
        expect(
          ChordCatalog.symbolFor(root: -1, type: 'maj', extension: 'none'),
          '',
        );
      },
    );
  });

  group('Inyección de dependencias (DIP)', () {
    test('el controlador usa el AudioEngine inyectado', () {
      final c = makeContainer();
      addTearDown(c.dispose);
      final n = c.read(accordionSimulatorProvider.notifier);
      n.pressButton('b1', 64);
      n.releaseButton('b1', 64);
      expect(engine.calls, containsAllInOrder(['on:64', 'off:64']));
    });

    test('playFreeChord envía las notas del catálogo al motor', () {
      final c = makeContainer();
      addTearDown(c.dispose);
      final n = c.read(accordionSimulatorProvider.notifier);
      n.setFreeChordRoot(0);
      n.setFreeChordType('min');
      n.playFreeChord();
      expect(engine.calls, containsAll(['on:60', 'on:63', 'on:67']));
    });

    test(
      'pickAndLoadAudio devuelve Cancelled si el loader no devuelve archivo',
      () async {
        final loader = FakeLoader(null);
        final c = makeContainer(loader: loader);
        addTearDown(c.dispose);
        final r = await c
            .read(accordionSimulatorProvider.notifier)
            .pickAndLoadAudio();
        expect(r, isA<AudioLoadCancelled>());
        expect(loader.calls, 1);
        expect(c.read(accordionSimulatorProvider).audioReport, isNull);
      },
    );

    test('pickAndLoadAudio carga el archivo sin iniciar el análisis', () async {
      final bytes = const DemoTrackGenerator().generate();
      final c = makeContainer(
        loader: FakeLoader(PickedAudioData(name: 'x.wav', bytes: bytes)),
      );
      addTearDown(c.dispose);
      final r = await c
          .read(accordionSimulatorProvider.notifier)
          .pickAndLoadAudio();
      expect(r, isA<AudioLoadSuccess>());
      expect(c.read(accordionSimulatorProvider).loadedAudioFileName, 'x.wav');
      expect(c.read(accordionSimulatorProvider).audioReport, isNull);
    });

    test(
      'un fallo del análisis solicitado se traduce en Failure sin dejar isAnalyzing colgado',
      () async {
        final c = makeContainer(
          loader: FakeLoader(
            PickedAudioData(name: 'x.mp3', bytes: Uint8List(10)),
          ),
          analyzer: ThrowingAnalyzer(),
        );
        addTearDown(c.dispose);
        final notifier = c.read(accordionSimulatorProvider.notifier);
        final loadResult = await notifier.pickAndLoadAudio();
        expect(loadResult, isA<AudioLoadSuccess>());
        final r = await notifier.analyzeLoadedAudio();
        expect(r, isA<AudioLoadFailure>());
        expect(c.read(accordionSimulatorProvider).isAnalyzingAudio, isFalse);
      },
    );

    test('el archivo queda listo para reproducir antes del análisis', () async {
      final player = FakeAudioFilePlayer();
      final bytes = Uint8List.fromList([1, 2, 3, 4]);
      final c = makeContainer(
        loader: FakeLoader(PickedAudioData(name: 'cancion.mp3', bytes: bytes)),
        analyzer: ThrowingAnalyzer(),
        player: player,
      );
      addTearDown(c.dispose);
      final notifier = c.read(accordionSimulatorProvider.notifier);
      final r = await notifier.pickAndLoadAudio();
      expect(r, isA<AudioLoadSuccess>());
      expect(player.loaded, isTrue);
      expect(player.calls, contains('load:4:audio/mpeg'));
      expect(c.read(accordionSimulatorProvider).audioReport, isNull);
    });

    test('play, pausa y stop delegan en el reproductor del archivo', () async {
      final player = FakeAudioFilePlayer();
      final c = makeContainer(
        loader: FakeLoader(
          PickedAudioData(
            name: 'demo.wav',
            bytes: const DemoTrackGenerator().generate(),
          ),
        ),
        player: player,
      );
      addTearDown(c.dispose);
      final n = c.read(accordionSimulatorProvider.notifier);

      final r = await n.pickAndLoadAudio();
      expect(r, isA<AudioLoadSuccess>());
      expect(player.loaded, isTrue);

      n.togglePlayAudio();
      expect(player.calls, contains('play'));

      n.togglePlayAudio();
      expect(player.calls, contains('pause'));

      n.togglePlayAudio();
      n.stopAudio();
      expect(player.calls, contains('stop'));
    });

    test('FallbackAudioLoader prueba los cargadores en orden', () async {
      final a = FakeLoader(null);
      final b = FakeLoader(PickedAudioData(name: 'b', bytes: Uint8List(1)));
      final picked = await FallbackAudioLoader([a, b]).pickAudioFile();
      expect(picked?.name, 'b');
      expect(a.calls, 1);
      expect(b.calls, 1);
    });
  });

  group('Golden: pista demo', () {
    test('el informe de la demo es estable tras el refactor', () async {
      final report = await AudioAnalyzerService().analyzeAudio(
        const DemoTrackGenerator().generate(),
        DemoTrackGenerator.demoFileName,
      );
      expect(report.duration, closeTo(4.0, 0.1));
      expect(report.chords, isNotEmpty);
      expect(report.mainKey.keyNameLat, isNotEmpty);
    });
  });

  group('Caracterización: diapasones y cuadrícula', () {
    test('volumen sincronizado y toggles de diapasón', () {
      final c = makeContainer();
      addTearDown(c.dispose);
      final n = c.read(accordionSimulatorProvider.notifier);
      n.setVolume1(0.5);
      var s = c.read(accordionSimulatorProvider);
      expect(s.volume1, 0.5);
      expect(s.volume2, 0.5);
      expect(engine.calls, contains('vol:0.5'));
      n.toggleSyncVolume();
      n.setVolume1(0.3);
      s = c.read(accordionSimulatorProvider);
      expect(s.volume2, 0.5);
      n.setBellows2(BellowsMode.push);
      n.toggleMirror1();
      n.setTuning2(TuningRegistry.defaultTunings[0]);
      s = c.read(accordionSimulatorProvider);
      expect(s.bellows2, BellowsMode.push);
      expect(s.mirror1, isTrue);
      expect(s.tuning2, TuningRegistry.defaultTunings[0]);
    });

    test(
      'el volumen del Compás es independiente del volumen del diapasón',
      () async {
        final player = FakeAudioFilePlayer();
        final c = makeContainer(
          loader: FakeLoader(
            PickedAudioData(
              name: 'demo.wav',
              bytes: const DemoTrackGenerator().generate(),
            ),
          ),
          player: player,
        );
        addTearDown(c.dispose);
        final n = c.read(accordionSimulatorProvider.notifier);

        await n.pickAndLoadAudio();
        expect(player.calls, contains('vol:0.8'));

        n.setCompasVolume(0.35);
        expect(c.read(accordionSimulatorProvider).compasVolume, 0.35);
        expect(player.calls, contains('vol:0.35'));

        player.calls.clear();
        n.setVolume1(0.5);
        expect(player.calls, isNot(contains('vol:0.5')));
      },
    );

    test(
      'acoplar/desacoplar decide si la pista manda en el transporte',
      () async {
        final player = FakeAudioFilePlayer();
        final c = makeContainer(
          loader: FakeLoader(
            PickedAudioData(
              name: 'demo.wav',
              bytes: const DemoTrackGenerator().generate(),
            ),
          ),
          player: player,
        );
        addTearDown(c.dispose);
        final n = c.read(accordionSimulatorProvider.notifier);

        await n.pickAndLoadAudio();
        expect(c.read(accordionSimulatorProvider).isAudioCoupled, isTrue);

        // Desacoplado: la pista sigue reproduciéndose independientemente del Compás.
        n.toggleAudioCoupling();
        expect(c.read(accordionSimulatorProvider).isAudioCoupled, isFalse);
        expect(player.calls, isNot(contains('pause')));

        // Reacoplado: la pista salta a la posición actual del Compás.
        n.seekAudio(3.0);
        player.calls.clear();
        n.toggleAudioCoupling();
        expect(c.read(accordionSimulatorProvider).isAudioCoupled, isTrue);
        expect(player.calls, contains('seek:0.0'));

        // Desacoplar durante la reproducción no pausa el archivo.
        n.togglePlayAudio();
        expect(player.calls, contains('play'));
        player.calls.clear();
        n.toggleAudioCoupling();
        expect(player.calls, isNot(contains('pause')));
        player.calls.clear();
        n.toggleAudioCoupling();
        expect(player.calls.any((call) => call.startsWith('seek:')), isTrue);
        expect(player.calls, contains('play'));

        n.stopAudio();
      },
    );

    test('edición de cuadrícula', () {
      final c = makeContainer();
      addTearDown(c.dispose);
      final n = c.read(accordionSimulatorProvider.notifier);
      expect(c.read(accordionSimulatorProvider).measures.length, 8);
      n.addMeasure();
      expect(c.read(accordionSimulatorProvider).measures.length, 9);
      n.updateMeasureBeat(1, 2, 'G7');
      expect(
        c.read(accordionSimulatorProvider).measures[1].beats[2].chord,
        'G7',
      );
      n.setBeatChord(2, 0, 'F');
      expect(
        c.read(accordionSimulatorProvider).measures[2].beats[0].chord,
        'F',
      );
      n.clearAllGridChords();
      final all = c
          .read(accordionSimulatorProvider)
          .measures
          .expand((m) => m.beats);
      expect(all.every((b) => b.chord.isEmpty), isTrue);
    });

    test('inserta el acorde generado en la celda seleccionada del Compás', () {
      final c = makeContainer();
      addTearDown(c.dispose);
      final n = c.read(accordionSimulatorProvider.notifier);

      n.selectBeat(2, 3);
      n.setFreeChordRoot(7); // Sol
      n.setFreeChordType('min');
      n.setFreeChordFourth('dom7');

      final symbol = n.insertFreeChordIntoSelectedBeat();
      expect(symbol, 'Solm7');
      expect(
        c.read(accordionSimulatorProvider).measures[2].beats[3].chord,
        'Solm7',
      );
    });

    test('inserta con notación alemana y no inserta sin tónica', () {
      final c = makeContainer();
      addTearDown(c.dispose);
      final n = c.read(accordionSimulatorProvider.notifier);

      n.setNotation(NotationMode.alemana);
      n.selectBeat(0, 1);
      n.setFreeChordRoot(10); // Si♭ → Bb
      n.setFreeChordType('maj');
      n.setFreeChordFourth('maj6');

      expect(n.insertFreeChordIntoSelectedBeat(), 'Bb6');
      expect(
        c.read(accordionSimulatorProvider).measures[0].beats[1].chord,
        'Bb6',
      );

      // Sin tónica (tocar la tónica activa la desactiva) no se inserta nada.
      n.setFreeChordRoot(10);
      expect(n.insertFreeChordIntoSelectedBeat(), isNull);
      expect(
        c.read(accordionSimulatorProvider).measures[0].beats[1].chord,
        'Bb6',
      );
    });
  });
}
