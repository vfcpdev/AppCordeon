import 'dart:typed_data';

/// Reproductor del archivo de audio cargado por el usuario (MP3/WAV/OGG…).
///
/// La reproducción es independiente del motor de síntesis de acordeón: el
/// archivo se escucha tal cual mientras la cuadrícula y los diapasones se
/// sincronizan con su posición.
abstract class AudioFilePlayer {
  /// Carga los bytes en memoria y deja el reproductor listo para sonar.
  void load(Uint8List bytes, String mimeType);

  void play();
  void pause();
  void stop();
  void seek(double seconds);
  void setVolume(double volume);

  /// Ajusta la velocidad de reproducción preservando el tono cuando la
  /// plataforma lo soporta.
  ///
  /// {P}: [rate] finito en `[minPlaybackRate, maxPlaybackRate]`.
  /// {Q}: la reproducción continúa sin distorsión de tono a la nueva tasa.
  void setPlaybackRate(double rate);

  /// Ajusta el desplazamiento tonal en semitonos.
  ///
  /// {P}: [semitones] en `[minPitchSemitones, maxPitchSemitones]`.
  /// {Q}: el tono de salida se ajusta según [semitones] si la plataforma lo soporta.
  void setPitchSemitones(int semitones);

  /// `true` cuando hay un archivo cargado y listo para reproducir.
  bool get isLoaded;

  /// Posición actual en segundos (0 si no hay archivo).
  double get positionSeconds;

  /// Duración real del archivo en segundos (0 si aún no se conoce).
  double get durationSeconds;

  /// Espera a que el reproductor conozca la duración real del archivo.
  ///
  /// {P}: puede llamarse antes o después de [load].
  /// {Q}: retorna una duración finita `>= 0`; `0` si la plataforma no puede
  ///      exponerla (por ejemplo, el stub nativo).
  Future<double> waitForDuration({
    Duration timeout = const Duration(seconds: 10),
  });
}
