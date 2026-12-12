abstract class WebAudioSynth {
  void init();
  void noteOn(
    int midiNote,
    double frequency, {
    double velocity = 0.8,
    int accordionNumber = 1,
  });
  void noteOff(int midiNote, {int accordionNumber = 1});
  void allNotesOff();
  void allNotesOffForPanel(int accordionNumber);
  void setVolume(double volume);
  void setPanelVolume(int accordionNumber, double volume);
  void playPercussiveClick({bool isDownbeat = true, double volume = 0.8});
}
