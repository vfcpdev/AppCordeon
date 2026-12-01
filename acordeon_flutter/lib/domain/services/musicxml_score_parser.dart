import 'package:xml/xml.dart';
import '../models/score_models.dart';

/// Parsea un documento MusicXML (`score-partwise`) en un [ScoreDocument] listo para
/// renderizado vectorial en pentagrama y sincronización temporal con el reproductor.
class MusicXmlScoreParser {
  const MusicXmlScoreParser();

  ScoreDocument parse(
    String xmlContent, {
    double fallbackBpm = 120.0,
    double startOffsetSec = 0.0,
  }) {
    final doc = XmlDocument.parse(xmlContent);
    final root = doc.rootElement;
    if (root.name.local != 'score-partwise') {
      throw const FormatException('El documento no es un MusicXML score-partwise válido.');
    }

    final workTitle = _firstText(root, 'work-title') ??
        _firstText(root, 'movement-title') ??
        'Partitura de Acordeón';
    final partName = _firstText(root, 'part-name') ?? 'Acordeón Diatónico';

    final part = root.childElements.firstWhere(
      (e) => e.name.local == 'part',
      orElse: () => throw const FormatException('MusicXML sin elemento <part>.'),
    );

    int divisions = 4;
    int fifths = 0;
    String mode = 'major';
    int beatsPerBar = 4;
    int beatType = 4;
    double bpm = fallbackBpm > 0 ? fallbackBpm : 120.0;

    // Primera lectura rápida de tempo en compás 1 si viene en <sound tempo="..."/>
    for (final m in part.childElements.where((e) => e.name.local == 'measure')) {
      for (final dir in m.childElements.where((e) => e.name.local == 'direction')) {
        final sound = _child(dir, 'sound');
        final tAttr = double.tryParse(sound?.getAttribute('tempo') ?? '');
        if (tAttr != null && tAttr > 0) {
          bpm = tAttr;
          break;
        }
        final perMin = int.tryParse(_firstText(dir, 'per-minute') ?? '');
        if (perMin != null && perMin > 0) {
          bpm = perMin.toDouble();
          break;
        }
      }
      break;
    }

    final measures = <ScoreMeasure>[];
    var currentAudioSec = startOffsetSec;

    for (final mElem in part.childElements.where((e) => e.name.local == 'measure')) {
      final number = int.tryParse(mElem.getAttribute('number') ?? '') ?? (measures.length + 1);

      final attrs = _child(mElem, 'attributes');
      if (attrs != null) {
        final divVal = int.tryParse(_childText(attrs, 'divisions') ?? '');
        if (divVal != null && divVal > 0) divisions = divVal;

        final keyElem = _child(attrs, 'key');
        if (keyElem != null) {
          fifths = int.tryParse(_childText(keyElem, 'fifths') ?? '') ?? fifths;
          mode = _childText(keyElem, 'mode') ?? mode;
        }

        final timeElem = _child(attrs, 'time');
        if (timeElem != null) {
          beatsPerBar = int.tryParse(_childText(timeElem, 'beats') ?? '') ?? beatsPerBar;
          beatType = int.tryParse(_childText(timeElem, 'beat-type') ?? '') ?? beatType;
        }
      }

      final spb = (60.0 / bpm) * (4.0 / beatType);
      final secPerTick = spb / divisions;
      final expectedBarTicks = beatsPerBar * divisions;

      final harmonies = <ScoreHarmonySymbol>[];
      final events = <ScoreEvent>[];
      final pendingGraces = <ScorePitch>[];

      var tickCursor = 0;

      for (final child in mElem.childElements) {
        final tag = child.name.local;
        if (tag == 'direction') {
          final sound = _child(child, 'sound');
          final tAttr = double.tryParse(sound?.getAttribute('tempo') ?? '');
          if (tAttr != null && tAttr > 0) bpm = tAttr;
        } else if (tag == 'harmony') {
          final offsetVal = int.tryParse(_childText(child, 'offset') ?? '') ?? 0;
          final sym = _parseHarmonyLabel(child);
          if (sym.isNotEmpty) {
            harmonies.add(ScoreHarmonySymbol(
              tickInMeasure: (tickCursor + offsetVal).clamp(0, expectedBarTicks),
              symbol: sym,
            ));
          }
        } else if (tag == 'backup') {
          final d = int.tryParse(_childText(child, 'duration') ?? '') ?? 0;
          tickCursor = (tickCursor - d).clamp(0, expectedBarTicks * 2);
        } else if (tag == 'forward') {
          final d = int.tryParse(_childText(child, 'duration') ?? '') ?? 0;
          tickCursor += d;
        } else if (tag == 'note') {
          final isGrace = _child(child, 'grace') != null;
          final isChordVoice = _child(child, 'chord') != null;
          final isRest = _child(child, 'rest') != null;
          final pitch = _parsePitch(_child(child, 'pitch'));

          if (isGrace) {
            if (pitch != null) pendingGraces.add(pitch);
            continue;
          }

          if (isChordVoice && events.isNotEmpty && pitch != null) {
            // Añadir segunda voz simultánea (<chord/>: tercera, sexta o décima paralela) al último evento
            final prev = events.removeLast();
            events.add(ScoreEvent(
              startTickInMeasure: prev.startTickInMeasure,
              durationTicks: prev.durationTicks,
              startTimeSec: prev.startTimeSec,
              endTimeSec: prev.endTimeSec,
              isRest: false,
              noteType: prev.noteType,
              isDotted: prev.isDotted,
              tieStart: prev.tieStart,
              tieStop: prev.tieStop,
              pitches: [...prev.pitches, pitch],
              graceNotes: prev.graceNotes,
              buttonTab: prev.buttonTab,
            ));
            continue;
          }

          final durTicks = (int.tryParse(_childText(child, 'duration') ?? '') ?? divisions).clamp(1, expectedBarTicks * 4);
          final noteType = _childText(child, 'type') ?? _inferTypeFromTicks(durTicks, divisions);
          final isDotted = _child(child, 'dot') != null;

          bool tieStart = false;
          bool tieStop = false;
          for (final tie in child.childElements.where((e) => e.name.local == 'tie')) {
            final t = tie.getAttribute('type');
            if (t == 'start') tieStart = true;
            if (t == 'stop') tieStop = true;
          }

          final lyricElem = _child(child, 'lyric');
          final buttonTab = lyricElem == null ? null : _childText(lyricElem, 'text');

          final evStartSec = currentAudioSec + tickCursor * secPerTick;
          final evEndSec = evStartSec + durTicks * secPerTick;

          events.add(ScoreEvent(
            startTickInMeasure: tickCursor,
            durationTicks: durTicks,
            startTimeSec: evStartSec,
            endTimeSec: evEndSec,
            isRest: isRest || pitch == null,
            noteType: noteType,
            isDotted: isDotted,
            tieStart: tieStart,
            tieStop: tieStop,
            pitches: pitch != null ? [pitch] : const [],
            graceNotes: List<ScorePitch>.from(pendingGraces),
            buttonTab: buttonTab,
          ));
          pendingGraces.clear();
          tickCursor += durTicks;
        }
      }

      final actualBarTicks = tickCursor > 0 ? tickCursor : expectedBarTicks;
      final barEndSec = currentAudioSec + actualBarTicks * secPerTick;

      measures.add(ScoreMeasure(
        number: number,
        startTimeSec: currentAudioSec,
        endTimeSec: barEndSec,
        totalTicks: actualBarTicks,
        harmonies: harmonies,
        events: events,
      ));

      currentAudioSec = barEndSec;
    }

    return ScoreDocument(
      title: workTitle,
      partName: partName,
      bpm: bpm,
      startOffsetSec: startOffsetSec,
      fifths: fifths,
      mode: mode,
      beatsPerBar: beatsPerBar,
      beatType: beatType,
      divisions: divisions,
      measures: measures,
    );
  }

