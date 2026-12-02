/// Constantes de dominio e invariantes para el transporte de audio.
///
/// Centraliza límites, pasos predefinidos y métricas de UI sin hardcodear
/// valores mágicos en controladores ni widgets (SRP / OCP).
class AudioTransportConstants {
  AudioTransportConstants._();

  /// Velocidad mínima tolerable sin distorsión severa (0.25x).
  static const double minPlaybackRate = 0.25;

  /// Velocidad máxima soportada (3.0x).
  static const double maxPlaybackRate = 3.0;

  /// Velocidad nominal por defecto (1.0x).
  static const double defaultPlaybackRate = 1.0;

  /// Pasos discretos recomendados para los botones `-` y `+` de velocidad.
  static const List<double> playbackRatePresets = <double>[
    0.25,
    0.5,
    0.75,
    1.0,
    1.2,
    1.5,
    2.0,
    2.5,
    3.0,
  ];

  /// Desplazamiento mínimo de tono en semitonos (-1 octava).
  static const int minPitchSemitones = -12;

  /// Desplazamiento máximo de tono en semitonos (+1 octava).
  static const int maxPitchSemitones = 12;

  /// Desplazamiento de tono nominal (0 semitonos).
  static const int defaultPitchSemitones = 0;

  /// Paso de salto rápido (Atrás / Adelante) en segundos.
  static const double seekStepSeconds = 5.0;

  /// Tamaño cuadrado de los botones de la matriz 2x2 de acciones.
  static const double matrixButtonSize = 32.0;

  /// Tamaño cuadrado mínimo del botón de carga de audio (altura completa).
  static const double loadAudioButtonSize = 68.0;

  /// Posición inicial segura (top, left) para la barra flotante desacoplada.
  static const double defaultFloatingTop = 64.0;
  static const double defaultFloatingLeft = 16.0;

  /// Precondición de Hoare: verifica que [rate] esté en [minPlaybackRate, maxPlaybackRate].
  static bool isValidPlaybackRate(double rate) =>
      rate.isFinite && rate >= minPlaybackRate && rate <= maxPlaybackRate;

  /// Acota [rate] al rango válido [minPlaybackRate, maxPlaybackRate].
  static double clampPlaybackRate(double rate) =>
      rate.isFinite ? rate.clamp(minPlaybackRate, maxPlaybackRate).toDouble() : defaultPlaybackRate;

  /// Precondición de Hoare: verifica que [semitones] esté en [minPitchSemitones, maxPitchSemitones].
  static bool isValidPitchSemitones(int semitones) =>
      semitones >= minPitchSemitones && semitones <= maxPitchSemitones;

  /// Acota [semitones] al rango válido [minPitchSemitones, maxPitchSemitones].
  static int clampPitchSemitones(int semitones) =>
      semitones.clamp(minPitchSemitones, maxPitchSemitones);

  /// Formatea [seconds] con precisión de milisegundos (`mm:ss.SSS`).
  static String formatDurationMs(double seconds) {
    final safe = seconds.isFinite && seconds > 0 ? seconds : 0.0;
    final totalMs = (safe * 1000).round();
    final mins = totalMs ~/ 60000;
    final secs = (totalMs % 60000) ~/ 1000;
    final ms = totalMs % 1000;
    final mStr = mins.toString().padLeft(2, '0');
    final sStr = secs.toString().padLeft(2, '0');
    final msStr = ms.toString().padLeft(3, '0');
    return '$mStr:$sStr.$msStr';
  }
}
