import 'acordeon_engine_ffi.dart';
import 'web_audio_synth_interface.dart';

WebAudioSynth getWebAudioSynth() => WebAudioSynthStub();

/// Implementación para plataformas nativas (Windows desktop)
/// conectada al motor DSP y sintetizador en Rust mediante FFI y WASAPI.
class WebAudioSynthStub implements WebAudioSynth {
  final AcordeonEngineFFI _engine = AcordeonEngineFFI.instance;

  @override
  void init() {
    _engine.init(sampleRate: 44100.0);
  }

  @override
  void noteOn(
    int midiNote,
    double frequency, {
    double velocity = 0.8,
    int accordionNumber = 1,
  }) {
    _engine.noteOn(midiNote, accordionNumber: accordionNumber);
  }

  @override
  void noteOff(int midiNote, {int accordionNumber = 1}) {
    _engine.noteOff(midiNote, accordionNumber: accordionNumber);
  }

  @override
  void allNotesOff() {
    _engine.allNotesOff();
  }

  @override
  void allNotesOffForPanel(int accordionNumber) {
    _engine.allNotesOff(accordionNumber: accordionNumber);
  }

  @override
  void setVolume(double volume) {
    _engine.setVolume(volume);
  }

  @override
  void setPanelVolume(int accordionNumber, double volume) {
    _engine.setPanelVolume(accordionNumber, volume);
  }

  @override
  void playPercussiveClick({bool isDownbeat = true, double volume = 0.8}) {
    _engine.playClick(isDownbeat: isDownbeat, volume: volume);
  }
}
