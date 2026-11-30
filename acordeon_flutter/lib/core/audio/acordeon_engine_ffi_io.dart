import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

typedef AcordeonInitNative = Void Function(Float sampleRate);
typedef AcordeonInitDart = void Function(double sampleRate);

typedef AcordeonNoteNative = Void Function(Uint8 midiNote);
typedef AcordeonNoteDart = void Function(int midiNote);

typedef AcordeonVoidNative = Void Function();
typedef AcordeonVoidDart = void Function();

typedef AcordeonVolumeNative = Void Function(Float volume);
typedef AcordeonVolumeDart = void Function(double volume);

/// Render de buffer PCM mono (render en hilo WASAPI).
typedef AcordeonProcessNative = Void Function(Pointer<Float> buffer, UintPtr length);
typedef AcordeonProcessDart = void Function(Pointer<Float> buffer, int length);

/// Detección de acorde desde notas MIDI → CString JSON.
typedef AcordeonDetectChordNative = Pointer<Utf8> Function(
    Pointer<Uint8> notes, UintPtr count);
typedef AcordeonDetectChordDart = Pointer<Utf8> Function(
    Pointer<Uint8> notes, int count);

/// Decodificación nativa (`symphonia`) + análisis completo desde bytes de archivo → CString JSON.
typedef AcordeonAnalyzeEncodedNative = Pointer<Utf8> Function(
    Pointer<Uint8> bytes, UintPtr length);
typedef AcordeonAnalyzeEncodedDart = Pointer<Utf8> Function(
    Pointer<Uint8> bytes, int length);

/// Análisis completo de audio Float32 → CString JSON.
typedef AcordeonAnalyzeNative = Pointer<Utf8> Function(
    Pointer<Float> data, UintPtr length, Float sampleRate);
typedef AcordeonAnalyzeDart = Pointer<Utf8> Function(
    Pointer<Float> data, int length, double sampleRate);

/// Acordes sincronizados por compás desde caché nativo → CString JSON.
typedef AcordeonBeatChordsCachedNative = Pointer<Utf8> Function(
    Float bpm, Float startOffset, UintPtr beatsPerBar);
typedef AcordeonBeatChordsCachedDart = Pointer<Utf8> Function(
    double bpm, double startOffset, int beatsPerBar);

/// Acordes sincronizados por compás → CString JSON.
typedef AcordeonBeatChordsNative = Pointer<Utf8> Function(
    Pointer<Float> data, UintPtr length, Float sampleRate, Float bpm, Float startOffset);
typedef AcordeonBeatChordsDart = Pointer<Utf8> Function(
    Pointer<Float> data, int length, double sampleRate, double bpm, double startOffset);

/// Liberación de cadenas asignadas por Rust.
typedef AcordeonFreeStringNative = Void Function(Pointer<Utf8> ptr);
typedef AcordeonFreeStringDart = void Function(Pointer<Utf8> ptr);

/// Reserva de buffer Float32 DE RUST (evita el bug del malloc de Dart SDK 3.12).
typedef AcordeonAllocBufferNative = Pointer<Float> Function(UintPtr len);
typedef AcordeonAllocBufferDart = Pointer<Float> Function(int len);

/// Liberación de buffer Float32 de Rust.
typedef AcordeonFreeBufferNative = Void Function(Pointer<Float> ptr, UintPtr len);
typedef AcordeonFreeBufferDart = void Function(Pointer<Float> ptr, int len);

/// Reserva de buffer Uint8 DE RUST para archivos codificados (MP3, WAV, FLAC, OGG, M4A).
typedef AcordeonAllocByteBufferNative = Pointer<Uint8> Function(UintPtr len);
typedef AcordeonAllocByteBufferDart = Pointer<Uint8> Function(int len);

/// Liberación de buffer Uint8 de Rust.
typedef AcordeonFreeByteBufferNative = Void Function(Pointer<Uint8> ptr, UintPtr len);
typedef AcordeonFreeByteBufferDart = void Function(Pointer<Uint8> ptr, int len);

/// Puente FFI con la librería dinámica en Rust `acordeon_engine.dll`.
class AcordeonEngineFFI {
  static AcordeonEngineFFI? _instance;
  static AcordeonEngineFFI get instance => _instance ??= AcordeonEngineFFI._();

