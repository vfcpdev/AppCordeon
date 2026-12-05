import 'dart:typed_data';
import 'package:acordeon_flutter/core/constants/enums.dart';
import 'package:acordeon_flutter/domain/models/audio_analysis_models.dart';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
import 'package:acordeon_flutter/presentation/widgets/floating_timeline_compas_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

Uint8List _buildTestWavBytes({int seconds = 6, int sampleRate = 44100}) {
  final numSamples = seconds * sampleRate;
  final dataBytes = numSamples * 2;
  final bytes = ByteData(44 + dataBytes);
  // RIFF header
  bytes.setUint8(0, 0x52);
  bytes.setUint8(1, 0x49);
  bytes.setUint8(2, 0x46);
  bytes.setUint8(3, 0x46);
  bytes.setUint32(4, 36 + dataBytes, Endian.little);
  bytes.setUint8(8, 0x57);
  bytes.setUint8(9, 0x41);
  bytes.setUint8(10, 0x56);
  bytes.setUint8(11, 0x45);
  // fmt
  bytes.setUint8(12, 0x66);
  bytes.setUint8(13, 0x6D);
  bytes.setUint8(14, 0x74);
  bytes.setUint8(15, 0x20);
  bytes.setUint32(16, 16, Endian.little);
  bytes.setUint16(20, 1, Endian.little);
  bytes.setUint16(22, 1, Endian.little);
  bytes.setUint32(24, sampleRate, Endian.little);
  bytes.setUint32(28, sampleRate * 2, Endian.little);
  bytes.setUint16(32, 2, Endian.little);
  bytes.setUint16(34, 16, Endian.little);
  // data
  bytes.setUint8(36, 0x64);
  bytes.setUint8(37, 0x61);
  bytes.setUint8(38, 0x74);
  bytes.setUint8(39, 0x61);
  bytes.setUint32(40, dataBytes, Endian.little);
  return bytes.buffer.asUint8List();
}

