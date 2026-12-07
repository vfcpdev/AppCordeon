import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/constants/enums.dart';
import '../../core/theme/app_palette.dart';
import '../../domain/models/accordion_data.dart';
import '../../domain/theory/chord_catalog.dart';
import '../../domain/theory/music_theory.dart';
import '../controllers/accordion_controller.dart';
import 'voicing_gallery_widget.dart';

/// Panel flotante no-modal para visualizar, navegar, editar y aplicar voicings
/// de un acorde directamente sobre una réplica reducida del diapasón.
class VoicingCarouselDialog extends ConsumerStatefulWidget {
  static double? savedTop;
  static double? savedLeft;
  static double savedWidth = 720;
  static double savedHeight = 520;

  final int accordionNumber;
  final String chordSymbol;
  final VoidCallback? onClose;
  final ValueChanged<Offset>? onDragDelta;

  const VoicingCarouselDialog({
    super.key,
    required this.accordionNumber,
    required this.chordSymbol,
    this.onClose,
    this.onDragDelta,
  });

  @override
  ConsumerState<VoicingCarouselDialog> createState() =>
      _VoicingCarouselDialogState();
}

class _VoicingCarouselDialogState extends ConsumerState<VoicingCarouselDialog> {
  late int _currentIndex;
  late Set<String> _editedButtonIds;
  final Set<String> _customButtonIds = {};
  late BellowsMode _lockedBellows;
  final List<Set<String>> _undoStack = [];
  final TextEditingController _customNameController = TextEditingController();
  int _activeTab = 0; // 0: Voicings, 1: Personalizar
  String? _editingCustomId;
  String? _saveErrorMessage;
  bool _showAllBellows = true;
  bool _applyToAllMatching = false;
  bool _setAsDefault = false;
  bool _initialized = false;

  @override
  void dispose() {
    _customNameController.dispose();
    super.dispose();
  }

  void _close() {
    if (widget.onClose != null) {
      widget.onClose!();
    } else {
      Navigator.of(context).pop();
    }
  }

  void _initFromVoicings(List<dynamic> voicings) {
    if (_initialized) return;
    _initialized = true;
    final state = ref.read(accordionSimulatorProvider);
    final currentBellows =
        widget.accordionNumber == 1 ? state.bellows1 : state.bellows2;

    if (voicings.isNotEmpty) {
      _currentIndex =
          state.compasVoicingIndexFor(widget.accordionNumber) % voicings.length;
      final v = voicings[_currentIndex];
      _lockedBellows = v.bellows;
      _editedButtonIds = Set<String>.from(v.buttonIds);
    } else {
      _currentIndex = 0;
      _lockedBellows = currentBellows == BellowsMode.push
          ? BellowsMode.push
          : BellowsMode.pull;
      _editedButtonIds = <String>{};
    }
  }

  void _selectVoicing(List<dynamic> voicings, int nextIndex) {
    if (voicings.isEmpty) return;
    final wrapped =
        (nextIndex % voicings.length + voicings.length) % voicings.length;
    final v = voicings[wrapped];
    setState(() {
      _undoStack.add(Set<String>.from(_editedButtonIds));
      _currentIndex = wrapped;
      _lockedBellows = v.bellows;
      _editedButtonIds = Set<String>.from(v.buttonIds);
    });
    _playCurrentVoicing();
  }

  void _toggleButton(String btnId, int midi) {
    if (_activeTab != 1) {
      ref.read(accordionSimulatorProvider.notifier).playExactMidiNotes([midi]);
      return;
    }
    final targetSet = _customButtonIds;
    setState(() {
      _saveErrorMessage = null;
      _undoStack.add(Set<String>.from(targetSet));
      if (targetSet.contains(btnId)) {
        targetSet.remove(btnId);
      } else {
        targetSet.add(btnId);
      }
    });
    ref.read(accordionSimulatorProvider.notifier).playExactMidiNotes([midi]);
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    setState(() {
      if (_activeTab == 1) {
        _customButtonIds
          ..clear()
          ..addAll(_undoStack.removeLast());
      } else {
        _editedButtonIds = _undoStack.removeLast();
      }
    });
  }

