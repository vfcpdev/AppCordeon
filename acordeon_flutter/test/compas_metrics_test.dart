import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:acordeon_flutter/core/constants/layout_constants.dart';
import 'package:acordeon_flutter/domain/models/audio_analysis_models.dart';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
import 'package:acordeon_flutter/presentation/widgets/measure_grid_widget.dart';

/// Verifica que la **métrica del Compás** (dimensiones de layout y tiempos por
/// pulso) se aplique de forma efectiva y coherente con BPM, offset y velocidad.
///
/// Tripla de Hoare (temporal):
/// - {P}: `bpm > 0` y `offset >= 0`.
/// - {C}: generar/re-metricar la cuadrícula.
/// - {Q}: `startTime(beat) = offset + idx * (60/(bpm*rate))` y `timeText` coherente.
void main() {
  int flatIndex(int bar, int beat) => bar * 4 + beat;

  group('Métrica de layout (única fuente de verdad: CompasCardMetrics)', () {
    test('{P} CompasCardMetrics {Q} cuadrícula aloja 6 compases completos', () {
      // 6 filas completas + padding exterior (8 px).
      expect(
        CompasCardMetrics.gridMaxHeight,
        CompasCardMetrics.visibleMeasureCount * CompasCardMetrics.measureRowHeight + 8,
      );
      expect(
        CompasCardMetrics.measureRowHeight,
        CompasCardMetrics.beatCellHeight + 5.0,
      );
      expect(CompasCardMetrics.visibleMeasureCount, 6);
    });

    testWidgets('{P} Compás montado {Q} ancho = métrica y alto ≈ 6 compases', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: MeasureGridWidget()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Ancho: la métrica declarada se aplica literalmente.
      expect(
        tester.getSize(find.byType(MeasureGridWidget)).width,
        CompasCardMetrics.gridWidth,
      );

      // Alto: la cuadrícula ocupa al menos 6 filas reales.
      final height = tester.getSize(find.byType(MeasureGridWidget)).height;
      expect(
        height,
        greaterThanOrEqualTo(
          CompasCardMetrics.visibleMeasureCount *
                  CompasCardMetrics.measureRowHeight -
              1,
        ),
      );
    });
  });

  group('Métrica temporal por pulso (BPM, offset y velocidad)', () {
    test('{P} BPM 100 {Q} cada pulso dista 0.6 s y los tiempos no se solapan', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(accordionSimulatorProvider.notifier);

      notifier.generateMeasuresForAudio(durationSeconds: 34.0, bpm: 100);
      final state = container.read(accordionSimulatorProvider);

      // Duración 34 s / 0.6 s = 57 pulsos → 15 compases (ceil/4).
      expect(state.measures.length, 15);
      expect(state.measures.every((m) => m.beats.length == 4), isTrue);

      for (var bar = 0; bar < state.measures.length; bar++) {
        for (var beat = 0; beat < 4; beat++) {
          final b = state.measures[bar].beats[beat];
          final expected = flatIndex(bar, beat) * 0.6;
          expect(b.startTime, closeTo(expected, 1e-6),
              reason: 'C${bar + 1}.${beat + 1} startTime');
          expect(b.endTime, closeTo(expected + 0.6, 1e-6));
          expect(b.timeText, isNotEmpty);
        }
      }
    });

    test('{P} BPM 100 {Q} el offset desplaza toda la cuadrícula sin cambiar el intervalo', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(accordionSimulatorProvider.notifier);

      notifier.generateMeasuresForAudio(
        durationSeconds: 34.0,
        bpm: 100,
        startOffset: 1.25,
      );
      final state = container.read(accordionSimulatorProvider);
      // 34 - 1.25 = 32.75 s / 0.6 = 54.58 → 55 pulsos → 14 compases.
      expect(state.measures.length, 14);

      final b0 = state.measures[0].beats[0];
      final b1 = state.measures[0].beats[1];
      expect(b0.startTime, closeTo(1.25, 1e-6));
      expect(b1.startTime! - b0.startTime!, closeTo(0.6, 1e-6));
    });

    test('{P} exactBpm 117.3 {Q} la métrica usa el BPM exacto, no el redondeado', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(accordionSimulatorProvider.notifier);

      notifier.generateMeasuresForAudio(
        durationSeconds: 30.0,
        bpm: 117,
        exactBpm: 117.3,
      );
      final state = container.read(accordionSimulatorProvider);
      final spb = 60.0 / 117.3;
      final beat5 = state.measures[0].beats[1];
      expect(beat5.startTime, closeTo(spb, 1e-6));
      expect(beat5.endTime, closeTo(spb * 2, 1e-6));
    });

    test('{P} reporte BPM 100 {C} cambiar velocidad a 0.5x {Q} la métrica se recalcula', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(accordionSimulatorProvider.notifier);

      notifier.setAudioReport(
        const AudioAnalysisReport(
          duration: 30.0,
          bpm: 100,
          mainKey: KeyDetectionResult(
            rootMod: 0,
            mode: 'major',
            keyNameLat: 'Do Mayor',
            keyNameAle: 'C Major',
            recommendedTuning: 'Genérica',
            recommendedOffset: 0,
            recommendedRow: 'row2',
            correlation: 0.9,
          ),
          chords: [],
        ),
      );
      notifier.generateMeasuresForAudio(durationSeconds: 30.0, bpm: 100);
      var state = container.read(accordionSimulatorProvider);
      expect(state.measures[0].beats[1].startTime, closeTo(0.6, 1e-6));

      // A media velocidad el audio dura el doble: cada pulso es 1.2 s.
      notifier.setAudioPlaybackRate(0.5);
      state = container.read(accordionSimulatorProvider);
      final b0 = state.measures[0].beats[0];
      final b1 = state.measures[0].beats[1];
      final b2 = state.measures[0].beats[2];
      expect(b0.startTime, closeTo(0.0, 1e-6));
      expect(b1.startTime, closeTo(1.2, 1e-6));
      expect(b2.startTime, closeTo(2.4, 1e-6));
      expect(b1.endTime! - b1.startTime!, closeTo(1.2, 1e-6));
    });
  });
}
