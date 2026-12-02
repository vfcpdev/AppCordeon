import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/constants/enums.dart';
import '../../domain/models/accordion_data.dart';
import '../../domain/models/bass_rhythm_pattern.dart';
import '../../domain/services/bass_capture_matrix_mapper.dart';
import '../../domain/theory/chord_catalog.dart';
import '../../domain/theory/music_theory.dart';
import '../controllers/accordion_controller.dart';
import 'accordion_button_3d.dart';
import 'bass_rhythm_capture_dialog.dart';
import 'bass_rhythm_pattern_library_dialog.dart';
import 'bpm_input_control.dart';

class BassPanelWidget extends ConsumerWidget {
  final int accordionNumber;

  static const double _buttonSize = 50.0;

  const BassPanelWidget({super.key, this.accordionNumber = 1});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(accordionSimulatorProvider);
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final isPrimary = accordionNumber == 1;
    final isCollapsed = isPrimary
        ? state.isBass1Collapsed
        : state.isBass2Collapsed;

    if (isCollapsed) {
      return Padding(
        padding: const EdgeInsets.only(right: 12),
        child: Tooltip(
          message: 'Mostrar bajos',
          child: InkWell(
            key: ValueKey('bass_panel_restore_btn_$accordionNumber'),
            onTap: () => _toggleCollapsed(notifier, isPrimary),
            borderRadius: BorderRadius.circular(8),
            child: RotatedBox(
              quarterTurns: 3,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFCBD5E1)),
                ),
                child: Text(
                  'Bajos',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF059669),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final basses = isPrimary ? state.bassData1 : state.bassData2;
    final funds = basses
        .where((b) => b.type == ButtonType.fundamental)
        .toList();
    final chords = basses.where((b) => b.type == ButtonType.chord).toList();

    // Columna Exterior: pares 1, 3, 5 (Acorde, Bajo, Acorde, Bajo, Acorde, Bajo)
    final List<BassButtonModel> exteriorButtons = [
      chords[0],
      funds[0],
      chords[2],
      funds[2],
      chords[4],
      funds[4],
    ];

    // Columna Interior: pares 2, 4, 6
    final List<BassButtonModel> interiorButtons = [
      chords[1],
      funds[1],
      chords[3],
      funds[3],
      chords[5],
      funds[5],
    ];

    final activeChordPitchClasses = ref.watch(
      activeChordPitchClassesProvider(accordionNumber),
    );
    final rhythmButtonIndexes = state.activeBassRhythmButtonIndexes;
    final rhythmHits = state.activeBassRhythmHits;

    return Container(
      key: ValueKey('bass_panel_container_$accordionNumber'),
      margin: const EdgeInsets.only(right: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFCBD5E1)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: IntrinsicWidth(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            // Cabecera del panel de bajos (compacta en dos micro-filas para ajustar al ancho de los botones)
            Container(
              key: ValueKey('bass_panel_header_$accordionNumber'),
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: const BoxDecoration(
                color: Color(0xFFE2E8F0),
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(13),
                  topRight: Radius.circular(13),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.max,
                    children: [
                      Text(
                        'Bajos',
                        key: ValueKey('bass_panel_title_$accordionNumber'),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF059669),
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        key: ValueKey('bass_panel_collapse_btn_$accordionNumber'),
                        tooltip: 'Ocultar bajos',
                        onPressed: () => _toggleCollapsed(notifier, isPrimary),
                        constraints: const BoxConstraints.tightFor(
                          width: 22,
                          height: 22,
                        ),
                        padding: EdgeInsets.zero,
                        splashRadius: 12,
                        icon: const Icon(
                          Icons.close,
                          size: 14,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            _buildRhythmControls(context, state, notifier),

            // Panel inline de captura (no modal): permite tocar los bajos
            // mientras el reloj de captura corre.
            if (state.isBassCapturePanelOpen)
              BassRhythmCapturePanel(
                key: ValueKey('bass_capture_panel_$accordionNumber'),
                accordionNumber: accordionNumber,
                onClose: notifier.toggleBassCapturePanel,
              ),

            // Cuerpo: Checkboxes de hilera fuera del contenedor + Tablero de bajos
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 4.0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildExteriorRowCheckboxes(state, notifier),
                  const SizedBox(width: 4),
                  Container(
                    key: ValueKey('bass_panel_board_$accordionNumber'),
                    padding: const EdgeInsets.only(left: 14.0, right: 8.0, top: 8.0, bottom: 8.0),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E293B),
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.35),
                          blurRadius: 10,
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _buildBassColumn(
                          title: 'Exterior',
                          buttons: exteriorButtons,
                          state: state,
                          notifier: notifier,
                          activeChordPitchClasses: activeChordPitchClasses,
                          rhythmHits: rhythmHits,
                          rhythmButtonIndexes: rhythmButtonIndexes,
                          rhythmButtonOffset: 0,
                          isColumnEnabled: state.bassColumnFilter != BassColumnFilter.internalOnly,
                        ),
                        const SizedBox(width: 24.0),
                        _buildBassColumn(
                          title: 'Interior',
                          buttons: interiorButtons,
                          state: state,
                          notifier: notifier,
                          activeChordPitchClasses: activeChordPitchClasses,
                          rhythmHits: rhythmHits,
                          rhythmButtonIndexes: rhythmButtonIndexes,
                          rhythmButtonOffset: 6,
                          isColumnEnabled: state.bassColumnFilter != BassColumnFilter.externalOnly,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Selector de Ritmo y Biblioteca en la parte inferior del contenedor de bajos
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 3.0),
              child: Row(
                mainAxisSize: MainAxisSize.max,
                children: [
                  Expanded(
                    child: _buildPatternQuickSelector(context, state, notifier),
                  ),
                  const SizedBox(width: 4),
                  Tooltip(
                    message: 'Biblioteca de patrones',
                    child: InkWell(
                      key: ValueKey('bass_rhythm_library_btn_$accordionNumber'),
                      onTap: () => BassRhythmPatternLibraryDialog.show(
                        context,
                        accordionNumber: accordionNumber,
                      ),
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        width: 29.0,
                        height: 29.0,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: const Color(0xFFCBD5E1),
                            width: 0.8,
                          ),
                        ),
                        child: const Center(
                          child: Icon(
                            Icons.library_music_outlined,
                            size: 16,
                            color: Color(0xFF475569),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Leyenda inferior y Control de BPM en el pie del panel
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: const BoxDecoration(
                color: Color(0xFFE2E8F0),
                border: Border(
                  top: BorderSide(color: Color(0xFFCBD5E1), width: 0.6),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Leyenda de coincidencia armónica
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: Color(0xFFEF4444),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 3),
                      const Text(
                        'Exacto',
                        style: TextStyle(
                          fontSize: 8.0,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: Color(0xFFF59E0B),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 3),
                      const Text(
                        'Cercano',
                        style: TextStyle(
                          fontSize: 8.0,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 4),
                  // Control numérico estándar de BPM idéntico a compás
                  Tooltip(
                    message: 'Tempo / BPM de acompañamiento de bajos',
                    child: BpmInputControl(
                      bpm: state.effectiveBassBpm.round(),
                      textKey: ValueKey('bass_bpm_control_$accordionNumber'),
                      onChanged: (newBpm) =>
                          notifier.setBassBpm(newBpm.toDouble()),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Tooltip(
                    message: state.isBassBpmSyncedWithCompas
                        ? 'BPM de Bajos sincronizado con Compás (clic para independizar)'
                        : 'BPM de Bajos independiente (clic para sincronizar con Compás)',
                    child: InkWell(
                      key: ValueKey('bass_bpm_sync_toggle_$accordionNumber'),
                      onTap: notifier.toggleBassBpmSyncWithCompas,
                      borderRadius: BorderRadius.circular(5),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: state.isBassBpmSyncedWithCompas
                              ? const Color(0xFFE0F2FE)
                              : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                            color: state.isBassBpmSyncedWithCompas
                                ? const Color(0xFF0284C7)
                                : const Color(0xFFCBD5E1),
                          ),
                        ),
                        child: FaIcon(
                          state.isBassBpmSyncedWithCompas
                              ? FontAwesomeIcons.link
                              : FontAwesomeIcons.linkSlash,
                          size: 11,
                          color: state.isBassBpmSyncedWithCompas
                              ? const Color(0xFF0369A1)
                              : const Color(0xFF64748B),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }

  void _toggleCollapsed(AccordionSimulatorNotifier notifier, bool isPrimary) {
    if (isPrimary) {
      notifier.toggleBass1();
    } else {
      notifier.toggleBass2();
    }
  }

  Widget _buildBassColumn({
    required String title,
    required List<BassButtonModel> buttons,
    required AccordionSimulatorState state,
    required AccordionSimulatorNotifier notifier,
    required Set<int> activeChordPitchClasses,
    required Map<int, BassRhythmHit> rhythmHits,
    required Set<int> rhythmButtonIndexes,
    required int rhythmButtonOffset,
    bool isColumnEnabled = true,
  }) {
    final isPrimary = accordionNumber == 1;
    final currentTuning = isPrimary ? state.tuning1 : state.tuning2;

    final int activeChordRoot;
    if (state.detectedChord != null) {
      activeChordRoot = state.detectedChord!.rootPitchClass;
    } else if (!state.isFreeChordFixed &&
        !state.isFreeChordBeingEdited &&
        state.activeCompasChord.isNotEmpty) {
      activeChordRoot =
          ChordCatalog.rootPitchClassForChordSymbol(state.activeCompasChord) ??
          state.freeChordRoot;
    } else {
      activeChordRoot = state.freeChordRoot;
    }

    final isExterior = rhythmButtonOffset == 0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Botón toggle de columna (Exterior / Interior)
        Tooltip(
          message: isColumnEnabled
              ? 'Clic para apagar columna $title'
              : 'Clic para encender columna $title',
          child: InkWell(
            key: ValueKey(
              'bass_column_toggle_${isExterior ? "exterior" : "interior"}_$accordionNumber',
            ),
            onTap: () {
              final curr = state.bassColumnFilter;
              final BassColumnFilter next;
              if (isExterior) {
                next = curr == BassColumnFilter.internalOnly
                    ? BassColumnFilter.all
                    : BassColumnFilter.internalOnly;
              } else {
                next = curr == BassColumnFilter.externalOnly
                    ? BassColumnFilter.all
                    : BassColumnFilter.externalOnly;
              }
              notifier.selectBassColumnFilter(next);
            },
            borderRadius: BorderRadius.circular(5.4),
            child: Container(
              width: _buttonSize,
              height: 25.4,
              decoration: BoxDecoration(
                color: isColumnEnabled
                    ? const Color(0xFF0F172A)
                    : const Color(0xFF1E293B),
                borderRadius: BorderRadius.circular(5.4),
                border: Border.all(
                  color: isColumnEnabled
                      ? const Color(0xFF38BDF8).withValues(alpha: 0.55)
                      : Colors.white12,
                ),
              ),
              child: Center(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    color: isColumnEnabled
                        ? const Color(0xFF38BDF8)
                        : const Color(0xFF64748B),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6.5),
        // 6 Botones (atenuados cuando la columna está apagada)
        AnimatedOpacity(
          duration: const Duration(milliseconds: 150),
          opacity: isColumnEnabled ? 1.0 : 0.28,
          child: IgnorePointer(
            ignoring: !isColumnEnabled,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ...buttons.asMap().entries.map((entry) {
          final index = rhythmButtonOffset + entry.key + 1;
          final btn = entry.value;
          final isPressed = state.activeButtons.contains(btn.id);
          final pushMidi = btn.pushNotes.isNotEmpty ? btn.pushNotes.first : 0;
          final pullMidi = btn.pullNotes.isNotEmpty ? btn.pullNotes.first : 0;

          final isMinorPush = btn.namePush.toLowerCase().contains('min');
          final isMinorPull = btn.namePull.toLowerCase().contains('min');
          final rawPush = MusicTheory.midiToName(
            pushMidi,
            notation: state.notation,
            ignoreOctave: true,
            tuningOffset: currentTuning.offset,
          );
          final rawPull = MusicTheory.midiToName(
            pullMidi,
            notation: state.notation,
            ignoreOctave: true,
            tuningOffset: currentTuning.offset,
          );
          final pushName = btn.type == ButtonType.chord
              ? '$rawPush${isMinorPush ? "m" : ""}'
              : rawPush;
          final pullName = btn.type == ButtonType.chord
              ? '$rawPull${isMinorPull ? "m" : ""}'
              : rawPull;

          final currentBellows = isPrimary ? state.bellows1 : state.bellows2;
          // `bassData` ya está transpuesto según la afinación.
          final midiToPlay = currentBellows == BellowsMode.pull
              ? pullMidi
              : pushMidi;

          final pushMatch = ChordCatalog.evaluateBassMatch(
            notes: btn.pushNotes,
            type: btn.type,
            chordRoot: activeChordRoot,
            chordPitchClasses: activeChordPitchClasses,
            btnIndex: btn.btnIndex,
          );
          final pullMatch = ChordCatalog.evaluateBassMatch(
            notes: btn.pullNotes,
            type: btn.type,
            chordRoot: activeChordRoot,
            chordPitchClasses: activeChordPitchClasses,
            btnIndex: btn.btnIndex,
          );

          final isChordPull = pullMatch.isMatch;
          final isChordPush = pushMatch.isMatch;
          final rhythmHit = rhythmHits[rhythmButtonOffset + entry.key];
          final fingerNumber = rhythmHit?.fingerNumberFor(
            rhythmButtonOffset + entry.key,
          );

          String tooltipMsg;
          if (currentBellows == BellowsMode.push) {
            final desc = pushMatch == BassMatchType.exact
                ? 'Coincidencia exacta'
                : (pushMatch == BassMatchType.close
                      ? 'Acompañamiento cercano'
                      : '');
            tooltipMsg = desc.isNotEmpty ? '${btn.label} ($desc)' : btn.label;
          } else if (currentBellows == BellowsMode.pull) {
            final desc = pullMatch == BassMatchType.exact
                ? 'Coincidencia exacta'
                : (pullMatch == BassMatchType.close
                      ? 'Acompañamiento cercano'
                      : '');
            tooltipMsg = desc.isNotEmpty ? '${btn.label} ($desc)' : btn.label;
          } else {
            final parts = <String>[];
            if (pullMatch == BassMatchType.exact) {
              parts.add('Abre: Exacto');
            } else if (pullMatch == BassMatchType.close) {
              parts.add('Abre: Cercano');
            }
            if (pushMatch == BassMatchType.exact) {
              parts.add('Cierra: Exacto');
            } else if (pushMatch == BassMatchType.close) {
              parts.add('Cierra: Cercano');
            }
            tooltipMsg = parts.isNotEmpty
                ? '${btn.label} (${parts.join(' · ')})'
                : btn.label;
          }
          if (fingerNumber != null) {
            final fingerName = switch (fingerNumber) {
              2 => 'índice',
              3 => 'medio',
              4 => 'anular',
              _ => 'dedo $fingerNumber',
            };
            tooltipMsg = '$tooltipMsg · Dedo $fingerNumber ($fingerName)';
          }
          if (rhythmHit?.isStaccato ?? false) {
            tooltipMsg = '$tooltipMsg · Staccato';
          }

          return Padding(
            padding: const EdgeInsets.only(bottom: 6.5),
            child: Tooltip(
              message: tooltipMsg,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  Positioned(
                    // Alineado a la derecha contra el borde izquierdo del botón:
                    // los números de 1 y 2 dígitos quedan en la misma columna.
                    right: _buttonSize + 4.8,
                    child: Text(
                      '$index',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w900,
                        color: Colors.white.withValues(alpha: 0.95),
                        shadows: const [
                          Shadow(
                            color: Colors.black,
                            offset: Offset(0, 1),
                            blurRadius: 3,
                          ),
                          Shadow(color: Colors.black87, blurRadius: 2),
                        ],
                      ),
                    ),
                  ),
                  AccordionButton3D(
                    size: _buttonSize,
                    isPressed: isPressed,
                    bellowsMode: currentBellows,
                    buttonType: btn.type,
                    isChordPull: isChordPull,
                    isChordPush: isChordPush,
                    bassMatchPush: pushMatch,
                    bassMatchPull: pullMatch,
                    isSelectedForRhythm: rhythmButtonIndexes.contains(
                      rhythmButtonOffset + entry.key,
                    ),
                    onPointerDown: () {
                      notifier.pressButton(btn.id, midiToPlay);
                      if (state.isBassCaptureActive) {
                        // La regla de mapeo vive en el dominio
                        // (BassCaptureMatrixMapper) para mantener alta
                        // cohesión y evitar duplicidad con la ruta de teclado.
                        final matrixButton = BassCaptureMatrixMapper.fromPhysical(
                          rhythmButtonOffset: rhythmButtonOffset,
                          btnIndex: btn.btnIndex,
                          type: btn.type,
                        );
                        if (matrixButton != null) {
                          notifier.captureBassMatrixHit(matrixButton);
                        }
                      }
                    },
                    onPointerUp: () =>
                        notifier.releaseButton(btn.id, midiToPlay),
                    child: _buildBassButtonLabel(
                      pushName,
                      pullName,
                      currentBellows,
                    ),
                  ),
                  if (fingerNumber != null)
                    Positioned(
                      top: -4,
                      right: -4,
                      child: Container(
                        width: 21,
                        height: 21,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: const Color(0xFF0E7490),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.4),
                        ),
                        child: Text(
                          '$fingerNumber',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),

                  // Insignia flotante Abre / Cierra al presionar bajo
                  if (isPressed &&
                      (currentBellows == BellowsMode.push ||
                          currentBellows == BellowsMode.pull))
                    Positioned(
                      top: -13.0,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6.5,
                          vertical: 1.1,
                        ),
                        decoration: BoxDecoration(
                          color: currentBellows == BellowsMode.push
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF059669),
                          borderRadius: BorderRadius.circular(9999),
                          border: Border.all(
                            color: currentBellows == BellowsMode.push
                                ? const Color(0xFFFCA5A5)
                                : const Color(0xFF6EE7B7),
                            width: 1.1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: currentBellows == BellowsMode.push
                                  ? const Color(
                                      0xFFDC2626,
                                    ).withValues(alpha: 0.80)
                                  : const Color(
                                      0xFF059669,
                                    ).withValues(alpha: 0.80),
                              blurRadius: 14.5,
                              spreadRadius: 1,
                            ),
                          ],
                        ),
                        child: Text(
                          currentBellows == BellowsMode.push
                              ? 'CIERRA'
                              : 'ABRE',
                          style: const TextStyle(
                            fontSize: 8.7,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        }),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Controles de captura de patrón rítmico.
  ///
  /// Reemplaza al antiguo combobox de selección y al modal de listado: el
  /// botón abre el diálogo con la matriz 2×2 (bajos 7, 8, 4 y 5).
  Widget _buildRhythmControls(
    BuildContext context,
    AccordionSimulatorState state,
    AccordionSimulatorNotifier notifier,
  ) {
    final isCapturing = state.isBassCaptureActive;
    final patternCount = state.bassRhythmPatterns.length;
    final hasPatterns = state.bassRhythmPatterns.isNotEmpty;
    final isPatternPlaying =
        state.isBassMetronomeActive && state.selectedBassRhythmPattern != null;

    return Container(
      key: ValueKey('bass_rhythm_controls_$accordionNumber'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: const BoxDecoration(
        color: Color(0xFFE2E8F0),
        border: Border(
          bottom: BorderSide(color: Color(0xFFCBD5E1), width: 0.6),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.max,
        children: [
          // Botón Play homogéneo 29x29 px
          Tooltip(
            message: 'Retroceder',
            child: InkWell(
              key: ValueKey('bass_rhythm_prev_btn_$accordionNumber'),
              onTap: notifier.previousBar,
              borderRadius: BorderRadius.circular(6),
              child: Container(
                width: 29.0,
                height: 29.0,
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFCBD5E1), width: 0.8),
                ),
                child: const Center(
                  child: FaIcon(
                    FontAwesomeIcons.backwardStep,
                    size: 13,
                    color: Color(0xFF475569),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Tooltip(
            message: !hasPatterns
                ? 'Sin patrones para reproducir'
                : isPatternPlaying
                    ? 'Detener patrón de bajos'
                    : 'Reproducir patrón de bajos',
            child: InkWell(
              key: ValueKey('bass_rhythm_play_btn_$accordionNumber'),
              onTap:
                  hasPatterns ? notifier.toggleSelectedBassRhythmPlayback : null,
              borderRadius: BorderRadius.circular(6),
              child: Container(
                width: 29.0,
                height: 29.0,
                decoration: BoxDecoration(
                  color: isPatternPlaying
                      ? const Color(0xFFDCFCE7)
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: isPatternPlaying
                        ? const Color(0xFF16A34A)
                        : const Color(0xFFCBD5E1),
                    width: 0.8,
                  ),
                ),
                child: Center(
                  child: Icon(
                    isPatternPlaying
                        ? Icons.pause_circle_filled
                        : Icons.play_circle_fill,
                    size: 19,
                    color: !hasPatterns
                        ? const Color(0xFF94A3B8)
                        : isPatternPlaying
                            ? const Color(0xFF16A34A)
                            : const Color(0xFF0284C7),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Tooltip(
            message: 'Adelantar',
            child: InkWell(
              key: ValueKey('bass_rhythm_next_btn_$accordionNumber'),
              onTap: notifier.nextBar,
              borderRadius: BorderRadius.circular(6),
              child: Container(
                width: 29.0,
                height: 29.0,
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFCBD5E1), width: 0.8),
                ),
                child: const Center(
                  child: FaIcon(
                    FontAwesomeIcons.forwardStep,
                    size: 13,
                    color: Color(0xFF475569),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Tooltip(
            message: 'Detener',
            child: InkWell(
              key: ValueKey('bass_rhythm_stop_btn_$accordionNumber'),
              onTap: isPatternPlaying
                  ? notifier.toggleSelectedBassRhythmPlayback
                  : notifier.stopAudio,
              borderRadius: BorderRadius.circular(6),
              child: Container(
                width: 29.0,
                height: 29.0,
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFCBD5E1), width: 0.8),
                ),
                child: const Center(
                  child: FaIcon(
                    FontAwesomeIcons.stop,
                    size: 13,
                    color: Color(0xFF475569),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          // Botón Captura homogéneo 29x29 px
          Tooltip(
            message: isCapturing
                ? 'Capturando patrón… ($patternCount)'
                : 'Capturar patrón rítmico de bajos',
            child: InkWell(
              key: ValueKey('bass_rhythm_capture_btn_$accordionNumber'),
              onTap: () => notifier.toggleBassCapturePanel(),
              borderRadius: BorderRadius.circular(6),
              child: Container(
                width: 29.0,
                height: 29.0,
                decoration: BoxDecoration(
                  color: isCapturing
                      ? const Color(0xFFFEE2E2)
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: isCapturing
                        ? const Color(0xFFDC2626)
                        : const Color(0xFFCBD5E1),
                    width: 0.8,
                  ),
                ),
                child: Center(
                  child: Icon(
                    isCapturing
                        ? Icons.fiber_manual_record
                        : Icons.grid_view_rounded,
                    size: 17,
                    color: isCapturing
                        ? const Color(0xFFDC2626)
                        : const Color(0xFF334155),
                  ),
                ),
              ),
            ),
          ),
          if (isCapturing) ...[
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Capturando… ($patternCount)',
                key: ValueKey('bass_rhythm_capture_label_$accordionNumber'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFDC2626),
                ),
              ),
            ),
            IconButton(
              key: ValueKey('bass_rhythm_quick_stop_btn_$accordionNumber'),
              tooltip: 'Detener captura',
              onPressed: notifier.stopBassRhythmCapture,
              constraints: const BoxConstraints.tightFor(width: 26, height: 26),
              padding: EdgeInsets.zero,
              splashRadius: 13,
              icon: const Icon(
                Icons.stop_rounded,
                size: 18,
                color: Color(0xFFDC2626),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBassButtonLabel(
    String pushName,
    String pullName,
    BellowsMode bellows,
  ) {
    // Texto de las notas de los bajos en color negro para máxima nitidez y contraste.
    const noteTextColor = Color(0xFF0F172A);
    const labelShadows = [
      Shadow(color: Colors.white70, offset: Offset(0, 0.6), blurRadius: 1.5),
    ];
    if (bellows == BellowsMode.push) {
      return Text(
        pushName,
        style: const TextStyle(
          fontSize: 13.0,
          fontWeight: FontWeight.w900,
          color: noteTextColor,
          shadows: labelShadows,
        ),
      );
    }
    if (bellows == BellowsMode.pull) {
      return Text(
        pullName,
        style: const TextStyle(
          fontSize: 13.0,
          fontWeight: FontWeight.w900,
          color: noteTextColor,
          shadows: labelShadows,
        ),
      );
    }

    // Modo Both: cada mitad del botón muestra su nota respectiva.
    // Izquierda = Pull / Abre · Derecha = Push / Cierra.
    return SizedBox(
      width: _buttonSize,
      height: _buttonSize,
      child: Row(
        children: [
          Expanded(
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  pullName,
                  style: const TextStyle(
                    fontSize: 10.0,
                    fontWeight: FontWeight.w900,
                    color: noteTextColor,
                    height: 1.0,
                    shadows: labelShadows,
                  ),
                ),
              ),
            ),
          ),
          Container(
            width: 2.0,
            height: _buttonSize * 0.5,
            color: Colors.black26,
          ),
          Expanded(
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  pushName,
                  style: const TextStyle(
                    fontSize: 10.0,
                    fontWeight: FontWeight.w900,
                    color: noteTextColor,
                    height: 1.0,
                    shadows: labelShadows,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExteriorRowCheckboxes(
    AccordionSimulatorState state,
    AccordionSimulatorNotifier notifier,
  ) {
    // Altura de cada par de botones (2 botones + sus 2 separadores de 6.5 px)
    final pairHeight = (_buttonSize + 6.5) * 2;
    return Padding(
      // Alinear debajo del padding superior del tablero (8) + etiqueta Exterior (~20) + gap (6.5)
      padding: const EdgeInsets.only(top: 34.5),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: AccordionRowTarget.values.map((target) {
          final isRowSelected = state.selectedBassRowTarget == target;
          return SizedBox(
            height: pairHeight,
            child: Center(
              child: Tooltip(
                message: 'Hilera ${target.label}',
                child: InkWell(
                  key: ValueKey('bass_row_target_${target.name}_$accordionNumber'),
                  onTap: () => notifier.selectBassRowTarget(target),
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      color: isRowSelected ? const Color(0xFF059669) : Colors.white,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: isRowSelected
                            ? const Color(0xFF047857)
                            : const Color(0xFF94A3B8),
                        width: 1.3,
                      ),
                    ),
                    child: isRowSelected
                        ? const Icon(
                            Icons.check,
                            size: 11.5,
                            color: Colors.white,
                          )
                        : null,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildPatternQuickSelector(
    BuildContext context,
    AccordionSimulatorState state,
    AccordionSimulatorNotifier notifier,
  ) {
    final selectedPattern = state.selectedBassRhythmPattern;
    final patterns = state.bassRhythmPatterns;
    final label = selectedPattern != null ? selectedPattern.name : 'Elegir ritmo…';

    return PopupMenuButton<String>(
      key: ValueKey('bass_pattern_quick_selector_$accordionNumber'),
      tooltip: 'Cambiar patrón activo',
      onSelected: (val) {
        if (val == '__open_library__') {
          BassRhythmPatternLibraryDialog.show(
            context,
            accordionNumber: accordionNumber,
          );
        } else if (val == '__load_audio_base__') {
          notifier.pickAndLoadBassRhythmAudio();
        } else {
          notifier.selectBassRhythmPattern(val);
        }
      },
      itemBuilder: (context) {
        return [
          const PopupMenuItem<String>(
            value: '__load_audio_base__',
            height: 32,
            child: Row(
              children: [
                Icon(Icons.audio_file, size: 14, color: Color(0xFF0284C7)),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Cargar base rítmica (MP3/WAV)…',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
          const PopupMenuDivider(height: 4),
          ...patterns.map((p) {
            final isCurrent = p.id == state.selectedBassRhythmPatternId;
            return PopupMenuItem<String>(
              value: p.id,
              height: 32,
              child: Row(
                children: [
                  Icon(
                    isCurrent ? Icons.check_circle : Icons.circle_outlined,
                    size: 14,
                    color: isCurrent ? const Color(0xFF059669) : const Color(0xFF94A3B8),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      p.name,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: isCurrent ? FontWeight.w800 : FontWeight.normal,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
          const PopupMenuDivider(),
          PopupMenuItem<String>(
            key: ValueKey('bass_rhythm_library_btn_$accordionNumber'),
            value: '__open_library__',
            height: 34,
            child: Row(
              children: const [
                Icon(
                  Icons.library_music_outlined,
                  size: 15,
                  color: Color(0xFF0284C7),
                ),
                SizedBox(width: 6),
                Text(
                  'Biblioteca de patrones…',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0284C7),
                  ),
                ),
              ],
            ),
          ),
        ];
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 110),
            child: Text(
              label,
              key: ValueKey('bass_rhythm_quick_label_$accordionNumber'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 9.0,
                fontWeight: FontWeight.w700,
                color: Color(0xFF1E293B),
              ),
            ),
          ),
          const Icon(
            Icons.arrow_drop_down,
            size: 14,
            color: Color(0xFF64748B),
          ),
        ],
      ),
    );
  }

}