  DynamicLibrary? _lib;
  AcordeonInitDart? _initFn;
  AcordeonNoteDart? _noteOnFn;
  AcordeonNoteDart? _noteOffFn;
  AcordeonVoidDart? _allNotesOffFn;
  AcordeonVolumeDart? _setVolumeFn;
  AcordeonDetectChordDart? _detectChordFn;
  AcordeonAnalyzeEncodedDart? _analyzeEncodedFn;
  AcordeonAnalyzeDart? _analyzeFn;
  AcordeonBeatChordsCachedDart? _beatChordsCachedFn;
  AcordeonBeatChordsDart? _beatChordsFn;
  AcordeonFreeStringDart? _freeStringFn;
  AcordeonAllocBufferDart? _allocBufferFn;
  AcordeonFreeBufferDart? _freeBufferFn;
  AcordeonAllocByteBufferDart? _allocByteBufferFn;
  AcordeonFreeByteBufferDart? _freeByteBufferFn;
  bool _isAvailable = false;

  bool get isAvailable => _isAvailable;

  AcordeonEngineFFI._() {
    _loadLibrary();
  }

  void _loadLibrary() {
    if (kIsWeb) return;

    final candidates = [
      if (Platform.isWindows) ...[
        '${File(Platform.resolvedExecutable).parent.path}\\acordeon_engine.dll',
        r'..\acordeon_engine\target\release\acordeon_engine.dll',
        r'd:\Documents\SideProjects\AppCordeon\acordeon_engine\target\release\acordeon_engine.dll',
        r'C:\Users\vfcp1\Documents\SideProjects\AppCordeon\acordeon_engine\target\release\acordeon_engine.dll',
      ],
      'acordeon_engine.dll',
    ];

    for (final path in candidates) {
      try {
        _lib = DynamicLibrary.open(path);
        debugPrint('[AcordeonEngineFFI] DLL de Rust cargada exitosamente desde: $path');
        break;
      } catch (_) {
        // Intenta la siguiente ruta candidata
      }
    }

    if (_lib != null) {
      try {
        _initFn = _lib!.lookupFunction<AcordeonInitNative, AcordeonInitDart>('acordeon_engine_init');
        _noteOnFn = _lib!.lookupFunction<AcordeonNoteNative, AcordeonNoteDart>('acordeon_engine_note_on');
        _noteOffFn = _lib!.lookupFunction<AcordeonNoteNative, AcordeonNoteDart>('acordeon_engine_note_off');
        _allNotesOffFn = _lib!.lookupFunction<AcordeonVoidNative, AcordeonVoidDart>('acordeon_engine_all_notes_off');
        _setVolumeFn = _lib!.lookupFunction<AcordeonVolumeNative, AcordeonVolumeDart>('acordeon_engine_set_volume');
        _detectChordFn = _lib!.lookupFunction<AcordeonDetectChordNative, AcordeonDetectChordDart>('acordeon_detect_chord_ffi');
        _analyzeFn = _lib!.lookupFunction<AcordeonAnalyzeNative, AcordeonAnalyzeDart>('acordeon_analyze_audio_ffi');
        _beatChordsFn = _lib!.lookupFunction<AcordeonBeatChordsNative, AcordeonBeatChordsDart>('acordeon_detect_beat_chords_ffi');
        _freeStringFn = _lib!.lookupFunction<AcordeonFreeStringNative, AcordeonFreeStringDart>('acordeon_free_string');
        _allocBufferFn = _lib!.lookupFunction<AcordeonAllocBufferNative, AcordeonAllocBufferDart>('acordeon_alloc_buffer');
        _freeBufferFn = _lib!.lookupFunction<AcordeonFreeBufferNative, AcordeonFreeBufferDart>('acordeon_free_buffer');

        // Símbolos extendidos para decodificación nativa Symphonia y caché de compases
        try {
          _analyzeEncodedFn = _lib!.lookupFunction<AcordeonAnalyzeEncodedNative, AcordeonAnalyzeEncodedDart>(
            'acordeon_analyze_encoded_bytes_ffi',
          );
          _beatChordsCachedFn = _lib!.lookupFunction<AcordeonBeatChordsCachedNative, AcordeonBeatChordsCachedDart>(
            'acordeon_detect_beat_chords_cached_ffi',
          );
          _allocByteBufferFn = _lib!.lookupFunction<AcordeonAllocByteBufferNative, AcordeonAllocByteBufferDart>(
            'acordeon_alloc_byte_buffer',
          );
          _freeByteBufferFn = _lib!.lookupFunction<AcordeonFreeByteBufferNative, AcordeonFreeByteBufferDart>(
            'acordeon_free_byte_buffer',
          );
        } catch (extErr) {
          debugPrint('[AcordeonEngineFFI] Símbolos Symphonia opcionales no presentes en esta DLL: $extErr');
        }

        _isAvailable = true;
      } catch (e) {
        debugPrint('[AcordeonEngineFFI] Error al vincular símbolos C ABI: $e');
      }
    } else {
      debugPrint('[AcordeonEngineFFI] Advertencia: No se encontró acordeon_engine.dll');
    }
  }

