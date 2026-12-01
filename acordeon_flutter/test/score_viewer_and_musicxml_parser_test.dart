import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:acordeon_flutter/core/audio/audio_analyzer.dart';
import 'package:acordeon_flutter/core/di/providers.dart';
import 'package:acordeon_flutter/core/storage/file_storage_interface.dart';
import 'package:acordeon_flutter/domain/models/audio_analysis_models.dart';
import 'package:acordeon_flutter/domain/services/musicxml_score_parser.dart';
import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
import 'package:acordeon_flutter/presentation/widgets/audio_analysis_dialog.dart';
import 'package:acordeon_flutter/presentation/widgets/score_viewer_dialog.dart';

const _sampleMusicXml = '''<?xml version="1.0" encoding="UTF-8" standalone="no"?>
<score-partwise version="4.0">
  <work><work-title>Paseo Prueba</work-title></work>
  <part-list>
    <score-part id="P1">
      <part-name>Acordeón (Cinco Letras)</part-name>
    </score-part>
  </part-list>
  <part id="P1">
    <measure number="1">
      <attributes>
        <divisions>4</divisions>
        <key><fifths>-3</fifths><mode>major</mode></key>
        <time><beats>4</beats><beat-type>4</beat-type></time>
        <clef><sign>G</sign><line>2</line></clef>
      </attributes>
      <direction placement="above">
        <direction-type><metronome><beat-unit>quarter</beat-unit><per-minute>120</per-minute></metronome></direction-type>
        <sound tempo="120.00"/>
      </direction>
      <harmony>
        <root><root-step>E</root-step><root-alter>-1</root-alter></root>
        <kind>major</kind>
      </harmony>
      <note>
        <grace slash="yes"/>
        <pitch><step>D</step><octave>5</octave></pitch>
        <voice>1</voice>
        <type>16th</type>
      </note>
      <note>
        <pitch><step>E</step><alter>-1</alter><octave>5</octave></pitch>
        <duration>8</duration>
        <voice>1</voice>
        <type>half</type>
        <lyric number="1"><syllabic>single</syllabic><text>▼ H2-6+7</text></lyric>
      </note>
      <note>
        <chord/>
        <pitch><step>G</step><octave>5</octave></pitch>
        <duration>8</duration>
        <voice>1</voice>
        <type>half</type>
      </note>
      <note>
        <pitch><step>B</step><alter>-1</alter><octave>5</octave></pitch>
        <duration>8</duration>
        <tie type="start"/>
        <voice>1</voice>
        <type>half</type>
      </note>
    </measure>
    <measure number="2">
      <harmony>
        <root><root-step>B</root-step><root-alter>-1</root-alter></root>
        <kind text="7">dominant</kind>
      </harmony>
      <note>
        <pitch><step>B</step><alter>-1</alter><octave>5</octave></pitch>
        <duration>4</duration>
        <tie type="stop"/>
        <voice>1</voice>
        <type>quarter</type>
      </note>
      <note>
        <rest/>
        <duration>12</duration>
        <voice>1</voice>
        <type>half</type>
        <dot/>
      </note>
    </measure>
  </part>
</score-partwise>''';

class _FakeScoreTranscriberAnalyzer implements ScoreTranscriberAudioAnalyzer {
  final List<bool> vocalFlags = [];

  @override
  Future<AudioAnalysisReport> analyzeAudio(Uint8List bytes, String fileName) async {
    return AudioAnalysisReport.placeholder(120);
  }

  @override
  String? exportMelodyMusicXml({
    Uint8List? encodedBytes,
    required double bpm,
    required double startOffset,
    required int tuningOffset,
    required bool vocalSuppression,
    required String title,
  }) {
    vocalFlags.add(vocalSuppression);
    final label = vocalSuppression ? 'Con Voz Filtrada' : 'Instrumental';
    return _sampleMusicXml.replaceFirst('Paseo Prueba', '$title - $label');
  }
}

class _MemoryStorage implements FileStorageService {
  final Map<String, String> saved = {};

  @override
  Future<void> saveFile({required String fileName, required String content}) async {
    saved[fileName] = content;
  }

  @override
  Future<String?> pickTextFile({List<String>? allowedExtensions}) async => null;
}

