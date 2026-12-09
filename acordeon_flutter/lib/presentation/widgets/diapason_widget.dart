import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/constants/enums.dart';
import '../../domain/models/accordion_data.dart';
import '../../domain/models/tuning.dart';
import '../../domain/theory/chord_catalog.dart';
import '../../domain/theory/second_voice_engine.dart';
import '../controllers/accordion_controller.dart';
import 'active_chord_banner_widget.dart';
import 'voicing_carousel_dialog.dart';
import 'diapason_button_widget.dart';
import 'tuning_picker_dialog.dart';

class DiapasonWidget extends ConsumerWidget {
  static const double _buttonSize = 50.0;

  final int accordionNumber;
  final String title;
  final TuningDefinition currentTuning;
  final ValueChanged<TuningDefinition?> onTuningChanged;

  const DiapasonWidget({
    super.key,
    this.accordionNumber = 1,
    this.title = 'Diapasón Principal',
    required this.currentTuning,
    required this.onTuningChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isPrimary = accordionNumber == 1;
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final trebleData = ref.watch(
      accordionSimulatorProvider.select(
        (s) => isPrimary ? s.trebleData1 : s.trebleData2,
      ),
    );
    final isMirror = ref.watch(
      accordionSimulatorProvider.select(
        (s) => isPrimary ? s.mirror1 : s.mirror2,
      ),
    );
    final bellowsMode = ref.watch(
      accordionSimulatorProvider.select(
        (s) => isPrimary ? s.bellows1 : s.bellows2,
      ),
    );
    final onBellowsChanged = isPrimary
        ? notifier.setBellows1
        : notifier.setBellows2;
    final onToggleMirror = isPrimary
        ? notifier.toggleMirror1
        : notifier.toggleMirror2;
    final isFixed = ref.watch(
      accordionSimulatorProvider.select(
        (s) => s.isFreeChordFixedFor(accordionNumber),
      ),
    );
    void onToggleFixed() =>
        notifier.toggleFreeChordFixed(accordionNumber: accordionNumber);
    final isNoteOnly = ref.watch(noteOnlyModeProvider);

    // Selector memoizado para no recalcular acordes en cada frame ni provocar rebuilds innecesarios
    final activeChordPitchClasses = ref.watch(
      activeChordPitchClassesProvider(accordionNumber),
    );

    final isFreeChordBeingEdited = ref.watch(
      accordionSimulatorProvider.select(
        (s) => s.freeChordFor(accordionNumber).isBeingEdited,
      ),
    );
    final isClearSynced = ref.watch(
      accordionSimulatorProvider.select((s) => s.isClearSynced),
    );
    // Acorde activo en el Compás (seleccionado o reproduciéndose). El A2 en
    // modo Independencia no hereda nada del Compás de A1.
    final compasChord = ref.watch(
      accordionSimulatorProvider.select(
        (s) => s.compasChordFor(accordionNumber),
      ),
    );
    final rowList = [
      _RowDef(
        rowKey: 'row3',
        title: 'Hilera 3\nAdentro',
        buttons: trebleData['row3'] ?? [],
        topOffset: 31.0,
      ),
      _RowDef(
        rowKey: 'row2',
        title: 'Hilera 2\nMedio',
        buttons: trebleData['row2'] ?? [],
        topOffset: 0.0,
      ),
      _RowDef(
        rowKey: 'row1',
        title: 'Hilera 1\nAfuera',
        buttons: trebleData['row1'] ?? [],
        topOffset: 31.0,
      ),
    ];

    final effectiveRows = isMirror ? rowList.reversed.toList() : rowList;

    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topCenter,
      children: [
        // Contenedor principal del Diapasón
        Container(
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.fromLTRB(8, 16, 8, 10),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF334155), Color(0xFF1E293B)],
            ),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 25,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onSecondaryTap: () {
              final s = ref.read(accordionSimulatorProvider);
              final fc = s.freeChordFor(accordionNumber);
              final chordLabel = s.sustainedVisualChord.isNotEmpty
                  ? s.sustainedVisualChord
                  : (fc.root >= 0
                        ? '${ChordCatalog.latinRootNames[fc.root]}${fc.type == 'maj' ? '' : ' ${fc.type}'}'
                        : '');
              if (chordLabel.isEmpty) return;
              double panelLeft = VoicingCarouselDialog.savedLeft ?? 24;
              double panelTop = VoicingCarouselDialog.savedTop ?? 64;
              late OverlayEntry entry;
              entry = OverlayEntry(
                builder: (ctx) => StatefulBuilder(
                  builder: (ctx, setOverlayState) => Positioned(
                    top: panelTop,
                    left: panelLeft,
                    child: VoicingCarouselDialog(
                      accordionNumber: accordionNumber,
                      chordSymbol: chordLabel,
                      onClose: () => entry.remove(),
                      onDragDelta: (delta) {
                        setOverlayState(() {
                          panelTop = (panelTop + delta.dy).clamp(0.0, 900.0);
                          panelLeft =
                              (panelLeft + delta.dx).clamp(0.0, 1400.0);
                          VoicingCarouselDialog.savedTop = panelTop;
                          VoicingCarouselDialog.savedLeft = panelLeft;
                        });
                      },
                    ),
                  ),
                ),
              );
              Overlay.of(context).insert(entry);
            },
            child: IntrinsicWidth(
            child: Stack(
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ── Barra unificada: Fuelle (Ambos / Abrir / Cerrar) + Intercambiar Hileras ──
                    Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: const Color(0xFF334155),
                            width: 1.0,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x33000000),
                              blurRadius: 4,
                              offset: Offset(0, 1.5),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            // ⇄ Ambos
                            _BellowsBtn(
                              icon: FontAwesomeIcons.arrowsLeftRight,
                              mode: BellowsMode.both,
                              current: bellowsMode,
                              activeColor: const Color(0xFFEAB308),
                              onTap: onBellowsChanged,
                              tooltip: 'Ambos (Abrir y Cerrar)',
                            ),
                            const SizedBox(width: 3),

                            // ← Abre / Pull
                            _BellowsBtn(
                              icon: FontAwesomeIcons.arrowLeft,
                              mode: BellowsMode.pull,
                              current: bellowsMode,
                              activeColor: const Color(0xFF16A34A),
                              onTap: onBellowsChanged,
                              tooltip: 'Abre (Pull)',
                            ),
                            const SizedBox(width: 3),

                            // → Cierra / Push
                            _BellowsBtn(
                              icon: FontAwesomeIcons.arrowRight,
                              mode: BellowsMode.push,
                              current: bellowsMode,
                              activeColor: const Color(0xFFEF4444),
                              onTap: onBellowsChanged,
                              tooltip: 'Cierra (Push)',
                            ),

                            // Separador vertical sutil
                            Container(
                              width: 1,
                              height: 18,
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              color: const Color(0xFF334155),
                            ),

                            // ⇄ Intercambiar Hileras
                            _BarActionBtn(
                              icon: FontAwesomeIcons.arrowsRotate,
                              isActive: isMirror,
                              activeColor: const Color(0xFF16A34A),
                              onTap: onToggleMirror,
                              tooltip: 'Intercambiar hileras',
                            ),
                            const SizedBox(width: 3),
                            // Limpiar diapasón
                            _BarActionBtn(
                              icon: FontAwesomeIcons.broom,
                              isActive: false,
                              activeColor: const Color(0xFFDC2626),
                              onTap: notifier.clearDiapason,
                              tooltip: isClearSynced
                                  ? 'Limpiar diapasón y compás (sincronizado)'
                                  : 'Limpiar diapasón (independiente)',
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),

                    // Reserva el espacio original sin dejar que la etiqueta defina el ancho.
                    const SizedBox(height: 30),
                    const SizedBox(height: 10),

                    // ── Hileras de botones + volumen vertical al borde derecho ──
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: effectiveRows.map((rDef) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                              ),
                              child: _buildRow(
                                context: context,
                                ref: ref,
                                buttons: rDef.buttons,
                                topOffset: rDef.topOffset,
                                activeChordPitchClasses:
                                    activeChordPitchClasses,
                                compasChord: compasChord,
                                isFreeChordBeingEdited: isFreeChordBeingEdited,
                                isNoteOnly: isNoteOnly,
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(width: 4),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _VerticalVolumeControl(
                              volume: ref.watch(
                                accordionSimulatorProvider.select(
                                  (s) => isPrimary ? s.volume1 : s.volume2,
                                ),
                              ),
                              isMuted: ref.watch(
                                accordionSimulatorProvider.select(
                                  (s) => isPrimary ? s.isMuted1 : s.isMuted2,
                                ),
                              ),
                              onVolumeChanged: isPrimary
                                  ? notifier.setVolume1
                                  : notifier.setVolume2,
                              onToggleMute: isPrimary
                                  ? notifier.toggleMute1
                                  : notifier.toggleMute2,
                            ),
                            const SizedBox(height: 8),
                            _VerticalVoicingControl(
                              accordionNumber: accordionNumber,
                            ),
                            const SizedBox(height: 6),
                            // Fijar: pin compacto debajo del indicador de voicings.
                            _FixedChordPinButton(
                              key: ValueKey(
                                accordionNumber == 1
                                    ? 'free_chord_fixed_checkbox'
                                    : 'free_chord_fixed_checkbox_2',
                              ),
                              isActive: isFixed,
                              onTap: onToggleFixed,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
                Positioned(
                  top: 35,
                  left: 0,
                  right: 0,
                  child: KeyedSubtree(
                    key: ValueKey('diapason_chord_info_$accordionNumber'),
                    child: ActiveChordBannerWidget(
                      accordionNumber: accordionNumber,
                      showStructureSelector: true,
                      labelKey: ValueKey('diapason_chord_label_$accordionNumber'),
                    ),
                  ),
                ),
              ],
            ),
          ),
          ),
        ),

        // ── Botón de Tonalidad: ocupa el ancho del diapasón, fondo blanco y texto negro ──
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Material(
            color: Colors.transparent,
            child: Tooltip(
              message: 'Seleccionar acordeón / tonalidad',
              child: InkWell(
                key: ValueKey('diapason_tuning_btn_$accordionNumber'),
                onTap: () => showTuningPickerDialog(
                  context: context,
                  currentTuning: currentTuning,
                  onTuningChanged: onTuningChanged,
                ),
                borderRadius: BorderRadius.circular(6),
                child: Ink(
                  height: 24,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFF94A3B8), width: 1.2),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x55000000),
                        blurRadius: 5,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        currentTuning.name,
                        key: ValueKey('diapason_tuning_pill_$accordionNumber'),
                        style: const TextStyle(
                          // +5% respecto de 11.0 (tamaño anterior)
                          fontSize: 11.55,
                          fontWeight: FontWeight.w900,
                          color: Colors.black,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRow({
    required BuildContext context,
    required WidgetRef ref,
    required List<TrebleButtonModel> buttons,
    required double topOffset,
    required Set<int> activeChordPitchClasses,
    required String compasChord,
    required bool isFreeChordBeingEdited,
    required bool isNoteOnly,
  }) {
    final isSecondVoiceActive = ref.watch(
      accordionSimulatorProvider.select((s) => s.isSecondVoiceActive),
    );
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final isPrimary = accordionNumber == 1;
    final currentTuning = ref.watch(
      accordionSimulatorProvider.select(
        (s) => isPrimary ? s.tuning1 : s.tuning2,
      ),
    );
    final currentBellows = ref.watch(
      accordionSimulatorProvider.select(
        (s) => isPrimary ? s.bellows1 : s.bellows2,
      ),
    );
    final activeButtons = ref.watch(
      accordionSimulatorProvider.select((s) => s.activeButtons),
    );
    final detectorSelectedButtons = ref.watch(
      accordionSimulatorProvider.select((s) => s.detectorSelectedButtons),
    );
    final notation = ref.watch(
      accordionSimulatorProvider.select((s) => s.notation),
    );
    final detectorMode = ref.watch(
      accordionSimulatorProvider.select((s) => s.detectorMode),
    );
    final freeChordOctave = ref.watch(
      accordionSimulatorProvider.select(
        (s) => s.freeChordFor(accordionNumber).octave,
      ),
    );
    final isFreeChordFixed = ref.watch(
      accordionSimulatorProvider.select(
        (s) => s.isFreeChordFixedFor(accordionNumber),
      ),
    );
    final isNoteOnly = ref.watch(noteOnlyModeProvider);
    final isPlayingScale = ref.watch(
      accordionSimulatorProvider.select((s) => s.isPlayingScale),
    );
    final activeCompasVoicing = ref.watch(
      activeCompasVoicingProvider(accordionNumber),
    );
    final secondVoiceResolutions = (accordionNumber == 2 && isSecondVoiceActive)
        ? ref.watch(secondVoiceResolutionsProvider)
        : const <SecondVoiceResolution>[];
    final useSecondVoiceTarget =
        accordionNumber == 2 &&
        isSecondVoiceActive &&
        secondVoiceResolutions.isNotEmpty;
    // El voicing filtra posiciones; cuando el usuario elige una octava
    // concreta, el resaltado debe cubrir TODAS las posiciones de esa octava
    // (la octava es la fuente de verdad del resaltado, no el voicing).
    final hasOctaveFilter =
        freeChordOctave == '3' ||
        freeChordOctave == '4' ||
        freeChordOctave == '5';
    final useCompasVoicing = !useSecondVoiceTarget &&
        !detectorMode &&
        !isPlayingScale &&
        !hasOctaveFilter &&
        activeCompasVoicing != null;

    var chordArrowAssigned = false;

    final freeChordType = ref.watch(
      accordionSimulatorProvider.select(
        (s) => s.freeChordFor(accordionNumber).type,
      ),
    );
    final freeChordRoot = ref.watch(
      accordionSimulatorProvider.select(
        (s) => s.freeChordFor(accordionNumber).root,
      ),
    );
    final freeChordFourth = ref.watch(
      accordionSimulatorProvider.select(
        (s) => s.freeChordFor(accordionNumber).fourth,
      ),
    );
    final freeChordBass = ref.watch(
      accordionSimulatorProvider.select(
        (s) => s.freeChordFor(accordionNumber).bass,
      ),
    );

    // Modo Solo Nota: resalta únicamente la tónica en la octava más grave.
    // {P}: la fila no tiene acorde propio (extensión, detector, 2da voz, Tras
    // ni acorde del Compás) y el modo Solo Nota está activo.
    // {Q}: como máximo un botón (la tónica grave) queda teñido.
    final noteOnlyPreview = isNoteOnly &&
        !detectorMode &&
        !isPlayingScale &&
        freeChordRoot >= 0 &&
        freeChordType.isEmpty &&
        freeChordFourth.isEmpty &&
        freeChordBass.isEmpty &&
        compasChord.isEmpty &&
        secondVoiceResolutions.isEmpty &&
        detectorSelectedButtons.isEmpty;
    final noteOnlyButton = noteOnlyPreview
        ? notifier.noteOnlyPreviewButton(
            accordionNumber: accordionNumber,
            noteOnlyPreview: true,
          )
        : null;
    // `noteOnlyButton` incluye el MIDI como sufijo (`<id>_<midi>`); el id es
    // único por botón, así se resalta exactamente una posición.
    final noteOnlyButtonId = (noteOnlyButton?.lastIndexOf('_') ?? -1) > 0
        ? noteOnlyButton!.substring(0, noteOnlyButton.lastIndexOf('_'))
        : null;
    // Fuelle que produce la tónica en el botón resaltado: cuando el botón
    // contiene la tónica en una sola dirección, el cuerpo se enfrenta a esa
    // dirección para que la nota teñida sea la de la octava grave elegida
    // (evita que la tinta marque la otra nota del mismo botón).
    final noteOnlyBellows = noteOnlyPreview && noteOnlyButton != null
        ? () {
            final midi = int.parse(noteOnlyButton.split('_').last);
            for (final b in buttons) {
              if (b.id != noteOnlyButtonId) continue;
              if (b.pull == midi && b.push != midi) return BellowsMode.pull;
              if (b.push == midi && b.pull != midi) return BellowsMode.push;
            }
            return BellowsMode.both;
          }()
        : BellowsMode.both;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (topOffset > 0) SizedBox(height: topOffset),
        // Resalta todas las posiciones de cada nota del acorde en el fuelle activo.
        ...buttons.map((btn) {
          final isPressedRaw =
              activeButtons.contains('a${accordionNumber}_${btn.id}') ||
              activeButtons.contains(btn.id);
          final isPressed = !isPlayingScale && isPressedRaw;
          final isDetector = detectorSelectedButtons.contains(btn.id);
          final midiToPlay = currentBellows == BellowsMode.pull
              ? btn.pull
              : btn.push;

          // `btn.pull`/`btn.push` ya incluyen la transposición de la afinación.
          // Indica si esta instancia exacta (clase de altura + octava) pertenece
          // al acorde. Si la octava elegida no existe en el diapasón, NO se debe
          // resaltar nada de esa clase de altura (evita teñir todas las octavas).
          bool matchesOctave(int midi) {
            if (!isFreeChordFixed &&
                !isFreeChordBeingEdited &&
                compasChord.isNotEmpty) {
              return true;
            }
            if (freeChordOctave == 'all' || freeChordOctave.isEmpty) {
              return true;
            }
            // Octava 3: 48 a 59, Octava 4: 60 a 71, Octava 5: 72 a 83
            final oct = (midi / 12).floor() - 1;
            return '$oct' == freeChordOctave;
          }

          // {Q} Solo Nota: solo se tiñe el botón de la tónica grave, y solo en
          // la dirección del fuelle que produce esa nota.
          final noteOnlyTint = noteOnlyPreview && noteOnlyButtonId == btn.id;
          final noteOnlyPull = noteOnlyTint &&
              (noteOnlyBellows == BellowsMode.pull ||
                  noteOnlyBellows == BellowsMode.both) &&
              noteOnlyButton!.endsWith('_${btn.pull}');
          final noteOnlyPush = noteOnlyTint &&
              (noteOnlyBellows == BellowsMode.push ||
                  noteOnlyBellows == BellowsMode.both) &&
              noteOnlyButton!.endsWith('_${btn.push}');

          // Durante la escala: el botón activo solo se resalta (cuerpo blanco +
          // aro verde/rojo como un acorde), sin agrandarlo ni pintar el texto
          // con glow. Ese efecto lo produce `isPressed`, que aquí queda en false.
          final scaleActive = isPlayingScale && isPressedRaw;
          final isChordPull = isPlayingScale
              ? scaleActive
              : (noteOnlyPreview
                  ? noteOnlyPull
                  : (useSecondVoiceTarget
                      ? secondVoiceResolutions.any(
                          (r) =>
                              r.targetBellows == BellowsMode.pull &&
                              r.targetButton.id == btn.id,
                        )
                      : (useCompasVoicing
                          ? (activeCompasVoicing.bellows == BellowsMode.pull &&
                              activeCompasVoicing.buttonIds.contains(btn.id) &&
                              matchesOctave(btn.pull) &&
                              matchesOctave(btn.push))
                          : (activeChordPitchClasses.contains(btn.pull % 12) &&
                              matchesOctave(btn.pull)))));
          final isChordPush = isPlayingScale
              ? scaleActive
              : (noteOnlyPreview
                  ? noteOnlyPush
                  : (useSecondVoiceTarget
                      ? secondVoiceResolutions.any(
                          (r) =>
                              r.targetBellows == BellowsMode.push &&
                              r.targetButton.id == btn.id,
                        )
                      : (useCompasVoicing
                          ? (activeCompasVoicing.bellows == BellowsMode.push &&
                              activeCompasVoicing.buttonIds.contains(btn.id) &&
                              matchesOctave(btn.pull) &&
                              matchesOctave(btn.push))
                          : (activeChordPitchClasses.contains(btn.push % 12) &&
                              matchesOctave(btn.push)))));

          final isChordActiveInCurrentBellows =
              (currentBellows == BellowsMode.pull && isChordPull) ||
              (currentBellows == BellowsMode.push && isChordPush) ||
              (currentBellows == BellowsMode.both &&
                  (isChordPull || isChordPush));
          final isChordArrow =
              isChordActiveInCurrentBellows && !chordArrowAssigned;
          if (isChordArrow) {
            chordArrowAssigned = true;
          }

          return Padding(
            padding: const EdgeInsets.only(bottom: 8.0),
            child: DiapasonButtonWidget(
              btnIndex: btn.btnIndex,
              pushMidi: btn.push,
              pullMidi: btn.pull,
              isPressed: isPressed,
              isDetectorSelected: isDetector,
              isChordPull: isChordPull,
              isChordPush: isChordPush,
              showGloss: false,
              hasActiveChord: activeChordPitchClasses.isNotEmpty,
              showBellowsArrow: !isPlayingScale && (isPressed || isDetector || isChordArrow),
              bellowsMode: currentBellows,
              notation: notation,
              tuningOffset: currentTuning.offset,
              size: _buttonSize,
              onPointerDown: () {
                if (detectorMode) {
                  notifier.toggleDetectorButton(btn.id, midiToPlay);
                } else {
                  notifier.pressButton(
                    btn.id,
                    midiToPlay,
                    accordionNumber: accordionNumber,
                  );
                }
              },
              onPointerUp: () {
                if (!detectorMode) {
                  notifier.releaseButton(
                    btn.id,
                    midiToPlay,
                    accordionNumber: accordionNumber,
                  );
                }
              },
            ),
          );
        }),
      ],
    );
  }
}

