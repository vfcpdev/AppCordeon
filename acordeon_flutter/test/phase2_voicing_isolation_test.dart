import 'package:acordeon_flutter/core/constants/enums.dart';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Fase 2: compasVoicingIndex es independiente entre A1 y A2', () {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final notifier = container.read(accordionSimulatorProvider.notifier);

    notifier.nextCompasVoicing(4, accordionNumber: 1);
    expect(container.read(accordionSimulatorProvider).compasVoicingIndex, 1);
    expect(container.read(accordionSimulatorProvider).compasVoicingIndex2, 0);

    notifier.nextCompasVoicing(3, accordionNumber: 2);
    notifier.nextCompasVoicing(3, accordionNumber: 2);
    expect(container.read(accordionSimulatorProvider).compasVoicingIndex, 1);
    expect(container.read(accordionSimulatorProvider).compasVoicingIndex2, 2);

    notifier.previousCompasVoicing(3, accordionNumber: 2);
    expect(container.read(accordionSimulatorProvider).compasVoicingIndex2, 1);
    expect(container.read(accordionSimulatorProvider).compasVoicingIndex, 1);
  });

  test('Fase 2: voicing de A2 persiste en SharedPreferences independiente de A1 incluso con misma afinación', () async {
    SharedPreferences.setMockInitialValues({});

    final container1 = ProviderContainer();
    final n1 = container1.read(accordionSimulatorProvider.notifier);

    // Igualar afinación en ambos diapasones para comprobar independencia real
    final t1 = container1.read(accordionSimulatorProvider).tuning1;
    n1.setTuning2(t1);
    n1.setFreeChordRoot(2); // D maj

    n1.applyVoicingSelection(
      voicingIndex: 1,
      bellows: BellowsMode.pull,
      accordionNumber: 1,
      chordSymbol: 'D',
      setAsDefault: true,
    );
    n1.applyVoicingSelection(
      voicingIndex: 3,
      bellows: BellowsMode.push,
      accordionNumber: 2,
      chordSymbol: 'D',
      setAsDefault: true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    container1.dispose();

    // Nuevo contenedor: simula reinicio de la app cargando SharedPreferences
    final container2 = ProviderContainer();
    addTearDown(container2.dispose);
    final n2 = container2.read(accordionSimulatorProvider.notifier);
    n2.setTuning2(t1);

    n2.getDefaultChordVoicing('D', accordionNumber: 1);
    // Esperar a que termine _loadPersistedVoicings async
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final def1Loaded = n2.getDefaultChordVoicing('D', accordionNumber: 1);
    final def2Loaded = n2.getDefaultChordVoicing('D', accordionNumber: 2);

    expect(def1Loaded?.index, 1);
    expect(def1Loaded?.bellows, BellowsMode.pull);
    expect(def2Loaded?.index, 3);
    expect(def2Loaded?.bellows, BellowsMode.push);

    // Al seleccionar D en Acorde Libre, restaura independientemente A1 y A2
    n2.setFreeChordRoot(2);
    final state = container2.read(accordionSimulatorProvider);
    expect(state.compasVoicingIndex, 1);
    expect(state.bellows1, BellowsMode.pull);
    expect(state.compasVoicingIndex2, 3);
    expect(state.bellows2, BellowsMode.push);
  });
}
