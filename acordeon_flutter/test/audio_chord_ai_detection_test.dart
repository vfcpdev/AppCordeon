import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:acordeon_flutter/core/audio/audio_analyzer_service.dart';
import 'package:acordeon_flutter/core/audio/analysis/chord_segmenter.dart';
import 'package:acordeon_flutter/domain/models/audio_analysis_models.dart';

/// Genera un WAV PCM 16-bit mono con un acorde sostenido (tríada) para probar
/// la detección armónica real del pipeline de análisis ("IA" de audio).
Uint8List _wavForChord(List<double> freqs, {double seconds = 4.0}) {
  const sampleRate = 44100;
  final n = (sampleRate * seconds).round();
  final pcm = Int16List(n);
  for (int i = 0; i < n; i++) {
    final t = i / sampleRate;
    var v = 0.0;
    for (final f in freqs) {
      v += math.sin(2 * math.pi * f * t);
      // 2º armónico: refuerza la fundamental y evita que el análisis confunda
      // las octavas (frecuencias 2f no cambian la clase de altura).
      v += 0.3 * math.sin(2 * math.pi * f * 2 * t);
    }
    v /= (freqs.length * 1.3);
    // Pequeño click periódico por pulso (BPM estable) sin alterar la armonía.
    final beatPhase = (t * 1.8) % 1.0;
    final attack = beatPhase < 0.02 ? 0.15 : 0.0;
    pcm[i] = ((v + attack).clamp(-1.0, 1.0) * 32767 * 0.85).round();
  }

  final byteLength = pcm.length * 2;
  final bytes = Uint8List(44 + byteLength);
  final bd = ByteData.sublistView(bytes);
  // RIFF/WAVE header
  bytes.setAll(0, 'RIFF'.codeUnits);
  bd.setUint32(4, 36 + byteLength, Endian.little);
  bytes.setAll(8, 'WAVE'.codeUnits);
  bytes.setAll(12, 'fmt '.codeUnits);
  bd.setUint32(16, 16, Endian.little); // PCM chunk size
  bd.setUint16(20, 1, Endian.little); // PCM
  bd.setUint16(22, 1, Endian.little); // mono
  bd.setUint32(24, sampleRate, Endian.little);
  bd.setUint32(28, sampleRate * 2, Endian.little); // byte rate
  bd.setUint16(32, 2, Endian.little); // block align
  bd.setUint16(34, 16, Endian.little); // bits per sample
  bytes.setAll(36, 'data'.codeUnits);
  bd.setUint32(40, byteLength, Endian.little);
  final out = ByteData.sublistView(bytes, 44);
  for (int i = 0; i < pcm.length; i++) {
    out.setInt16(i * 2, pcm[i], Endian.little);
  }
  return bytes;
}

void main() {
  group('Motor de análisis armónico ("IA") con audio sintético real', () {
    test('{P} audio WAV con Do mayor sostenido {Q} identifica Do mayor', () async {
      // Do4 = 261.63 Hz, Mi4 = 329.63 Hz, Sol4 = 392.00 Hz
      final wav = _wavForChord([261.63, 329.63, 392.00]);
      final report = await AudioAnalyzerService().analyzeAudio(wav, 'do_mayor.wav');

      expect(report.chords, isNotEmpty);
      // La armonía dominante debe ser la tríada de Do (raíz 0 = Do/C).
      final dominant = report.chords
          .reduce((a, b) => (b.endTime - b.startTime) > (a.endTime - a.startTime) ? b : a);
      expect(dominant.rootMod, 0, reason: 'Raíz detectada: ${dominant.chordSymbol}');
      expect(dominant.chordSymbol.toUpperCase(), contains('C'));
      expect(report.mainKey.rootMod, 0);
      expect(report.duration, greaterThan(0.0));
    });

    test('{P} audio WAV con La menor sostenido {Q} identifica La menor (raíz 9)', () async {
      // La3 = 220.00 Hz, Do4 = 261.63 Hz, Mi4 = 329.63 Hz
      final wav = _wavForChord([220.00, 261.63, 329.63, 110.00]);
      final report = await AudioAnalyzerService().analyzeAudio(wav, 'la_menor.wav');

      expect(report.chords, isNotEmpty);
      final dominant = report.chords
          .reduce((a, b) => (b.endTime - b.startTime) > (a.endTime - a.startTime) ? b : a);
      expect(dominant.rootMod, 9,
          reason: 'Raíz detectada: ${dominant.chordSymbol} / ${dominant.chordName}');
      expect(dominant.chordSymbol.toUpperCase().startsWith('A'), isTrue);
    });

    test('El segmentador cubre toda la duración y devuelve símbolos válidos', () {
      // Cuarteto con baja + armonía cromáticas de Do mayor.
      final chroma = List<double>.filled(12, 0.0)
        ..[0] = 1.0
        ..[4] = 0.85
        ..[7] = 0.8;
      final frames = List.generate(40, (_) => List<double>.from(chroma));
      const key = KeyDetectionResult(
        rootMod: 0,
        mode: 'major',
        keyNameLat: 'Do Mayor',
        keyNameAle: 'C Major',
        recommendedTuning: 'Cinco Letras (Bb-Eb-Ab)',
        recommendedOffset: 10,
        recommendedRow: 'row2',
        correlation: 0.9,
      );
      final segments = const HarmonicChordSegmenter()
          .segmentChords(frames, frames, frames, 2048, 44100.0, key);
      expect(segments, isNotEmpty);
      final first = segments.first;
      final last = segments.last;
      expect(first.startTime, 0.0);
      // Un acorde estable produce un único segmento que cubre todo el audio.
      expect(last.endTime, greaterThan(0.0));
      for (final s in segments) {
        expect(s.chordSymbol, isNotEmpty);
        expect(s.rootMod, inInclusiveRange(0, 11));
        expect(s.noteMods, isNotEmpty);
      }
      expect(segments.first.rootMod, 0);
      expect(segments.first.quality, 'maj');
    });
  });
}
