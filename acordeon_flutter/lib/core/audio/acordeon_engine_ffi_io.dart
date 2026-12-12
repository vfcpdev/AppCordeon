import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

typedef AcordeonPlayClickNative = Void Function(Bool, Float);
typedef AcordeonPlayClickDart = void Function(bool, double);
typedef AcordeonSetMetronomeNative = Void Function(Bool, Float, Float);
typedef AcordeonSetMetronomeDart = void Function(bool, double, double);
typedef AcordeonTrackSeekNative = Void Function(Double);
typedef AcordeonTrackSeekDart = void Function(double);
typedef AcordeonTrackPitchNative = Void Function(Int32);
typedef AcordeonTrackPitchDart = void Function(int);
typedef AcordeonTrackDoubleNative = Double Function();
typedef AcordeonTrackDoubleDart = double Function();
typedef AcordeonTrackLoadEncodedNative =
    Double Function(Pointer<Uint8>, IntPtr);
typedef AcordeonTrackLoadEncodedDart = double Function(Pointer<Uint8>, int);
typedef AcordeonTrackSlotLoadEncodedNative =
    Double Function(Int32, Pointer<Uint8>, IntPtr);
typedef AcordeonTrackSlotLoadEncodedDart =
    double Function(int, Pointer<Uint8>, int);
typedef AcordeonTrackSlotVoidNative = Void Function(Int32);
typedef AcordeonTrackSlotVoidDart = void Function(int);
typedef AcordeonTrackSlotSeekNative = Void Function(Int32, Double);
typedef AcordeonTrackSlotSeekDart = void Function(int, double);
typedef AcordeonTrackSlotFloatNative = Void Function(Int32, Float);
typedef AcordeonTrackSlotFloatDart = void Function(int, double);
typedef AcordeonTrackSlotPitchNative = Void Function(Int32, Int32);
typedef AcordeonTrackSlotPitchDart = void Function(int, int);
typedef AcordeonTrackSlotDoubleNative = Double Function(Int32);
typedef AcordeonTrackSlotDoubleDart = double Function(int);
typedef AcordeonInitNative = Void Function(Float sampleRate);
typedef AcordeonInitDart = void Function(double sampleRate);

typedef AcordeonNoteNative = Void Function(Uint8 midiNote);
typedef AcordeonNoteDart = void Function(int midiNote);
typedef AcordeonNoteChannelNative = Void Function(Uint8, Uint8);
typedef AcordeonNoteChannelDart = void Function(int, int);
typedef AcordeonPanelNative = Void Function(Uint8);
typedef AcordeonPanelDart = void Function(int);

typedef AcordeonVoidNative = Void Function();
typedef AcordeonVoidDart = void Function();

typedef AcordeonVolumeNative = Void Function(Float volume);
typedef AcordeonVolumeDart = void Function(double volume);
typedef AcordeonPanelVolumeNative = Void Function(Uint8, Float);
typedef AcordeonPanelVolumeDart = void Function(int, double);

/// Render de buffer PCM mono (render en hilo WASAPI).
typedef AcordeonProcessNative =
    Void Function(Pointer<Float> buffer, UintPtr length);
typedef AcordeonProcessDart = void Function(Pointer<Float> buffer, int length);

/// Detección de acorde desde notas MIDI → CString JSON.
typedef AcordeonDetectChordNative =
    Pointer<Utf8> Function(Pointer<Uint8> notes, UintPtr count);
typedef AcordeonDetectChordDart =
    Pointer<Utf8> Function(Pointer<Uint8> notes, int count);

/// Decodificación nativa (`symphonia`) + análisis completo desde bytes de archivo → CString JSON.
typedef AcordeonAnalyzeEncodedNative =
    Pointer<Utf8> Function(Pointer<Uint8> bytes, UintPtr length);
typedef AcordeonAnalyzeEncodedDart =
    Pointer<Utf8> Function(Pointer<Uint8> bytes, int length);

/// Análisis completo de audio Float32 → CString JSON.
typedef AcordeonAnalyzeNative =
    Pointer<Utf8> Function(
      Pointer<Float> data,
      UintPtr length,
      Float sampleRate,
    );
typedef AcordeonAnalyzeDart =
    Pointer<Utf8> Function(Pointer<Float> data, int length, double sampleRate);

/// Acordes sincronizados por compás desde caché nativo → CString JSON.
typedef AcordeonBeatChordsCachedNative =
    Pointer<Utf8> Function(Float bpm, Float startOffset, UintPtr beatsPerBar);