// ─── Botones de la barra unificada de fuelle y control ──────────────────────

/// Pin compacto del botón "Fijar" (movido del Compás al diapasón).
///
/// Tripla de Hoare:
/// - {P}: `isActive` refleja `state.isFreeChordFixedFor(accordionNumber)`.
/// - {C}: un toque llama a `toggleFreeChordFixed`.
/// - {Q}: visualmente gris cuando está desactivado y rojo cuando está activo,
///   sin texto (solo el pin) y con tamaño menor que los demás botones de la barra.
class _FixedChordPinButton extends StatelessWidget {
  static const Color activeRed = Color(0xFFDC2626);
  static const double size = 20.0;
  final bool isActive;
  final VoidCallback onTap;

  const _FixedChordPinButton({
    super.key,
    required this.isActive,
    required this.onTap,
  });

  Color get foregroundColor =>
      isActive ? activeRed : const Color(0xFF94A3B8); // gris

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: isActive
          ? 'Fijo activo: el acorde se sigue reproduciendo'
          : 'Activar Fijo: mantiene el acorde reproduciéndose',
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 80),
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isActive
                ? activeRed.withValues(alpha: 0.16)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: isActive ? activeRed : const Color(0xFF475569),
              width: isActive ? 0.9 : 0.6,
            ),
          ),
          child: FaIcon(
            FontAwesomeIcons.thumbtack,
            size: 10,
            color: foregroundColor,
          ),
        ),
      ),
    );
  }
}