  void init({double sampleRate = 44100.0}) {
    if (_isAvailable && _initFn != null) {
      _initFn!(sampleRate);
    }
  }

  void noteOn(int midiNote) {
    if (_isAvailable && _noteOnFn != null) {
      _noteOnFn!(midiNote);
    }
  }

  void noteOff(int midiNote) {
    if (_isAvailable && _noteOffFn != null) {
      _noteOffFn!(midiNote);
    }
  }

  void allNotesOff() {
    if (_isAvailable && _allNotesOffFn != null) {
      _allNotesOffFn!();
    }
  }

  void setVolume(double volume) {
    if (_isAvailable && _setVolumeFn != null) {
      _setVolumeFn!(volume);
    }
  }

  /// Indica si las funciones de análisis Rust están vinculadas.
  bool get analysisAvailable => _isAvailable && _analyzeFn != null;

  /// Indica si el decodificador nativo de contenedores (`symphonia`) está activo en la DLL.
  bool get encodedAnalysisAvailable => _isAvailable && _analyzeEncodedFn != null;

  Pointer<Float>? _sharedAnalysisBuffer;
  int _sharedAnalysisCapacity = 0;

  Pointer<Uint8>? _sharedByteBuffer;
  int _sharedByteCapacity = 0;
  bool _byteBufferUsesByteAlloc = false;

  Pointer<Float> _ensureBuffer(int required) {
    final current = _sharedAnalysisBuffer;
    if (current != null && current != nullptr && _sharedAnalysisCapacity >= required) {
      return current;
    }
    if (current != null && current != nullptr) {
      _freeBufferFn?.call(current, _sharedAnalysisCapacity);
    }
    final allocated = _allocBufferFn!(required);
    _sharedAnalysisBuffer = allocated;
    _sharedAnalysisCapacity = allocated == nullptr ? 0 : required;
    return allocated;
  }

  Pointer<Uint8> _ensureUint8Buffer(int required) {
    final current = _sharedByteBuffer;
    if (current != null && current != nullptr && _sharedByteCapacity >= required) {
      return current;
    }
    if (current != null && current != nullptr) {
      if (_byteBufferUsesByteAlloc && _freeByteBufferFn != null) {
        _freeByteBufferFn!.call(current, _sharedByteCapacity);
      } else {
        _freeBufferFn?.call(current.cast<Float>(), _sharedByteCapacity);
      }
    }
    if (_allocByteBufferFn != null && _freeByteBufferFn != null) {
      final allocated = _allocByteBufferFn!(required);
      _sharedByteBuffer = allocated;
      _sharedByteCapacity = allocated == nullptr ? 0 : required;
      _byteBufferUsesByteAlloc = true;
      return allocated;
    } else {
      final allocated = _allocBufferFn!(required).cast<Uint8>();
      _sharedByteBuffer = allocated;
      _sharedByteCapacity = allocated == nullptr ? 0 : required;
      _byteBufferUsesByteAlloc = false;
      return allocated;
    }
  }

  void _copyToBuffer(Pointer<Float> buffer, Float32List samples) {
    buffer.asTypedList(samples.length).setAll(0, samples);
  }