typedef AcordeonBeatChordsCachedDart =
    Pointer<Utf8> Function(double bpm, double startOffset, int beatsPerBar);

/// Acordes sincronizados por compás → CString JSON.
typedef AcordeonBeatChordsNative =
    Pointer<Utf8> Function(
      Pointer<Float> data,
      UintPtr length,
      Float sampleRate,
      Float bpm,
      Float startOffset,
    );
typedef AcordeonBeatChordsDart =
    Pointer<Utf8> Function(
      Pointer<Float> data,
      int length,
      double sampleRate,
      double bpm,
      double startOffset,
    );

/// Liberación de cadenas asignadas por Rust.
typedef AcordeonFreeStringNative = Void Function(Pointer<Utf8> ptr);
typedef AcordeonFreeStringDart = void Function(Pointer<Utf8> ptr);

/// Reserva de buffer Float32 DE RUST (evita el bug del malloc de Dart SDK 3.12).
typedef AcordeonAllocBufferNative = Pointer<Float> Function(UintPtr len);
typedef AcordeonAllocBufferDart = Pointer<Float> Function(int len);

/// Liberación de buffer Float32 de Rust.
typedef AcordeonFreeBufferNative =
    Void Function(Pointer<Float> ptr, UintPtr len);
typedef AcordeonFreeBufferDart = void Function(Pointer<Float> ptr, int len);

/// Reserva de buffer Uint8 DE RUST para archivos codificados (MP3, WAV, FLAC, OGG, M4A).
typedef AcordeonAllocByteBufferNative = Pointer<Uint8> Function(UintPtr len);
typedef AcordeonAllocByteBufferDart = Pointer<Uint8> Function(int len);

/// Liberación de buffer Uint8 de Rust.
typedef AcordeonFreeByteBufferNative =
    Void Function(Pointer<Uint8> ptr, UintPtr len);
typedef AcordeonFreeByteBufferDart = void Function(Pointer<Uint8> ptr, int len);

/// Exporta MusicXML 4.0 desde el caché nativo de Rust.
typedef AcordeonExportCachedMusicXmlNative =
    Pointer<Utf8> Function(
      Float bpm,
      Float startOffset,
      Int32 tuningOffset,
      Uint8 vocalSuppression,
      Pointer<Utf8> title,
    );
typedef AcordeonExportCachedMusicXmlDart =
    Pointer<Utf8> Function(
      double bpm,
      double startOffset,
      int tuningOffset,
      int vocalSuppression,
      Pointer<Utf8> title,
    );

/// Transcribe bytes codificados directamente a MusicXML 4.0 en Rust.
typedef AcordeonTranscribeEncodedMusicXmlNative =
    Pointer<Utf8> Function(
      Pointer<Uint8> bytes,
      UintPtr length,
      Float bpm,
      Float startOffset,
      Int32 tuningOffset,
      Uint8 vocalSuppression,
      Pointer<Utf8> title,
    );
typedef AcordeonTranscribeEncodedMusicXmlDart =
    Pointer<Utf8> Function(
      Pointer<Uint8> bytes,
      int length,
      double bpm,
      double startOffset,
      int tuningOffset,
      int vocalSuppression,
      Pointer<Utf8> title,
    );

/// Puente FFI con la librería dinámica en Rust `acordeon_engine.dll`.
class AcordeonEngineFFI {
  static AcordeonEngineFFI? _instance;
  static AcordeonEngineFFI get instance => _instance ??= AcordeonEngineFFI._();

