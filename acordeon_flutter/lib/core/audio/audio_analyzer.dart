import 'dart:typed_data';
import '../../domain/models/audio_analysis_models.dart';

/// Abstracción del analizador espectral (DIP): el controlador depende de esto,
/// no de la implementación concreta.
abstract class AudioAnalyzer {
  Future<AudioAnalysisReport> analyzeAudio(Uint8List bytes, String fileName);
}

/// Extensión segregada (ISP) para analizadores con evaluación armónica nativa alineada a pulsos/compases.
abstract interface class BeatAlignedAudioAnalyzer implements AudioAnalyzer {
  List<BeatChordAnalysisModel>? detectBeatChordsCached({
    required double bpm,
    required double startOffset,
    int beatsPerBar = 4,
  });
}