void main() {
  group('MusicXmlScoreParser', () {
    const parser = MusicXmlScoreParser();

    test('parsea armadura, dobles cuerdas, apoyaturas, ligaduras, cifrado y tablatura', () {
      final doc = parser.parse(_sampleMusicXml);

      expect(doc.title, 'Paseo Prueba');
      expect(doc.partName, 'Acordeón (Cinco Letras)');
      expect(doc.bpm, 120.0);
      expect(doc.fifths, -3);
      expect(doc.beatsPerBar, 4);
      expect(doc.beatType, 4);
      expect(doc.measures, hasLength(2));
      expect(doc.totalNoteCount, 2); // Eb5(+G5) y Bb5 (el tie stop no suma nota nueva)

      final m1 = doc.measures[0];
      expect(m1.harmonies.single.symbol, 'Eb');
      expect(m1.harmonies.single.tickInMeasure, 0);
      expect(m1.events, hasLength(2));

      final ev1 = m1.events[0];
      expect(ev1.graceNotes, hasLength(1));
      expect(ev1.graceNotes.first.midiNote, 74); // D5
      expect(ev1.pitches.map((p) => p.midiNote).toList(), [75, 79]); // Eb5 + G5
      expect(ev1.buttonTab, '▼ H2-6+7');
      expect(ev1.isClosingBellows, isTrue);
      expect(ev1.startTimeSec, closeTo(0.0, 0.001));
      expect(ev1.endTimeSec, closeTo(1.0, 0.001));

      final ev2 = m1.events[1];
      expect(ev2.tieStart, isTrue);
      expect(ev2.pitches.single.midiNote, 82); // Bb5

      final m2 = doc.measures[1];
      expect(m2.harmonies.single.symbol, 'Bb7');
      expect(m2.events[0].tieStop, isTrue);
      expect(m2.events[1].isRest, isTrue);
      expect(m2.events[1].isDotted, isTrue);
    });
  });

  group('ScoreViewerDialog', () {
    testWidgets('renderiza partitura desde audio analizado, conmuta modo vocal y exporta .musicxml',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final analyzer = _FakeScoreTranscriberAnalyzer();
      final storage = _MemoryStorage();
      final container = ProviderContainer(
        overrides: [
          audioAnalyzerProvider.overrideWithValue(analyzer),
          fileStorageProvider.overrideWithValue(storage),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(accordionSimulatorProvider.notifier);
      final report = AudioAnalysisReport.placeholder(120).copyWith(duration: 4.0);
      notifier.replaceState(
        container.read(accordionSimulatorProvider).copyWith(
              audioReport: report,
              loadedAudioFileName: 'la_gota_fria.mp3',
            ),
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: ScoreViewerDialog()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('la_gota_fria - Instrumental'), findsOneWidget);
      expect(find.byKey(const ValueKey('score_sheet_canvas')), findsOneWidget);
      expect(analyzer.vocalFlags, [false]);

      // Cambiar a modo Canción con Voz en vivo
      await tester.tap(find.byKey(const ValueKey('score_mode_vocal_btn')));
      await tester.pumpAndSettle();
      expect(find.text('la_gota_fria - Con Voz Filtrada'), findsOneWidget);
      expect(analyzer.vocalFlags, [false, true]);

      // Ocultar y volver a mostrar tablatura
      await tester.tap(find.byKey(const ValueKey('score_toggle_tab_btn')));
      await tester.pumpAndSettle();
      expect(find.text('▼ Cerrando fuelle (Hilera-Botón)'), findsNothing);

      // Guardar .musicxml
      await tester.tap(find.byKey(const ValueKey('score_save_file_btn')));
      await tester.pumpAndSettle();
      expect(storage.saved.containsKey('la_gota_fria_voz_filtrada.musicxml'), isTrue);

      // Tocar sobre el pentagrama posiciona el audio
      await tester.tap(find.byKey(const ValueKey('score_sheet_canvas')));
      await tester.pump();
      expect(container.read(accordionSimulatorProvider).currentAudioTime, greaterThanOrEqualTo(0.0));
    });

    testWidgets('AudioAnalysisDialog abre ScoreViewerDialog mediante Ver Partitura',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final analyzer = _FakeScoreTranscriberAnalyzer();
      final container = ProviderContainer(
        overrides: [audioAnalyzerProvider.overrideWithValue(analyzer)],
      );
      addTearDown(container.dispose);

      final report = AudioAnalysisReport.placeholder(120).copyWith(duration: 4.0);
      container.read(accordionSimulatorProvider.notifier).replaceState(
            container.read(accordionSimulatorProvider).copyWith(
                  audioReport: report,
                  loadedAudioFileName: 'paseo.wav',
                ),
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: AudioAnalysisDialog(report: report, fileName: 'paseo.wav'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('dialog_view_score_btn')));
      await tester.pumpAndSettle();

      expect(find.byType(ScoreViewerDialog), findsOneWidget);
      expect(find.text('paseo - Instrumental'), findsOneWidget);
    });
  });
}
