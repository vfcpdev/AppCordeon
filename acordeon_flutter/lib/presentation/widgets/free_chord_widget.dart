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
          const SizedBox(height: 6),

          // ══════════════ CONSTRUCTOR DE ACORDE (VERTICAL) ══════════════
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildMatrixSection(
                context: context,
                title: 'Extensión',
                color: const Color(0xFF7C3AED),
                child: _buildMatrixGrid(
                  columns: 1,
                  rowHeight: 34,
                  cells: [
                    _buildOptionButton(
                      context: context,
                      sigla: '7',
                      tooltip: 'Séptima dominante',
                      isActive: state.freeChordFourth == 'dom7',
                      activeColor: const Color(0xFF7C3AED),
                      onTap: () => notifier.setFreeChordFourth('dom7'),
                    ),
                    _buildOptionButton(
                      context: context,
                      sigla: 'maj7',
                      tooltip: 'Séptima mayor',
                      isActive: state.freeChordFourth == 'maj7',
                      activeColor: const Color(0xFF7C3AED),
                      onTap: () => notifier.setFreeChordFourth('maj7'),
                    ),
                    _buildOptionButton(
                      context: context,
                      sigla: '6',
                      tooltip: 'Sexta mayor',
                      isActive: state.freeChordFourth == 'maj6',
                      activeColor: const Color(0xFF7C3AED),
                      onTap: () => notifier.setFreeChordFourth('maj6'),
                    ),
                    _buildOptionButton(
                      context: context,
                      sigla: 'add9',
                      tooltip: 'Novena añadida',
                      isActive: state.freeChordFourth == 'add9',
                      activeColor: const Color(0xFF7C3AED),
                      onTap: () => notifier.setFreeChordFourth('add9'),
                    ),
                    _buildOptionButton(
                      context: context,
                      sigla: '8',
                      tooltip: 'Octava añadida',
                      isActive: state.freeChordFourth == 'octave',
                      activeColor: const Color(0xFF7C3AED),
                      onTap: () => notifier.setFreeChordFourth('octave'),
                    ),
                    _buildOptionButton(
                      context: context,
                      sigla: '—',
                      tooltip: 'Sin extensión',
                      isActive:
                          state.freeChordRoot >= 0 &&
                          (state.freeChordFourth == 'none' ||
                              state.freeChordFourth.isEmpty),
                      activeColor: const Color(0xFF7C3AED),
                      onTap: () => notifier.setFreeChordFourth('none'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),

              // Bajo alterado / Inversión con barra '/'
              _buildMatrixSection(
                context: context,
                title: 'Bajo (/)',
                color: const Color(0xFF0D9488),
                child: _buildMatrixGrid(
                  columns: 1,
                  rowHeight: 34,
                  cells: [
                    _buildOptionButton(
                      context: context,
                      sigla: '—',
                      tooltip: 'Fundamental (sin bajo alterado)',
                      isActive:
                          state.freeChordRoot >= 0 &&
                          (state.freeChordBass.isEmpty ||
                              state.freeChordBass == 'none'),
                      activeColor: const Color(0xFF0D9488),
                      onTap: () => notifier.setFreeChordBass(''),
                    ),
                    _buildOptionButton(
                      context: context,
                      sigla: '/3',
                      tooltip: '1ª Inversión (Bajo en 3ra)',
                      isActive:
                          state.freeChordBass == '3' ||
                          state.freeChordBass == '/3',
                      activeColor: const Color(0xFF0D9488),
                      onTap: () => notifier.setFreeChordBass('3'),
                    ),
                    _buildOptionButton(
                      context: context,
                      sigla: '/5',
                      tooltip: '2ª Inversión (Bajo en 5ta)',
                      isActive:
                          state.freeChordBass == '5' ||
                          state.freeChordBass == '/5',
                      activeColor: const Color(0xFF0D9488),
                      onTap: () => notifier.setFreeChordBass('5'),
                    ),
                    _buildOptionButton(
                      context: context,
                      sigla: '/7',
                      tooltip: '3ª Inversión (Bajo en 7ma)',
                      isActive:
                          state.freeChordBass == '7' ||
                          state.freeChordBass == '/7',
                      activeColor: const Color(0xFF0D9488),
                      onTap: () => notifier.setFreeChordBass('7'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Sección matricial: etiqueta pequeña + rejilla de celdas alineadas.
  Widget _buildMatrixSection({
    required BuildContext context,
    required String title,
    required Color color,
    required Widget child,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 3,
              height: 9,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 8.5,
                  fontWeight: FontWeight.w900,
                  color: color,
                  letterSpacing: 0.3,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: context.palette.surfaceMuted,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: context.palette.border),
          ),
          child: child,
        ),
      ],
    );
  }

  /// Distribuye las celdas en filas de [columns] columnas de igual ancho.
  Widget _buildMatrixGrid({
    required int columns,
    required List<Widget> cells,
    double spacing = 3,
    double rowHeight = 24,
  }) {
    final rows = <Widget>[];
    for (var start = 0; start < cells.length; start += columns) {
      if (rows.isNotEmpty) rows.add(SizedBox(height: spacing));
      rows.add(
        SizedBox(
          height: rowHeight,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var col = 0; col < columns; col++) ...[
                if (col > 0) SizedBox(width: spacing),
                SizedBox(
                  width: rowHeight,
                  height: rowHeight,
                  child: start + col < cells.length
                      ? cells[start + col]
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }

  /// Botón compacto con sigla de acorde (M, m, °, +, 7, maj7…).
  Widget _buildOptionButton({
    required BuildContext context,
    required String sigla,
    required String tooltip,
    required bool isActive,
    required Color activeColor,
    required VoidCallback onTap,
    double minWidth = 26,
  }) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          constraints: BoxConstraints(minWidth: minWidth, minHeight: 23.1),
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isActive ? activeColor : context.palette.surface,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: isActive ? activeColor : context.palette.border,
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              sigla,
              maxLines: 1,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w900,
                height: 1.0,
                color: isActive ? Colors.white : context.palette.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}