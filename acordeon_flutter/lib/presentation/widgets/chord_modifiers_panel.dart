 import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/theme/app_palette.dart';
import '../controllers/accordion_controller.dart';

/// Ventana no modal flotante y arrastrable con los modificadores armónicos
/// del Constructor de Acorde Libre: **Extensión** y **Bajo (/)**.
class ChordModifiersPanel extends ConsumerWidget {
  static double savedLeft = 420.0;
  static double savedTop = 140.0;

  final int accordionNumber;
  final VoidCallback onClose;
  final void Function(Offset delta) onDragDelta;

  const ChordModifiersPanel({
    super.key,
    this.accordionNumber = 1,
    required this.onClose,
    required this.onDragDelta,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final state = ref.watch(accordionSimulatorProvider);
    final fc = state.freeChordFor(accordionNumber);
    final notifier = ref.read(accordionSimulatorProvider.notifier);

    return Material(
      key: const ValueKey('chord_modifiers_panel'),
      color: Colors.transparent,
      elevation: 10,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 248,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: palette.border),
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
                  FaIcon(
                    FontAwesomeIcons.sliders,
                    size: 12,
                    color: const Color(0xFF7C3AED),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Extensión y Bajo (/)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                  InkWell(
                    key: const ValueKey('chord_modifiers_close_btn'),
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

            // Sección Extensión
            _buildMatrixSection(
              context: context,
              title: 'Extensión',
              color: const Color(0xFF7C3AED),
              child: _buildMatrixGrid(
                columns: 3,
                rowHeight: 32,
                cells: [
                  _buildOptionButton(
                    context: context,
                    sigla: '7',
                    tooltip: 'Séptima dominante',
                    isActive: fc.fourth == 'dom7',
                    activeColor: const Color(0xFF7C3AED),
                    onTap: () => notifier.setFreeChordFourth('dom7', accordionNumber: accordionNumber),
                  ),
                  _buildOptionButton(
                    context: context,
                    sigla: 'maj7',
                    tooltip: 'Séptima mayor',
                    isActive: fc.fourth == 'maj7',
                    activeColor: const Color(0xFF7C3AED),
                    onTap: () => notifier.setFreeChordFourth('maj7', accordionNumber: accordionNumber),
                  ),
                  _buildOptionButton(
                    context: context,
                    sigla: '6',
                    tooltip: 'Sexta mayor',
                    isActive: fc.fourth == 'maj6',
                    activeColor: const Color(0xFF7C3AED),
                    onTap: () => notifier.setFreeChordFourth('maj6', accordionNumber: accordionNumber),
                  ),
                  _buildOptionButton(
                    context: context,
                    sigla: 'add9',
                    tooltip: 'Novena añadida',
                    isActive: fc.fourth == 'add9',
                    activeColor: const Color(0xFF7C3AED),
                    onTap: () => notifier.setFreeChordFourth('add9', accordionNumber: accordionNumber),
                  ),
                  _buildOptionButton(
                    context: context,
                    sigla: '8',
                    tooltip: 'Octava añadida',
                    isActive: fc.fourth == 'octave',
                    activeColor: const Color(0xFF7C3AED),
                    onTap: () => notifier.setFreeChordFourth('octave', accordionNumber: accordionNumber),
                  ),
                  _buildOptionButton(
                    context: context,
                    sigla: '—',
                    tooltip: 'Sin extensión',
                    isActive:
                        fc.root >= 0 &&
                        (fc.fourth == 'none' || fc.fourth.isEmpty),
                    activeColor: const Color(0xFF7C3AED),
                    onTap: () => notifier.setFreeChordFourth('none', accordionNumber: accordionNumber),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),

            // Sección Bajo (/)
            _buildMatrixSection(
              context: context,
              title: 'Bajo (/)',
              color: const Color(0xFF0D9488),
              child: _buildMatrixGrid(
                columns: 4,
                rowHeight: 32,
                cells: [
                  _buildOptionButton(
                    context: context,
                    sigla: '—',
                    tooltip: 'Fundamental (sin bajo alterado)',
                    isActive:
                        fc.root >= 0 &&
                        (fc.bass.isEmpty || fc.bass == 'none'),
                    activeColor: const Color(0xFF0D9488),
                    onTap: () => notifier.setFreeChordBass('', accordionNumber: accordionNumber),
                  ),
                  _buildOptionButton(
                    context: context,
                    sigla: '/3',
                    tooltip: '1ª Inversión (Bajo en 3ra)',
                    isActive: fc.bass == '3' || fc.bass == '/3',
                    activeColor: const Color(0xFF0D9488),
                    onTap: () => notifier.setFreeChordBass('3', accordionNumber: accordionNumber),
                  ),
                  _buildOptionButton(
                    context: context,
                    sigla: '/5',
                    tooltip: '2ª Inversión (Bajo en 5ta)',
                    isActive: fc.bass == '5' || fc.bass == '/5',
                    activeColor: const Color(0xFF0D9488),
                    onTap: () => notifier.setFreeChordBass('5', accordionNumber: accordionNumber),
                  ),
                  _buildOptionButton(
                    context: context,
                    sigla: '/7',
                    tooltip: '3ª Inversión (Bajo en 7ma)',
                    isActive: fc.bass == '7' || fc.bass == '/7',
                    activeColor: const Color(0xFF0D9488),
                    onTap: () => notifier.setFreeChordBass('7', accordionNumber: accordionNumber),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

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
                  fontSize: 9.5,
                  fontWeight: FontWeight.w900,
                  color: color,
                  letterSpacing: 0.3,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.all(4),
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

  Widget _buildMatrixGrid({
    required int columns,
    required List<Widget> cells,
    double spacing = 4,
    double rowHeight = 32,
  }) {
    final rows = <Widget>[];
    for (var start = 0; start < cells.length; start += columns) {
      if (rows.isNotEmpty) rows.add(SizedBox(height: spacing));
      rows.add(
        SizedBox(
          height: rowHeight,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var col = 0; col < columns; col++) ...[
                if (col > 0) SizedBox(width: spacing),
                Expanded(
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

  Widget _buildOptionButton({
    required BuildContext context,
    required String sigla,
    required String tooltip,
    required bool isActive,
    required Color activeColor,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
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
                fontSize: 10.5,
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
