import 'dart:typed_data';
import 'package:acordeon_flutter/core/audio/audio_engine_bridge.dart';
import 'package:acordeon_flutter/core/audio/audio_file_player.dart';
import 'package:acordeon_flutter/core/constants/enums.dart';
import 'package:acordeon_flutter/core/di/providers.dart';
import 'package:acordeon_flutter/domain/models/diapason_state.dart';
import 'package:acordeon_flutter/domain/services/accordion_note_mapper.dart';
import 'package:acordeon_flutter/domain/theory/hilera_scale_quantizer.dart';
import 'package:acordeon_flutter/domain/theory/second_voice_engine.dart';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
import 'package:acordeon_flutter/presentation/widgets/active_chord_banner_widget.dart';
import 'package:acordeon_flutter/presentation/widgets/tonic_notes_matrix_widget.dart';
import 'package:acordeon_flutter/presentation/widgets/track_info_card_widget.dart';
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

class _SpyAudioFilePlayer implements AudioFilePlayer {
  bool loaded = false;
  bool playing = false;
  double dur = 10.0;
  double pos = 0.0;
  double vol = 0.8;
  int pitchSemitones = 0;

  @override
  bool get isLoaded => loaded;
  @override
  double get durationSeconds => dur;
  @override
  double get positionSeconds => pos;
  @override
  Future<double> waitForDuration({
    Duration timeout = const Duration(seconds: 10),
  }) async => dur;
  @override
  void load(Uint8List bytes, String mimeType) {
    loaded = bytes.isNotEmpty;
    pos = 0.0;
  }

  @override
  void play() => playing = true;
  @override
  void pause() => playing = false;
  @override
  void stop() {
    playing = false;
    pos = 0.0;
  }

  @override
  void seek(double seconds) => pos = seconds;
  @override
  void setVolume(double volume) => vol = volume;
  @override
  void setPlaybackRate(double rate) {}
  @override
  void setPitchSemitones(int semitones) => pitchSemitones = semitones;
}

