import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/theme/app_palette.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/constants/enums.dart';
import '../../domain/theory/chord_catalog.dart';
import '../../domain/theory/chord_detector_engine.dart';
import '../controllers/accordion_controller.dart';
import 'chord_modifiers_panel.dart';

/// Controla si la matriz de notas opera en modo "Solo Nota" (true) o "Acorde" (false).
class NoteOnlyModeNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void setNoteOnly(bool value) => state = value;
}

final noteOnlyModeProvider = NotifierProvider<NoteOnlyModeNotifier, bool>(
  NoteOnlyModeNotifier.new,
);

/// Widget unificado y reutilizable que muestra la etiqueta del acorde activo
/// y las notas que lo conforman (SRP + OCP + DRY).
///
/// Se utiliza en:
/// 1. El Diapasón (con selector de estructura de acordes 3, 4, 5).
/// 2. La cabecera sobre los botones de la tónica (sin los botones 3, 4, 5).
///
/// Triplas de Hoare:
/// - Precondición {P}: Estado del simulador con o sin acorde activo definido.
/// - Ejecución {C}: Renderiza la etiqueta del acorde y notas entre paréntesis o '—' si no hay acorde.
/// - Poscondición {Q}: Interfaz homogénea, legible y sincronizada en tiempo real.
class ActiveChordBannerWidget extends ConsumerWidget {
  final int accordionNumber;
  final bool showStructureSelector;
  final String? customChord;
  final double height;
  final Key? labelKey;

