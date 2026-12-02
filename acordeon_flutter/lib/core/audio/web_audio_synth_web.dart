import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;
import 'web_audio_synth_interface.dart';

WebAudioSynth getWebAudioSynth() => WebAudioSynthImpl();

class _ActiveNote {
  final web.OscillatorNode osc1;
  final web.OscillatorNode osc2;
  final web.GainNode gainNode;

  _ActiveNote({required this.osc1, required this.osc2, required this.gainNode});
}

class WebAudioSynthImpl implements WebAudioSynth {
  web.AudioContext? _ctx;
  web.GainNode? _masterGain;
  final Map<int, _ActiveNote> _activeNotes = {};
  double _volume = 0.8;

  @override
  void init() {
    _ensureContext();
  }

  void _ensureContext() {
    if (_ctx != null) return;
    try {
      final ctx = web.AudioContext();
      final master = ctx.createGain();
      master.gain.value = _volume;
      master.connect(ctx.destination);
      _ctx = ctx;
      _masterGain = master;
    } catch (error, stackTrace) {
      debugPrint('WebAudioSynth no pudo inicializar AudioContext: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  @override
  void setVolume(double volume) {
    _volume = volume.clamp(0.0, 1.0);
    final master = _masterGain;
    final ctx = _ctx;
    if (master != null && ctx != null) {
      master.gain.setValueAtTime(_volume, ctx.currentTime);
    }
  }

  @override
  void noteOn(int midiNote, double frequency, {double velocity = 0.8}) {
    _ensureContext();
    final ctx = _ctx;
    final master = _masterGain;
    if (ctx == null || master == null) return;

    if (ctx.state == 'suspended') {
      ctx.resume();
    }

    if (_activeNotes.containsKey(midiNote)) {
      noteOff(midiNote);
    }

    try {
      final now = ctx.currentTime;

      // Ganancia individual con envolvente de acordeón
      final noteGain = ctx.createGain();
      noteGain.gain.setValueAtTime(0.0001, now);
      final targetGain = (velocity * 0.45).clamp(0.01, 0.7);
      noteGain.gain.linearRampToValueAtTime(targetGain, now + 0.015);

      // Oscilador 1 (Lengüeta principal: diente de sierra suave)
      final osc1 = ctx.createOscillator();
      osc1.type = 'sawtooth';
      osc1.frequency.setValueAtTime(frequency, now);

      // Oscilador 2 (Lengüeta musette: ligero vibrato +4 cents)
      final osc2 = ctx.createOscillator();
      osc2.type = 'triangle';
      final detunedFreq = frequency * 1.0025;
      osc2.frequency.setValueAtTime(detunedFreq, now);

      // Filtro pasa-bajas para calidez acústica
      final filter = ctx.createBiquadFilter();
      filter.type = 'lowpass';
      final cutoff = (frequency * 4.5).clamp(800.0, 7500.0);
      filter.frequency.setValueAtTime(cutoff, now);

      // Conexiones de audio
      osc1.connect(noteGain);
      osc2.connect(noteGain);
      noteGain.connect(filter);
      filter.connect(master);

      osc1.start(now);
      osc2.start(now);

      _activeNotes[midiNote] = _ActiveNote(
        osc1: osc1,
        osc2: osc2,
        gainNode: noteGain,
      );
    } catch (e, st) {
      // ignore: avoid_print
      print('[WebAudioSynth] Error en noteOn: $e\n$st');
    }
  }

  @override
  void noteOff(int midiNote) {
    final note = _activeNotes.remove(midiNote);
    final ctx = _ctx;
    if (note == null || ctx == null) return;

    try {
      final now = ctx.currentTime;
      const releaseTime = 0.06;
      note.gainNode.gain.cancelScheduledValues(now);
      note.gainNode.gain.setValueAtTime(note.gainNode.gain.value, now);
      note.gainNode.gain.linearRampToValueAtTime(0.0001, now + releaseTime);

      note.osc1.stop(now + releaseTime + 0.02);
      note.osc2.stop(now + releaseTime + 0.02);
    } catch (e) {
      // ignore: avoid_print
      print('[WebAudioSynth] Error en noteOff: $e');
    }
  }

  @override
  void allNotesOff() {
    final keys = _activeNotes.keys.toList();
    for (final k in keys) {
      noteOff(k);
    }
    _activeNotes.clear();
  }

  @override
  void playPercussiveClick({bool isDownbeat = true, double volume = 0.8}) {
    _ensureContext();
    final ctx = _ctx;
    if (ctx == null || _masterGain == null || volume <= 0 || _volume <= 0) {
      return;
    }

    unawaited(_resumeAndPlayClick(ctx, isDownbeat, volume));
  }

  Future<void> _resumeAndPlayClick(
    web.AudioContext context,
    bool isDownbeat,
    double volume,
  ) async {
    try {
      if (context.state != 'running') {
        await context.resume().toDart;
      }
      if (context.state != 'running') {
        throw StateError('AudioContext permanece en estado ${context.state}.');
      }

      final master = _masterGain;
      if (master == null) {
        throw StateError('El volumen maestro de Web Audio no está disponible.');
      }

      final now = context.currentTime;
      final effectiveVolume = (volume * _volume).clamp(0.0, 1.0);
      if (effectiveVolume == 0) return;

      final clickGain = context.createGain();
      clickGain.gain.setValueAtTime(0.0001, now);
      clickGain.gain.linearRampToValueAtTime(
        effectiveVolume * (isDownbeat ? 1.0 : 0.82),
        now + 0.001,
      );
      clickGain.gain.exponentialRampToValueAtTime(0.0001, now + 0.016);

      // Síntesis de chasquido seco: ráfaga corta de ruido blanco filtrada (16 ms).
      final sampleRate = context.sampleRate.toInt();
      final frameCount = (sampleRate * 0.018).round().clamp(128, 4096);
      final noiseBuffer = context.createBuffer(1, frameCount, context.sampleRate);
      final channelData = noiseBuffer.getChannelData(0).toDart;
      var seed = isDownbeat ? 1337 : 7331;
      for (var i = 0; i < frameCount; i++) {
        seed = (seed * 1664525 + 1013904223) & 0x7fffffff;
        channelData[i] = (seed / 0x3fffffff) - 1.0;
      }

      final noise = context.createBufferSource();
      noise.buffer = noiseBuffer;

      final filter = context.createBiquadFilter();
      filter.type = 'bandpass';
      filter.frequency.setValueAtTime(isDownbeat ? 2200.0 : 1850.0, now);
      filter.Q.setValueAtTime(3.5, now);

      noise.connect(filter);
      filter.connect(clickGain);
      clickGain.connect(master);
      noise.start(now);
      noise.stop(now + 0.018);
    } catch (error, stackTrace) {
      debugPrint('WebAudioSynth no pudo reproducir el click: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }
}
