import 'package:acordeon_flutter/core/audio/acordeon_engine_ffi.dart';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Metrónomo - Chasquido en Rust y disparo sin audio cargado', () {
    test('AcordeonEngineFFI.playClick no lanza excepciones', () {
      final ffi = AcordeonEngineFFI.instance;
      ffi.init();
      expect(
        () => ffi.playClick(isDownbeat: true, volume: 0.9),
        returnsNormally,
      );
    });

    test('toggleMetronome activa el metrónomo aunque no haya audio cargado', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      expect(container.read(accordionSimulatorProvider).loadedAudioFileName, isNull);

      notifier.toggleMetronome();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(container.read(accordionSimulatorProvider).isMetronomeActive, isTrue);

      notifier.toggleMetronome();
      expect(container.read(accordionSimulatorProvider).isMetronomeActive, isFalse);
    });
  });
}