  const ActiveChordBannerWidget({
    super.key,
    required this.accordionNumber,
    this.showStructureSelector = false,
    this.customChord,
    this.height = 34.0,
    this.labelKey,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(accordionSimulatorProvider);
    final notation = state.notation;
    final isLatin = notation != NotationMode.alemana;

    final fc = state.freeChordFor(accordionNumber);
    final isIndA2 = accordionNumber == 2 && state.isIndependentA2Active;
    final isFixed = state.isFreeChordFixedFor(accordionNumber);

    String chordLabel = customChord ?? '';
    Set<int>? overridePcs;
    final transposed = (chordLabel.isEmpty &&
            accordionNumber == 2 &&
            state.isTransposeA2Active)
        ? ref.watch(transposedA2ChordResultProvider)
        : null;
    if (transposed != null) {
      chordLabel = transposed.formattedSymbol(notation);
      overridePcs = transposed.pitchClasses;
    } else if (chordLabel.isEmpty &&
        accordionNumber == 2 &&
        state.isSecondVoiceActive) {
      final secondVoices = ref.watch(secondVoiceResolutionsProvider);
      if (secondVoices.isNotEmpty) {
        final midis = secondVoices.map((r) => r.targetMidi).toList();
        overridePcs = midis.map((m) => m % 12).toSet();
        if (overridePcs.length >= 2) {
          final detected = ChordDetectorEngine.detect(
            midiNotes: midis,
            notation: notation,
          );
          if (detected != null) {
            chordLabel = detected.formattedSymbol(notation);
          }
        }
        if (chordLabel.isEmpty) {
          final names = isLatin
              ? ChordCatalog.latinRootNames
              : ChordCatalog.germanRootNames;
          chordLabel = names[secondVoices.last.targetMidi % 12];
        }
      }
    }
    if (chordLabel.isEmpty) {
      // 1. Acorde activo en el Compás (seleccionado o reproduciéndose)
      final compasChord = isIndA2 ? '' : state.activeCompasChord;
      final formattedCompasChord = compasChord.isNotEmpty
          ? ChordCatalog.formatChordForNotation(compasChord, notation)
          : '';

      // 2. Acorde del constructor armónico si la tónica está definida (root >= 0)
      final formattedFreeChord = fc.root >= 0
          ? ChordCatalog.symbolFor(
              root: fc.root,
              type: fc.type.isNotEmpty ? fc.type : 'maj',
              extension: fc.fourth,
              bass: fc.bass,
              latin: isLatin,
              display: true,
            )
          : '';

      // 3. Acorde detectado en el diapasón físico
      final detectedChord = state.detectedChord;
      final formattedDetectedChord = detectedChord != null
          ? detectedChord.formattedSymbol(notation)
          : '';

      if (!isIndA2 &&
          state.syncDiapason &&
          !isFixed &&
          !fc.isBeingEdited &&
          formattedCompasChord.isNotEmpty) {
        chordLabel = formattedCompasChord;
      } else if (formattedFreeChord.isNotEmpty) {
        chordLabel = formattedFreeChord;
      } else if (formattedDetectedChord.isNotEmpty) {
        chordLabel = formattedDetectedChord;
      } else if (!isIndA2 &&
          state.syncDiapason &&
          formattedCompasChord.isNotEmpty) {
        chordLabel = formattedCompasChord;
      }
    }

    final chordNoteCount = overridePcs != null
        ? overridePcs.length
        : (chordLabel.isNotEmpty
              ? ChordCatalog.pitchClassesForChordSymbol(chordLabel).length
              : 0);
    final displayedChordStructure = switch (chordNoteCount) {
      3 => 'triad',
      4 => 'seventh',
      5 => 'five',
      _ => state.freeChordScaleHarmonicMode,
    };

    final isNoteOnly = ref.watch(noteOnlyModeProvider);
    final noteOnlyCtrl = ref.read(noteOnlyModeProvider.notifier);

    return Container(
      constraints: BoxConstraints(minHeight: height > 34.0 ? height : 34.0),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: context.palette.surface,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: context.palette.border, width: 0.8),
      ),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text.rich(
                  chordLabel.isEmpty
                      ? TextSpan(
                          text: '—',
                          style: TextStyle(
                            fontSize: 15.8,
                            fontWeight: FontWeight.w600,
                            color: context.palette.textFaint,
                          ),
                        )
                      : ChordCatalog.buildChordLabelSpans(
                          chord: chordLabel,
                          notation: notation,
                          fontSize: 15.8,
                          overridePitchClasses: overridePcs,
                          chordColor: context.palette.textPrimary,
                          notesColor: context.palette.tintGreenText,
                        ),
                  style: TextStyle(color: context.palette.textPrimary),
                  key: labelKey ?? ValueKey('diapason_chord_label_$accordionNumber'),
                  maxLines: 1,
                ),
              ),
            ),
          ),
          if (showStructureSelector) ...[
            const SizedBox(width: 6),
            ChordStructureSelectorWidget(
              selectedStructure: displayedChordStructure,
            ),
          ] else ...[
            const SizedBox(width: 6),
            _ChordModifiersToggleButton(
              accordionNumber: accordionNumber,
              hasActiveModifiers:
                  (fc.fourth.isNotEmpty && fc.fourth != 'none') ||
                  (fc.bass.isNotEmpty && fc.bass != 'none'),
            ),
            const SizedBox(width: 4),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment<bool>(value: true, label: Text('Nota')),
                ButtonSegment<bool>(value: false, label: Text('Acorde')),
              ],
              selected: {isNoteOnly},
              onSelectionChanged: (selection) {
                if (selection.isNotEmpty) {
                  final nextNoteOnly = selection.first;
                  noteOnlyCtrl.setNoteOnly(nextNoteOnly);
                  ref
                      .read(accordionSimulatorProvider.notifier)
                      .syncNoteOnlyMode(
                        nextNoteOnly,
                        accordionNumber: accordionNumber,
                      );
                }
              },
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                visualDensity: const VisualDensity(horizontal: -3, vertical: -3),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                textStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                selectedBackgroundColor: context.palette.tintGreenText.withValues(alpha: 0.15),
                selectedForegroundColor: context.palette.tintGreenText,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ChordModifiersToggleButton extends StatefulWidget {
  final int accordionNumber;
  final bool hasActiveModifiers;

  const _ChordModifiersToggleButton({
    required this.accordionNumber,
    required this.hasActiveModifiers,
  });

  @override
  State<_ChordModifiersToggleButton> createState() =>
      _ChordModifiersToggleButtonState();
}

