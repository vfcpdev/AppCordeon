import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../domain/models/audio_analysis_models.dart';
import 'acordeon_engine_ffi.dart';
import 'analysis/pcm_decoder.dart';
import 'audio_analyzer.dart';
import 'audio_analyzer_service.dart';
import 'web_audio_decoder.dart';

/// Analizador que delega la decodificación de contenedores (`symphonia`) y el DSP
/// multirresolución + Viterbi directamente al motor nativo en Rust vía FFI.
class RustAudioAnalyzer
    implements AudioAnalyzer, BeatAlignedAudioAnalyzer, ScoreTranscriberAudioAnalyzer {
  final AcordeonEngineFFI _engine;
  final AudioAnalyzer _dartFallback;

  RustAudioAnalyzer({
    AcordeonEngineFFI? engine,
    AudioAnalyzer? dartFallback,
  })  : _engine = engine ?? AcordeonEngineFFI.instance,
        _dartFallback = dartFallback ?? AudioAnalyzerService();

  @override
  Future<AudioAnalysisReport> analyzeAudio(
    Uint8List bytes,
    String fileName,
  ) async {
    // 1. Ruta primaria en Windows: decodificación nativa real en Rust (MP3, WAV 8/16/24/32-bit,
    //    mono/estéreo, cualquier sample_rate, FLAC, OGG, M4A/AAC) sin pasar por simuladores.
    if (_engine.encodedAnalysisAvailable && bytes.length >= 16) {
      try {
        final encodedJson = _engine.analyzeEncodedBytesJson(bytes);
        if (encodedJson != null && encodedJson.isNotEmpty) {
          final decodedMap = jsonDecode(encodedJson) as Map<String, dynamic>;
          if (!decodedMap.containsKey('error')) {
            debugPrint('[RustAudioAnalyzer] análisis nativo Symphonia+Viterbi listo para $fileName');
            return AudioAnalysisReport.fromJson(decodedMap);
          } else {
            debugPrint(
              '[RustAudioAnalyzer] Symphonia rechazó contenedor de $fileName: '
              '${decodedMap['error']}. Intentando ruta PCM directa.',
            );
          }
        }
      } catch (e) {
        debugPrint('[RustAudioAnalyzer] fallo en analyzeEncodedBytesJson para $fileName: $e');
      }
    }

    // 2. Ruta secundaria: bytes PCM crudos sin cabecera o decodificados por el entorno.
    final Float32List samples;
    double sampleRate = 44100.0;

    final decoded = await createAudioDecoder().decode(bytes);
    if (decoded != null && decoded.samples.isNotEmpty) {
      samples = decoded.samples;
      sampleRate = decoded.sampleRate;
    } else {
      samples = pcmDecoderShared.decodePcmOrSimulate(bytes);
    }

    try {
      final json = _engine.analyzeAudioJson(samples, sampleRate);
      if (json != null && json.isNotEmpty) {
        final decodedJson = jsonDecode(json) as Map<String, dynamic>;
        if (decodedJson.containsKey('error')) {
          debugPrint(
            '[RustAudioAnalyzer] Rust rechazó PCM de $fileName: '
            '${decodedJson['error']}',
          );
        } else {
          debugPrint('[RustAudioAnalyzer] análisis PCM listo para $fileName');
          return AudioAnalysisReport.fromJson(decodedJson);
        }
      }
    } catch (rustError) {
      debugPrint(
        '[RustAudioAnalyzer] fallo vía FFI para $fileName: $rustError. '
        'Usando fallback Dart.',
      );
    }

    // 3. Fallback garantizado: el pipeline Dart puro produce el reporte.
    return _dartFallback.analyzeAudio(bytes, fileName);
  }

  @override
  List<BeatChordAnalysisModel>? detectBeatChordsCached({
    required double bpm,
    required double startOffset,
    int beatsPerBar = 4,
  }) {
    final json = _engine.detectBeatChordsCachedJson(
      bpm: bpm,
      startOffset: startOffset,
      beatsPerBar: beatsPerBar,
    );
    if (json == null || json.isEmpty) return null;

    try {
      final decoded = jsonDecode(json) as Map<String, dynamic>;
      if (decoded.containsKey('error')) {
        debugPrint('[RustAudioAnalyzer] detectBeatChordsCached rechazado: ${decoded['error']}');
        return null;
      }
      final list = decoded['beatChords'] as List<dynamic>?;
      if (list == null || list.isEmpty) return null;
      return list
          .map((e) => BeatChordAnalysisModel.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('[RustAudioAnalyzer] error parseando detectBeatChordsCached: $e');
      return null;
    }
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
    final cachedXml = _engine.exportCachedMusicXml(
      bpm: bpm,
      startOffset: startOffset,
      tuningOffset: tuningOffset,
      vocalSuppression: vocalSuppression,
      title: title,
    );
    if (cachedXml != null && cachedXml.trimLeft().startsWith('<?xml')) {
      return cachedXml;
    }

    if (encodedBytes != null && encodedBytes.length >= 16) {
      final directXml = _engine.transcribeEncodedMusicXml(
        encodedBytes,
        bpm: bpm,
        startOffset: startOffset,
        tuningOffset: tuningOffset,
        vocalSuppression: vocalSuppression,
        title: title,
      );
      if (directXml != null && directXml.trimLeft().startsWith('<?xml')) {
        return directXml;
      }
    }
    return null;
  }

  /// Detección de acorde puntual desde notas MIDI.
  String? detectChordJson(List<int> midiNotes) =>
      _engine.detectChordJson(midiNotes);

  /// Acordes sincronizados por compás (BPM + offset conocidos) desde muestras explícitas.
  String? detectBeatChordsJson(
    Float32List samples,
    double sampleRate, {
    required double bpm,
    required double startOffset,
  }) =>
      _engine.detectBeatChordsJson(
        samples,
        sampleRate,
        bpm: bpm,
        startOffset: startOffset,
      );
}

/// Instancia compartida del decodificador PCM de respaldo.
const StandardPcmDecoder pcmDecoderShared = StandardPcmDecoder();