  void _copyToByteBuffer(Pointer<Uint8> buffer, Uint8List bytes) {
    buffer.asTypedList(bytes.length).setAll(0, bytes);
  }

  String? _takeCString(Pointer<Utf8>? ptr) {
    if (ptr == null || ptr == nullptr) return null;
    final value = ptr.toDartString();
    _freeStringFn?.call(ptr);
    return value;
  }

  /// Detección de acorde desde notas MIDI vía Rust.
  String? detectChordJson(List<int> midiNotes) {
    if (!analysisAvailable || midiNotes.isEmpty) return null;
    final byteBuffer = _ensureUint8Buffer(midiNotes.length);
    if (byteBuffer == nullptr) return null;
    final clamped = Uint8List(midiNotes.length);
    for (var i = 0; i < midiNotes.length; i++) {
      clamped[i] = midiNotes[i].clamp(0, 255);
    }
    _copyToByteBuffer(byteBuffer, clamped);
    try {
      final result = _detectChordFn!(byteBuffer, midiNotes.length);
      return _takeCString(result);
    } catch (e) {
      debugPrint('[AcordeonEngineFFI] detectChordJson falló: $e');
      return null;
    }
  }

  /// Decodifica y analiza directamente los bytes de un archivo de audio (MP3, WAV, FLAC, OGG, M4A) en Rust.
  String? analyzeEncodedBytesJson(Uint8List bytes) {
    if (!encodedAnalysisAvailable || bytes.length < 16) {
      return null;
    }
    try {
      final buffer = _ensureUint8Buffer(bytes.length);
      if (buffer == nullptr) return null;
      _copyToByteBuffer(buffer, bytes);
      final result = _analyzeEncodedFn!(buffer, bytes.length);
      return _takeCString(result);
    } catch (e) {
      debugPrint('[AcordeonEngineFFI] analyzeEncodedBytesJson falló: $e');
      return null;
    }
  }

  /// Análisis completo de audio (tonalidad, BPM, acordes) desde PCM Float32 vía Rust.
  String? analyzeAudioJson(Float32List samples, double sampleRate) {
    if (!analysisAvailable || samples.length < 4096 || sampleRate <= 0 || !sampleRate.isFinite) {
      return null;
    }
    try {
      final buffer = _ensureBuffer(samples.length);
      if (buffer == nullptr) return null;
      _copyToBuffer(buffer, samples);
      final result = _analyzeFn!(buffer, samples.length, sampleRate);
      return _takeCString(result);
    } catch (e) {
      debugPrint('[AcordeonEngineFFI] analyzeAudioJson falló: $e');
      return null;
    }
  }

  /// Acordes sincronizados por compás evaluados instantáneamente sobre el cromagrama en caché en Rust.
  String? detectBeatChordsCachedJson({
    required double bpm,
    required double startOffset,
    int beatsPerBar = 4,
  }) {
    if (!_isAvailable || _beatChordsCachedFn == null || bpm <= 0 || !bpm.isFinite) {
      return null;
    }
    try {
      final result = _beatChordsCachedFn!(bpm, startOffset, beatsPerBar);
      return _takeCString(result);
    } catch (e) {
      debugPrint('[AcordeonEngineFFI] detectBeatChordsCachedJson falló: $e');
      return null;
    }
  }

  /// Acordes sincronizados por compás vía Rust a partir de PCM Float32.
  String? detectBeatChordsJson(
    Float32List samples,
    double sampleRate, {
    required double bpm,
    required double startOffset,
  }) {
    if (!analysisAvailable || samples.length < 4096 || sampleRate <= 0 || !sampleRate.isFinite) {
      return null;
    }
    try {
      final buffer = _ensureBuffer(samples.length);
      if (buffer == nullptr) return null;
      _copyToBuffer(buffer, samples);
      final result = _beatChordsFn!(
        buffer,
        samples.length,
        sampleRate,
        bpm,
        startOffset,
      );
      return _takeCString(result);
    } catch (e) {
      debugPrint('[AcordeonEngineFFI] detectBeatChordsJson falló: $e');
      return null;
    }
  }
}
