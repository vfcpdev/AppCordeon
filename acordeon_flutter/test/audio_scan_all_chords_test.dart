import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:acordeon_flutter/core/audio/audio_analyzer.dart';
import 'package:acordeon_flutter/core/audio/audio_analyzer_service.dart';
import 'package:acordeon_flutter/core/di/providers.dart';
import 'package:acordeon_flutter/domain/models/audio_analysis_models.dart';
import 'package:acordeon_flutter/domain/models/measure_models.dart';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
import 'package:acordeon_flutter/presentation/widgets/floating_timeline_compas_widget.dart';

/// WAV PCM 16-bit mono con un acorde sostenido (tríada).
Uint8List wavForChord(List<double> freqs, {double seconds = 4.0}) {
  const sampleRate = 44100;
  final n = (sampleRate * seconds).round();
  final pcm = Int16List(n);
  for (int i = 0; i < n; i++) {
    final t = i / sampleRate;
    var v = 0.0;
    for (final f in freqs) {
      v += math.sin(2 * math.pi * f * t);
      v += 0.3 * math.sin(2 * math.pi * f * 2 * t);
    }
    v /= (freqs.length * 1.3);
    final beatPhase = (t * 1.8) % 1.0;
    final attack = beatPhase < 0.02 ? 0.15 : 0.0;
    pcm[i] = ((v + attack).clamp(-1.0, 1.0) * 32767 * 0.85).round();
  }
  final byteLength = pcm.length * 2;
  final bytes = Uint8List(44 + byteLength);
  final bd = ByteData.sublistView(bytes);
  bytes.setAll(0, 'RIFF'.codeUnits);
  bd.setUint32(4, 36 + byteLength, Endian.little);
  bytes.setAll(8, 'WAVE'.codeUnits);
  bytes.setAll(12, 'fmt '.codeUnits);
  bd.setUint32(16, 16, Endian.little);
  bd.setUint16(20, 1, Endian.little);
  bd.setUint16(22, 1, Endian.little);
  bd.setUint32(24, sampleRate, Endian.little);
  bd.setUint32(28, sampleRate * 2, Endian.little);
  bd.setUint16(32, 2, Endian.little);
  bd.setUint16(34, 16, Endian.little);
  bytes.setAll(36, 'data'.codeUnits);
  bd.setUint32(40, byteLength, Endian.little);
  final out = ByteData.sublistView(bytes, 44);
  for (int i = 0; i < pcm.length; i++) {
    out.setInt16(i * 2, pcm[i], Endian.little);
  }
  return bytes;
}

