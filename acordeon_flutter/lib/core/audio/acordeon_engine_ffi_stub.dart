import 'dart:typed_data';

/// Stub del motor Rust para plataformas sin `dart:ffi` (web).
class AcordeonEngineFFI {
  static AcordeonEngineFFI? _instance;
  static AcordeonEngineFFI get instance =>
      _instance ??= AcordeonEngineFFI._();

  AcordeonEngineFFI._();

  bool get isAvailable => false;

  bool get analysisAvailable => false;

  bool get encodedAnalysisAvailable => false;

  bool get musicXmlAvailable => false;

  void init({double sampleRate = 44100.0}) {}

  void noteOn(int midiNote) {}

  void noteOff(int midiNote) {}

  void allNotesOff() {}

  void setVolume(double volume) {}

  void setMetronome({
    required bool active,
    required double bpm,
    required double volume,
  }) {}

  void setMetronomeOffset(double offsetSec) {}

  String? detectChordJson(List<int> midiNotes) => null;

  String? analyzeEncodedBytesJson(Uint8List bytes) => null;

  String? analyzeAudioJson(Float32List samples, double sampleRate) => null;

  String? detectBeatChordsCachedJson({
    required double bpm,
    required double startOffset,
    int beatsPerBar = 4,
  }) =>
      null;

  String? detectBeatChordsJson(
    Float32List samples,
    double sampleRate, {
    required double bpm,
    required double startOffset,
  }) =>
      null;

  String? exportCachedMusicXml({
    required double bpm,
    required double startOffset,
    required int tuningOffset,
    required bool vocalSuppression,
    required String title,
  }) =>
      null;

  String? transcribeEncodedMusicXml(
    Uint8List bytes, {
    required double bpm,
    required double startOffset,
    required int tuningOffset,
    required bool vocalSuppression,
    required String title,
  }) =>
      null;
}
