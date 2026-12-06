import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../../core/audio/acordeon_engine_ffi.dart';
import '../../core/theme/app_palette.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../controllers/accordion_controller.dart';
import '../controllers/theme_controller.dart';
import 'audio_load_feedback.dart';
import 'music_theory_dialog.dart';

class AppHeaderWidget extends ConsumerWidget {
  const AppHeaderWidget({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(accordionSimulatorProvider);
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final palette = context.palette;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border(
          bottom: BorderSide(color: palette.borderSubtle, width: 1),
        ),
        boxShadow: [
          BoxShadow(
            color: palette.shadow.withValues(alpha: isDark ? 0.35 : 0.04),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Wrap(
        spacing: 16,
        runSpacing: 8,
        alignment: WrapAlignment.start,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          // Branding + Selectores A1 / A2
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.asset(
                  'assets/accordion_icon.jpg',
                  width: 24,
                  height: 24,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                'AppCordeon',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: palette.textPrimary,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(width: 14),

              // Botones A1 y A2
              Container(
                decoration: BoxDecoration(
                  color: palette.surfaceSunken,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: palette.border),
                ),
                padding: const EdgeInsets.all(2),
                child: const SizedBox.shrink(),
              ),
            ],
          ),

          // Acciones: carga y análisis explícito de audio + notación + paleta
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: 10),

              // Botón Modal de Teoría Musical
              Tooltip(
                message: 'Abrir Guía y Manual de Teoría Musical para Acordeón',
                child: InkWell(
                  key: const ValueKey('music_theory_modal_btn'),
                  onTap: () => MusicTheoryDialog.show(context),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF0284C7), Color(0xFF0369A1)],
                      ),
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF0284C7).withValues(alpha: 0.3),
                          blurRadius: 4,
                          offset: const Offset(0, 1.5),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FaIcon(
                          FontAwesomeIcons.graduationCap,
                          size: 12,
                          color: palette.onSolidAccent,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Teoría Musical',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: palette.onSolidAccent,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              const SizedBox(width: 8),
              const _LiveMicAccordionButton(),
              const SizedBox(width: 8),

              // Botón para alternar entre tema claro y oscuro
              Tooltip(
                message: isDark
                    ? 'Cambiar a tema claro'
                    : 'Cambiar a tema oscuro',
                child: InkWell(
                  key: const ValueKey('theme_toggle_btn'),
                  onTap: () => ref
                      .read(themeModeProvider.notifier)
                      .toggle(Theme.of(context).brightness),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(
                      color: palette.surfaceSunken,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: palette.border),
                    ),
                    child: FaIcon(
                      isDark ? FontAwesomeIcons.sun : FontAwesomeIcons.moon,
                      size: 12,
                      color: palette.textSecondary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LiveMicAccordionButton extends StatefulWidget {
  const _LiveMicAccordionButton();

  @override
  State<_LiveMicAccordionButton> createState() =>
      _LiveMicAccordionButtonState();
}

class _LiveMicAccordionButtonState extends State<_LiveMicAccordionButton> {
  bool _isListening = false;
  Timer? _pollTimer;
  String? _detectedNote;
  String? _detectedChord;

  @override
  void dispose() {
    _pollTimer?.cancel();
    if (_isListening) {
      AcordeonEngineFFI.instance.stopMicCapture();
    }
    super.dispose();
  }

  void _toggleMic() {
    if (_isListening) {
      _pollTimer?.cancel();
      _pollTimer = null;
      AcordeonEngineFFI.instance.stopMicCapture();
      setState(() {
        _isListening = false;
        _detectedNote = null;
        _detectedChord = null;
      });
      return;
    }

    final started = AcordeonEngineFFI.instance.startMicCapture();
    if (!started) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No se pudo iniciar el micrófono (solo disponible en Windows con acordeon_engine.dll).',
            ),
            duration: Duration(seconds: 3),
          ),
        );
      }
      return;
    }

    setState(() => _isListening = true);
    _pollTimer = Timer.periodic(const Duration(milliseconds: 120), (_) {
      final raw = AcordeonEngineFFI.instance.pollMicDetectionJson();
      if (raw == null || !mounted) return;
      try {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        setState(() {
          _detectedNote = map['noteName'] as String?;
          _detectedChord = map['chordSymbol'] as String?;
        });
      } catch (_) {}
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final label = _isListening
        ? (_detectedNote != null || _detectedChord != null
            ? '${_detectedNote ?? '—'} · ${_detectedChord ?? '—'}'
            : 'Escuchando...')
        : 'Micrófono';

    return Tooltip(
      message: _isListening
          ? 'Detener captura de acordeón real'
          : 'Capturar sonido de un acordeón real (Nota / Acorde)',
      child: InkWell(
        key: const ValueKey('live_mic_accordion_btn'),
        onTap: _toggleMic,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: _isListening
                ? const Color(0xFFDC2626)
                : palette.surfaceSunken,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: _isListening ? const Color(0xFF991B1B) : palette.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FaIcon(
                _isListening
                    ? FontAwesomeIcons.microphoneLines
                    : FontAwesomeIcons.microphone,
                size: 12,
                color: _isListening
                    ? palette.onSolidAccent
                    : palette.textSecondary,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: _isListening
                      ? palette.onSolidAccent
                      : palette.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