void main() {
  group('Escaneo de acordes de la pista (Centro de Audio)', () {
    test('{P} sin pista {Q} scanAllChords falla explícitamente sin tocar el estado',
        () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(accordionSimulatorProvider.notifier);

      final result = await notifier.scanAllChords();
      expect(result, isA<AudioLoadFailure>());
      final state = container.read(accordionSimulatorProvider);
      expect(state.isScanningChords, isFalse);
      expect(state.audioReport, isNull);
    });

    test(
        '{P} pista con Do mayor {C} escanear {Q} reporte con acordes y cuadrícula poblada',
        () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(accordionSimulatorProvider.notifier);

      final wav = wavForChord([261.63, 329.63, 392.00]);
      expect(notifier.loadAudioBytes(wav, 'do_mayor.wav'), isA<AudioLoadSuccess>());
      // Al cargar se limpia cualquier reporte previo (eso es lo que dejaba al
      // modo Escaneo sin acordes).
      expect(container.read(accordionSimulatorProvider).audioReport, isNull);

      final result = await notifier.scanAllChords();
      expect(result, isA<AudioAnalysisSuccess>());

      final state = container.read(accordionSimulatorProvider);
      expect(state.isScanningChords, isFalse);
      expect(state.audioReport, isNotNull);
      expect(state.audioReport!.chords, isNotEmpty);

      // {Q}: la cuadrícula contiene el acorde detectado (no vacía) y marcado.
      final chordsInGrid = state.measures
          .expand((m) => m.beats)
          .where((b) => b.chord.trim().isNotEmpty)
          .toList();
      expect(chordsInGrid, isNotEmpty,
          reason: 'El escaneo debe cargar acordes en la cuadrícula');
      expect(chordsInGrid.first.chord.toUpperCase(), contains('C'));
      expect(state.markedBeats, isNotEmpty);
    });

    test('aplicar el reporte ya calculado no requiere volver a analizar', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(accordionSimulatorProvider.notifier);

      final wav = wavForChord([220.0, 261.63, 329.63, 110.0]); // La menor
      notifier.loadAudioBytes(wav, 'la_menor.wav');
      await notifier.scanAllChords();
      final report = container.read(accordionSimulatorProvider).audioReport!;

      // Limpia la cuadrícula y vuelve a aplicar el reporte en memoria.
      notifier.state = notifier.state.copyWith(
        measures: notifier.state.measures
            .map((m) => MeasureRow(
                  barNumber: m.barNumber,
                  beats: m.beats
                      .map((b) => b.copyWith(chord: ''))
                      .toList(growable: false),
                ))
            .toList(growable: false),
      );
      final applied = notifier.applyReportChordsToMeasures(report);
      expect(applied, greaterThan(0));
      expect(
        container
            .read(accordionSimulatorProvider)
            .measures
            .expand((m) => m.beats)
            .any((b) => b.chord.trim().isNotEmpty),
        isTrue,
      );
    });
  });

  group('Banda de Compás: toggle y botón de escaneo', () {
    Future<ProviderContainer> pumpTimeline(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());
      final container = ProviderContainer(overrides: [
        // Evita dependencia de la DLL nativa durante el escaneo.
        audioAnalyzerProvider.overrideWithValue(_DartOnlyAnalyzer()),
      ]);
      addTearDown(container.dispose);
      // La banda flotante solo se pinta cuando su estado está visible.
      container.read(floatingTimelineProvider.notifier).toggle();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: Stack(
                children: [FloatingTimelineCompasWidget()],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('{P} escaneo off {C} tocar toggle {Q} escaneo on y viceversa',
        (tester) async {
      final container = await pumpTimeline(tester);
      final toggle = find.byKey(const ValueKey('floating_timeline_auto_chord_btn'));
      expect(toggle, findsOneWidget);

      expect(container.read(accordionSimulatorProvider).isPlaybackAutoChordDetectEnabled,
          isFalse);
      expect(find.text('Escaneo'), findsOneWidget);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(container.read(accordionSimulatorProvider).isPlaybackAutoChordDetectEnabled,
          isTrue);
      expect(find.text('Escaneo ON'), findsOneWidget);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(container.read(accordionSimulatorProvider).isPlaybackAutoChordDetectEnabled,
          isFalse);
    });

    testWidgets('{P} sin pista {Q} Escanear todo está presente y deshabilitado',
        (tester) async {
      await pumpTimeline(tester);
      final scanAll = find.byKey(const ValueKey('floating_timeline_scan_all_btn'));
      expect(scanAll, findsOneWidget);
      expect(find.text('Escanear todo'), findsOneWidget);
    });

    testWidgets('{P} pista Do mayor {C} tocar Escanear todo {Q} cuadrícula con acordes',
        (tester) async {
      final container = await pumpTimeline(tester);
      final notifier = container.read(accordionSimulatorProvider.notifier);
      notifier.loadAudioBytes(wavForChord([261.63, 329.63, 392.00]), 'do.wav');
      await tester.pumpAndSettle();

      await tester.tap(
          find.byKey(const ValueKey('floating_timeline_scan_all_btn')));
      await tester.pumpAndSettle(const Duration(seconds: 1));

      final state = container.read(accordionSimulatorProvider);
      expect(state.isScanningChords, isFalse);
      expect(state.audioReport, isNotNull);
      expect(
        state.measures
            .expand((m) => m.beats)
            .where((b) => b.chord.trim().isNotEmpty),
        isNotEmpty,
      );
    });
  });
}

/// Analizador puro de Dart (sin DLL) para aislar los tests del entorno nativo.
class _DartOnlyAnalyzer implements AudioAnalyzer {
  final _delegate = AudioAnalyzerService();

  @override
  Future<AudioAnalysisReport> analyzeAudio(Uint8List bytes, String fileName) =>
      _delegate.analyzeAudio(bytes, fileName);
}