  DynamicLibrary? _lib;
  AcordeonInitDart? _initFn;
  AcordeonNoteDart? _noteOnFn;
  AcordeonNoteDart? _noteOffFn;
  AcordeonNoteChannelDart? _noteOnChannelFn;
  AcordeonNoteChannelDart? _noteOffChannelFn;
  AcordeonPanelDart? _allNotesOffChannelFn;
  AcordeonPanelVolumeDart? _setPanelVolumeFn;
  AcordeonVoidDart? _allNotesOffFn;
  AcordeonVolumeDart? _setVolumeFn;
  AcordeonPlayClickDart? _playClickFn;
  AcordeonSetMetronomeDart? _setMetronomeFn;
  AcordeonTrackSeekDart? _setMetronomeOffsetFn;
  AcordeonTrackLoadEncodedDart? _trackLoadEncodedFn;
  AcordeonVoidDart? _trackPlayFn;
  AcordeonVoidDart? _trackPauseFn;
  AcordeonVoidDart? _trackStopFn;
  AcordeonTrackSeekDart? _trackSeekFn;
  AcordeonVolumeDart? _trackSetVolumeFn;
  AcordeonVolumeDart? _trackSetRateFn;
  AcordeonTrackPitchDart? _trackSetPitchFn;
  AcordeonTrackDoubleDart? _trackPositionFn;
  AcordeonTrackDoubleDart? _trackDurationFn;
  AcordeonTrackSlotLoadEncodedDart? _trackSlotLoadEncodedFn;
  AcordeonTrackSlotVoidDart? _trackSlotPlayFn;
  AcordeonTrackSlotVoidDart? _trackSlotPauseFn;
  AcordeonTrackSlotVoidDart? _trackSlotStopFn;
  AcordeonTrackSlotSeekDart? _trackSlotSeekFn;
  AcordeonTrackSlotFloatDart? _trackSlotSetVolumeFn;
  AcordeonTrackSlotFloatDart? _trackSlotSetRateFn;
  AcordeonTrackSlotPitchDart? _trackSlotSetPitchFn;
  AcordeonTrackSlotDoubleDart? _trackSlotPositionFn;
  AcordeonTrackSlotDoubleDart? _trackSlotDurationFn;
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
  AcordeonExportCachedMusicXmlDart? _exportCachedMusicXmlFn;
  AcordeonTranscribeEncodedMusicXmlDart? _transcribeEncodedMusicXmlFn;
  bool _isAvailable = false;
  bool _reportedPanelRoutingUnavailable = false;

  bool get isAvailable => _isAvailable;

  AcordeonEngineFFI._() {
    _loadLibrary();
  }