  List<int> _sortedMidisFor(
    Set<String> buttonIds,
    BellowsMode bellows,
    Map<String, List<dynamic>> trebleData,
  ) {
    final midis = <int>[];
    for (final row in trebleData.values) {
      for (final btn in row) {
        if (buttonIds.contains(btn.id)) {
          midis.add(bellows == BellowsMode.push ? btn.push : btn.pull);
        }
      }
    }
    midis.sort();
    return midis;
  }

  int? _findMatchingExistingVoicingIndex(List<dynamic> voicings) {
    final activeSet = _activeTab == 1 ? _customButtonIds : _editedButtonIds;
    if (activeSet.isEmpty) return null;
    final state = ref.read(accordionSimulatorProvider);
    final tuning = widget.accordionNumber == 1 ? state.tuning1 : state.tuning2;
    final trebleData = AccordionData.getTransposedTreble(tuning.offset);
    final activeMidis = _sortedMidisFor(activeSet, _lockedBellows, trebleData);

    for (int i = 0; i < voicings.length; i++) {
      final v = voicings[i];
      if (v.bellows != _lockedBellows) continue;
      final vMidis = _sortedMidisFor(
        Set<String>.from(v.buttonIds as Iterable),
        v.bellows as BellowsMode,
        trebleData,
      );
      if (vMidis.length != activeMidis.length) continue;
      var matches = true;
      for (int k = 0; k < vMidis.length; k++) {
        if (vMidis[k] != activeMidis[k]) {
          matches = false;
          break;
        }
      }
      if (matches) return i;
    }
    return null;
  }

  void _restore(List<dynamic> voicings) {
    if (voicings.isEmpty) return;
    final v = voicings[_currentIndex % voicings.length];
    setState(() {
      _undoStack.add(Set<String>.from(_editedButtonIds));
      _lockedBellows = v.bellows;
      _editedButtonIds = Set<String>.from(v.buttonIds);
    });
    _playCurrentVoicing();
  }

  void _playCurrentVoicing() {
    final state = ref.read(accordionSimulatorProvider);
    final tuning = widget.accordionNumber == 1 ? state.tuning1 : state.tuning2;
    final trebleData = AccordionData.getTransposedTreble(tuning.offset);
    final rows = [
      trebleData['row3'] ?? [],
      trebleData['row2'] ?? [],
      trebleData['row1'] ?? [],
    ];
    final activeSet = _activeTab == 1 ? _customButtonIds : _editedButtonIds;
    final midis = <int>[];
    for (final row in rows) {
      for (final btn in row) {
        if (activeSet.contains(btn.id)) {
          midis.add(_lockedBellows == BellowsMode.push ? btn.push : btn.pull);
        }
      }
    }
    ref.read(accordionSimulatorProvider.notifier).playExactMidiNotes(midis);
  }

