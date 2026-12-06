import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/audio/acordeon_engine_ffi.dart';
import '../../core/theme/app_palette.dart';
import '../controllers/accordion_controller.dart';

class _CapturedMicEvent {
  final int timeMs;
  final int midi;
  final String noteName;
  final String chordSymbol;
  final String chordName;

  const _CapturedMicEvent({
    required this.timeMs,
    required this.midi,
    required this.noteName,
    required this.chordSymbol,
    required this.chordName,
  });
}

class MicCaptureDialog extends ConsumerStatefulWidget {
  const MicCaptureDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const MicCaptureDialog(),
    );
  }

  @override
  ConsumerState<MicCaptureDialog> createState() => _MicCaptureDialogState();
}

class _MicCaptureDialogState extends ConsumerState<MicCaptureDialog> {
  bool _isRecording = false;
  bool _isPlayingPreview = false;
  Timer? _pollTimer;
  Timer? _previewTimer;
  double _level = 0.0;
  String? _liveNote;
  String? _liveChord;
  final Stopwatch _stopwatch = Stopwatch();
  final List<_CapturedMicEvent> _events = [];
  int? _previewIndex;

  @override
  void dispose() {
    _pollTimer?.cancel();
    _previewTimer?.cancel();
    if (_isRecording) {
      AcordeonEngineFFI.instance.stopMicCapture();
    }
    super.dispose();
  }

