class DetectedChordSegment {
  final double startTime;
  final double endTime;
  final int rootMod;
  final String quality;
  final String chordName;
  final String chordSymbol;
  final List<int> noteMods;
  final List<int> playbackMidis;
  final double confidence;

  const DetectedChordSegment({
    required this.startTime,
    required this.endTime,
    required this.rootMod,
    required this.quality,
    required this.chordName,
    required this.chordSymbol,
    required this.noteMods,
    required this.playbackMidis,
    required this.confidence,
  });

  factory DetectedChordSegment.fromJson(Map<String, dynamic> json) {
    return DetectedChordSegment(
      startTime: (json['startTime'] as num).toDouble(),
      endTime: (json['endTime'] as num).toDouble(),
      rootMod: json['rootMod'] as int? ?? 0,
      quality: json['quality'] as String? ?? 'maj',
      chordName: json['chordName'] as String? ?? '',
      chordSymbol: json['chordSymbol'] as String? ?? '',
      noteMods: (json['noteMods'] as List<dynamic>?)?.map((e) => e as int).toList() ?? [],
      playbackMidis: (json['playbackMidis'] as List<dynamic>?)?.map((e) => e as int).toList() ?? [],
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0.8,
    );
  }

  DetectedChordSegment copyWith({
    double? startTime,
    double? endTime,
    int? rootMod,
    String? quality,
    String? chordName,
    String? chordSymbol,
    List<int>? noteMods,
    List<int>? playbackMidis,
    double? confidence,
  }) {
    return DetectedChordSegment(
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      rootMod: rootMod ?? this.rootMod,
      quality: quality ?? this.quality,
      chordName: chordName ?? this.chordName,
      chordSymbol: chordSymbol ?? this.chordSymbol,
      noteMods: noteMods ?? this.noteMods,
      playbackMidis: playbackMidis ?? this.playbackMidis,
      confidence: confidence ?? this.confidence,
    );
  }

  Map<String, dynamic> toJson() => {
    'startTime': startTime,
    'endTime': endTime,
    'rootMod': rootMod,
    'quality': quality,
    'chordName': chordName,
    'chordSymbol': chordSymbol,
    'noteMods': noteMods,
    'playbackMidis': playbackMidis,
    'confidence': confidence,
  };
}

class KeyDetectionResult {
  final int rootMod;
  final String mode; // 'major' | 'minor'
  final String keyNameLat;
  final String keyNameAle;
  final String recommendedTuning;
  final int recommendedOffset;
  final String recommendedRow;
  final double correlation;

  const KeyDetectionResult({
    required this.rootMod,
    required this.mode,
    required this.keyNameLat,
    required this.keyNameAle,
    required this.recommendedTuning,
    required this.recommendedOffset,
    required this.recommendedRow,
    required this.correlation,
  });

  factory KeyDetectionResult.fromJson(Map<String, dynamic> json) {
    return KeyDetectionResult(
      rootMod: json['rootMod'] as int? ?? 0,
      mode: json['mode'] as String? ?? 'major',
      keyNameLat: json['keyNameLat'] as String? ?? 'Do Mayor',
      keyNameAle: json['keyNameAle'] as String? ?? 'C Major',
      recommendedTuning: json['recommendedTuning'] as String? ?? 'Cinco Letras (Bb-Eb-Ab)',
      recommendedOffset: json['recommendedOffset'] as int? ?? 10,
      recommendedRow: json['recommendedRow'] as String? ?? 'row2',
      correlation: (json['correlation'] as num?)?.toDouble() ?? 0.85,
    );
  }

  KeyDetectionResult copyWith({
    int? rootMod,
    String? mode,
    String? keyNameLat,
    String? keyNameAle,
    String? recommendedTuning,
    int? recommendedOffset,
    String? recommendedRow,
    double? correlation,
  }) {
    return KeyDetectionResult(
      rootMod: rootMod ?? this.rootMod,
      mode: mode ?? this.mode,
      keyNameLat: keyNameLat ?? this.keyNameLat,
      keyNameAle: keyNameAle ?? this.keyNameAle,
      recommendedTuning: recommendedTuning ?? this.recommendedTuning,
      recommendedOffset: recommendedOffset ?? this.recommendedOffset,
      recommendedRow: recommendedRow ?? this.recommendedRow,
      correlation: correlation ?? this.correlation,
    );
  }