  Widget _squareIconBtn({
    required String tooltip,
    required FaIconData icon,
    required VoidCallback? onTap,
    Color? color,
    bool filled = false,
  }) {
    final enabled = onTap != null;
    final fg = filled
        ? context.palette.onSolidAccent
        : (enabled
            ? (color ?? context.palette.textPrimary)
            : context.palette.textFaint);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: filled
                ? (color ?? context.palette.tintGreenText)
                : context.palette.surfaceSunken,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: filled
                  ? (color ?? context.palette.tintGreenText)
                  : context.palette.border,
              width: 0.9,
            ),
          ),
          child: FaIcon(icon, size: 12, color: fg),
        ),
      ),
    );
  }

  VoicingDifficulty? _difficultyFor(
    AccordionSimulatorNotifier notifier,
    int idx,
  ) {
    final name = notifier.getVoicingDifficulty(
      accordionNumber: widget.accordionNumber,
      chordSymbol: widget.chordSymbol,
      voicingIndex: idx,
    );
    if (name == null) return null;
    for (final d in VoicingDifficulty.values) {
      if (d.name == name) return d;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final voicings = ref.watch(allChordVoicingsProvider(widget.accordionNumber));
    _initFromVoicings(voicings);

    final state = ref.watch(accordionSimulatorProvider);
    final tuning = widget.accordionNumber == 1 ? state.tuning1 : state.tuning2;
    final trebleData = AccordionData.getTransposedTreble(tuning.offset);
    final baseRows = [
      trebleData['row3'] ?? [],
      trebleData['row2'] ?? [],
      trebleData['row1'] ?? [],
    ];
    final isMirror =
        widget.accordionNumber == 1 ? state.mirror1 : state.mirror2;
    final rows = isMirror ? baseRows.reversed.toList() : baseRows;
    final isPush = _lockedBellows == BellowsMode.push;
    final accentColor =
        isPush ? context.palette.tintRedText : context.palette.tintGreenText;
    final duplicateIdx = _findMatchingExistingVoicingIndex(voicings);
    final showDuplicateWarning =
        _undoStack.isNotEmpty &&
        duplicateIdx != null &&
        duplicateIdx != _currentIndex;

    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final customVoicings = notifier.getCustomVoicings(
      widget.chordSymbol,
      accordionNumber: widget.accordionNumber,
    );

    final calculatedCount = (voicings.length - customVoicings.length)
        .clamp(0, voicings.length)
        .toInt();
    final galleryItems = <VoicingGalleryItem>[
      for (int idx = 0; idx < calculatedCount; idx++)
        if (_showAllBellows || voicings[idx].bellows == _lockedBellows)
          VoicingGalleryItem(
            index: idx,
            bellows: voicings[idx].bellows,
            buttonIds: idx == _currentIndex
                ? _editedButtonIds
                : Set<String>.from(voicings[idx].buttonIds as Iterable),
            difficulty: _difficultyFor(notifier, idx),
          ),
      for (int cIdx = 0; cIdx < customVoicings.length; cIdx++)
        if (_showAllBellows || customVoicings[cIdx].bellows == _lockedBellows)
          VoicingGalleryItem(
            index: calculatedCount + cIdx,
            bellows: customVoicings[cIdx].bellows,
            buttonIds: customVoicings[cIdx].buttonIds,
            isCustom: true,
            customName: customVoicings[cIdx].name,
            difficulty: _difficultyFor(notifier, calculatedCount + cIdx),
          ),
    ];

    return Material(
      elevation: 12,
      color: context.palette.surface,
      borderRadius: BorderRadius.circular(12),
      child: Stack(
        children: [
          Container(
            width: VoicingCarouselDialog.savedWidth,
            height: VoicingCarouselDialog.savedHeight,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: context.palette.border, width: 1.2),
            ),
            padding: const EdgeInsets.all(12),
            child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Cabecera arrastrable: Voicing de [Acorde] + Fuelle + Cerrar
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanUpdate: (details) =>
                  widget.onDragDelta?.call(details.delta),
              child: MouseRegion(
                cursor: widget.onDragDelta != null
                    ? SystemMouseCursors.move
                    : MouseCursor.defer,
                child: Row(
                  children: [
                Expanded(
                  child: Text(
                    'Voicing de ${widget.chordSymbol}',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: context.palette.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Cerrar',
                  visualDensity: VisualDensity.compact,
                  onPressed: _close,
                  icon: FaIcon(
                    FontAwesomeIcons.xmark,
                    size: 14,
                    color: context.palette.textSecondary,
                  ),
                ),
              ],
            ),
              ),
            ),
            const SizedBox(height: 6),

            // Barra unificada: Voicing #/#, Fuelle (Abre/Cierra), Solo/Todos, Play, Deshacer, Restaurar, Aplicar
            Row(
              children: [
                _squareIconBtn(
                  tooltip: 'Voicing anterior',
                  icon: FontAwesomeIcons.chevronLeft,
                  onTap: voicings.length > 1
                      ? () => _selectVoicing(voicings, _currentIndex - 1)
                      : null,
                ),
                const SizedBox(width: 4),
                SizedBox(
                  width: 44,
                  child: Center(
                    child: Text(
                      voicings.isEmpty
                          ? 'Pers.'
                          : '${_currentIndex + 1}/${voicings.length}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: context.palette.textSecondary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                _squareIconBtn(
                  tooltip: 'Siguiente voicing',
                  icon: FontAwesomeIcons.chevronRight,
                  onTap: voicings.length > 1
                      ? () => _selectVoicing(voicings, _currentIndex + 1)
                      : null,
                ),
                const SizedBox(width: 6),
                _squareIconBtn(
                  tooltip: 'Todos los fuelles',
                  icon: FontAwesomeIcons.arrowsLeftRight,
                  filled: _showAllBellows,
                  color: context.palette.textPrimary,
                  onTap: () => setState(() => _showAllBellows = true),
                ),
                const SizedBox(width: 3),
                _squareIconBtn(
                  tooltip: 'Abre fuelle',
                  icon: FontAwesomeIcons.arrowLeft,
                  filled: !_showAllBellows && !isPush,
                  color: context.palette.tintGreenText,
                  onTap: () => setState(() {
                    _showAllBellows = false;
                    _lockedBellows = BellowsMode.pull;
                  }),
                ),
                const SizedBox(width: 3),
                _squareIconBtn(
                  tooltip: 'Cierra fuelle',
                  icon: FontAwesomeIcons.arrowRight,
                  filled: !_showAllBellows && isPush,
                  color: context.palette.tintRedText,
                  onTap: () => setState(() {
                    _showAllBellows = false;
                    _lockedBellows = BellowsMode.push;
                  }),
                ),
                const SizedBox(width: 6),
                _squareIconBtn(
                  tooltip: _applyToAllMatching
                      ? 'Alcance: Todos iguales en el compás'
                      : 'Alcance: Solo este',
                  icon: _applyToAllMatching
                      ? FontAwesomeIcons.layerGroup
                      : FontAwesomeIcons.square,
                  filled: _applyToAllMatching,
                  color: Theme.of(context).colorScheme.primary,
                  onTap: () => setState(
                    () => _applyToAllMatching = !_applyToAllMatching,
                  ),
                ),
                const SizedBox(width: 6),
                _squareIconBtn(
                  tooltip: 'Voicings (galería)',
                  icon: FontAwesomeIcons.tableCells,
                  filled: _activeTab == 0,
                  color: context.palette.tintGreenText,
                  onTap: () => setState(() => _activeTab = 0),
                ),
                const SizedBox(width: 3),
                _squareIconBtn(
                  tooltip: 'Personalizar voicing',
                  icon: FontAwesomeIcons.sliders,
                  filled: _activeTab == 1,
                  color: Theme.of(context).colorScheme.tertiary,
                  onTap: () => setState(() {
                    _activeTab = 1;
                    _editingCustomId = null;
                  }),
                ),
                const SizedBox(width: 3),
                _squareIconBtn(
                  tooltip: 'Copiar voicing seleccionado a Personalizar',
                  icon: FontAwesomeIcons.copy,
                  color: Theme.of(context).colorScheme.primary,
                  onTap: () => setState(() {
                    _activeTab = 1;
                    _editingCustomId = null;
                    _customButtonIds
                      ..clear()
                      ..addAll(_editedButtonIds);
                    if (_customNameController.text.trim().isEmpty) {
                      _customNameController.text = 'Nuevo';
                    }
                  }),
                ),
                const Spacer(),
                const SizedBox(width: 6),
                _squareIconBtn(
                  tooltip: 'Reproducir voicing (octava real)',
                  icon: FontAwesomeIcons.play,
                  color: accentColor,
                  onTap: _playCurrentVoicing,
                ),
                const SizedBox(width: 3),
                _squareIconBtn(
                  tooltip: 'Deshacer',
                  icon: FontAwesomeIcons.rotateLeft,
                  onTap: _undoStack.isNotEmpty ? _undo : null,
                ),
                const SizedBox(width: 3),
                _squareIconBtn(
                  tooltip: 'Restaurar',
                  icon: FontAwesomeIcons.arrowsRotate,
                  onTap: voicings.isNotEmpty ? () => _restore(voicings) : null,
                ),
                const SizedBox(width: 3),
                _squareIconBtn(
                  tooltip: 'Aplicar',
                  icon: FontAwesomeIcons.check,
                  filled: true,
                  color: context.palette.tintGreenText,
                  onTap: () {
                    ref
                        .read(accordionSimulatorProvider.notifier)
                        .applyVoicingSelection(
                          voicingIndex: _currentIndex,
                          bellows: _setAsDefault
                              ? _lockedBellows
                              : (_showAllBellows
                                    ? BellowsMode.both
                                    : _lockedBellows),
                          accordionNumber: widget.accordionNumber,
                          chordSymbol: widget.chordSymbol,
                          setAsDefault: _setAsDefault,
                          applyToAllMatching: _applyToAllMatching,
                        );
                  },
                ),
              ],
            ),
            const SizedBox(height: 6),

            // Fijar como predeterminado (encima del contenedor del diapasón)
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () {
                final next = !_setAsDefault;
                setState(() => _setAsDefault = next);
                if (next) {
                  notifier.applyVoicingSelection(
                    voicingIndex: _currentIndex,
                    bellows: _lockedBellows,
                    accordionNumber: widget.accordionNumber,
                    chordSymbol: widget.chordSymbol,
                    setAsDefault: true,
                    applyToAllMatching: _applyToAllMatching,
                  );
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: Checkbox(
                        value: _setAsDefault,
                        onChanged: (v) {
                          final next = v ?? false;
                          setState(() => _setAsDefault = next);
                          if (next) {
                            notifier.applyVoicingSelection(
                              voicingIndex: _currentIndex,
                              bellows: _lockedBellows,
                              accordionNumber: widget.accordionNumber,
                              chordSymbol: widget.chordSymbol,
                              setAsDefault: true,
                              applyToAllMatching: _applyToAllMatching,
                            );
                          }
                        },
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Fijar como predeterminado para ${widget.chordSymbol}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: context.palette.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),

            // Complejidad del voicing: Fácil, Medio, Difícil, Imposible
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  Text(
                    'Complejidad:',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: context.palette.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  for (final diff in VoicingDifficulty.values) ...[
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(5),
                        onTap: () {
                          final current = _difficultyFor(
                            notifier,
                            _currentIndex,
                          );
                          setState(() {
                            notifier.setVoicingDifficulty(
                              accordionNumber: widget.accordionNumber,
                              chordSymbol: widget.chordSymbol,
                              voicingIndex: _currentIndex,
                              difficultyName: current == diff ? null : diff.name,
                            );
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: _difficultyFor(notifier, _currentIndex) ==
                                    diff
                                ? Theme.of(
                                    context,
                                  ).colorScheme.primary.withValues(alpha: 0.16)
                                : context.palette.surfaceSunken,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color:
                                  _difficultyFor(notifier, _currentIndex) ==
                                      diff
                                  ? Theme.of(context).colorScheme.primary
                                  : context.palette.border,
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            diff.label,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color:
                                  _difficultyFor(notifier, _currentIndex) ==
                                      diff
                                  ? Theme.of(context).colorScheme.primary
                                  : context.palette.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 8),

            // Vista principal responsive: Diapasón a la izquierda + Galería a la derecha
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final panelH = constraints.maxHeight;
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.topCenter,
                        child: Container(
                          constraints: BoxConstraints(maxHeight: panelH),
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
              decoration: BoxDecoration(
                color: const Color(0xFF0F172A),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF334155)),
              ),
              child: SingleChildScrollView(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (int colIdx = 0; colIdx < rows.length; colIdx++) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (colIdx != 1) const SizedBox(height: 16),
                            ...rows[colIdx].map((btn) {
                              final activeSet = _activeTab == 1
                                  ? _customButtonIds
                                  : _editedButtonIds;
                              final isSelected = activeSet.contains(btn.id);
                              final midi = isPush ? btn.push : btn.pull;
                              final noteName = MusicTheory.midiToName(
                                midi,
                                notation: state.notation,
                              );
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () => _toggleButton(btn.id, midi),
                                  child: Container(
                                    width: 30,
                                    height: 30,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: isSelected
                                          ? accentColor
                                          : const Color(0xFF1E293B),
                                      border: Border.all(
                                        color: isSelected
                                            ? accentColor
                                            : const Color(0xFF475569),
                                        width: isSelected ? 1.5 : 0.8,
                                      ),
                                    ),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        noteName,
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w800,
                                          color: isSelected
                                              ? Colors.white
                                              : const Color(0xFFCBD5E1),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_activeTab == 1) ...[
                        Builder(
                          builder: (context) {
                            final chordPcs =
                                ChordCatalog.pitchClassesForChordSymbol(
                                  widget.chordSymbol,
                                );
                            final selectedPcs = <int>{};
                            for (final row in rows) {
                              for (final btn in row) {
                                if (_customButtonIds.contains(btn.id)) {
                                  selectedPcs.add(
                                    (isPush ? btn.push : btn.pull) % 12,
                                  );
                                }
                              }
                            }
                            final fitsChord =
                                chordPcs.isEmpty ||
                                (selectedPcs.isNotEmpty &&
                                    selectedPcs.every(chordPcs.contains) &&
                                    chordPcs.every(selectedPcs.contains));
                            final canSave =
                                _customButtonIds.isNotEmpty && fitsChord;

                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: SizedBox(
                                        height: 30,
                                        child: TextField(
                                          controller: _customNameController,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: context.palette.textPrimary,
                                          ),
                                          decoration: InputDecoration(
                                            hintText:
                                                'Nombre del voicing personalizado',
                                            hintStyle: TextStyle(
                                              fontSize: 11,
                                              color: context.palette.textFaint,
                                            ),
                                            isDense: true,
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                                  horizontal: 10,
                                                  vertical: 6,
                                                ),
                                            border: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    _squareIconBtn(
                                      tooltip: 'Guardar voicing personalizado',
                                      icon: FontAwesomeIcons.floppyDisk,
                                      filled: canSave,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.tertiary,
                                      onTap: !canSave
                                          ? null
                                          : () {
                                              final dupIdx =
                                                  _findMatchingExistingVoicingIndex(
                                                    voicings,
                                                  );
                                              if (dupIdx != null &&
                                                  _editingCustomId == null) {
                                                setState(() {
                                                  _saveErrorMessage =
                                                      'Este Voicing ya existe es el # ${dupIdx + 1}';
                                                });
                                                return;
                                              }
                                              setState(() {
                                                _saveErrorMessage = null;
                                                if (_editingCustomId != null) {
                                                  notifier.updateCustomVoicing(
                                                    chordSymbol:
                                                        widget.chordSymbol,
                                                    id: _editingCustomId!,
                                                    name: _customNameController
                                                        .text,
                                                    bellows: _lockedBellows,
                                                    buttonIds: _customButtonIds,
                                                    accordionNumber:
                                                        widget.accordionNumber,
                                                  );
                                                } else {
                                                  notifier.addCustomVoicing(
                                                    chordSymbol:
                                                        widget.chordSymbol,
                                                    name: _customNameController
                                                        .text,
                                                    bellows: _lockedBellows,
                                                    buttonIds: _customButtonIds,
                                                    accordionNumber:
                                                        widget.accordionNumber,
                                                  );
                                                }
                                                _customNameController.clear();
                                                _customButtonIds.clear();
                                                _editingCustomId = null;
                                              });
                                            },
                                    ),
                                    if (_editingCustomId != null) ...[
                                      const SizedBox(width: 3),
                                      _squareIconBtn(
                                        tooltip: 'Borrar voicing personalizado',
                                        icon: FontAwesomeIcons.trash,
                                        color: context.palette.tintRedText,
                                        onTap: () {
                                          setState(() {
                                            notifier.deleteCustomVoicing(
                                              chordSymbol: widget.chordSymbol,
                                              id: _editingCustomId!,
                                              accordionNumber:
                                                  widget.accordionNumber,
                                            );
                                            _editingCustomId = null;
                                            _customNameController.clear();
                                            _customButtonIds.clear();
                                            if (_currentIndex >=
                                                calculatedCount) {
                                              _currentIndex = 0;
                                            }
                                          });
                                        },
                                      ),
                                    ],
                                  ],
                                ),
                                if (_saveErrorMessage != null) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    _saveErrorMessage!,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.tertiary,
                                    ),
                                  ),
                                ] else if (_customButtonIds.isNotEmpty &&
                                    !fitsChord) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    'El voicing no corresponde al acorde ${widget.chordSymbol}',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: context.palette.tintRedText,
                                    ),
                                  ),
                                ],
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 8),
                      ],
                      Expanded(
                        child: LayoutBuilder(
                          builder: (ctx, gConstraints) => VoicingGalleryWidget(
                            items: galleryItems,
                            selectedIndex: _currentIndex,
                            rows: rows,
                            maxHeight: gConstraints.maxHeight,
                            onSelect: (idx) {
                              if (idx < calculatedCount) {
                                setState(() {
                                  _editingCustomId = null;
                                  if (_activeTab == 1) {
                                    _customButtonIds
                                      ..clear()
                                      ..addAll(
                                        voicings[idx].buttonIds
                                            as Iterable<String>,
                                      );
                                  }
                                });
                                _selectVoicing(voicings, idx);
                              } else if (idx - calculatedCount <
                                  customVoicings.length) {
                                final c =
                                    customVoicings[idx - calculatedCount];
                                setState(() {
                                  _currentIndex = idx;
                                  _editingCustomId = c.id;
                                  _lockedBellows = c.bellows;
                                  _customNameController.text = c.name;
                                  _customButtonIds
                                    ..clear()
                                    ..addAll(c.buttonIds);
                                  if (_activeTab == 0) {
                                    _editedButtonIds = Set<String>.from(
                                      c.buttonIds,
                                    );
                                  }
                                });
                                _playCurrentVoicing();
                              }
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
                },
              ),
            ),

            if (showDuplicateWarning) ...[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.amber.shade700, width: 1),
                ),
                child: Row(
                  children: [
                    FaIcon(
                      FontAwesomeIcons.triangleExclamation,
                      size: 12,
                      color: Colors.amber.shade800,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Este Voicing ya existe es el # ${duplicateIdx + 1}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.amber.shade900,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],

          ],
        ),
      ),
          // Borde derecho redimensionable
          Positioned(
            top: 12,
            bottom: 16,
            right: 0,
            width: 8,
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeLeftRight,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onPanUpdate: (d) {
                  setState(() {
                    VoicingCarouselDialog.savedWidth =
                        (VoicingCarouselDialog.savedWidth + d.delta.dx)
                            .clamp(520.0, 1100.0);
                  });
                },
              ),
            ),
          ),
          // Borde inferior redimensionable
          Positioned(
            left: 12,
            right: 16,
            bottom: 0,
            height: 8,
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeUpDown,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onPanUpdate: (d) {
                  setState(() {
                    VoicingCarouselDialog.savedHeight =
                        (VoicingCarouselDialog.savedHeight + d.delta.dy)
                            .clamp(360.0, 820.0);
                  });
                },
              ),
            ),
          ),
          Positioned(
            right: 2,
            bottom: 2,
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeDownRight,
              child: GestureDetector(
                onPanUpdate: (d) {
                  setState(() {
                    VoicingCarouselDialog.savedWidth =
                        (VoicingCarouselDialog.savedWidth + d.delta.dx)
                            .clamp(520.0, 1100.0);
                    VoicingCarouselDialog.savedHeight =
                        (VoicingCarouselDialog.savedHeight + d.delta.dy)
                            .clamp(360.0, 820.0);
                  });
                },
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: FaIcon(
                    FontAwesomeIcons.upRightAndDownLeftFromCenter,
                    size: 10,
                    color: context.palette.textFaint,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