  static XmlElement? _child(XmlElement parent, String localName) {
    for (final c in parent.childElements) {
      if (c.name.local == localName) return c;
    }
    return null;
  }

  static String? _childText(XmlElement parent, String localName) =>
      _child(parent, localName)?.innerText.trim();

  static String? _firstText(XmlElement root, String localName) {
    for (final e in root.descendants.whereType<XmlElement>()) {
      if (e.name.local == localName) {
        final t = e.innerText.trim();
        if (t.isNotEmpty) return t;
      }
    }
    return null;
  }

  static ScorePitch? _parsePitch(XmlElement? elem) {
    if (elem == null) return null;
    final step = _childText(elem, 'step');
    final octave = int.tryParse(_childText(elem, 'octave') ?? '');
    if (step == null || step.isEmpty || octave == null) return null;
    final alter = int.tryParse(_childText(elem, 'alter') ?? '') ?? 0;
    return ScorePitch(step: step, alter: alter, octave: octave);
  }

  static String _parseHarmonyLabel(XmlElement harmony) {
    final root = _child(harmony, 'root');
    if (root == null) return '';
    final rStep = _childText(root, 'root-step') ?? '';
    if (rStep.isEmpty) return '';
    final rAlter = int.tryParse(_childText(root, 'root-alter') ?? '') ?? 0;
    final rootAcc = rAlter == 1 ? '#' : (rAlter == -1 ? 'b' : '');

    final kindElem = _child(harmony, 'kind');
    final kindTextAttr = kindElem?.getAttribute('text');
    final kindVal = kindElem?.innerText.trim() ?? 'major';
    final suffix = kindTextAttr ??
        switch (kindVal) {
          'minor' => 'm',
          'dominant' => '7',
          'minor-seventh' => 'm7',
          'major-seventh' => 'maj7',
          'suspended-fourth' => 'sus4',
          'suspended-second' => 'sus2',
          'diminished' => 'dim',
          'augmented' => 'aug',
          'major-sixth' => '6',
          'minor-sixth' => 'm6',
          _ => '',
        };

    final bass = _child(harmony, 'bass');
    String slash = '';
    if (bass != null) {
      final bStep = _childText(bass, 'bass-step') ?? '';
      if (bStep.isNotEmpty) {
        final bAlter = int.tryParse(_childText(bass, 'bass-alter') ?? '') ?? 0;
        final bAcc = bAlter == 1 ? '#' : (bAlter == -1 ? 'b' : '');
        slash = '/$bStep$bAcc';
      }
    }

    return '$rStep$rootAcc$suffix$slash';
  }

  static String _inferTypeFromTicks(int ticks, int divisions) {
    if (ticks >= divisions * 4) return 'whole';
    if (ticks >= divisions * 2) return 'half';
    if (ticks >= divisions) return 'quarter';
    if (ticks >= divisions ~/ 2) return 'eighth';
    return '16th';
  }
}
