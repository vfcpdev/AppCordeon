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

  void noteOn(int midiNote, {int accordionNumber = 1}) {}

  void noteOff(int midiNote, {int accordionNumber = 1}) {}

  void allNotesOff({int? accordionNumber}) {}

  void setVolume(double volume) {}
  void setPanelVolume(int accordionNumber, double volume) {}

  void setMetronome({
    required bool active,
    required double bpm,
    required double volume,
  }) {}

  void setMetronomeOffset(double offsetSec) {}

  bool get trackPlayerAvailable => false;
  double trackLoadEncoded(Uint8List bytes) => 0.0;
  void trackPlay() {}
  void trackPause() {}
  void trackStop() {}
  void trackSeek(double seconds) {}
  void trackSetVolume(double volume) {}
  void trackSetRate(double rate) {}
  void trackSetPitch(int semitones) {}
  double get trackPosition => 0.0;
  double get trackDuration => 0.0;

  double trackSlotLoadEncoded(int slot, Uint8List bytes) => 0.0;
  void trackSlotPlay(int slot) {}
  void trackSlotPause(int slot) {}
  void trackSlotStop(int slot) {}
  void trackSlotSeek(int slot, double seconds) {}
  void trackSlotSetVolume(int slot, double volume) {}
  void trackSlotSetRate(int slot, double rate) {}
  void trackSlotSetPitch(int slot, int semitones) {}
  double trackSlotPosition(int slot) => 0.0;
  double trackSlotDuration(int slot) => 0.0;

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

  bool startMicCapture() => false;
  void stopMicCapture() {}

  bool saveMicWav(String path) => false;
  String? pollMicDetectionJson() => null;
}