class _BellowsBtn extends StatelessWidget {
  final FaIconData icon;
  final BellowsMode mode;
  final BellowsMode current;
  final Color activeColor;
  final ValueChanged<BellowsMode> onTap;
  final String tooltip;

  const _BellowsBtn({
    required this.icon,
    required this.mode,
    required this.current,
    required this.activeColor,
    required this.onTap,
    required this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final isActive = current == mode;
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: () => onTap(mode),
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 80),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5.5),
          decoration: BoxDecoration(
            color: isActive ? activeColor : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: FaIcon(
            icon,
            size: 12,
            color: isActive
                ? (activeColor.computeLuminance() > 0.45
                      ? const Color(0xFF0F172A)
                      : Colors.white)
                : const Color(0xFF94A3B8),
          ),
        ),
      ),
    );
  }
}

class _BarActionBtn extends StatelessWidget {
  final FaIconData icon;
  final bool isActive;
  final Color activeColor;
  final VoidCallback onTap;
  final String tooltip;

  const _BarActionBtn({
    required this.icon,
    required this.isActive,
    required this.activeColor,
    required this.onTap,
    required this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 80),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5.5),
          decoration: BoxDecoration(
            color: isActive ? activeColor : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: FaIcon(
            icon,
            size: 11,
            color: isActive ? Colors.white : const Color(0xFF94A3B8),
          ),
        ),
      ),
    );
  }
}