void main() {
  group('FloatingTimelineCompasWidget - Controles, Loop A-B y Edición', () {
    testWidgets(
      'renderiza Play/Pausa y -5s en el cabezal de la onda, con scrollbar y manija de arrastre',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: Stack(
                  children: [
                    Consumer(
                      builder: (context, ref, _) {
                        // Activar banda flotante
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (!ref.read(floatingTimelineProvider).isVisible) {
                            ref
                                .read(floatingTimelineProvider.notifier)
                                .toggle();
                          }
                        });
                        return const SizedBox.shrink();
                      },
                    ),
                    const FloatingTimelineCompasWidget(),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final sliderFinder = find.byKey(
          const ValueKey('floating_timeline_slider'),
        );
        final controlsRowFinder = find.byKey(
          const ValueKey('floating_timeline_controls_row'),
        );
        expect(sliderFinder, findsOneWidget);
        expect(controlsRowFinder, findsOneWidget);

        final sliderRect = tester.getRect(sliderFinder);
        final rowRect = tester.getRect(controlsRowFinder);
        expect(rowRect.top, greaterThanOrEqualTo(sliderRect.bottom - 1));

        // El Play/Pausa y el -5s ahora viven en el cabezal rojo de la onda.
        final waveHeadFinder = find.byKey(
          const ValueKey('floating_timeline_wave_head'),
        );
        final playPauseFinder = find.byKey(
          const ValueKey('floating_timeline_play_pause_btn'),
        );
        final rewindFinder = find.byKey(
          const ValueKey('floating_timeline_rewind_5s_btn'),
        );
        final dragHandleFinder = find.byKey(
          const ValueKey('floating_timeline_wave_head_drag_handle'),
        );
        final scrollbarFinder = find.byKey(
          const ValueKey('floating_timeline_wave_scrollbar'),
        );
        final scrollbarThumbFinder = find.byKey(
          const ValueKey('floating_timeline_wave_scrollbar_thumb'),
        );
        expect(waveHeadFinder, findsOneWidget);
        expect(playPauseFinder, findsOneWidget);
        expect(rewindFinder, findsOneWidget);
        expect(dragHandleFinder, findsOneWidget);
        expect(scrollbarFinder, findsOneWidget);
        expect(scrollbarThumbFinder, findsOneWidget);
        expect(
          find.descendant(of: waveHeadFinder, matching: playPauseFinder),
          findsOneWidget,
        );
        expect(
          find.descendant(of: waveHeadFinder, matching: rewindFinder),
          findsOneWidget,
        );
        expect(
          find.descendant(of: waveHeadFinder, matching: dragHandleFinder),
          findsOneWidget,
        );

        final waveHeadRect = tester.getRect(waveHeadFinder);
        final scrollbarRect = tester.getRect(scrollbarFinder);
        final dragHandleRect = tester.getRect(dragHandleFinder);
        final playPauseRect = tester.getRect(playPauseFinder);

        // La scrollbar está en la parte superior de la onda y el cabezal
        // queda justo debajo; la manija de arrastre va debajo de los botones.
        expect(scrollbarRect.bottom, lessThanOrEqualTo(waveHeadRect.top + 1));
        expect(
          dragHandleRect.top,
          greaterThanOrEqualTo(playPauseRect.bottom - 1),
        );
        expect(waveHeadRect.top, greaterThan(rowRect.bottom - 1));

        // El cabezal del slider ya no aloja el transporte.
        final sliderHeadFinder = find.byKey(
          const ValueKey('floating_timeline_slider_head'),
        );
        expect(sliderHeadFinder, findsOneWidget);
        expect(
          find.descendant(of: sliderHeadFinder, matching: playPauseFinder),
          findsNothing,
        );
        expect(
          find.descendant(of: sliderHeadFinder, matching: rewindFinder),
          findsNothing,
        );

        // Ya no hay botones Play y Pause separados en la fila de controles.
        expect(
          find.byKey(const ValueKey('floating_timeline_play_btn')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('floating_timeline_pause_btn')),
          findsNothing,
        );

        expect(
          find.byKey(const ValueKey('floating_timeline_stop_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('floating_timeline_undo_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('floating_timeline_redo_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('floating_timeline_set_a_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('floating_timeline_set_b_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('floating_timeline_loop_ab_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('floating_timeline_optimize_segment_btn')),
          findsOneWidget,
        );

        // Stop queda alineado al borde izquierdo de la fila de controles.
        final stopRect = tester.getRect(
          find.byKey(const ValueKey('floating_timeline_stop_btn')),
        );
        expect(stopRect.left - rowRect.left, lessThan(24.0));
      },
    );

    testWidgets(
      'el botón Play/Pausa del cabezal de la onda alterna su icono sin moverse del cabezal',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final container = ProviderContainer();
        addTearDown(container.dispose);
        container.read(floatingTimelineProvider.notifier).toggle();

        final notifier = container.read(accordionSimulatorProvider.notifier);
        notifier.setAudioReport(
          const AudioAnalysisReport(
            duration: 12.0,
            bpm: 120,
            bpmExact: 120.0,
            firstBeatOffset: 0.0,
            mainKey: KeyDetectionResult(
              rootMod: 0,
              mode: 'major',
              keyNameLat: 'Do Mayor',
              keyNameAle: 'C Major',
              correlation: 0.95,
              recommendedTuning: 'Colibrí',
              recommendedOffset: 0,
              recommendedRow: 'Medio',
            ),
            chords: [],
          ),
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: Scaffold(
                body: Stack(children: [FloatingTimelineCompasWidget()]),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final waveHeadFinder = find.byKey(
          const ValueKey('floating_timeline_wave_head'),
        );
        final playPauseFinder = find.byKey(
          const ValueKey('floating_timeline_play_pause_btn'),
        );
        expect(waveHeadFinder, findsOneWidget);
        expect(
          find.descendant(
            of: playPauseFinder,
            matching: find.byIcon(FontAwesomeIcons.play.data),
          ),
          findsOneWidget,
        );

        // Tocar el transporte del cabezal no debe hacer seek en la base de la
        // onda: el tiempo se conserva al pulsar Play/Pausa.
        notifier.seekAudio(6.0);
        await tester.pump();
        final beforePlayTime = container
            .read(accordionSimulatorProvider)
            .currentAudioTime;
        final startX = tester.getCenter(waveHeadFinder).dx;

        // El mismo botón pasa de Play a Pausa.
        await tester.tap(playPauseFinder);
        await tester.pump();
        expect(
          container.read(accordionSimulatorProvider).isPlayingAudio,
          isTrue,
        );
        expect(
          container.read(accordionSimulatorProvider).currentAudioTime,
          closeTo(beforePlayTime, 0.2),
        );
        expect(
          find.descendant(
            of: playPauseFinder,
            matching: find.byIcon(FontAwesomeIcons.pause.data),
          ),
          findsOneWidget,
        );

        // El cabezal de la línea roja permanece anclado en la onda.
        final movedX = tester.getCenter(waveHeadFinder).dx;
        expect((movedX - startX).abs(), lessThan(2.0));

        // Y vuelve a Play al pausar.
        await tester.tap(playPauseFinder);
        await tester.pump();
        expect(
          container.read(accordionSimulatorProvider).isPlayingAudio,
          isFalse,
        );
        expect(
          find.descendant(
            of: playPauseFinder,
            matching: find.byIcon(FontAwesomeIcons.play.data),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'la scrollbar superior y la manija del cabezal desplazan el tiempo de la onda',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final container = ProviderContainer();
        addTearDown(container.dispose);
        container.read(floatingTimelineProvider.notifier).toggle();

        final notifier = container.read(accordionSimulatorProvider.notifier);
        notifier.loadAudioBytes(
          _buildTestWavBytes(seconds: 12),
          'timeline_scroll.wav',
        );
        notifier.setAudioReport(
          const AudioAnalysisReport(
            duration: 12.0,
            bpm: 120,
            bpmExact: 120.0,
            firstBeatOffset: 0.0,
            mainKey: KeyDetectionResult(
              rootMod: 0,
              mode: 'major',
              keyNameLat: 'Do Mayor',
              keyNameAle: 'C Major',
              correlation: 0.95,
              recommendedTuning: 'Colibrí',
              recommendedOffset: 0,
              recommendedRow: 'Medio',
            ),
            chords: [],
          ),
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: Scaffold(
                body: Stack(children: [FloatingTimelineCompasWidget()]),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final scrollbarFinder = find.byKey(
          const ValueKey('floating_timeline_wave_scrollbar'),
        );
        expect(scrollbarFinder, findsOneWidget);

        // Tocar la scrollbar en el 50 % del ancho salta a la mitad del audio.
        final scrollbarRect = tester.getRect(scrollbarFinder);
        await tester.tapAt(
          Offset(
            scrollbarRect.left + scrollbarRect.width * 0.5,
            scrollbarRect.center.dy,
          ),
        );
        await tester.pumpAndSettle();
        final afterScrollbar = container
            .read(accordionSimulatorProvider)
            .currentAudioTime;
        expect(afterScrollbar, closeTo(6.0, 0.6));

        // Arrastrar la manija del cabezal rojo avanza el tiempo.
        final dragHandleFinder = find.byKey(
          const ValueKey('floating_timeline_wave_head_drag_handle'),
        );
        expect(dragHandleFinder, findsOneWidget);
        await tester.drag(dragHandleFinder, const Offset(40, 0));
        await tester.pumpAndSettle();
        final afterDrag = container
            .read(accordionSimulatorProvider)
            .currentAudioTime;
        expect(afterDrag, greaterThan(afterScrollbar + 0.1));
        expect(afterDrag, lessThanOrEqualTo(12.0));
      },
    );

    testWidgets(
      'la barra espaciadora marca cambios de acorde y el punto permite asignar un acorde',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final container = ProviderContainer();
        addTearDown(container.dispose);
        container.read(floatingTimelineProvider.notifier).toggle();

        final notifier = container.read(accordionSimulatorProvider.notifier);
        notifier.loadAudioBytes(
          _buildTestWavBytes(seconds: 12),
          'timeline_markers.wav',
        );
        notifier.setAudioReport(
          const AudioAnalysisReport(
            duration: 12.0,
            bpm: 120,
            bpmExact: 120.0,
            firstBeatOffset: 0.0,
            mainKey: KeyDetectionResult(
              rootMod: 0,
              mode: 'major',
              keyNameLat: 'Do Mayor',
              keyNameAle: 'C Major',
              correlation: 0.95,
              recommendedTuning: 'Colibrí',
              recommendedOffset: 0,
              recommendedRow: 'Medio',
            ),
            chords: [],
          ),
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: Scaffold(
                body: Stack(children: [FloatingTimelineCompasWidget()]),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final markerFinder = find.byKey(
          const ValueKey('floating_timeline_change_marker_0'),
        );

        // Sin reproducción la barra espaciadora no marca nada.
        await tester.tapAt(
          tester.getCenter(
            find.byKey(const ValueKey('floating_timeline_wave_scrollbar')),
          ),
        );
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        expect(markerFinder, findsNothing);

        // Al reproducir (con el botón del cabezal), la barra espaciadora
        // coloca un punto rojo sin perder el foco de la banda.
        await tester.tap(
          find.byKey(const ValueKey('floating_timeline_play_pause_btn')),
        );
        await tester.pump();
        expect(
          container.read(accordionSimulatorProvider).isPlayingAudio,
          isTrue,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(markerFinder, findsOneWidget);

        // Repetir la pulsación en el mismo instante no duplica el punto.
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(markerFinder, findsOneWidget);

        // El punto es seleccionable y abre el panel para asignar el acorde.
        await tester.tap(markerFinder);
        await tester.pump();
        final assignFinder = find.byKey(
          const ValueKey('floating_timeline_assign_chord_to_marker_btn'),
        );
        expect(
          find.byKey(const ValueKey('floating_timeline_change_marker_panel')),
          findsOneWidget,
        );
        expect(assignFinder, findsOneWidget);

        await tester.tap(assignFinder);
        await tester.pumpAndSettle();
        expect(find.text('Guardar'), findsOneWidget);
        await tester.tap(find.text('Guardar'));
        await tester.pumpAndSettle();

        // El punto desaparece y el acorde queda asignado al beat del cambio.
        expect(markerFinder, findsNothing);
        final state = container.read(accordionSimulatorProvider);
        final assigned = state.measures
            .expand((row) => row.beats)
            .any((beat) => beat.chord.trim().isNotEmpty);
        expect(assigned, isTrue);

        // Detener la reproducción para cancelar el temporizador del transporte.
        if (container.read(accordionSimulatorProvider).isPlayingAudio) {
          notifier.togglePlayAudio();
          await tester.pump();
        }
      },
    );

    testWidgets(
      'el chip de la onda elimina los acordes marcados con Ctrl+Clic',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final container = ProviderContainer();
        addTearDown(container.dispose);
        container.read(floatingTimelineProvider.notifier).toggle();

        final notifier = container.read(accordionSimulatorProvider.notifier);
        notifier.updateMeasureBeat(0, 0, 'Do');
        notifier.updateMeasureBeat(0, 1, 'Sol');
        notifier.updateMeasureBeat(0, 2, 'Re');

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: Scaffold(
                body: Stack(children: [FloatingTimelineCompasWidget()]),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.tap(
          find.byKey(const ValueKey('floating_timeline_chord_badge_0_0')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('floating_timeline_chord_badge_0_1')),
        );
        await tester.pumpAndSettle();
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();

        final waveDeleteFinder = find.byKey(
          const ValueKey('floating_timeline_wave_delete_marked_btn'),
        );
        expect(waveDeleteFinder, findsOneWidget);
        expect(
          find.descendant(
            of: waveDeleteFinder,
            matching: find.textContaining('2 marcados'),
          ),
          findsOneWidget,
        );

        await tester.tap(waveDeleteFinder);
        await tester.pumpAndSettle();

        final updated = container.read(accordionSimulatorProvider);
        expect(updated.measures[0].beats[0].chord, isEmpty);
        expect(updated.measures[0].beats[1].chord, isEmpty);
        expect(updated.measures[0].beats[2].chord, isNotEmpty);
        expect(waveDeleteFinder, findsNothing);
      },
    );

    test('rewindAudioSeconds retrocede 5s y hace clamp a 0.0 si es < 5s', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      notifier.loadAudioBytes(_buildTestWavBytes(seconds: 12), 'test.wav');
      notifier.seekAudio(8.2);
      expect(
        container.read(accordionSimulatorProvider).currentAudioTime,
        closeTo(8.2, 0.05),
      );

      notifier.rewindAudioSeconds(5.0);
      expect(
        container.read(accordionSimulatorProvider).currentAudioTime,
        closeTo(3.2, 0.05),
      );

      notifier.rewindAudioSeconds(5.0);
      expect(
        container.read(accordionSimulatorProvider).currentAudioTime,
        closeTo(0.0, 0.001),
      );
    });

    test(
      'Loop A-B y optimizeChordsInInterval procesan el rango delimitado',
      () async {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final notifier = container.read(accordionSimulatorProvider.notifier);
        notifier.loadAudioBytes(
          _buildTestWavBytes(seconds: 8),
          'loop_test.wav',
        );
        notifier.setAudioReport(
          const AudioAnalysisReport(
            duration: 8.0,
            bpm: 120,
            bpmExact: 120.0,
            firstBeatOffset: 0.0,
            mainKey: KeyDetectionResult(
              rootMod: 0,
              mode: 'major',
              keyNameLat: 'Do Mayor',
              keyNameAle: 'C Major',
              correlation: 0.95,
              recommendedTuning: 'Colibrí',
              recommendedOffset: 0,
              recommendedRow: 'Medio',
            ),
            chords: [
              DetectedChordSegment(
                startTime: 0.0,
                endTime: 2.0,
                rootMod: 0,
                quality: 'maj',
                chordName: 'Do Mayor',
                chordSymbol: 'C',
                noteMods: [0, 4, 7],
                playbackMidis: [48, 52, 55],
                confidence: 0.95,
              ),
              DetectedChordSegment(
                startTime: 2.0,
                endTime: 4.0,
                rootMod: 7,
                quality: 'dom7',
                chordName: 'Sol 7ma',
                chordSymbol: 'G7',
                noteMods: [7, 11, 2, 5],
                playbackMidis: [55, 59, 62, 65],
                confidence: 0.95,
              ),
            ],
          ),
        );

        notifier.setLoopPointA(2.0);
        notifier.setLoopPointB(4.0);
        expect(
          container.read(accordionSimulatorProvider).hasValidLoopAb,
          isTrue,
        );

        notifier.toggleLoopAb();
        expect(
          container.read(accordionSimulatorProvider).isLoopAbEnabled,
          isTrue,
        );

        final updated = await notifier.optimizeChordsInInterval(2.0, 4.0);
        expect(updated, greaterThan(0));

        // Edición y eliminación contextual de acorde
        notifier.updateBeatChordAndBellows(
          barIndex: 0,
          beatIndex: 0,
          chord: 'Sol7',
          bellows: BellowsMode.push,
        );
        final cell = container
            .read(accordionSimulatorProvider)
            .measures[0]
            .beats[0];
        expect(cell.chord, 'Sol7');
        expect(cell.bellows, BellowsMode.push);

        notifier.updateMeasureBeat(0, 0, '');
        expect(
          container.read(accordionSimulatorProvider).measures[0].beats[0].chord,
          isEmpty,
        );
      },
    );

    test('Acordes agregados se sincronizan con markedBeats y se ejecutan', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      // Simular compás con otros beats marcados previamente
      notifier.toggleBeatMark(0, 0);
      expect(
        container.read(accordionSimulatorProvider).markedBeats.contains(0),
        isTrue,
      );

      // Agregar acorde en (0, 2)
      notifier.updateMeasureBeat(0, 2, 'Do');
      expect(
        container.read(accordionSimulatorProvider).markedBeats.contains(2),
        isTrue,
      );

      notifier.auditionBeatChord(0, 2);
      expect(
        container.read(accordionSimulatorProvider).playingChordNotes,
        isNotEmpty,
      );
    });

    testWidgets(
      'Ctrl+Clic selecciona varias etiquetas de acordes y permite eliminarlas juntas',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final container = ProviderContainer();
        addTearDown(container.dispose);
        container.read(floatingTimelineProvider.notifier).toggle();

        final notifier = container.read(accordionSimulatorProvider.notifier);
        notifier.updateMeasureBeat(0, 0, 'Do');
        notifier.updateMeasureBeat(0, 1, 'Sol');
        notifier.updateMeasureBeat(0, 2, 'Re');

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: Scaffold(
                body: Stack(children: [FloatingTimelineCompasWidget()]),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final badge00 = find.byKey(
          const ValueKey('floating_timeline_chord_badge_0_0'),
        );
        final badge01 = find.byKey(
          const ValueKey('floating_timeline_chord_badge_0_1'),
        );
        final badge02 = find.byKey(
          const ValueKey('floating_timeline_chord_badge_0_2'),
        );
        expect(badge00, findsOneWidget);
        expect(badge01, findsOneWidget);
        expect(badge02, findsOneWidget);

        // Selección múltiple manteniendo Control pulsado.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.tap(badge00);
        await tester.pumpAndSettle();
        await tester.tap(badge01);
        await tester.pumpAndSettle();
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();

        expect(
          find.byKey(
            const ValueKey('floating_timeline_chord_selected_marker_0_0'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(
            const ValueKey('floating_timeline_chord_selected_marker_0_1'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(
            const ValueKey('floating_timeline_chord_selected_marker_0_2'),
          ),
          findsNothing,
        );

        final multiChip = find.byKey(
          const ValueKey('floating_timeline_multi_selection_chip'),
        );
        expect(multiChip, findsOneWidget);
        expect(
          find.descendant(
            of: multiChip,
            matching: find.textContaining('2 acordes'),
          ),
          findsOneWidget,
        );

        // El botón elimina únicamente los acordes seleccionados.
        final deleteSelected = find.byKey(
          const ValueKey('floating_timeline_delete_selected_chords_btn'),
        );
        await tester.ensureVisible(deleteSelected);
        await tester.pumpAndSettle();
        await tester.tap(deleteSelected);
        await tester.pumpAndSettle();

        final updated = container.read(accordionSimulatorProvider);
        expect(updated.measures[0].beats[0].chord, isEmpty);
        expect(updated.measures[0].beats[1].chord, isEmpty);
        expect(updated.measures[0].beats[2].chord, isNotEmpty);
        expect(
          find.byKey(const ValueKey('floating_timeline_multi_selection_chip')),
          findsNothing,
        );
      },
    );
  });
}
