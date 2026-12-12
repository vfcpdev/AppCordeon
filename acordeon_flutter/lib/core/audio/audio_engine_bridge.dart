import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../domain/theory/music_theory.dart';
import 'web_audio_synth.dart';

abstract class AudioEngine {
  Future<void> init({double sampleRate = 44100.0});
  void noteOn(int midiNote, {double velocity = 0.8});
  void noteOff(int midiNote);
  void allNotesOff();
  void setVolume(double volume);
  void playPercussiveClick({bool isDownbeat = true, double volume = 0.8});
}

abstract interface class PanelAudioEngine {
  void noteOnForPanel(
    int accordionNumber,
    int midiNote, {
    double velocity = 0.8,
  });
  void noteOffForPanel(int accordionNumber, int midiNote);
  void allNotesOffForPanel(int accordionNumber);
  void setPanelVolume(int accordionNumber, double volume);
}

/// Implementación del motor de síntesis de acordeón con Web Audio / Multi-plataforma
/// Preparado para enlazar con el crate de Rust `acordeon_engine` vía FFI o WASM.
/// Su ciclo de vida lo gestiona `audioEngineProvider` (ya no es singleton).
class AcordeonEngineBridge implements AudioEngine, PanelAudioEngine {
  AcordeonEngineBridge();

  bool _initialized = false;
  double _volume = 0.8;
  final Map<int, double> _panelVolumes = {1: 0.8, 2: 0.8};
  final Set<(int, int)> _activeMidiNotes = {};
  WebAudioSynth? _synth;

  Set<int> get activeNotes =>
      Set.unmodifiable(_activeMidiNotes.map((entry) => entry.$2).toSet());

  void _guard(String op, void Function() action) {
    try {
      action();
    } catch (e) {
      debugPrint('AcordeonEngineBridge.$op falló: $e');
    }
  }

  void _ensureSynth() {
    if (_synth == null) {
      _guard('ensureSynth', () {
        _synth = createWebAudioSynth();
        _synth?.init();
        _synth?.setVolume(_volume);
        for (final entry in _panelVolumes.entries) {
          _synth?.setPanelVolume(entry.key, entry.value);
        }
      });
    }
  }

  @override
  Future<void> init({double sampleRate = 44100.0}) async {
    if (_initialized) return;
    _initialized = true;
    _ensureSynth();
    debugPrint(
      'AcordeonEngineBridge inicializado (Sample Rate: $sampleRate Hz, synth: $_synth)',
    );
  }

  @override
  void noteOn(int midiNote, {double velocity = 0.8}) {
    noteOnForPanel(1, midiNote, velocity: velocity);
  }

  @override
  void noteOnForPanel(
    int accordionNumber,
    int midiNote, {
    double velocity = 0.8,
  }) {
    _validatePanel(accordionNumber);
    _activeMidiNotes.add((accordionNumber, midiNote));
    final freq = MusicTheory.midiToFrequency(midiNote);
    _ensureSynth();
    _guard(
      'noteOn',
      () => _synth?.noteOn(
        midiNote,
        freq,
        velocity: velocity,
        accordionNumber: accordionNumber,
      ),
    );
  }

  @override
  void noteOff(int midiNote) {
    noteOffForPanel(1, midiNote);
  }

  @override
  void noteOffForPanel(int accordionNumber, int midiNote) {
    _validatePanel(accordionNumber);
    _activeMidiNotes.remove((accordionNumber, midiNote));
    _guard(
      'noteOff',
      () => _synth?.noteOff(midiNote, accordionNumber: accordionNumber),
    );
  }

  @override
  void allNotesOff() {
    _activeMidiNotes.clear();
    _guard('allNotesOff', () => _synth?.allNotesOff());
  }

  @override
  void allNotesOffForPanel(int accordionNumber) {
    _validatePanel(accordionNumber);
    _activeMidiNotes.removeWhere((entry) => entry.$1 == accordionNumber);
    _guard(
      'allNotesOffForPanel',
      () => _synth?.allNotesOffForPanel(accordionNumber),
    );
  }

  @override
  void setVolume(double volume) {
    _volume = volume.clamp(0.0, 1.0);
    _guard('setVolume', () => _synth?.setVolume(_volume));
  }

  @override
  void setPanelVolume(int accordionNumber, double volume) {
    _validatePanel(accordionNumber);
    final clamped = volume.clamp(0.0, 1.0);
    _panelVolumes[accordionNumber] = clamped;
    _ensureSynth();
    _guard(
      'setPanelVolume',
      () => _synth?.setPanelVolume(accordionNumber, clamped),
    );
  }

  void _validatePanel(int accordionNumber) {
    if (accordionNumber != 1 && accordionNumber != 2) {
      throw ArgumentError.value(accordionNumber, 'accordionNumber');
    }
  }

  @override
  void playPercussiveClick({bool isDownbeat = true, double volume = 0.8}) {
    _ensureSynth();
    _guard(
      'playPercussiveClick',
      () => _synth?.playPercussiveClick(isDownbeat: isDownbeat, volume: volume),
    );
  }
}
