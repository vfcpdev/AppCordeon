,import 'package:acordeon_flutter/core/constants/enums.dart';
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

  test('Cinco Letras + Do Mayor restaura voicing predeterminado guardado desde Compás al iniciar', () async {
    SharedPreferences.setMockInitialValues({});

    final c1 = ProviderContainer();
    final n1 = c1.read(accordionSimulatorProvider.notifier);
    // Simular guardado desde el Compás (sin freeChordRoot seleccionado) en Cinco Letras
    n1.applyVoicingSelection(
      voicingIndex: 2,
      bellows: BellowsMode.push,
      accordionNumber: 1,
      chordSymbol: 'C',
      setAsDefault: true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    c1.dispose();

    // Simular reinicio de app: build() pre-carga SharedPreferences
    final c2 = ProviderContainer();
    addTearDown(c2.dispose);
    final n2 = c2.read(accordionSimulatorProvider.notifier);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    // Seleccionar Do Mayor (root 0) en Cinco Letras
    n2.setFreeChordRoot(0);
    final state = c2.read(accordionSimulatorProvider);
    expect(state.compasVoicingIndex, 2);
    expect(state.bellows1, BellowsMode.push);
  });

  test('Custom voicing: agregar, editar y borrar actualiza getCustomVoicings y allChordVoicingsProvider', () {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final notifier = container.read(accordionSimulatorProvider.notifier);
    notifier.setFreeChordRoot(0); // Do

    final baseCount = container.read(allChordVoicingsProvider(1)).length;

    notifier.addCustomVoicing(
      chordSymbol: 'Do',
      name: 'Mi Voicing',
      bellows: BellowsMode.pull,
      buttonIds: {'F1_0', 'F1_1', 'F1_2'},
      accordionNumber: 1,
    );

    final customList = notifier.getCustomVoicings('Do', accordionNumber: 1);
    expect(customList.length, 1);
    expect(customList.first.name, 'Mi Voicing');
    expect(
      container.read(allChordVoicingsProvider(1)).length,
      baseCount + 1,
    );

    // Editar
    notifier.updateCustomVoicing(
      chordSymbol: 'Do',
      id: customList.first.id,
      name: 'Mi Voicing Editado',
      bellows: BellowsMode.push,
      buttonIds: {'F1_0', 'F1_2', 'F1_3'},
      accordionNumber: 1,
    );
    final editedList = notifier.getCustomVoicings('Do', accordionNumber: 1);
    expect(editedList.first.name, 'Mi Voicing Editado');
    expect(editedList.first.bellows, BellowsMode.push);
    expect(editedList.first.buttonIds, {'F1_0', 'F1_2', 'F1_3'});

    // Borrar
    notifier.deleteCustomVoicing(
      chordSymbol: 'Do',
      id: editedList.first.id,
      accordionNumber: 1,
    );
    expect(notifier.getCustomVoicings('Do', accordionNumber: 1), isEmpty);
    expect(container.read(allChordVoicingsProvider(1)).length, baseCount);
  });
}