class _ChordModifiersToggleButtonState
    extends State<_ChordModifiersToggleButton> {
  static OverlayEntry? _overlayEntry;

  void _togglePanel() {
    if (_overlayEntry != null) {
      _overlayEntry?.remove();
      _overlayEntry = null;
      if (mounted) setState(() {});
      return;
    }

    double panelLeft = ChordModifiersPanel.savedLeft;
    double panelTop = ChordModifiersPanel.savedTop;
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setOverlayState) => Positioned(
          top: panelTop,
          left: panelLeft,
          child: ChordModifiersPanel(
            accordionNumber: widget.accordionNumber,
            onClose: () {
              entry.remove();
              if (_overlayEntry == entry) {
                _overlayEntry = null;
              }
              if (mounted) setState(() {});
            },
            onDragDelta: (delta) {
              setOverlayState(() {
                panelTop = (panelTop + delta.dy).clamp(0.0, 900.0);
                panelLeft = (panelLeft + delta.dx).clamp(0.0, 1400.0);
                ChordModifiersPanel.savedTop = panelTop;
                ChordModifiersPanel.savedLeft = panelLeft;
              });
            },
          ),
        ),
      ),
    );
    _overlayEntry = entry;
    Overlay.of(context).insert(entry);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final isOpen = _overlayEntry != null;
    final isHighlighted = isOpen || widget.hasActiveModifiers;
    final palette = context.palette;

    return Tooltip(
      message: 'Extensión y Bajo (/) (ventana no modal)',
      child: InkWell(
        key: ValueKey('chord_modifiers_toggle_btn_${widget.accordionNumber}'),
        onTap: _togglePanel,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 7),
          decoration: BoxDecoration(
            color: isHighlighted
                ? const Color(0xFF7C3AED).withValues(alpha: 0.14)
                : palette.surfaceMuted,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: isHighlighted
                  ? const Color(0xFF7C3AED)
                  : palette.border,
              width: isHighlighted ? 1.1 : 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FaIcon(
                FontAwesomeIcons.sliders,
                size: 11,
                color: isHighlighted
                    ? const Color(0xFF7C3AED)
                    : palette.textSecondary,
              ),
              const SizedBox(width: 4),
              Text(
                'Ext / Bajo',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: isHighlighted
                      ? const Color(0xFF7C3AED)
                      : palette.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Selector de estructura armónica (3: Tríada, 4: Cuatríada, 5: Cinco notas)
class ChordStructureSelectorWidget extends ConsumerWidget {
  final String selectedStructure;

  const ChordStructureSelectorWidget({
    super.key,
    required this.selectedStructure,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(accordionSimulatorProvider.notifier);

    return Row(
      key: const ValueKey('diapason_structure_selector'),
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildButton(
          context: context,
          label: '3',
          tooltip: 'Tríada: 3 notas',
          key: 'diapason_structure_triad',
          isSelected: selectedStructure == 'triad',
          onTap: () => notifier.setFreeChordScaleHarmonicMode('triad'),
        ),
        const SizedBox(width: 2),
        _buildButton(
          context: context,
          label: '4',
          tooltip: 'Cuatríada: 4 notas',
          key: 'diapason_structure_seventh',
          isSelected: selectedStructure == 'seventh',
          onTap: () => notifier.setFreeChordScaleHarmonicMode('seventh'),
        ),
        const SizedBox(width: 2),
        _buildButton(
          context: context,
          label: '5',
          tooltip: 'Acorde de cinco notas: 1, 3, 5, 7 y 9',
          key: 'diapason_structure_five',
          isSelected: selectedStructure == 'five',
          onTap: () => notifier.setFreeChordScaleHarmonicMode('five'),
        ),
      ],
    );
  }

  Widget _buildButton({
    required BuildContext context,
    required String label,
    required String tooltip,
    required String key,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        key: ValueKey(key),
        onTap: onTap,
        borderRadius: BorderRadius.circular(3),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          width: 25,
          height: 20,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFFEA580C) : context.palette.surface,
            borderRadius: BorderRadius.circular(3),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFFC2410C)
                  : const Color(0xFFFDBA74),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 8.5,
              fontWeight: FontWeight.bold,
              color: isSelected ? Colors.white : const Color(0xFF9A3412),
            ),
          ),
        ),
      ),
    );
  }
}
