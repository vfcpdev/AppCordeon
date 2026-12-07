import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Fase 2: compasVoicingIndex es independiente entre A1 y A2', () {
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
}