  void _loadLibrary() {
    if (kIsWeb) return;

    final candidates = [
      if (Platform.isWindows) ...[
        '${File(Platform.resolvedExecutable).parent.path}\\acordeon_engine.dll',
        r'windows\acordeon_engine.dll',
        r'..\acordeon_engine\target\release\acordeon_engine.dll',
        r'd:\Documents\SideProjects\AppCordeon\acordeon_flutter\windows\acordeon_engine.dll',
        r'd:\Documents\SideProjects\AppCordeon\acordeon_engine\target\release\acordeon_engine.dll',
      ],
      'acordeon_engine.dll',
    ];

    for (final path in candidates) {
      try {
        _lib = DynamicLibrary.open(path);
        debugPrint(
          '[AcordeonEngineFFI] DLL de Rust cargada exitosamente desde: $path',
        );
        break;
      } catch (_) {
        // Intenta la siguiente ruta candidata
      }
    }

    if (_lib != null) {
      try {
        _initFn = _lib!.lookupFunction<AcordeonInitNative, AcordeonInitDart>(
          'acordeon_engine_init',
        );
        _noteOnFn = _lib!.lookupFunction<AcordeonNoteNative, AcordeonNoteDart>(
          'acordeon_engine_note_on',
        );
        _noteOffFn = _lib!.lookupFunction<AcordeonNoteNative, AcordeonNoteDart>(
          'acordeon_engine_note_off',
        );
        try {
          _noteOnChannelFn = _lib!
              .lookupFunction<
                AcordeonNoteChannelNative,
                AcordeonNoteChannelDart
              >('acordeon_engine_note_on_channel');
          _noteOffChannelFn = _lib!
              .lookupFunction<
                AcordeonNoteChannelNative,
                AcordeonNoteChannelDart
              >('acordeon_engine_note_off_channel');
          _allNotesOffChannelFn = _lib!
              .lookupFunction<AcordeonPanelNative, AcordeonPanelDart>(
                'acordeon_engine_all_notes_off_channel',
              );
          _setPanelVolumeFn = _lib!
              .lookupFunction<
                AcordeonPanelVolumeNative,
                AcordeonPanelVolumeDart
              >('acordeon_engine_set_panel_volume');
        } catch (e) {
          _noteOnChannelFn = null;
          _noteOffChannelFn = null;
          _allNotesOffChannelFn = null;
          _setPanelVolumeFn = null;
          debugPrint(
            '[AcordeonEngineFFI] La DLL no incluye mezcla por acordeón; '
            'reconstrúyala para habilitar A2 independiente: $e',
          );
        }
        _allNotesOffFn = _lib!
            .lookupFunction<AcordeonVoidNative, AcordeonVoidDart>(
              'acordeon_engine_all_notes_off',
            );
        _setVolumeFn = _lib!
            .lookupFunction<AcordeonVolumeNative, AcordeonVolumeDart>(
              'acordeon_engine_set_volume',
            );
        _playClickFn = _lib!
            .lookupFunction<AcordeonPlayClickNative, AcordeonPlayClickDart>(
              'acordeon_engine_play_click',
            );
        _setMetronomeFn = _lib!
            .lookupFunction<
              AcordeonSetMetronomeNative,
              AcordeonSetMetronomeDart
            >('acordeon_engine_set_metronome');
        try {
          _setMetronomeOffsetFn = _lib!
              .lookupFunction<AcordeonTrackSeekNative, AcordeonTrackSeekDart>(
                'acordeon_engine_set_metronome_offset',
              );
        } catch (_) {
          _setMetronomeOffsetFn = null;
        }
        try {
          _trackLoadEncodedFn = _lib!
              .lookupFunction<
                AcordeonTrackLoadEncodedNative,
                AcordeonTrackLoadEncodedDart
              >('acordeon_track_load_encoded');
        } catch (_) {
          _trackLoadEncodedFn = null;
        }
        _trackPlayFn = _lib!
            .lookupFunction<AcordeonVoidNative, AcordeonVoidDart>(
              'acordeon_track_play',
            );
        _trackPauseFn = _lib!
            .lookupFunction<AcordeonVoidNative, AcordeonVoidDart>(
              'acordeon_track_pause',
            );
        _trackStopFn = _lib!
            .lookupFunction<AcordeonVoidNative, AcordeonVoidDart>(
              'acordeon_track_stop',
            );
        _trackSeekFn = _lib!
            .lookupFunction<AcordeonTrackSeekNative, AcordeonTrackSeekDart>(
              'acordeon_track_seek',
            );
        _trackSetVolumeFn = _lib!
            .lookupFunction<AcordeonVolumeNative, AcordeonVolumeDart>(
              'acordeon_track_set_volume',
            );
        _trackSetRateFn = _lib!
            .lookupFunction<AcordeonVolumeNative, AcordeonVolumeDart>(
              'acordeon_track_set_rate',
            );
        _trackSetPitchFn = _lib!
            .lookupFunction<AcordeonTrackPitchNative, AcordeonTrackPitchDart>(
              'acordeon_track_set_pitch',
            );
        _trackPositionFn = _lib!
            .lookupFunction<AcordeonTrackDoubleNative, AcordeonTrackDoubleDart>(
              'acordeon_track_position',
            );
        _trackDurationFn = _lib!
            .lookupFunction<AcordeonTrackDoubleNative, AcordeonTrackDoubleDart>(
              'acordeon_track_duration',
            );
        try {
          _trackSlotLoadEncodedFn = _lib!
              .lookupFunction<
                AcordeonTrackSlotLoadEncodedNative,
                AcordeonTrackSlotLoadEncodedDart
              >('acordeon_track_slot_load_encoded');
          _trackSlotPlayFn = _lib!
              .lookupFunction<
                AcordeonTrackSlotVoidNative,
                AcordeonTrackSlotVoidDart
              >('acordeon_track_slot_play');
          _trackSlotPauseFn = _lib!
              .lookupFunction<
                AcordeonTrackSlotVoidNative,
                AcordeonTrackSlotVoidDart
              >('acordeon_track_slot_pause');
          _trackSlotStopFn = _lib!
              .lookupFunction<
                AcordeonTrackSlotVoidNative,
                AcordeonTrackSlotVoidDart
              >('acordeon_track_slot_stop');
          _trackSlotSeekFn = _lib!
              .lookupFunction<
                AcordeonTrackSlotSeekNative,
                AcordeonTrackSlotSeekDart
              >('acordeon_track_slot_seek');
          _trackSlotSetVolumeFn = _lib!
              .lookupFunction<
                AcordeonTrackSlotFloatNative,
                AcordeonTrackSlotFloatDart
              >('acordeon_track_slot_set_volume');
          _trackSlotSetRateFn = _lib!
              .lookupFunction<
                AcordeonTrackSlotFloatNative,
                AcordeonTrackSlotFloatDart
              >('acordeon_track_slot_set_rate');
          _trackSlotSetPitchFn = _lib!
              .lookupFunction<
                AcordeonTrackSlotPitchNative,
                AcordeonTrackSlotPitchDart
              >('acordeon_track_slot_set_pitch');
          _trackSlotPositionFn = _lib!
              .lookupFunction<
                AcordeonTrackSlotDoubleNative,
                AcordeonTrackSlotDoubleDart
              >('acordeon_track_slot_position');
          _trackSlotDurationFn = _lib!
              .lookupFunction<
                AcordeonTrackSlotDoubleNative,
                AcordeonTrackSlotDoubleDart
              >('acordeon_track_slot_duration');
        } catch (_) {
          _trackSlotLoadEncodedFn = null;
        }
        _detectChordFn = _lib!
            .lookupFunction<AcordeonDetectChordNative, AcordeonDetectChordDart>(
              'acordeon_detect_chord_ffi',
            );
        _analyzeFn = _lib!
            .lookupFunction<AcordeonAnalyzeNative, AcordeonAnalyzeDart>(
              'acordeon_analyze_audio_ffi',
            );
        _beatChordsFn = _lib!
            .lookupFunction<AcordeonBeatChordsNative, AcordeonBeatChordsDart>(
              'acordeon_detect_beat_chords_ffi',
            );
        _freeStringFn = _lib!
            .lookupFunction<AcordeonFreeStringNative, AcordeonFreeStringDart>(
              'acordeon_free_string',
            );
        _allocBufferFn = _lib!
            .lookupFunction<AcordeonAllocBufferNative, AcordeonAllocBufferDart>(
              'acordeon_alloc_buffer',
            );
        _freeBufferFn = _lib!
            .lookupFunction<AcordeonFreeBufferNative, AcordeonFreeBufferDart>(
              'acordeon_free_buffer',
            );

        // Símbolos extendidos para decodificación nativa Symphonia y caché de compases
        try {
          _analyzeEncodedFn = _lib!
              .lookupFunction<
                AcordeonAnalyzeEncodedNative,
                AcordeonAnalyzeEncodedDart
              >('acordeon_analyze_encoded_bytes_ffi');
          _beatChordsCachedFn = _lib!
              .lookupFunction<
                AcordeonBeatChordsCachedNative,
                AcordeonBeatChordsCachedDart
              >('acordeon_detect_beat_chords_cached_ffi');
          _allocByteBufferFn = _lib!
              .lookupFunction<
                AcordeonAllocByteBufferNative,
                AcordeonAllocByteBufferDart
              >('acordeon_alloc_byte_buffer');
          _freeByteBufferFn = _lib!
              .lookupFunction<
                AcordeonFreeByteBufferNative,
                AcordeonFreeByteBufferDart
              >('acordeon_free_byte_buffer');
          _exportCachedMusicXmlFn = _lib!
              .lookupFunction<
                AcordeonExportCachedMusicXmlNative,
                AcordeonExportCachedMusicXmlDart
              >('acordeon_export_cached_musicxml_ffi');
          _transcribeEncodedMusicXmlFn = _lib!
              .lookupFunction<
                AcordeonTranscribeEncodedMusicXmlNative,
                AcordeonTranscribeEncodedMusicXmlDart
              >('acordeon_transcribe_encoded_musicxml_ffi');
        } catch (extErr) {
          debugPrint(
            '[AcordeonEngineFFI] Símbolos Symphonia opcionales no presentes en esta DLL: $extErr',
          );
        }

        _isAvailable = true;
      } catch (e) {
        debugPrint('[AcordeonEngineFFI] Error al vincular símbolos C ABI: $e');
      }
    } else {
      debugPrint(
        '[AcordeonEngineFFI] Advertencia: No se encontró acordeon_engine.dll',
      );
    }
  }

