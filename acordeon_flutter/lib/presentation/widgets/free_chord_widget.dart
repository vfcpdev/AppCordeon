import 'package:flutter/material.dart';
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
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFCBD5E1)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Cabecera: título, botones de reproducción (aumentados 50%) y checkbox Fijo
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              const Text(
                'Acorde',
                key: ValueKey('free_chord_title'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF059669),
                ),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: ToggleButtons(
                  key: const ValueKey('free_chord_notation_toggle'),
                  isSelected: [
                    state.notation == NotationMode.latina,
                    state.notation == NotationMode.alemana,
                  ],
                  onPressed: (idx) {
                    notifier.setNotation(
                      idx == 0 ? NotationMode.latina : NotationMode.alemana,
                    );
                  },
                  borderRadius: BorderRadius.circular(7),
                  selectedColor: Colors.white,
                  fillColor: const Color(0xFF0284C7),
                  constraints: const BoxConstraints(minHeight: 24, minWidth: 44),
                  children: const [
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: Text('Latina', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold)),
                    ),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: Text('Alemana', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              ),

              // Botones de acción: Play Acorde (+50%), Play Arpegio (+50%) y Checkbox Fijo
              Wrap(
                spacing: 5,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Tooltip(
                    message: 'Reproducir Acorde',
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0284C7),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        minimumSize: const Size(32, 28),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      onPressed: notifier.playFreeChord,
                      child: const FaIcon(FontAwesomeIcons.play, size: 13),
                    ),
                  ),
                  Tooltip(
                    message: 'Reproducir Arpegio',
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF059669),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        minimumSize: const Size(32, 28),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      onPressed: notifier.arpeggioFreeChord,
                      child: const FaIcon(FontAwesomeIcons.music, size: 13),
                    ),
                  ),
                  // Checkbox para mantener el acorde fijo en el acordeón seleccionado
                  Tooltip(
                    message: 'Fijar acorde en el acordeón',
                    child: InkWell(
                      key: const ValueKey('free_chord_fixed_checkbox'),
                      onTap: notifier.toggleFreeChordFixed,
                      borderRadius: BorderRadius.circular(4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: Checkbox(
                              value: state.isFreeChordFixed,
                              onChanged: (_) => notifier.toggleFreeChordFixed(),
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              activeColor: const Color(0xFF059669),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                          const SizedBox(width: 3),
                          const Text(
                            'Fijo',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF334155),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),

          // ══════════════ CONSTRUCTOR DE ACORDE (MATRICIAL) ══════════════
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Octava
              _buildMatrixSection(
                title: 'Octava',
                color: const Color(0xFF0284C7),
                child: _buildMatrixGrid(
                  columns: 4,
                  cells: [
                    _buildOptionButton(
                      sigla: 'Todas',
                      tooltip: 'Todas las octavas',
                      isActive: state.freeChordOctave == 'all',
                      activeColor: const Color(0xFF0284C7),
                      onTap: () => notifier.setFreeChordOctave('all'),
                    ),
                    _buildOptionButton(
                      sigla: '3',
                      tooltip: 'Octava 3',
                      isActive: state.freeChordOctave == '3',
                      activeColor: const Color(0xFF0284C7),
                      onTap: () => notifier.setFreeChordOctave('3'),
                    ),
                    _buildOptionButton(
                      sigla: '4',
                      tooltip: 'Octava 4',
                      isActive: state.freeChordOctave == '4',
                      activeColor: const Color(0xFF0284C7),
                      onTap: () => notifier.setFreeChordOctave('4'),
                    ),
                    _buildOptionButton(
                      sigla: '5',
                      tooltip: 'Octava 5',
                      isActive: state.freeChordOctave == '5',
                      activeColor: const Color(0xFF0284C7),
                      onTap: () => notifier.setFreeChordOctave('5'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),

              _buildMatrixSection(
                title: 'Extensión',
                color: const Color(0xFF7C3AED),
                child: _buildMatrixGrid(
                  columns: 4,
                  cells: [
                    _buildOptionButton(
                      sigla: '7',
                      tooltip: 'Séptima dominante',
                      isActive: state.freeChordFourth == 'dom7',
                      activeColor: const Color(0xFF7C3AED),
                      onTap: () => notifier.setFreeChordFourth('dom7'),
                    ),
                    _buildOptionButton(
                      sigla: 'maj7',
                      tooltip: 'Séptima mayor',
                      isActive: state.freeChordFourth == 'maj7',
                      activeColor: const Color(0xFF7C3AED),
                      onTap: () => notifier.setFreeChordFourth('maj7'),
                    ),
                    _buildOptionButton(
                      sigla: '6',
                      tooltip: 'Sexta mayor',
                      isActive: state.freeChordFourth == 'maj6',
                      activeColor: const Color(0xFF7C3AED),
                      onTap: () => notifier.setFreeChordFourth('maj6'),
                    ),
                    _buildOptionButton(
                      sigla: 'add9',
                      tooltip: 'Novena añadida',
                      isActive: state.freeChordFourth == 'add9',
                      activeColor: const Color(0xFF7C3AED),
                      onTap: () => notifier.setFreeChordFourth('add9'),
                    ),
                    _buildOptionButton(
                      sigla: '8',
                      tooltip: 'Octava añadida',
                      isActive: state.freeChordFourth == 'octave',
                      activeColor: const Color(0xFF7C3AED),
                      onTap: () => notifier.setFreeChordFourth('octave'),
                    ),
                    _buildOptionButton(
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
                title: 'Bajo (/)',
                color: const Color(0xFF0D9488),
                child: _buildMatrixGrid(
                  columns: 4,
                  cells: [
                    _buildOptionButton(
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
                      sigla: '/3',
                      tooltip: '1ª Inversión (Bajo en 3ra)',
                      isActive:
                          state.freeChordBass == '3' ||
                          state.freeChordBass == '/3',
                      activeColor: const Color(0xFF0D9488),
                      onTap: () => notifier.setFreeChordBass('3'),
                    ),
                    _buildOptionButton(
                      sigla: '/5',
                      tooltip: '2ª Inversión (Bajo en 5ta)',
                      isActive:
                          state.freeChordBass == '5' ||
                          state.freeChordBass == '/5',
                      activeColor: const Color(0xFF0D9488),
                      onTap: () => notifier.setFreeChordBass('5'),
                    ),
                    _buildOptionButton(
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
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: const Color(0xFFCBD5E1)),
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
      children: [
        ...rows,
        const SizedBox(height: 6),
        const _ScaleSequencePanel(),
      ],
    );
  }

  /// Botón compacto con sigla de acorde (M, m, °, +, 7, maj7…).
  Widget _buildOptionButton({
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
          constraints: BoxConstraints(minWidth: minWidth, minHeight: 22),
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isActive ? activeColor : Colors.white,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: isActive ? activeColor : const Color(0xFFCBD5E1),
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
                color: isActive ? Colors.white : const Color(0xFF334155),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Panel de secuencia de escala para la tonalidad seleccionada:
/// muestra desde la nota base hasta su octava y permite continuar hasta el tope del diapasón.
class _ScaleSequencePanel extends ConsumerWidget {
  const _ScaleSequencePanel();

  static const _latNames = [
    'Do',
    'Do♯',
    'Re',
    'Mi♭',
    'Mi',
    'Fa',
    'Fa♯',
    'Sol',
    'La♭',
    'La',
    'Si♭',
    'Si',
  ];

  static const _amNames = [
    'C',
    'C♯',
    'D',
    'E♭',
    'E',
    'F',
    'F♯',
    'G',
    'A♭',
    'A',
    'B♭',
    'B',
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(accordionSimulatorProvider);
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    if (state.freeChordRoot == null) return const SizedBox.shrink();

    final seq = notifier.getScaleMidiSequence();
    if (seq.isEmpty) return const SizedBox.shrink();

    final fullSeq = notifier.getScaleMidiSequence(fullRange: true);
    final canContinueFurther = fullSeq.length > seq.length;
    final isLatin = state.notation == NotationMode.latina;

    String formatMidi(int midi) {
      final name = isLatin ? _latNames[midi % 12] : _amNames[midi % 12];
      final oct = (midi ~/ 12) - 1;
      return '$name$oct';
    }

    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Text(
                'Escala',
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const Spacer(),
              InkWell(
                key: const ValueKey('scale_octave_btn'),
                borderRadius: BorderRadius.circular(4),
                onTap: () => notifier.playScaleSequence(fullRange: false),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: !state.isScaleFullRange
                        ? const Color(0xFF0284C7)
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    '1 Oct',
                    style: TextStyle(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w800,
                      color: !state.isScaleFullRange
                          ? Colors.white
                          : const Color(0xFF475569),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              InkWell(
                key: const ValueKey('scale_continue_btn'),
                borderRadius: BorderRadius.circular(4),
                onTap: () => notifier.playScaleSequence(fullRange: true),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: state.isScaleFullRange
                        ? const Color(0xFF059669)
                        : const Color(0xFFDCFCE7),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    canContinueFurther ? 'Continuar →' : 'Completa',
                    style: TextStyle(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w800,
                      color: state.isScaleFullRange
                          ? Colors.white
                          : const Color(0xFF15803D),
                    ),
                  ),
                ),
              ),
              if (state.isPlayingScale) ...[
                const SizedBox(width: 4),
                InkWell(
                  key: const ValueKey('scale_stop_btn'),
                  borderRadius: BorderRadius.circular(4),
                  onTap: notifier.stopScaleSequence,
                  child: const Padding(
                    padding: EdgeInsets.all(2),
                    child: FaIcon(
                      FontAwesomeIcons.stop,
                      size: 9,
                      color: Color(0xFFDC2626),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 5),
          Wrap(
            spacing: 3,
            runSpacing: 3,
            children: [
              for (var i = 0; i < seq.length; i++)
                InkWell(
                  onTap: () => notifier.previewScaleNote(seq[i], i),
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: state.activeScaleStepIndex == i
                          ? const Color(0xFF0284C7)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: state.activeScaleStepIndex == i
                            ? const Color(0xFF0369A1)
                            : const Color(0xFFCBD5E1),
                        width: 0.7,
                      ),
                    ),
                    child: Text(
                      formatMidi(seq[i]),
                      style: TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w700,
                        color: state.activeScaleStepIndex == i
                            ? Colors.white
                            : const Color(0xFF1E293B),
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