  Map<String, dynamic> toJson() => {
    'rootMod': rootMod,
    'mode': mode,
    'keyNameLat': keyNameLat,
    'keyNameAle': keyNameAle,
    'recommendedTuning': recommendedTuning,
    'recommendedOffset': recommendedOffset,
    'recommendedRow': recommendedRow,
    'correlation': correlation,
  };
}

class AudioAnalysisReport {
  final double duration;
  final int bpm;
  final double? bpmExact;
  final double firstBeatOffset;
  final KeyDetectionResult mainKey;
  final List<DetectedChordSegment> chords;
  final String engine;

  KeyDetectionResult get keyResult => mainKey;
  double get effectiveBpm => (bpmExact != null && bpmExact! > 0) ? bpmExact! : bpm.toDouble();

  const AudioAnalysisReport({
    required this.duration,
    required this.bpm,
    required this.mainKey,
    required this.chords,
    this.bpmExact,
    this.firstBeatOffset = 0.0,
    this.engine = 'Rust (WebAssembly / Native DSP)',
  });

  /// Reporte de reserva usado cuando el usuario ajusta el BPM sin haber
  /// cargado/analizado todavía ningún archivo de audio.
  factory AudioAnalysisReport.placeholder(int bpm) {
    return AudioAnalysisReport(
      duration: 16.0,
      bpm: bpm,
      mainKey: const KeyDetectionResult(
        rootMod: 0,
        mode: 'major',
        keyNameLat: 'Do Mayor',
        keyNameAle: 'C Major',
        recommendedTuning: 'Cinco Letras (Bb-Eb-Ab)',
        recommendedOffset: 10,
        recommendedRow: 'row2',
        correlation: 1.0,
      ),
      chords: const [],
    );
  }

  AudioAnalysisReport copyWith({
    double? duration,
    int? bpm,
    double? bpmExact,
    double? firstBeatOffset,
    KeyDetectionResult? mainKey,
    List<DetectedChordSegment>? chords,
    String? engine,
  }) {
    return AudioAnalysisReport(
      duration: duration ?? this.duration,
      bpm: bpm ?? this.bpm,
      bpmExact: bpmExact ?? (bpm != null ? bpm.toDouble() : this.bpmExact),
      firstBeatOffset: firstBeatOffset ?? this.firstBeatOffset,
      mainKey: mainKey ?? this.mainKey,
      chords: chords ?? this.chords,
      engine: engine ?? this.engine,
    );
  }

  factory AudioAnalysisReport.fromJson(Map<String, dynamic> json) {
    final parsedBpm = json['bpm'] as int? ?? 120;
    return AudioAnalysisReport(
      duration: (json['duration'] as num).toDouble(),
      bpm: parsedBpm,
      bpmExact: (json['bpmExact'] as num?)?.toDouble(),
      firstBeatOffset: (json['firstBeatOffset'] as num?)?.toDouble() ?? 0.0,
      mainKey: KeyDetectionResult.fromJson(json['mainKey'] as Map<String, dynamic>),
      chords: (json['chords'] as List<dynamic>?)
              ?.map((e) => DetectedChordSegment.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      engine: json['engine'] as String? ?? 'Rust (WebAssembly / Native DSP)',
    );
  }
}

/// Acorde detectado por pulso/compás devuelto por el analizador rítmico-armónico de Rust.
class BeatChordAnalysisModel {
  final int barIndex;
  final int beatIndex;
  final double startTime;
  final double endTime;
  final int rootMod;
  final String quality;
  final String chordName;
  final String chordSymbol;
  final bool isChordChange;
  final double confidence;

  const BeatChordAnalysisModel({
    required this.barIndex,
    required this.beatIndex,
    required this.startTime,
    required this.endTime,
    required this.rootMod,
    required this.quality,
    required this.chordName,
    required this.chordSymbol,
    required this.isChordChange,
    required this.confidence,
  });

  factory BeatChordAnalysisModel.fromJson(Map<String, dynamic> json) {
    return BeatChordAnalysisModel(
      barIndex: json['barIndex'] as int? ?? 0,
      beatIndex: json['beatIndex'] as int? ?? 0,
      startTime: (json['startTime'] as num?)?.toDouble() ?? 0.0,
      endTime: (json['endTime'] as num?)?.toDouble() ?? 0.0,
      rootMod: json['rootMod'] as int? ?? 0,
      quality: json['quality'] as String? ?? 'maj',
      chordName: json['chordName'] as String? ?? '',
      chordSymbol: json['chordSymbol'] as String? ?? '',
      isChordChange: json['isChordChange'] as bool? ?? false,
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0.85,
    );
  }
}