  void _toggleRecording() {
    if (_isRecording) {
      _pollTimer?.cancel();
      _pollTimer = null;
      _stopwatch.stop();
      AcordeonEngineFFI.instance.stopMicCapture();
      setState(() {
        _isRecording = false;
        _level = 0.0;
      });
      return;
    }

    _stopPreview();
    final started = AcordeonEngineFFI.instance.startMicCapture();
    if (!started) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No se pudo iniciar el micrófono (requiere Windows y acordeon_engine.dll).',
            ),
            duration: Duration(seconds: 3),
          ),
        );
      }
      return;
    }

    _events.clear();
    _stopwatch.reset();
    _stopwatch.start();
    setState(() {
      _isRecording = true;
      _liveNote = null;
      _liveChord = null;
    });

    _pollTimer = Timer.periodic(const Duration(milliseconds: 90), (_) {
      final raw = AcordeonEngineFFI.instance.pollMicDetectionJson();
      if (raw == null || !mounted) return;
      try {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        final lvl = (map['level'] as num?)?.toDouble() ?? 0.0;
        final midi = (map['midi'] as num?)?.toInt();
        final noteName = map['noteName'] as String?;
        final chordSymbol = map['chordSymbol'] as String?;
        final chordName = map['chordName'] as String? ?? '';

        setState(() {
          _level = lvl.clamp(0.0, 1.0);
          _liveNote = noteName;
          _liveChord = chordSymbol;
          if (midi != null && noteName != null) {
            final last = _events.isNotEmpty ? _events.last : null;
            final elapsed = _stopwatch.elapsedMilliseconds;
            if (last == null ||
                last.midi != midi ||
                (elapsed - last.timeMs) > 260) {
              _events.add(
                _CapturedMicEvent(
                  timeMs: elapsed,
                  midi: midi,
                  noteName: noteName,
                  chordSymbol: chordSymbol ?? '',
                  chordName: chordName,
                ),
              );
            }
          }
        });
      } catch (_) {}
    });
  }

  void _stopPreview() {
    _previewTimer?.cancel();
    _previewTimer = null;
    if (mounted) {
      setState(() {
        _isPlayingPreview = false;
        _previewIndex = null;
      });
    }
  }

  void _playPreviewOnDiapason() {
    if (_events.isEmpty || _isPlayingPreview) return;
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    setState(() {
      _isPlayingPreview = true;
      _previewIndex = 0;
    });

    var idx = 0;
    void step() {
      if (!mounted || !_isPlayingPreview || idx >= _events.length) {
        _stopPreview();
        return;
      }
      final ev = _events[idx];
      setState(() => _previewIndex = idx);
      notifier.previewScaleNote(ev.midi, idx);
      idx++;
      _previewTimer = Timer(const Duration(milliseconds: 340), step);
    }

    step();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Dialog(
      backgroundColor: palette.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 500),
        child: Column(
          children: [
            // Cabecera
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
              decoration: BoxDecoration(
                color: palette.surfaceMuted,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(14),
                ),
                border: Border(bottom: BorderSide(color: palette.borderSubtle)),
              ),
              child: Row(
                children: [
                  FaIcon(
                    FontAwesomeIcons.microphone,
                    size: 16,
                    color: _isRecording
                        ? const Color(0xFFDC2626)
                        : palette.tintBlueText,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Captura de Acordeón Real (IA + Rust DSP)',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: FaIcon(
                      FontAwesomeIcons.xmark,
                      size: 14,
                      color: palette.textMuted,
                    ),
                  ),
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Controles de grabación y nivel
                  Row(
                    children: [
                      ElevatedButton.icon(
                        key: const ValueKey('mic_modal_record_btn'),
                        onPressed: _toggleRecording,
                        icon: FaIcon(
                          _isRecording
                              ? FontAwesomeIcons.stop
                              : FontAwesomeIcons.microphone,
                          size: 12,
                        ),
                        label: Text(
                          _isRecording ? 'Detener' : 'Grabar',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _isRecording
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF0284C7),
                          foregroundColor: palette.onSolidAccent,
                        ),
                      ),
                      const SizedBox(width: 10),
                      ElevatedButton.icon(
                        key: const ValueKey('mic_modal_preview_btn'),
                        onPressed: _events.isEmpty || _isRecording
                            ? null
                            : (_isPlayingPreview
                                ? _stopPreview
                                : _playPreviewOnDiapason),
                        icon: FaIcon(
                          _isPlayingPreview
                              ? FontAwesomeIcons.stop
                              : FontAwesomeIcons.play,
                          size: 11,
                        ),
                        label: Text(
                          _isPlayingPreview
                              ? 'Detener vista'
                              : 'Reproducir en Diapasón',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF16A34A),
                          foregroundColor: palette.onSolidAccent,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Medidor de nivel + lectura en vivo
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: palette.surfaceMuted,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: palette.borderSubtle),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LinearProgressIndicator(
                          value: (_level * 4.0).clamp(0.0, 1.0),
                          minHeight: 6,
                          backgroundColor: palette.surfaceSunken,
                          color: _isRecording
                              ? const Color(0xFF16A34A)
                              : palette.border,
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Nota: ${_liveNote ?? '—'}',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w900,
                                color: palette.textPrimary,
                              ),
                            ),
                            Text(
                              'Acorde (IA): ${_liveChord ?? '—'}',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w900,
                                color: palette.tintBlueText,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Vista previa de la secuencia capturada
            Expanded(
              child: _events.isEmpty
                  ? Center(
                      child: Text(
                        'Presiona Grabar y toca tu acordeón real.\nLas notas y acordes aparecerán aquí para reproducirlos en el diapasón.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: palette.textMuted,
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                      itemCount: _events.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 4),
                      itemBuilder: (context, idx) {
                        final ev = _events[idx];
                        final isPlaying = _previewIndex == idx;
                        return InkWell(
                          onTap: () => ref
                              .read(accordionSimulatorProvider.notifier)
                              .previewScaleNote(ev.midi, idx),
                          borderRadius: BorderRadius.circular(7),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: isPlaying
                                  ? palette.tintGreen
                                  : palette.surfaceMuted,
                              borderRadius: BorderRadius.circular(7),
                              border: Border.all(
                                color: isPlaying
                                    ? palette.tintGreenBorder
                                    : palette.borderSubtle,
                              ),
                            ),
                            child: Row(
                              children: [
                                Text(
                                  '${(ev.timeMs / 1000.0).toStringAsFixed(2)}s',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontFamily: 'monospace',
                                    color: palette.textMuted,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  ev.noteName,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                    color: palette.textPrimary,
                                  ),
                                ),
                                const Spacer(),
                                if (ev.chordSymbol.isNotEmpty)
                                  Text(
                                    '${ev.chordSymbol} (${ev.chordName})',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: palette.tintBlueText,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