  void init({double sampleRate = 44100.0}) {
    if (_isAvailable && _initFn != null) {
      _initFn!(sampleRate);
    }
  }

  void noteOn(int midiNote, {int accordionNumber = 1}) {
    if (!_isAvailable) return;
    if (_noteOnChannelFn != null) {
      _noteOnChannelFn!(accordionNumber, midiNote);
    } else if (accordionNumber == 1) {
      _noteOnFn!(midiNote);
    } else {
      _reportPanelRoutingUnavailable();
    }
  }

  void _reportPanelRoutingUnavailable() {
    if (_reportedPanelRoutingUnavailable) return;
    _reportedPanelRoutingUnavailable = true;
    debugPrint(
      '[AcordeonEngineFFI] La DLL cargada no admite audio independiente '
      'por acordeón; reconstruya acordeon_engine.',
    );
  }

  void playClick({required bool isDownbeat, required double volume}) {
    if (_isAvailable && _playClickFn != null) {
      _playClickFn!(isDownbeat, volume);
    }
  }

  void setMetronome({
    required bool active,
    required double bpm,
    required double volume,
  }) {
    if (_isAvailable && _setMetronomeFn != null) {
      _setMetronomeFn!(active, bpm, volume);
    }
  }

  void setMetronomeOffset(double offsetSec) {
    if (_isAvailable && _setMetronomeOffsetFn != null) {
      _setMetronomeOffsetFn!(offsetSec);
    }
  }

