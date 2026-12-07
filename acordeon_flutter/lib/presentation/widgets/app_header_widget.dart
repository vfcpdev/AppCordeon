import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/constants/enums.dart';
import '../controllers/accordion_controller.dart';
import '../controllers/theme_controller.dart';
import 'music_theory_dialog.dart';

class AppHeaderWidget extends ConsumerWidget {
  const AppHeaderWidget({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final notation = ref.watch(
      accordionSimulatorProvider.select((s) => s.notation),
    );
    final notifier = ref.read(accordionSimulatorProvider.notifier);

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
       e              child: FaIcon(
                      isDark ? FontAwesomeIcons.sun : FontAwesomeIcons.moon,
                      size: 12,
                      color: palette.textSecondary,
                    ),
                  ),
                ),
              ),

              const SizedBox(width: 6),

              // Toggle de notación Latina / Alemana a la derecha del botón de tema
              ToggleButtons(
                key: const ValueKey('free_chord_notation_toggle'),
                direction: Axis.horizontal,
                isSelected: [
                  notation == NotationMode.latina,
                  notation == NotationMode.alemana,
                ],
                onPressed: (idx) {
                  notifier.setNotation(
                    idx == 0 ? NotationMode.latina : NotationMode.alemana,
                  );
                },
                borderRadius: BorderRadius.circular(8),
                selectedColor: palette.onSolidAccent,
                color: palette.textSecondary,
                fillColor: const Color(0xFF0284C7),
                borderColor: palette.border,
                selectedBorderColor: const Color(0xFF0284C7),
                constraints: const BoxConstraints.tightFor(width: 52, height: 26),
                children: const [
                  Text(
                    'Latina',
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    'Alemana',
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