void main() {
  test(
    'Tras activo proyecta el mismo acorde de A1 en A2 con digitación propia de A2',
    () {
      SharedPreferences.setMockInitialValues({});
      final spy = _SpyAudioEngine();
      final container = ProviderContainer(
        overrides: [audioEngineProvider.overrideWithValue(spy)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      // A1 = Cinco Letras (offset 0), A2 = Rey Vallenato (offset -3)
      notifier.setFreeChordRoot(0); // Do Mayor en A1

      expect(
        container.read(accordionSimulatorProvider).isTransposeA2Active,
        isFalse,
      );

      notifier.toggleTransposeA2();
      expect(
        container.read(accordionSimulatorProvider).isTransposeA2Active,
        isTrue,
      );
      notifier.setBellows(2, BellowsMode.pull);

      final v1 = container.read(activeCompasVoicingProvider(1));
      final v2 = container.read(activeCompasVoicingProvider(2));
      expect(v1, isNotNull);
      expect(v2, isNotNull);
      final selectedVoicingA2 = v2!;
      expect(selectedVoicingA2.coveredPitchClasses, 3);

      // Mismo acorde (mismas clases de altura) en A2, digitación propia de A2.
      final pcs1 = container.read(activeChordPitchClassesProvider(1));
      final pcs2 = container.read(activeChordPitchClassesProvider(2));
      expect(pcs2, containsAll(pcs1));
      expect(pcs2, containsAll(<int>{0, 4, 7})); // Do Mayor

      final selectedA2Notes = <int>[];
      final state = container.read(accordionSimulatorProvider);
      for (final row in state.trebleData2.values) {
        for (final button in row) {
          if (selectedVoicingA2.buttonIds.contains(button.id)) {
            selectedA2Notes.add(
              selectedVoicingA2.bellows == BellowsMode.push
                  ? button.push
                  : button.pull,
            );
          }
        }
      }
      expect(selectedA2Notes.map((midi) => midi % 12).toSet(), {0, 4, 7});

      notifier.playFreeChord(accordionNumber: 2);
      expect(spy.notesOn, selectedA2Notes..sort());
    },
  );

  test('La escala de A1 no vincula ni detiene el Acordeón 2 independiente', () {
    SharedPreferences.setMockInitialValues({});
    final spy = _SpyAudioEngine();
    final container = ProviderContainer(
      overrides: [audioEngineProvider.overrideWithValue(spy)],
    );
    addTearDown(container.dispose);

    final notifier = container.read(accordionSimulatorProvider.notifier);
    notifier.setFreeChordRoot(0);
    notifier.toggleIndependentA2();
    notifier.setFreeChordRoot(7, accordionNumber: 2);
    notifier.playScaleSequence(fullRange: false);

    var state = container.read(accordionSimulatorProvider);
    expect(state.isPlayingScaleFor(1), isTrue);
    expect(state.isPlayingScaleFor(2), isFalse);
    expect(state.freeChord.root, 0);
    expect(state.freeChord2.root, 7);
    expect(spy.notesOn, isNotEmpty);
    final scaleActiveButtons = state.activeButtons;
    expect(scaleActiveButtons, isNotEmpty);

    notifier.setFreeChordType('min', accordionNumber: 2);
    state = container.read(accordionSimulatorProvider);
    expect(state.isPlayingScale, isTrue);
    expect(state.freeChord2.type, 'min');
    expect(state.activeButtons, scaleActiveButtons);

    notifier.stopScaleSequence();
  });

  test('La escala armonizada en Traslación reproduce voicings en A2', () {
    SharedPreferences.setMockInitialValues({});
    final spy = _SpyAudioEngine();
    final container = ProviderContainer(
      overrides: [audioEngineProvider.overrideWithValue(spy)],
    );
    addTearDown(container.dispose);

    final notifier = container.read(accordionSimulatorProvider.notifier);
    notifier.setAccordionSyncMode(AccordionSyncMode.traslacion);
    notifier.setFreeChordRoot(0);
    final initialBellows2 = container
        .read(accordionSimulatorProvider)
        .bellows2;
    notifier.playScaleSequence(fullRange: false, asChords: true);

    final state = container.read(accordionSimulatorProvider);
    final a2ButtonIds = state.activeButtons
        .where((buttonId) => buttonId.startsWith('a2_'))
        .map((buttonId) => buttonId.substring('a2_'.length))
        .toSet();
    final a2Notes = <int>[];
    for (final row in state.trebleData2.values) {
      for (final button in row) {
        if (!a2ButtonIds.contains(button.id)) continue;
        a2Notes.add(
          state.bellows2 == BellowsMode.push ? button.push : button.pull,
        );
      }
    }

    expect(a2Notes, isNotEmpty);
    expect(a2Notes.map((midi) => midi % 12), containsAll([0, 4, 7]));
    expect(spy.notesOn, containsAll(a2Notes));
    expect(state.isPlayingScaleFor(2), isTrue);

    notifier.stopScaleSequence();
    expect(container.read(accordionSimulatorProvider).bellows2, initialBellows2);
  });

  test(
    'Réplica conserva la figura física de A1 al mostrar y tocar el acorde en A2',
    () async {
      SharedPreferences.setMockInitialValues({});
      final spy = _SpyAudioEngine();
      final container = ProviderContainer(
        overrides: [audioEngineProvider.overrideWithValue(spy)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      notifier.setFreeChordRoot(0);
      notifier.setAccordionSyncMode(AccordionSyncMode.replica);

      final state = container.read(accordionSimulatorProvider);
      final voicingA1 = container.read(activeCompasVoicingProvider(1));
      final voicingA2 = container.read(activeCompasVoicingProvider(2));
      expect(voicingA1, isNotNull);
      expect(voicingA2, isNotNull);
      final sourceVoicing = voicingA1!;
      final targetVoicing = voicingA2!;
      expect(targetVoicing.buttonIds, sourceVoicing.buttonIds);
      expect(targetVoicing.bellows, sourceVoicing.bellows);
      expect(state.compasVoicingIndexFor(2), state.compasVoicingIndexFor(1));
      expect(state.isReplicaA2Active, isTrue);
      expect(state.isMuted2, isFalse);
      expect(state.freeChord.root, 0);

      final expectedA2Notes = <int>[];
      for (final row in state.trebleData2.values) {
        for (final button in row) {
          if (!sourceVoicing.buttonIds.contains(button.id)) continue;
          expectedA2Notes.add(
            sourceVoicing.bellows == BellowsMode.push
                ? button.push
                : button.pull,
          );
        }
      }
      expectedA2Notes.sort();

      notifier.playFreeChord(accordionNumber: 2);
      expect(spy.notesOn, expectedA2Notes);

      final expectedClosingNotes = <int>[];
      for (final row in state.trebleData2.values) {
        for (final button in row) {
          if (sourceVoicing.buttonIds.contains(button.id)) {
            expectedClosingNotes.add(button.push);
          }
        }
      }
      expectedClosingNotes.sort();
      spy.notesOn.clear();
      notifier.setArpeggioBellowsMode(2, ArpeggioBellowsMode.closing);
      expect(
        await notifier.arpeggioFreeChord(accordionNumber: 2),
        ArpeggioPlaybackResult.played,
      );
      expect(spy.notesOn, expectedClosingNotes);
    },
  );

  test(
    'Play, modo (N/A) y Fijo son independientes entre Diapasón 1 y Diapasón 2',
    () async {
      SharedPreferences.setMockInitialValues({});
      final spy = _SpyAudioEngine();
      final container = ProviderContainer(
        overrides: [audioEngineProvider.overrideWithValue(spy)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      notifier.setFreeChordRoot(0); // Do

      // A2 cambia a modo A (arpegio) y Fijo sin afectar a A1
      notifier.setFreeChordModeFor(2, 'melodic');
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
    },
  );

  testWidgets(
    'ActiveChordBannerWidget del Diapasón 2 muestra el mismo acorde de A1 al activar Tras (digitación A2)',
    (tester) async {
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

      // A1 = Cinco Letras (Do Mayor), Tras debe mostrar el mismo acorde en A2.
      notifier.setFreeChordRoot(0);
      await tester.pumpAndSettle();

      final labelFinder = find.byKey(const ValueKey('diapason_chord_label_2'));
      expect(labelFinder, findsOneWidget);
      var richText = tester.widget<Text>(labelFinder).textSpan!.toPlainText();
      expect(richText, contains('Do'));

      notifier.toggleTransposeA2();
      await tester.pumpAndSettle();

      richText = tester.widget<Text>(labelFinder).textSpan!.toPlainText();
      expect(richText, contains('Do'));
    },
  );

  testWidgets(
    'TonicNotesMatrixWidget del Acordeón 2 actualiza su etiqueta al activar Tras (mismo acorde)',
    (tester) async {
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

      final bannerFinder = find.byKey(
        const ValueKey('tonic_chord_header_banner_2'),
      );
      expect(bannerFinder, findsOneWidget);
      expect(
        tester.widget<Text>(bannerFinder).textSpan!.toPlainText(),
        contains('Do'),
      );

      notifier.toggleTransposeA2();
      await tester.pumpAndSettle();

      final updatedText = tester
          .widget<Text>(bannerFinder)
          .textSpan!
          .toPlainText();
      expect(updatedText, contains('Do'));
    },
  );

  test(
    'Ind es mutuamente excluyente con Tras y permite acordes independientes en A1 y A2',
    () {
      SharedPreferences.setMockInitialValues({});
      final spy = _SpyAudioEngine();
      final container = ProviderContainer(
        overrides: [audioEngineProvider.overrideWithValue(spy)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      // A1 construye Do Mayor (0)
      notifier.setFreeChordRoot(0);
      // Activar Tras y luego Ind: Ind debe desactivar Tras y **no heredar** nada
      // del Acordeón 1 (ni Constructor ni Compás).
      notifier.toggleTransposeA2();
      expect(
        container.read(accordionSimulatorProvider).isTransposeA2Active,
        isTrue,
      );

      notifier.toggleIndependentA2();
      var state = container.read(accordionSimulatorProvider);
      expect(state.isIndependentA2Active, isTrue);
      expect(state.isTransposeA2Active, isFalse);
      expect(
        state.freeChord2.root,
        -1,
        reason: 'La independencia no hereda el acorde de A1',
      );
      expect(
        state.compasChordFor(2),
        isEmpty,
        reason: 'La independencia no hereda el Compás de A1',
      );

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
    },
  );

  test(
    'setAccordionSyncMode alterna Traslación, Réplica e Independencia de forma idempotente',
    () {
      SharedPreferences.setMockInitialValues({});
      final spy = _SpyAudioEngine();
      final container = ProviderContainer(
        overrides: [audioEngineProvider.overrideWithValue(spy)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      var state = container.read(accordionSimulatorProvider);
      expect(state.accordionSyncMode, AccordionSyncMode.traslacion);

      notifier.setAccordionSyncMode(AccordionSyncMode.traslacion);
      state = container.read(accordionSimulatorProvider);
      expect(state.accordionSyncMode, AccordionSyncMode.traslacion);
      expect(state.isTransposeA2Active, isTrue);
      expect(state.isIndependentA2Active, isFalse);

      // Idempotente: repetir Traslación no alterna el estado.
      notifier.setAccordionSyncMode(AccordionSyncMode.traslacion);
      expect(
        container.read(accordionSimulatorProvider).isTransposeA2Active,
        isTrue,
      );

      // Con Traslación activa, presionar en D1 sincroniza fuelle (A2 mantiene digitación de acorde).
      final btn = state.trebleData1.values.first.first;
      notifier.setBellows(1, BellowsMode.push);
      final mapped = AccordionNoteMapper.translateNote(
        sourceMidi: btn.push,
        sourceButtonId: btn.id,
        sourceTreble: state.trebleData1,
        targetTreble: state.trebleData2,
        preferredBellows: BellowsMode.push,
      );
      expect(mapped, isNotNull);
      notifier.pressButton(btn.id, btn.push);
      state = container.read(accordionSimulatorProvider);
      expect(state.bellows2, mapped!.bellows);
      expect(state.activeButtons, contains('a2_${mapped.buttonId}'));

      notifier.setAccordionSyncMode(AccordionSyncMode.independencia);
      state = container.read(accordionSimulatorProvider);
      expect(state.accordionSyncMode, AccordionSyncMode.independencia);
      expect(state.isIndependentA2Active, isTrue);
      expect(state.isTransposeA2Active, isFalse);
      // Salir de Traslación retira las teclas que hubiera proyectado en D2.
      expect(state.activeButtons.any((b) => b.startsWith('a2_')), isFalse);

      notifier.setAccordionSyncMode(AccordionSyncMode.replica);
      state = container.read(accordionSimulatorProvider);
      expect(state.accordionSyncMode, AccordionSyncMode.replica);
      expect(state.isIndependentA2Active, isFalse);
      expect(state.isTransposeA2Active, isFalse);
    },
  );

  test(
    'setAllSyncLinks activa Traslación con Todo y libera a Independencia con Libre',
    () {
      SharedPreferences.setMockInitialValues({});
      final spy = _SpyAudioEngine();
      final container = ProviderContainer(
        overrides: [audioEngineProvider.overrideWithValue(spy)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      notifier.setAllSyncLinks(false);
      var state = container.read(accordionSimulatorProvider);
      expect(state.accordionSyncMode, AccordionSyncMode.independencia);
      expect(state.syncDiapason, isFalse);
      expect(state.isTransposeA2Active, isFalse);

      notifier.setAllSyncLinks(true);
      state = container.read(accordionSimulatorProvider);
      expect(state.accordionSyncMode, AccordionSyncMode.traslacion);
      expect(state.syncDiapason, isTrue);
      expect(state.isTransposeA2Active, isTrue);
      expect(state.isReplicaA2Active, isFalse);
      expect(state.isIndependentA2Active, isFalse);
    },
  );

  testWidgets(
    'TonicNotesMatrixWidget del Acordeón 2 edita su propio acorde en modo Ind sin alterar A1',
    (tester) async {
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
          .widget<Text>(
            find.byKey(const ValueKey('tonic_chord_header_banner_2')),
          )
          .textSpan!
          .toPlainText();
      expect(bannerText, contains('Fa'));
      expect(bannerText, contains('La'));
      expect(bannerText, contains('Do'));
    },
  );

  test(
    'Tras proyecta pulsacion directa de botones D1 en D2 y sincroniza fuelle bellows1 -> bellows2',
    () {
      SharedPreferences.setMockInitialValues({});
      final spy = _SpyAudioEngine();
      final container = ProviderContainer(
        overrides: [audioEngineProvider.overrideWithValue(spy)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      // A1 = Cinco Letras (offset 0), A2 = Rey Vallenato (offset -3)
      notifier.setBellows(1, BellowsMode.pull);
      notifier.setBellows(2, BellowsMode.push);

      // Al activar Tras, bellows2 se sincroniza con bellows1
      notifier.toggleTransposeA2();
      var state = container.read(accordionSimulatorProvider);
      expect(state.isTransposeA2Active, isTrue);
      expect(state.bellows2, BellowsMode.pull);

      // Cambiar fuelle en D1 sincroniza D2 automáticamente
      notifier.setBellows(1, BellowsMode.push);
      state = container.read(accordionSimulatorProvider);
      expect(state.bellows2, BellowsMode.push);

      // Pulsar botón directo en D1: en Traslación se sincroniza fuelle (A2 mantiene su digitación de acorde).
      final b3A1 = state.trebleData1['row2']!.firstWhere(
        (b) => b.btnIndex == 3,
      );
      spy.notesOn.clear();
      notifier.pressButton(b3A1.id, b3A1.push, accordionNumber: 1);

      state = container.read(accordionSimulatorProvider);
      expect(state.activeButtons.contains('a1_${b3A1.id}'), isTrue);
      expect(state.bellows2, BellowsMode.push);
      expect(spy.notesOn, contains(b3A1.push));
    },
  );

  test(
    'Reproduccion simultanea de 2 archivos de audio y hilera independiente en Diapason 2',
    () {
      SharedPreferences.setMockInitialValues({});
      final spy = _SpyAudioEngine();
      final player1 = _SpyAudioFilePlayer();
      final player2 = _SpyAudioFilePlayer();
      final container = ProviderContainer(
        overrides: [
          audioEngineProvider.overrideWithValue(spy),
          audioFilePlayerProvider.overrideWithValue(player1),
          audioFilePlayer2Provider.overrideWithValue(player2),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      final dummyBytes = Uint8List.fromList(List<int>.filled(32, 1));
      notifier.loadAudioBytes(dummyBytes, 'pista1.wav');
      notifier.loadAudioBytes2(dummyBytes, 'pista2.wav');

      var state = container.read(accordionSimulatorProvider);
      expect(state.loadedAudioFileName, 'pista1.wav');
      expect(state.loadedAudioFileName2, 'pista2.wav');

      notifier.playBothAudioTracks();
      state = container.read(accordionSimulatorProvider);
      expect(player1.playing, isTrue);
      expect(player2.playing, isTrue);
      expect(state.isPlayingAudio, isTrue);
      expect(state.isPlayingAudio2, isTrue);

      notifier.pauseBothAudioTracks();
      state = container.read(accordionSimulatorProvider);
      expect(player1.playing, isFalse);
      expect(player2.playing, isFalse);

      notifier.setTargetHilera2(AccordionHilera.adentro);
      expect(
        container.read(accordionSimulatorProvider).selectedHilera2,
        AccordionHilera.adentro,
      );

      // Con Sincronizar Audios activo, reproducir en uno inicia ambos y pausar en el otro pausa ambos
      notifier.toggleDualAudioSync();
      expect(
        container.read(accordionSimulatorProvider).isDualAudioSynced,
        isTrue,
      );

      notifier.togglePlayAudio();
      expect(player1.playing, isTrue);
      expect(player2.playing, isTrue);

      notifier.toggleAudio2PlayPause();
      expect(player1.playing, isFalse);
      expect(player2.playing, isFalse);

      notifier.toggleAudio2PlayPause();
      expect(player1.playing, isTrue);
      expect(player2.playing, isTrue);

      // Al activar 2da Voz ajusta el pitch de Audio 2 (+4 st en +3a, -8 st en -6a, +12 st en 8a)
      expect(notifier.toggleSecondVoice(), isTrue);
      expect(player2.pitchSemitones, 4);
      expect(
        container.read(accordionSimulatorProvider).audioPitchSemitones2,
        4,
      );

      notifier.setSecondVoiceIntervalMode(SecondVoiceIntervalMode.sixthBelow);
      expect(player2.pitchSemitones, -8);

      notifier.setSecondVoiceIntervalMode(SecondVoiceIntervalMode.octave);
      expect(player2.pitchSemitones, 12);

      // Al desactivar 2da Voz restaura el pitch de Audio 2 a 0
      notifier.toggleSecondVoice();
      expect(player2.pitchSemitones, 0);
    },
  );

  test(
    'Cargar solo Audio 1 y activar 2da Voz espeja el mismo audio en Audio 2 con pitch +4 st',
    () {
      SharedPreferences.setMockInitialValues({});
      final spy = _SpyAudioEngine();
      final player1 = _SpyAudioFilePlayer();
      final player2 = _SpyAudioFilePlayer();
      final container = ProviderContainer(
        overrides: [
          audioEngineProvider.overrideWithValue(spy),
          audioFilePlayerProvider.overrideWithValue(player1),
          audioFilePlayer2Provider.overrideWithValue(player2),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      final dummyBytes = Uint8List.fromList(List<int>.filled(32, 7));
      notifier.loadAudioBytes(dummyBytes, 'melodia.wav');
      expect(player2.isLoaded, isFalse);

      notifier.toggleDualAudioSync();
      expect(notifier.toggleSecondVoice(), isTrue);

      expect(player2.isLoaded, isTrue);
      expect(player2.pitchSemitones, 4);

      notifier.togglePlayAudio();
      expect(player1.playing, isTrue);
      expect(player2.playing, isTrue);
    },
  );

  testWidgets(
    'TrackInfoCardWidget del Diapason 2 muestra Audio 2, Play 1+2 e Hilera D2 sin SYNC; SYNC de D1 incluye Sincronizar Acordeones y Audios',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final spy = _SpyAudioEngine();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [audioEngineProvider.overrideWithValue(spy)],
          child: const MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  TrackInfoCardWidget(),
                  TrackInfoCardWidget(accordionNumber: 2),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('track_audio2_btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('track_audio2_play_btn')), findsNothing);
      expect(
        find.byKey(const ValueKey('track_second_voice_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('track_audio_play_both_btn')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('hilera2_btn_afuera')), findsOneWidget);
      expect(find.byKey(const ValueKey('hilera2_btn_medio')), findsOneWidget);
      expect(find.byKey(const ValueKey('hilera2_btn_adentro')), findsOneWidget);
      // Solo hay 1 botón SYNC (en D1, no en D2)
      expect(
        find.byKey(const ValueKey('unified_sync_menu_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('track_transpose_a2_btn')),
        findsNothing,
      );

      // 2da Voz sin Sincronizar Audios activo no debe activarse
      await tester.tap(find.byKey(const ValueKey('track_second_voice_btn')));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(TrackInfoCardWidget).first),
      );
      expect(
        container.read(accordionSimulatorProvider).isSecondVoiceActive,
        isFalse,
      );

      await tester.tap(find.byKey(const ValueKey('unified_sync_menu_btn')));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('sync_accordions_mode_traslacion')),
        findsOneWidget,
      );
      expect(find.text('Sincronizar Acordeones'), findsOneWidget);
      expect(find.text('Traslación'), findsOneWidget);
      expect(find.text('Réplica'), findsOneWidget);
      expect(find.text('Independencia'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('sync_link_dual_audio')),
        findsOneWidget,
      );
      expect(find.text('Sincronizar Audios'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const ValueKey('sync_accordions_mode_traslacion')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('sync_accordions_mode_traslacion')),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('sync_link_dual_audio')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('sync_link_dual_audio')));
      await tester.pumpAndSettle();

      expect(
        container.read(accordionSimulatorProvider).isTransposeA2Active,
        isTrue,
      );
      expect(
        container.read(accordionSimulatorProvider).isDualAudioSynced,
        isTrue,
      );

      // Ahora con Sincronizar Audios activo, 2da Voz sí se activa
      await tester.tap(find.byKey(const ValueKey('track_second_voice_btn')));
      await tester.pumpAndSettle();
      expect(
        container.read(accordionSimulatorProvider).isSecondVoiceActive,
        isTrue,
      );
    },
  );

  testWidgets(
    'Audio 2 abre AudioHubDialog en el tab Acordeon 2 y permite cambiar a Acordeon 1',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final spy = _SpyAudioEngine();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [audioEngineProvider.overrideWithValue(spy)],
          child: const MaterialApp(
            home: Scaffold(body: TrackInfoCardWidget(accordionNumber: 2)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('track_audio2_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('audio_hub_tab_1')), findsOneWidget);
      expect(find.byKey(const ValueKey('audio_hub_tab_2')), findsOneWidget);
      expect(find.text('Acordeón 1'), findsOneWidget);
      expect(find.text('Acordeón 2'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('audio_hub_tab_1')));
      await tester.pumpAndSettle();
    },
  );

  test(
    'FFI Windows nativo: reproduce Audio 1 y Audio 2 simultaneamente sobre acordeon_engine.dll',
    () async {
      SharedPreferences.setMockInitialValues({});

      Uint8List buildWav({required double freqHz, double seconds = 1.0}) {
        const sampleRate = 44100;
        final numSamples = (sampleRate * seconds).round();
        final dataSize = numSamples * 2;
        final buf = ByteData(44 + dataSize);
        // RIFF header
        buf.setUint8(0, 0x52);
        buf.setUint8(1, 0x49);
        buf.setUint8(2, 0x46);
        buf.setUint8(3, 0x46);
        buf.setUint32(4, 36 + dataSize, Endian.little);
        buf.setUint8(8, 0x57);
        buf.setUint8(9, 0x41);
        buf.setUint8(10, 0x56);
        buf.setUint8(11, 0x45);
        // fmt chunk
        buf.setUint8(12, 0x66);
        buf.setUint8(13, 0x6D);
        buf.setUint8(14, 0x74);
        buf.setUint8(15, 0x20);
        buf.setUint32(16, 16, Endian.little);
        buf.setUint16(20, 1, Endian.little); // PCM
        buf.setUint16(22, 1, Endian.little); // mono
        buf.setUint32(24, sampleRate, Endian.little);
        buf.setUint32(28, sampleRate * 2, Endian.little);
        buf.setUint16(32, 2, Endian.little);
        buf.setUint16(34, 16, Endian.little);
        // data chunk
        buf.setUint8(36, 0x64);
        buf.setUint8(37, 0x61);
        buf.setUint8(38, 0x74);
        buf.setUint8(39, 0x61);
        buf.setUint32(40, dataSize, Endian.little);
        for (int i = 0; i < numSamples; i++) {
          final v = ((i * freqHz / sampleRate) % 1.0) < 0.5 ? 6000 : -6000;
          buf.setInt16(44 + i * 2, v, Endian.little);
        }
        return buf.buffer.asUint8List();
      }

      final p1 = createAudioFilePlayer(trackSlot: 0);
      final p2 = createAudioFilePlayer(trackSlot: 1);
      p1.load(buildWav(freqHz: 440), 'audio/wav');
      p2.load(buildWav(freqHz: 660), 'audio/wav');

      expect(p1.isLoaded, isTrue);
      expect(p2.isLoaded, isTrue);
      expect(p1.durationSeconds, closeTo(1.0, 0.05));
      expect(p2.durationSeconds, closeTo(1.0, 0.05));

      p1.play();
      p2.play();
      p2.setPitchSemitones(4);
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(p1.positionSeconds, greaterThan(0.0));
      expect(p2.positionSeconds, greaterThan(0.0));

      p1.stop();
      p2.stop();
      p2.setPitchSemitones(0);
    },
  );
}