  bool get trackPlayerAvailable =>
      _isAvailable && _trackLoadEncodedFn != null && _trackPlayFn != null;

  double trackLoadEncoded(Uint8List bytes) {
    if (!_isAvailable || _trackLoadEncodedFn == null || bytes.length < 16) {
      return 0.0;
    }
    final ptr = calloc<Uint8>(bytes.length);
    try {
      ptr.asTypedList(bytes.length).setAll(0, bytes);
      return _trackLoadEncodedFn!(ptr, bytes.length);
    } finally {
      calloc.free(ptr);
    }
  }

  void trackPlay() => _trackPlayFn?.call();
  void trackPause() => _trackPauseFn?.call();
  void trackStop() => _trackStopFn?.call();
  void trackSeek(double seconds) => _trackSeekFn?.call(seconds);
  void trackSetVolume(double volume) => _trackSetVolumeFn?.call(volume);
  void trackSetRate(double rate) => _trackSetRateFn?.call(rate);
  void trackSetPitch(int semitones) => _trackSetPitchFn?.call(semitones);
  double get trackPosition => _trackPositionFn?.call() ?? 0.0;
  double get trackDuration => _trackDurationFn?.call() ?? 0.0;

  double trackSlotLoadEncoded(int slot, Uint8List bytes) {
    if (!_isAvailable || bytes.length < 16) return 0.0;
    if (_trackSlotLoadEncodedFn == null) {
      return slot == 0 ? trackLoadEncoded(bytes) : 0.0;
    }
    final ptr = calloc<Uint8>(bytes.length);
    try {
      ptr.asTypedList(bytes.length).setAll(0, bytes);
      return _trackSlotLoadEncodedFn!(slot, ptr, bytes.length);
    } finally {
      calloc.free(ptr);
    }
  }

  void trackSlotPlay(int slot) => _trackSlotPlayFn != null
      ? _trackSlotPlayFn!(slot)
      : (slot == 0 ? trackPlay() : null);
  void trackSlotPause(int slot) => _trackSlotPauseFn != null
      ? _trackSlotPauseFn!(slot)
      : (slot == 0 ? trackPause() : null);
  void trackSlotStop(int slot) => _trackSlotStopFn != null
      ? _trackSlotStopFn!(slot)
      : (slot == 0 ? trackStop() : null);
  void trackSlotSeek(int slot, double seconds) => _trackSlotSeekFn != null
      ? _trackSlotSeekFn!(slot, seconds)
      : (slot == 0 ? trackSeek(seconds) : null);
  void trackSlotSetVolume(int slot, double volume) =>
      _trackSlotSetVolumeFn != null
      ? _trackSlotSetVolumeFn!(slot, volume)
      : (slot == 0 ? trackSetVolume(volume) : null);
  void trackSlotSetRate(int slot, double rate) => _trackSlotSetRateFn != null
      ? _trackSlotSetRateFn!(slot, rate)
      : (slot == 0 ? trackSetRate(rate) : null);
  void trackSlotSetPitch(int slot, int semitones) =>
      _trackSlotSetPitchFn != null
      ? _trackSlotSetPitchFn!(slot, semitones)
      : (slot == 0 ? trackSetPitch(semitones) : null);
  double trackSlotPosition(int slot) => _trackSlotPositionFn != null
      ? _trackSlotPositionFn!(slot)
      : (slot == 0 ? trackPosition : 0.0);
  double trackSlotDuration(int slot) => _trackSlotDurationFn != null
      ? _trackSlotDurationFn!(slot)
      : (slot == 0 ? trackDuration : 0.0);

