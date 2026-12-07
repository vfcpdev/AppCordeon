import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/constants/enums.dart';
import '../../core/theme/app_palette.dart';
import '../../domain/theory/chord_catalog.dart';
import '../../domain/theory/second_voice_engine.dart';
import '../controllers/accordion_controller.dart';

/// Ventana flotante no modal y arrastrable para configurar la Segunda Voz
/// entre el Diapasón 1 (melodía) y el Diapasón 2 (armonía).
class SecondVoicePanel extends ConsumerWidget {
  static double savedLeft = 520.0;
  static double savedTop = 90.0;

  final VoidCallback onClose;
  final void Function(Offset delta) onDragDelta;

  const SecondVoicePanel({
    super.key,
    required this.onClose,
    required this.onDragDelta,
  });

  /// Abre la ventana modal explicativa sobre el cálculo armónico y mecánico de la 2da Voz.
  static Future<void> showInfoModal(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (ctx) {
        final palette = ctx.palette;
        return AlertDialog(
          key: const ValueKey('second_voice_info_modal'),
          backgroundColor: palette.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: palette.border),
          ),
          title: Row(
            children: [
              const FaIcon(
                FontAwesomeIcons.circleInfo,
                size: 16,
                color: Color(0xFFD97706),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '¿Cómo se calcula la Segunda Voz?',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    color: palette.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _infoSection(
                    palette: palette,
                    title: '1. Regla Diatónica (Terceras, Sextas y Octavas)',
                    body:
                        'Dada la escala mayor activa (ej. Mi♭ Mayor: Mi♭ - Fa - Sol - La♭ - Si♭ - Do - Re), '
                        'para cada nota pulsada en el Diapasón 1 (grado i):\n'
                        '• Tercera Superior (+3ª): toma el grado (i + 2) mod 7 por encima de la melodía (ej. Mi♭4 → Sol4).\n'
                        '• Sexta Inferior (-6ª): proyecta esa misma tercera una octava abajo (ej. Mi♭4 → Sol3).\n'
                        '• Octava (8ª): duplica la nota una octava arriba.',
                  ),
                  const SizedBox(height: 10),
                  _infoSection(
                    palette: palette,
                    title: '2. Misma Afinación vs. Afinaciones Distintas',
                    body:
                        '• Misma afinación (ej. ambos en Cinco Letras): cerrando el fuelle en la misma hilera suele '
                        'seleccionar el botón inmediatamente inferior; abriendo mantiene la escala en la misma dirección.\n'
                        '• Distinta afinación (ej. Si♭-Mi♭-La♭ vs. Si-Mi-La): nunca copia la posición física del botón. '
                        'Calcula la nota real (frecuencia MIDI) en tono de concierto y busca la coincidencia exacta '
                        'entre las tres hileras del Diapasón 2.',
                  ),
                  const SizedBox(height: 10),
                  _infoSection(
                    palette: palette,
                    title: '3. Prioridad de Fuelle y Ergonomía',
                    body:
                        '• Mismo fuelle (Recomendado): fuerza que el Diapasón 2 use la misma dirección de fuelle '
                        '(Abre/Cierra) que el Diapasón 1, apoyándose en hileras vecinas si hace falta.\n'
                        '• Misma hilera: prioriza permanecer en la misma hilera aunque requiera invertir el fuelle '
                        'en el Diapasón 2 (indicado visualmente como "Fuelle invertido").\n'
                        '• En empates, elige el botón más cercano al último pulsado en el Diapasón 2.',
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              key: const ValueKey('second_voice_info_close_btn'),
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Entendido'),
            ),
          ],
        );
      },
    );
  }

  static Widget _infoSection({
    required AppPalette palette,
    required String title,
    required String body,
  }) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: palette.surfaceSunken,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: palette.border, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: palette.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            body,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.38,
              color: palette.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final state = ref.watch(accordionSimulatorProvider);
    final resolutions = ref.watch(secondVoiceResolutionsProvider);
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final isLatin = state.notation != NotationMode.alemana;
    final rootNames =
        isLatin ? ChordCatalog.latinRootNames : ChordCatalog.germanRootNames;
    final effectiveKeyName = rootNames[state.effectiveSecondVoiceKeyRoot % 12];

    return Material(
      key: const ValueKey('second_voice_panel'),
      color: Colors.transparent,
      elevation: 10,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 296,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFD97706).withValues(alpha: 0.7)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.22),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Cabecera arrastrable
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanUpdate: (details) => onDragDelta(details.delta),
              child: Row(
                children: [
                  const FaIcon(
                    FontAwesomeIcons.music,
                    size: 13,
                    color: Color(0xFFD97706),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Segunda Voz (D1 → D2)',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                  Tooltip(
                    message: 'Cómo se calcula la Segunda Voz',
                    child: InkWell(
                      key: const ValueKey('second_voice_info_btn'),
                      onTap: () => showInfoModal(context),
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: FaIcon(
                          FontAwesomeIcons.circleInfo,
                          size: 14,
                          color: const Color(0xFF0284C7),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  InkWell(
                    key: const ValueKey('second_voice_panel_close_btn'),
                    onTap: onClose,
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: FaIcon(
                        FontAwesomeIcons.xmark,
                        size: 12,
                        color: palette.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),

            // Escala activa
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: palette.surfaceSunken,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: palette.border, width: 0.8),
              ),
              child: Row(
                children: [
                  Text(
                    'Escala:',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: palette.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        key: const ValueKey('second_voice_key_dropdown'),
                        value: state.secondVoiceKeyRoot,
                        isDense: true,
                        isExpanded: true,
                        dropdownColor: palette.surface,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: palette.textPrimary,
                        ),
                        items: [
                          DropdownMenuItem<int>(
                            value: -1,
                            child: Text('Auto ($effectiveKeyName Mayor)'),
                          ),
                          for (int i = 0; i < 12; i++)
                            DropdownMenuItem<int>(
                              value: i,
                              child: Text('${rootNames[i]} Mayor'),
                            ),
                        ],
                        onChanged: (v) {
                          if (v != null) notifier.setSecondVoiceKeyRoot(v);
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),

            // Modo de Segunda Voz (+3a / -6a / 8a)
            Row(
              children: [
                for (final mode in SecondVoiceIntervalMode.values)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: InkWell(
                        key: ValueKey('second_voice_mode_${mode.name}'),
                        onTap: () => notifier.setSecondVoiceIntervalMode(mode),
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: state.secondVoiceIntervalMode == mode
                                ? const Color(0xFFD97706)
                                : palette.surfaceSunken,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: state.secondVoiceIntervalMode == mode
                                  ? const Color(0xFFB45309)
                                  : palette.border,
                            ),
                          ),
                          child: Text(
                            mode.shortLabel,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: state.secondVoiceIntervalMode == mode
                                  ? Colors.white
                                  : palette.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),

            // Preferencia de Fuelle
            Row(
              children: [
                for (final pref in SecondVoiceBellowsPreference.values)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: InkWell(
                        key: ValueKey('second_voice_bellows_${pref.name}'),
                        onTap: () =>
                            notifier.setSecondVoiceBellowsPreference(pref),
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: state.secondVoiceBellowsPreference == pref
                                ? const Color(0xFF0284C7)
                                : palette.surfaceSunken,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: state.secondVoiceBellowsPreference == pref
                                  ? const Color(0xFF0369A1)
                                  : palette.border,
                            ),
                          ),
                          child: Text(
                            pref.shortLabel,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: state.secondVoiceBellowsPreference == pref
                                  ? Colors.white
                                  : palette.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),

            // Indicador visual sincronizado en vivo
            Container(
              key: const ValueKey('second_voice_status_banner'),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: palette.surfaceSunken,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: resolutions.isEmpty
                      ? palette.border
                      : (resolutions.any((r) => r.bellowsInverted)
                          ? const Color(0xFFF59E0B)
                          : const Color(0xFF10B981)),
                ),
              ),
              child: resolutions.isEmpty
                  ? Text(
                      'Pulsa un botón o selecciona una nota en D1 para ver su 2da Voz en D2.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 10,
                        fontStyle: FontStyle.italic,
                        color: palette.textMuted,
                      ),
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: resolutions.map((r) {
                        final src = r.formatNoteName(r.sourceMidi, state.notation);
                        final dst = r.formatNoteName(r.targetMidi, state.notation);
                        final dir = r.targetBellows == BellowsMode.pull
                            ? 'Abre'
                            : 'Cierra';
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 1),
                          child: Text(
                            '$src → $dst · B${r.targetButton.btnIndex} · '
                            '${r.targetRowLabel} · ${r.intervalLabel} · '
                            '$dir${r.bellowsInverted ? " (invertido)" : ""}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: palette.textPrimary,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
