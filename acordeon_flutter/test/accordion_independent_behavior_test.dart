import 'package:acordeon_flutter/core/audio/audio_engine_bridge.dart';
import 'package:acordeon_flutter/core/di/providers.dart';
import 'package:acordeon_flutter/domain/models/diapason_state.dart';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingAudioEngine implements AudioEngine, PanelAudioEngine {
  final List<int> notesOn = [];
  final List<int> notesOff = [];
  final List<(int, int)> panelNotesOn = [];
  final Map<int, double> panelVolumes = {1: 0.8, 2: 0.8};

  @override
  Future<void> init({double sampleRate = 44100.0}) async {}

  @override
  void noteOn(int midiNote, {double velocity = 0.8}) => notesOn.add(midiNote);

  @override
  void noteOff(int midiNote) => notesOff.add(midiNote);

  @override
  void noteOnForPanel(
    int accordionNumber,
    int midiNote, {
    double velocity = 0.8,
  }) {
    panelNotesOn.add((accordionNumber, midiNote));
    noteOn(midiNote, velocity: velocity);
  }

  @override
  void noteOffForPanel(int accordionNumber, int midiNote) {
    notesOff.add(midiNote);
  }

  @override
  void allNotesOffForPanel(int accordionNumber) {}

  @override
  void setPanelVolume(int accordionNumber, double volume) {
    panelVolumes[accordionNumber] = volume;
  }

  @override
  void allNotesOff() {}

  @override
  void setVolume(double volume) {}

  @override
  void playPercussiveClick({bool isDownbeat = true, double volume = 0.8}) {}
}

void main() {
  test(
    'A2 independiente reproduce su compás y no hereda marcas ni mute de A1',
    () {
      final engine = _RecordingAudioEngine();
      final container = ProviderContainer(
        overrides: [audioEngineProvider.overrideWithValue(engine)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      notifier.setAccordionSyncMode(AccordionSyncMode.independencia);
      notifier.updateMeasureBeat(0, 0, 'Do');
      notifier.updateMeasureBeat(0, 1, 'Fa', accordionNumber: 1);
      notifier.updateMeasureBeat(0, 1, 'Sol', accordionNumber: 2);
      notifier.toggleBeatMark(0, 0, accordionNumber: 1);
      notifier.toggleMuteMeasure(0, accordionNumber: 1);

      notifier.auditionBeatChord(0, 1, accordionNumber: 2);

      final state = container.read(accordionSimulatorProvider);
      expect(state.compasGridFor(1).getChord(0, 1), 'Fa');
      expect(state.compasGridFor(2).getChord(0, 1), 'Sol');
      expect(state.playingChordNotes2.map((midi) => midi % 12).toSet(), {
        7,
        11,
        2,
      });
      expect(engine.notesOn.map((midi) => midi % 12).toSet(), {7, 11, 2});
      expect(engine.panelNotesOn.map((entry) => entry.$1).toSet(), {2});
      expect(state.mutedMeasuresFor(1), contains(0));
      expect(state.mutedMeasuresFor(2), isEmpty);
    },
  );

  test(
    'la firma y asignación masiva del compás son propias de A2 independiente',
    () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      notifier.setAccordionSyncMode(AccordionSyncMode.independencia);
      notifier.updateMeasureBeat(0, 0, 'Sol', accordionNumber: 2);
      notifier.setCompasTimeSignature('6/8', accordionNumber: 2);
      notifier.toggleMultiBeatAssignmentMode(accordionNumber: 2);

      final state = container.read(accordionSimulatorProvider);
      expect(state.compasTimeSignatureFor(1), '4/4');
      expect(state.compasTimeSignatureFor(2), '6/8');
      expect(state.compasGridFor(2).measures.first.beats, hasLength(6));
      expect(state.isMultiBeatAssignmentModeFor(1), isFalse);
      expect(state.isMultiBeatAssignmentModeFor(2), isTrue);
    },
  );

  test(
    'el detector de A2 resalta sus botones sin consumir el detector de A1',
    () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      notifier.setAccordionSyncMode(AccordionSyncMode.independencia);
      notifier.toggleDetectorMode(accordionNumber: 2);
      notifier.toggleDetectorButton('row1_0', 64, accordionNumber: 2);

      final state = container.read(accordionSimulatorProvider);
      expect(state.detectorMode, isFalse);
      expect(state.detectorMode2, isTrue);
      final selectedButton = state.trebleData2['row1']!.first;
      expect(
        container.read(activeChordPitchClassesProvider(2)),
        containsAll({selectedButton.push % 12, selectedButton.pull % 12}),
      );
      expect(container.read(activeChordPitchClassesProvider(1)), isEmpty);
    },
  );

  test('la escala de A2 independiente conserva velocidad y reproducción', () {
    final engine = _RecordingAudioEngine();
    final container = ProviderContainer(
      overrides: [audioEngineProvider.overrideWithValue(engine)],
    );
    addTearDown(container.dispose);

    final notifier = container.read(accordionSimulatorProvider.notifier);
    notifier.setAccordionSyncMode(AccordionSyncMode.independencia);
    notifier.setFreeChordRoot(0, accordionNumber: 2);
    notifier.setScaleSpeed(1.7, accordionNumber: 2);

    expect(notifier.getScaleMidiSequence(accordionNumber: 2), isNotEmpty);
    notifier.playScaleSequence(fullRange: true, accordionNumber: 2);

    final state = container.read(accordionSimulatorProvider);
    expect(state.scaleSpeedFor(1), 1.0);
    expect(state.scaleSpeedFor(2), 1.7);
    expect(state.isScaleFullRangeFor(1), isFalse);
    expect(state.isScaleFullRangeFor(2), isTrue);
    expect(state.isPlayingScaleFor(1), isFalse);
    expect(state.isPlayingScaleFor(2), isTrue);

    notifier.stopScaleSequence(accordionNumber: 2);
    expect(
      container.read(accordionSimulatorProvider).isPlayingScaleFor(2),
      isFalse,
    );
  });

  test('el volumen y mute de A2 no cambian la ganancia de A1', () {
    final engine = _RecordingAudioEngine();
    final container = ProviderContainer(
      overrides: [audioEngineProvider.overrideWithValue(engine)],
    );
    addTearDown(container.dispose);

    final notifier = container.read(accordionSimulatorProvider.notifier);
    notifier.setAccordionSyncMode(AccordionSyncMode.independencia);
    notifier.toggleSyncVolume();
    notifier.setVolume(2, 0.35);

    var state = container.read(accordionSimulatorProvider);
    expect(state.syncVolume, isFalse);
    expect(state.volume1, 0.8);
    expect(state.volume2, 0.35);
    expect(engine.panelVolumes[1], 0.8);
    expect(engine.panelVolumes[2], 0.35);

    notifier.toggleMute(2);
    expect(engine.panelVolumes[1], 0.8);
    expect(engine.panelVolumes[2], 0.0);
    notifier.toggleMute(2);
    state = container.read(accordionSimulatorProvider);
    expect(state.isMuted2, isFalse);
    expect(engine.panelVolumes[2], 0.35);
  });
}