  void noteOff(int midiNote, {int accordionNumber = 1}) {
    if (!_isAvailable) return;
    if (_noteOffChannelFn != null) {
      _noteOffChannelFn!(accordionNumber, midiNote);
    } else if (accordionNumber == 1) {
      _noteOffFn!(midiNote);
    } else {
      _reportPanelRoutingUnavailable();
    }
  }

  void allNotesOff({int? accordionNumber}) {
    if (!_isAvailable) return;
    if (accordionNumber == null) {
      _allNotesOffFn?.call();
    } else if (_allNotesOffChannelFn != null) {
      _allNotesOffChannelFn!(accordionNumber);
    } else if (accordionNumber == 1) {
      _allNotesOffFn?.call();
    } else {
      _reportPanelRoutingUnavailable();
    }
  }

  void setVolume(double volume) {
    if (_isAvailable && _setVolumeFn != null) {
      _setVolumeFn!(volume);
    }
  }

  void setPanelVolume(int accordionNumber, double volume) {
    if (!_isAvailable) return;
    final setPanelVolume = _setPanelVolumeFn;
    if (setPanelVolume == null) {
      _reportPanelRoutingUnavailable();
      return;
    }
    setPanelVolume(accordionNumber, volume);
  }

  /// Indica si las funciones de análisis Rust están vinculadas.
  bool get analysisAvailable => _isAvailable && _analyzeFn != null;

  /// Indica si el decodificador nativo de contenedores (`symphonia`) está activo en la DLL.
  bool get encodedAnalysisAvailable =>
      _isAvailable && _analyzeEncodedFn != null;

  Pointer<Float>? _sharedAnalysisBuffer;
  int _sharedAnalysisCapacity = 0;

  Pointer<Uint8>? _sharedByteBuffer;
  int _sharedByteCapacity = 0;
  bool _byteBufferUsesByteAlloc = false;

