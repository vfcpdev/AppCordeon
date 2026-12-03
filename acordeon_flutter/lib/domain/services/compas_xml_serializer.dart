import '../../core/constants/enums.dart';
import '../models/measure_models.dart';

/// Registro de un archivo XML de compases guardado en la carpeta de la aplicación.
class CompasXmlRecord {
  final String fileName;
  final String audioName;
  final String version;
  final String linkedAudioFile;
  final double bpm;
  final String tuningName;
  final DateTime savedAt;
  final List<MeasureRow> measures;
  final String rawXml;
  final String? embeddedScoreXml;

  const CompasXmlRecord({
    required this.fileName,
    required this.audioName,
    required this.version,
    required this.linkedAudioFile,
    required this.bpm,
    required this.tuningName,
    required this.savedAt,
    required this.measures,
    required this.rawXml,
    this.embeddedScoreXml,
  });

  int get measureCount => measures.length;

  int get chordCount => measures.fold<int>(
    0,
    (sum, m) => sum + m.beats.where((b) => b.chord.trim().isNotEmpty).length,
  );
}

/// Serializador y parser XML propio de AppCordeón para guardar y restaurar
/// compases junto con metadatos del audio vinculado, versión y partitura MusicXML.
class CompasXmlSerializer {
  static String serialize({
    required String audioName,
    required String version,
    required String linkedAudioFile,
    required double bpm,
    required String tuningName,
    required List<MeasureRow> measures,
    DateTime? savedAt,
    String? embeddedScoreXml,
  }) {
    final ts = (savedAt ?? DateTime.now()).toIso8601String();
    final sb = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<appcordeon-compas format="1.0">')
      ..writeln('  <metadata>')
      ..writeln('    <audio-name>${_escape(audioName.trim())}</audio-name>')
      ..writeln('    <version>${_escape(version.trim())}</version>')
      ..writeln(
        '    <linked-audio-file>${_escape(linkedAudioFile.trim())}</linked-audio-file>',
      )
      ..writeln('    <bpm>${bpm.toStringAsFixed(2)}</bpm>')
      ..writeln('    <tuning>${_escape(tuningName.trim())}</tuning>')
      ..writeln('    <saved-at>${_escape(ts)}</saved-at>')
      ..writeln('  </metadata>')
      ..writeln('  <measures>');

    for (final row in measures) {
      sb.writeln('    <measure number="${row.barNumber}">');
      for (var i = 0; i < row.beats.length; i++) {
        final beat = row.beats[i];
        final chordAttr = _escapeAttr(beat.chord);
        final bellowsAttr = ' bellows="${_escapeAttr(beat.bellows.name)}"';
        sb.writeln(
          '      <beat index="$i" chord="$chordAttr"$bellowsAttr />',
        );
      }
      sb.writeln('    </measure>');
    }

    sb.writeln('  </measures>');

    if (embeddedScoreXml != null && embeddedScoreXml.trim().isNotEmpty) {
      final safeCdata = embeddedScoreXml.replaceAll(']]>', ']]]]><![CDATA[>');
      sb.writeln(
        '  <linked-score-musicxml><![CDATA[$safeCdata]]></linked-score-musicxml>',
      );
    }

    sb.writeln('</appcordeon-compas>');
    return sb.toString();
  }

  static CompasXmlRecord? parse(String xml, {String fileName = ''}) {
    if (!xml.contains('<appcordeon-compas')) return null;

    final audioName = _unescape(_readTag(xml, 'audio-name') ?? '').trim();
    final version = _unescape(_readTag(xml, 'version') ?? 'v1').trim();
    final linkedAudioFile =
        _unescape(_readTag(xml, 'linked-audio-file') ?? '').trim();
    final bpmRaw = _readTag(xml, 'bpm') ?? '120';
    final bpm = double.tryParse(bpmRaw.trim()) ?? 120.0;
    final tuningName = _unescape(_readTag(xml, 'tuning') ?? '').trim();
    final savedAtRaw = _readTag(xml, 'saved-at') ?? '';
    final savedAt = DateTime.tryParse(savedAtRaw.trim()) ?? DateTime.now();

    final measures = <MeasureRow>[];
    final measureRegex = RegExp(
      r'<measure\s+number="(\d+)"[^>]*>([\s\S]*?)</measure>',
    );
    final beatRegex = RegExp(r'<beat\s+([^/>]+)/?>');

    for (final mMatch in measureRegex.allMatches(xml)) {
      final barIdx = measures.length;
      final barNum = int.tryParse(mMatch.group(1) ?? '') ?? (barIdx + 1);
      final body = mMatch.group(2) ?? '';
      final beats = <MeasureBeat>[];

      for (final bMatch in beatRegex.allMatches(body)) {
        final attrs = bMatch.group(1) ?? '';
        final chord = _unescape(_readAttr(attrs, 'chord') ?? '');
        final bellowsRaw = _readAttr(attrs, 'bellows') ?? '';
        final bellows = BellowsMode.values.firstWhere(
          (e) => e.name == bellowsRaw,
          orElse: () => BellowsMode.pull,
        );
        beats.add(
          MeasureBeat(
            barIndex: barIdx,
            beatIndex: beats.length,
            chord: chord,
            bellows: bellows,
          ),
        );
      }

      while (beats.length < 4) {
        beats.add(MeasureBeat(barIndex: barIdx, beatIndex: beats.length));
      }
      measures.add(MeasureRow(barNumber: barNum, beats: beats));
    }

    if (measures.isEmpty) return null;

    String? embeddedScoreXml;
    final cdataMatch = RegExp(
      r'<linked-score-musicxml><!\[CDATA\[([\s\S]*?)\]\]></linked-score-musicxml>',
    ).firstMatch(xml);
    if (cdataMatch != null) {
      embeddedScoreXml = (cdataMatch.group(1) ?? '').replaceAll(
        ']]]]><![CDATA[>',
        ']]>',
      );
    }

    return CompasXmlRecord(
      fileName: fileName,
      audioName: audioName.isNotEmpty ? audioName : 'Compás sin nombre',
      version: version.isNotEmpty ? version : 'v1',
      linkedAudioFile: linkedAudioFile,
      bpm: bpm,
      tuningName: tuningName,
      savedAt: savedAt,
      measures: measures,
      rawXml: xml,
      embeddedScoreXml: embeddedScoreXml,
    );
  }

  /// Construye un nombre de archivo seguro `<nombre>_<version>.xml`.
  static String buildSafeFileName(String audioName, String version) {
    String clean(String input) {
      return input
          .trim()
          .replaceAll(RegExp(r'[^\w\-\.\s]+', unicode: true), '')
          .replaceAll(RegExp(r'\s+'), '_');
    }

    final base = clean(audioName);
    final ver = clean(version);
    final safeBase = base.isEmpty ? 'compas' : base;
    final safeVer = ver.isEmpty ? 'v1' : ver;
    return '${safeBase}_$safeVer.xml';
  }

  static String? _readTag(String xml, String tag) {
    final m = RegExp('<$tag>([\\s\\S]*?)</$tag>').firstMatch(xml);
    return m?.group(1);
  }

  static String? _readAttr(String attrs, String name) {
    final m = RegExp('$name="([^"]*)"').firstMatch(attrs);
    return m?.group(1);
  }

  static String _escape(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  static String _escapeAttr(String value) => _escape(value)
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static String _unescape(String value) => value
      .replaceAll('&apos;', "'")
      .replaceAll('&quot;', '"')
      .replaceAll('&gt;', '>')
      .replaceAll('&lt;', '<')
      .replaceAll('&amp;', '&');
}
