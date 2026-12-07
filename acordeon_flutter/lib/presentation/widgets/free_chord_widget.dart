import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/constants/enums.dart';
import '../controllers/accordion_controller.dart';

class FreeChordWidget extends ConsumerWidget {
  const FreeChordWidget({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(accordionSimulatorProvider);
    final notifier = ref.read(accordionSimulatorProvider.notifier);

    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: context.palette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.palette.border),
        boxShadow: [
          BoxShadow(
            color: context.palette.shadow.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Cabecera apilada verticalmente: título, notación, Play, Arpegio y Fijo
          const Text(
            'Acorde',
            key: ValueKey('free_chord_title'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w900,
              color: Color(0xFF059669),
            ),
          ),
          const SizedBox(height: 5),
          Center(
            child: ToggleButtons(
              key: const ValueKey('free_chord_notation_toggle'),
              direction: Axis.vertical,
              isSelected: [
                state.notation == NotationMode.latina,
                state.notation == NotationMode.alemana,
              ],
              onPressed: (idx) {
                notifier.setNotation(
                  idx == 0 ? NotationMode.latina : NotationMode.alemana,
                );
              },
              borderRadius: BorderRadius.circular(6),
              selectedColor: context.palette.surface,
              fillColor: const Color(0xFF0284C7),
              constraints: const BoxConstraints.tightFor(width: 34, height: 34),
              children: const [
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 2),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'Latina',
                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 2),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'Alemana',
                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 5),
          Center(
            child: Tooltip(
              message: 'Reproducir Acorde',
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0284C7),
                  foregroundColor: Colors.white,
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(34, 34),
                  fixedSize: const Size(34, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                onPressed: notifier.playFreeChord,
                child: const FaIcon(FontAwesomeIcons.play, size: 13),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Center(
            child: Tooltip(
              message: 'Reproducir Arpegio',
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF059669),
                  foregroundColor: Colors.white,
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(34, 34),
                  fixedSize: const Size(34, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                onPressed: notifier.arpeggioFreeChord,
                child: const FaIcon(FontAwesomeIcons.music, size: 13),
              ),
            ),
          ),
          const SizedBox(height: 5),
          // Checkbox para mantener el acorde fijo en el acordeón seleccionado
          Tooltip(
            message: 'Fijar acorde en el acordeón',
            child: InkWell(
              key: const ValueKey('free_chord_fixed_checkbox'),
              onTap: notifier.toggleFreeChordFixed,
              borderRadius: BorderRadius.circular(4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: Checkbox(
                      value: state.isFreeChordFixed,
                      onChanged: (_) => notifier.toggleFreeChordFixed(),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      activeColor: const Color(0xFF059669),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  const SizedBox(width: 3),
                  Text(
                    'Fijo',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.bold,
                      color: context.palette.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}