  Pointer<Float> _ensureBuffer(int required) {
    final current = _sharedAnalysisBuffer;
    if (current != null &&
        current != nullptr &&
        _sharedAnalysisCapacity >= required) {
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
    if (current != null &&
        current != nullptr &&
        _sharedByteCapacity >= required) {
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
    if (!analysisAvailable ||
        samples.length < 4096 ||
        sampleRate <= 0 ||
        !sampleRate.isFinite) {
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
    if (!_isAvailable ||
        _beatChordsCachedFn == null ||
        bpm <= 0 ||
        !bpm.isFinite) {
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
    if (!analysisAvailable ||
        samples.length < 4096 ||
        sampleRate <= 0 ||
        !sampleRate.isFinite) {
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

  /// Indica si la exportación nativa a MusicXML 4.0 está disponible en la DLL.
  bool get musicXmlAvailable => _isAvailable && _exportCachedMusicXmlFn != null;

  Pointer<Utf8> _allocRustCString(
    String text,
    void Function(Pointer<Uint8>, int) registerCleanup,
  ) {
    if (_allocByteBufferFn == null ||
        _freeByteBufferFn == null ||
        text.isEmpty) {
      return nullptr;
    }
    final utf8Bytes = text.codeUnits; // ASCII/UTF-8 vía encode seguro
    final encoded = Uint8List.fromList([..._encodeUtf8(text), 0]);
    final ptr = _allocByteBufferFn!(encoded.length);
    if (ptr == nullptr) return nullptr;
    _copyToByteBuffer(ptr, encoded);
    registerCleanup(ptr, encoded.length);
    // ignore: unused_local_variable
    final _ = utf8Bytes;
    return ptr.cast<Utf8>();
  }

  List<int> _encodeUtf8(String s) {
    final out = <int>[];
    for (final rune in s.runes) {
      if (rune <= 0x7F) {
        out.add(rune);
      } else if (rune <= 0x7FF) {
        out.add(0xC0 | (rune >> 6));
        out.add(0x80 | (rune & 0x3F));
      } else if (rune <= 0xFFFF) {
        out.add(0xE0 | (rune >> 12));
        out.add(0x80 | ((rune >> 6) & 0x3F));
        out.add(0x80 | (rune & 0x3F));
      } else {
        out.add(0xF0 | (rune >> 18));
        out.add(0x80 | ((rune >> 12) & 0x3F));
        out.add(0x80 | ((rune >> 6) & 0x3F));
        out.add(0x80 | (rune & 0x3F));
      }
    }
    return out;
  }

  /// Genera la partitura MusicXML 4.0 a partir del archivo ya analizado en caché de Rust.
  String? exportCachedMusicXml({
    required double bpm,
    required double startOffset,
    required int tuningOffset,
    required bool vocalSuppression,
    required String title,
  }) {
    if (!musicXmlAvailable || bpm <= 0 || !bpm.isFinite) return null;
    Pointer<Uint8>? titleBuf;
    int titleLen = 0;
    try {
      final titlePtr = _allocRustCString(title, (p, l) {
        titleBuf = p;
        titleLen = l;
      });
      final res = _exportCachedMusicXmlFn!(
        bpm,
        startOffset,
        tuningOffset,
        vocalSuppression ? 1 : 0,
        titlePtr,
      );
      return _takeCString(res);
    } catch (e) {
      debugPrint('[AcordeonEngineFFI] exportCachedMusicXml falló: $e');
      return null;
    } finally {
      if (titleBuf != null && titleBuf != nullptr && titleLen > 0) {
        _freeByteBufferFn?.call(titleBuf!, titleLen);
      }
    }
  }

  /// Decodifica y transcribe bytes de audio directamente a MusicXML 4.0 en Rust.
  String? transcribeEncodedMusicXml(
    Uint8List bytes, {
    required double bpm,
    required double startOffset,
    required int tuningOffset,
    required bool vocalSuppression,
    required String title,
  }) {
    if (!_isAvailable ||
        _transcribeEncodedMusicXmlFn == null ||
        bytes.length < 16) {
      return null;
    }
    Pointer<Uint8>? titleBuf;
    int titleLen = 0;
    try {
      final audioBuf = _ensureUint8Buffer(bytes.length);
      if (audioBuf == nullptr) return null;
      _copyToByteBuffer(audioBuf, bytes);
      final titlePtr = _allocRustCString(title, (p, l) {
        titleBuf = p;
        titleLen = l;
      });
      final res = _transcribeEncodedMusicXmlFn!(
        audioBuf,
        bytes.length,
        bpm,
        startOffset,
        tuningOffset,
        vocalSuppression ? 1 : 0,
        titlePtr,
      );
      return _takeCString(res);
    } catch (e) {
      debugPrint('[AcordeonEngineFFI] transcribeEncodedMusicXml falló: $e');
      return null;
    } finally {
      if (titleBuf != null && titleBuf != nullptr && titleLen > 0) {
        _freeByteBufferFn?.call(titleBuf!, titleLen);
      }
    }
  }

  /// Inicia la captura de micrófono en Windows para detectar notas/acordes de un acordeón real.
  bool startMicCapture() {
    if (!_isAvailable || _lib == null) return false;
    try {
      final fn = _lib!.lookupFunction<Bool Function(), bool Function()>(
        'acordeon_engine_mic_start',
      );
      return fn();
    } catch (e) {
      debugPrint('[AcordeonEngineFFI] startMicCapture falló: $e');
      return false;
    }
  }

  /// Detiene la captura de micrófono en Windows.
  void stopMicCapture() {
    if (!_isAvailable || _lib == null) return;
    try {
      final fn = _lib!.lookupFunction<Void Function(), void Function()>(
        'acordeon_engine_mic_stop',
      );
      fn();
    } catch (e) {
      debugPrint('[AcordeonEngineFFI] stopMicCapture falló: $e');
    }
  }

  /// Consulta el estado actual de detección del micrófono en JSON.
  String? pollMicDetectionJson() {
    if (!_isAvailable || _lib == null) return null;
    try {
      final fn = _lib!
          .lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>(
            'acordeon_engine_mic_poll_json',
          );
      return _takeCString(fn());
    } catch (e) {
      debugPrint('[AcordeonEngineFFI] pollMicDetectionJson falló: $e');
      return null;
    }
  }

  /// Guarda el audio PCM crudo grabado desde el micrófono en `path`.
  bool saveMicWav(String path) {
    if (!_isAvailable || _lib == null) return false;
    final ptr = path.toNativeUtf8();
    try {
      final fn = _lib!
          .lookupFunction<
            Bool Function(Pointer<Utf8>),
            bool Function(Pointer<Utf8>)
          >('acordeon_engine_mic_save_wav');
      return fn(ptr);
    } catch (e) {
      debugPrint('[AcordeonEngineFFI] saveMicWav falló: $e');
      return false;
    } finally {
      calloc.free(ptr);
    }
  }
}
