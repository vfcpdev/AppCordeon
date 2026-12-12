import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:acordeon_flutter/core/constants/enums.dart';
import 'package:acordeon_flutter/domain/models/free_chord_state.dart';
import 'package:acordeon_flutter/domain/models/tuning.dart';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';

void main() {
  group('Independencia A1/A2 (split por acordeón)', () {
    test('panelFor expone slices independientes A1/A2', () {
      final state = AccordionSimulatorState(
        notation: NotationMode.latina,
        showDiapason1: true,
        showDiapason2: true,
        tuning1: const TuningDefinition(id: 'test', name: 'Test', rowsDescription: '', offset: 0, preferFlats: false),
        bellows1: BellowsMode.push,
        isBass1Collapsed: false,
        mirror1: false,
        volume1: 0.8,
        isMuted1: false,
        tuning2: const TuningDefinition(id: 'test', name: 'Test', rowsDescription: '', offset: 0, preferFlats: false),
        bellows2: BellowsMode.pull,
        isBass2Collapsed: true,
        mirror2: true,
        volume2: 0.5,
        isMuted2: true,
        syncVolume: false,
        activeButtons: const {},
        syncDiapason: true,
        playingChordNotes: const {},
        sequenceMode: false,
        visibleGridRows: 4,
        measures: const [],
        detectorMode: false,
        detectorDirection: 'push',
        detectorSelectedButtons: const [],
        dock: const DockState(),
        freeChord: const FreeChordState(root: 0, type: 'maj'),
        freeChord2: const FreeChordState(root: 7, type: 'min'),
      );

      expect(state.panel1.accordionNumber, 1);
      expect(state.panel2.accordionNumber, 2);
      expect(state.panel1.bellows, BellowsMode.push);
      expect(state.panel2.bellows, BellowsMode.pull);
      expect(state.panel1.freeChord.type, 'maj');
      expect(state.panel2.freeChord.type, 'min');
      expect(state.panel1.isMuted, false);
      expect(state.panel2.isMuted, true);
    });

    test('copyWithPanel actualiza solo el acordeón objetivo', () {
      final state = AccordionSimulatorState(
        notation: NotationMode.latina,
        showDiapason1: true,
        showDiapason2: true,
        tuning1: const TuningDefinition(id: 'test', name: 'Test', rowsDescription: '', offset: 0, preferFlats: false),
        bellows1: BellowsMode.push,
        isBass1Collapsed: false,
        mirror1: false,
        volume1: 0.8,
        isMuted1: false,
        tuning2: const TuningDefinition(id: 'test', name: 'Test', rowsDescription: '', offset: 0, preferFlats: false),
        bellows2: BellowsMode.pull,
        isBass2Collapsed: false,
        mirror2: false,
        volume2: 0.7,
        isMuted2: false,
        syncVolume: false,
        activeButtons: const {},
        syncDiapason: true,
        playingChordNotes: const {},
        sequenceMode: false,
        visibleGridRows: 4,
        measures: const [],
        detectorMode: false,
        detectorDirection: 'push',
        detectorSelectedButtons: const [],
        dock: const DockState(),
      );

      final updated = state.copyWithPanel(
        state.panel2.copyWith(bellows: BellowsMode.push, isMuted: true, volume: 0.2),
      );

      expect(updated.bellows2, BellowsMode.push);
      expect(updated.isMuted2, true);
      expect(updated.volume2, 0.2);
      // A1 intacto
      expect(updated.bellows1, BellowsMode.push);
      expect(updated.isMuted1, false);
      expect(updated.volume1, 0.8);
    });

    test('accordionPanelStateProvider refleja el slice por acordeón', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final p1 = container.read(accordionPanelStateProvider(1));
      final p2 = container.read(accordionPanelStateProvider(2));

      expect(p1.accordionNumber, 1);
      expect(p2.accordionNumber, 2);
      expect(p1.isVisible, true);
      expect(p2.isVisible, true);
    });

    test('controlador por acordeón mutea solo su acordeón', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final c2 = container.read(accordionPanelControllerProvider(2));
      c2.toggleMute();

      final s = container.read(accordionSimulatorProvider);
      expect(s.isMuted2, true);
      expect(s.isMuted1, false);
    });
  });
}
