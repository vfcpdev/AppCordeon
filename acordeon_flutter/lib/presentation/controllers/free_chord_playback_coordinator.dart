import 'dart:async';

import '../../core/audio/audio_engine_bridge.dart';
import '../../domain/services/grid_metrics_service.dart' as grid_metrics;
import '../../domain/services/hoare_contract.dart';
import '../../domain/theory/chord_catalog.dart';
import '../../domain/theory/music_theory.dart';
import 'accordion_controller.dart';

/// Extracción SRP del bloque "Sección 5: Acorde Libre" de
/// [AccordionSimulatorNotifier].
///
/// Coordina la reproducción (armónica/arpegiada) del acorde libre sobre el
/// motor de audio y el resaltado de botones del diapasón. No duplica el
/// estado: el Notifier inyecta los accesores de lectura/escritura, de modo
/// que widgets y pruebas no cambian y no hay dependencia circular Riverpod.
class FreeChordPlaybackCoordinator with HoareContract {
  /// Fuente de estado y mutador, inyectados por el Notifier propietario para
  /// evitar dependencia circular del provider (Riverpod no permite que un
  /// Ref lea su propio provider).
  final AccordionSimulatorState Function() _readState;
  // ignore: unused_field
  final void Function(AccordionSimulatorState) _writeState;
  final AudioEngine Function() _readAudio;

  FreeChordPlaybackCoordinator(
    this._readState,
    this._writeState,
    this._readAudio,
  );

  AccordionSimulatorState get _state => _readState();

  AudioEngine get _audioBridge => _readAudio();

  final List<Timer> _highlightTimers = [];

  /// Delegación: los setters de configuración siguen viviendo en el notifier
  /// principal (mutan estado), pero la reproducción y el resaltado se extraen.
  void playFreeChord({required bool arpeggio, Duration highlight = Duration.zero}) {
    final notes = calculateNotes(_state.freeChord);
    // {P}: el acorde debe tener al menos una nota para producir audio.
    require(
      'playFreeChord',
      'el acorde libre debe tener notas',
      notes.isNotEmpty,
    );
    if (arpeggio) {
      _arpeggio(notes);
    } else {
      _block(notes);
    }
    if (highlight > Duration.zero) {
      highlightDiapasonButtons(notes, highlight);
    }
  }

  /// Notas MIDI del acorde libre según la octava seleccionada.
  List<int> calculateNotes(FreeChordState freeChord) {
    final baseMidi = switch (freeChord.octave) {
      '3' => 48,
      '4' => 60,
      '5' => 72,
      _ => 60,
    };
    return ChordCatalog.notesFor(
      root: freeChord.root,
      type: freeChord.type,
      extension: freeChord.fourth,
      baseMidi: baseMidi,
    );
  }

  /// Reproducción armónica (bloque) con apagado diferido.
  void _block(List<int> notes) {
    for (final midi in notes) {
      _audioBridge.noteOn(midi);
    }
    Future.delayed(const Duration(milliseconds: 900), () {
      for (final midi in notes) {
        _audioBridge.noteOff(midi);
      }
    });
  }

  /// Reproducción melódica (arpegio) nota por nota.
  Future<void> _arpeggio(List<int> notes) async {
    for (final midi in notes) {
      _audioBridge.noteOn(midi);
      await Future.delayed(const Duration(milliseconds: 220));
      _audioBridge.noteOff(midi);
    }
  }

  /// Resalta los **bajos acompañantes** del acorde en el panel de bajos.
  ///
  /// El panel de bajos ya tiñe sus botones con `isChordPull`/`isChordPush`
  /// derivados de las clases de altura activas, sin marcarlos como
  /// "presionados" (eso agranda el botón y pinta el texto en blanco). El
  /// teclado del diapasón se tiñe por el propio tinte armónico del voicing.
  /// Por eso este método no muta `activeButtons`: mantiene el resaltado solo
  /// como color, igual que en la imagen de referencia.
  ///
  /// {P}: `notes` no vacío.
  /// {Q}: el estado de botones presionados no se altera.
  void highlightDiapasonButtons(List<int> notes, Duration duration) {
    require('highlightDiapasonButtons', 'notes no vacío', notes.isNotEmpty);
    // Sin efecto de "presionado": el resaltado armónico es puramente color.
  }

  /// Cancela todos los resaltados diferidos pendientes.
  void dispose() {
    for (final t in _highlightTimers) {
      t.cancel();
    }
    _highlightTimers.clear();
  }

  /// Conversión pública reutilizable MIDI → frecuencia (delegación teórica).
  double midiToFrequency(int midi) => MusicTheory.midiToFrequency(midi);

  /// Formateo de tiempo delegado al servicio de dominio (consistencia).
  String formatTime(double seconds) => grid_metrics.formatBeatTime(seconds);
}