class _VerticalVolumeControl extends StatelessWidget {
  final double volume;
  final bool isMuted;
  final ValueChanged<double> onVolumeChanged;
  final VoidCallback onToggleMute;

  const _VerticalVolumeControl({
    required this.volume,
    required this.isMuted,
    required this.onVolumeChanged,
    required this.onToggleMute,
  });

  @override
  Widget build(BuildContext context) {
    final effective = isMuted ? 0.0 : volume;

    return Container(
      width: 30,
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.zero,
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${(effective * 100).toInt()}%',
            style: const TextStyle(
              fontSize: 7.5,
              fontWeight: FontWeight.w800,
              color: Colors.white70,
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: 20,
            height: 150,
            child: RotatedBox(
              // 270°: 100% arriba y 0% abajo, como un fader vertical.
              quarterTurns: 3,
              child: SliderTheme(
                data: SliderThemeData(
                  trackHeight: 3,
                  trackShape: const RectangularSliderTrackShape(),
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 5,
                  ),
                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 9),
                  activeTrackColor: const Color(0xFF38BDF8),
                  inactiveTrackColor: Colors.white24,
                  thumbColor: const Color(0xFF38BDF8),
                ),
                child: Slider(
                  value: effective,
                  min: 0.0,
                  max: 1.0,
                  onChanged: (value) {
                    if (isMuted) onToggleMute();
                    onVolumeChanged(value);
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Tooltip(
            message: isMuted ? 'Activar sonido' : 'Silenciar',
            child: InkWell(
              onTap: onToggleMute,
              borderRadius: BorderRadius.zero,
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: FaIcon(
                  isMuted
                      ? FontAwesomeIcons.volumeXmark
                      : FontAwesomeIcons.volumeHigh,
                  size: 10,
                  color: isMuted ? const Color(0xFFF87171) : Colors.white70,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Control vertical de posiciones / voicings ubicado debajo del volumen del diapasón.
class _VerticalVoicingControl extends ConsumerWidget {
  final int accordionNumber;

  const _VerticalVoicingControl({required this.accordionNumber});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(accordionSimulatorProvider);
    final voicings = ref.watch(compasVoicingsProvider(accordionNumber));
    final isActive = !state.detectorMode &&
        !state.isPlayingScale &&
        voicings.isNotEmpty;
    final canStep = isActive && voicings.length > 1;
    final currentVoicingPos = isActive
        ? (state.compasVoicingIndexFor(accordionNumber) % voicings.length) + 1
        : 0;
    final notifier = ref.read(accordionSimulatorProvider.notifier);

    return Container(
      width: 30,
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: isActive ? 0.08 : 0.03),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: Colors.white.withValues(alpha: isActive ? 0.18 : 0.08),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Tooltip(
            message: canStep
                ? 'Subir posición hacia la parte superior (1ª octava)'
                : 'Sin posiciones disponibles',
            child: InkWell(
              key: ValueKey('prev_voicing_btn_$accordionNumber'),
              onTap: canStep
                  ? () => notifier.previousCompasVoicing(
                      voicings.length,
                      accordionNumber: accordionNumber,
                    )
                  : null,
              borderRadius: BorderRadius.circular(4),
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: canStep
                      ? const Color(0xFF0284C7).withValues(alpha: 0.25)
                      : Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: canStep
                        ? const Color(0xFF38BDF8).withValues(alpha: 0.6)
                        : Colors.white.withValues(alpha: 0.10),
                  ),
                ),
                child: Center(
                  child: FaIcon(
                    FontAwesomeIcons.arrowUp,
                    size: 11,
                    color: canStep
                        ? const Color(0xFF38BDF8)
                        : Colors.white24,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                isActive ? '$currentVoicingPos/${voicings.length}' : '-/-',
                key: ValueKey('voicing_counter_$accordionNumber'),
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w900,
                  color: isActive ? Colors.white : Colors.white38,
                ),
              ),
            ),
          ),
          Tooltip(
            message: canStep
                ? 'Bajar posición hacia la parte inferior del diapasón'
                : 'Sin posiciones disponibles',
            child: InkWell(
              key: ValueKey('next_voicing_btn_$accordionNumber'),
              onTap: canStep
                  ? () => notifier.nextCompasVoicing(
                      voicings.length,
                      accordionNumber: accordionNumber,
                    )
                  : null,
              borderRadius: BorderRadius.circular(4),
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: canStep
                      ? const Color(0xFF0284C7).withValues(alpha: 0.25)
                      : Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: canStep
                        ? const Color(0xFF38BDF8).withValues(alpha: 0.6)
                        : Colors.white.withValues(alpha: 0.10),
                  ),
                ),
                child: Center(
                  child: FaIcon(
                    FontAwesomeIcons.arrowDown,
                    size: 11,
                    color: canStep
                        ? const Color(0xFF38BDF8)
                        : Colors.white24,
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

class _RowDef {
  final String rowKey;
  final String title;
  final List<TrebleButtonModel> buttons;
  final double topOffset;

  const _RowDef({
    required this.rowKey,
    required this.title,
    required this.buttons,
    required this.topOffset,
  });
}
