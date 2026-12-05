import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/constants/enums.dart';
import '../../core/theme/app_palette.dart';
import '../../domain/theory/chord_catalog.dart';
import '../controllers/accordion_controller.dart';

class _ScaleDef {
  final String id;
  final String name;
  final String formula;
  final List<int> intervals;
  final String accordionTip;

  const _ScaleDef({
    required this.id,
    required this.name,
    required this.formula,
    required this.intervals,
    required this.accordionTip,
  });
}

class _ChordFormulaDef {
  final String name;
  final String symbolSuffix;
  final String formula;
  final List<int> semitones;

  const _ChordFormulaDef({
    required this.name,
    required this.symbolSuffix,
    required this.formula,
    required this.semitones,
  });
}

class ScaleTheoryModalDialog extends ConsumerStatefulWidget {
  const ScaleTheoryModalDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const ScaleTheoryModalDialog(),
    );
  }

  @override
  ConsumerState<ScaleTheoryModalDialog> createState() =>
      _ScaleTheoryModalDialogState();
}

class _ScaleTheoryModalDialogState
    extends ConsumerState<ScaleTheoryModalDialog> {
  static const List<_ScaleDef> _scales = [
    _ScaleDef(
      id: 'major',
      name: 'Mayor (Jónica)',
      formula: 'T - T - S - T - T - T - S',
      intervals: [0, 2, 4, 5, 7, 9, 11],
      accordionTip:
          'Escala base de cada hilera del acordeón diatónico (Afuera, Medio, Adentro).',
    ),
    _ScaleDef(
      id: 'natural_minor',
      name: 'Menor Natural (Eólica)',
      formula: 'T - S - T - T - S - T - T',
      intervals: [0, 2, 3, 5, 7, 8, 10],
      accordionTip:
          'Relativa menor (VI grado). Muy usada en vallenato clásico y paseos nostálgicos.',
    ),
    _ScaleDef(
      id: 'harmonic_minor',
      name: 'Menor Armónica',
      formula: 'T - S - T - T - S - 1½T - S',
      intervals: [0, 2, 3, 5, 7, 8, 11],
      accordionTip:
          'Eleva el VII grado para crear dominante V7 que resuelve con fuerza a Im.',
    ),
    _ScaleDef(
      id: 'melodic_minor',
      name: 'Menor Melódica',
      formula: 'T - S - T - T - T - T - S',
      intervals: [0, 2, 3, 5, 7, 9, 11],
      accordionTip:
          'Suaviza la segunda aumentada de la menor armónica en pasajes melódicos ascendentes.',
    ),
    _ScaleDef(
      id: 'dorian',
      name: 'Modo Dórico',
      formula: 'T - S - T - T - T - S - T',
      intervals: [0, 2, 3, 5, 7, 9, 10],
      accordionTip:
          'Menor con 6ta mayor. Ideal para improvisar sobre progresiones Im - IV7.',
    ),
    _ScaleDef(
      id: 'phrygian',
      name: 'Modo Frigio',
      formula: 'S - T - T - T - S - T - T',
      intervals: [0, 1, 3, 5, 7, 8, 10],
      accordionTip:
          'Color flamenco/español por su b2. Se logra cruzando notas abriendo fuelle.',
    ),
    _ScaleDef(
      id: 'lydian',
      name: 'Modo Lidio',
      formula: 'T - T - T - S - T - T - S',
      intervals: [0, 2, 4, 6, 7, 9, 11],
      accordionTip:
          'Mayor con #4 brillante. Excelente para intros suspendidas y finales abiertos.',
    ),
    _ScaleDef(
      id: 'mixolydian',
      name: 'Modo Mixolidio',
      formula: 'T - T - S - T - T - S - T',
      intervals: [0, 2, 4, 5, 7, 9, 10],
      accordionTip:
          'Escala dominante (b7). Esencial en puya, merengue y son sobre acordes V7.',
    ),
    _ScaleDef(
      id: 'locrian',
      name: 'Modo Locrio',
      formula: 'S - T - T - S - T - T - T',
      intervals: [0, 1, 3, 5, 6, 8, 10],
      accordionTip:
          'Modo semidisminuido (b2, b5, b7). Útil sobre el VIIø7 antes de resolver a I.',
    ),
    _ScaleDef(
      id: 'pentatonic_major',
      name: 'Pentatónica Mayor',
      formula: '1 - 2 - 3 - 5 - 6',
      intervals: [0, 2, 4, 7, 9],
      accordionTip:
          'Sin semitonos; frases limpias y cantables abriendo o cerrando fuelle.',
    ),
    _ScaleDef(
      id: 'pentatonic_minor',
      name: 'Pentatónica Menor',
      formula: '1 - b3 - 4 - 5 - b7',
      intervals: [0, 3, 5, 7, 10],
      accordionTip:
          'Base melódica universal para solos expresivos en tonalidad menor.',
    ),
    _ScaleDef(
      id: 'blues',
      name: 'Escala Blues',
      formula: '1 - b3 - 4 - b5 - 5 - b7',
      intervals: [0, 3, 5, 6, 7, 10],
      accordionTip:
          'Añade la nota blues (b5) para apoyaturas y arrastres característicos.',
    ),
  ];

  static const List<_ChordFormulaDef> _chordFormulas = [
    _ChordFormulaDef(
      name: 'Major',
      symbolSuffix: '',
      formula: '1, 3, 5',
      semitones: [0, 4, 7],
    ),
    _ChordFormulaDef(
      name: 'Minor',
      symbolSuffix: 'm',
      formula: '1, b3, 5',
      semitones: [0, 3, 7],
    ),
    _ChordFormulaDef(
      name: 'Augmented',
      symbolSuffix: 'aug',
      formula: '1, 3, #5',
      semitones: [0, 4, 8],
    ),
    _ChordFormulaDef(
      name: 'Diminished',
      symbolSuffix: 'dim',
      formula: '1, b3, b5',
      semitones: [0, 3, 6],
    ),
    _ChordFormulaDef(
      name: 'Major 7',
      symbolSuffix: 'maj7',
      formula: '1, 3, 5, 7',
      semitones: [0, 4, 7, 11],
    ),
    _ChordFormulaDef(
      name: 'Minor 7',
      symbolSuffix: 'm7',
      formula: '1, b3, 5, b7',
      semitones: [0, 3, 7, 10],
    ),
    _ChordFormulaDef(
      name: 'Dominant 7',
      symbolSuffix: '7',
      formula: '1, 3, 5, b7',
      semitones: [0, 4, 7, 10],
    ),
    _ChordFormulaDef(
      name: 'Augmented 7',
      symbolSuffix: 'aug7',
      formula: '1, 3, #5, b7',
      semitones: [0, 4, 8, 10],
    ),
    _ChordFormulaDef(
      name: 'Dominant 7 b5',
      symbolSuffix: '7b5',
      formula: '1, 3, b5, b7',
      semitones: [0, 4, 6, 10],
    ),
    _ChordFormulaDef(
      name: 'Minor (Major 7)',
      symbolSuffix: 'm(maj7)',
      formula: '1, b3, 5, 7',
      semitones: [0, 3, 7, 11],
    ),
    _ChordFormulaDef(
      name: 'Half Diminished',
      symbolSuffix: 'm7b5',
      formula: '1, b3, b5, b7',
      semitones: [0, 3, 6, 10],
    ),
    _ChordFormulaDef(
      name: 'Diminished 7',
      symbolSuffix: 'dim7',
      formula: '1, b3, b5, bb7',
      semitones: [0, 3, 6, 9],
    ),
  ];

  /// Orden del Círculo de Quintas/Cuartas (sentido horario: C, G, D, A, E, B, Gb/F#, Db, Ab, Eb, Bb, F)
  static const List<int> _circleOrderPcs = [0, 7, 2, 9, 4, 11, 6, 1, 8, 3, 10, 5];

  late int _selectedRootPc;
  String _selectedScaleId = 'major';

  @override
  void initState() {
    super.initState();
    _selectedRootPc = ref.read(accordionSimulatorProvider).freeChordRoot % 12;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(accordionSimulatorProvider);
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final palette = context.palette;
    final isLatin = state.notation != NotationMode.alemana;
    final names =
        isLatin ? ChordCatalog.latinRootNames : ChordCatalog.germanRootNames;

    final activeScale = _scales.firstWhere(
      (s) => s.id == _selectedScaleId,
      orElse: () => _scales.first,
    );

    return Dialog(
      backgroundColor: palette.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820, maxHeight: 620),
        child: DefaultTabController(
          length: 4,
          child: Column(
            children: [
              // Cabecera
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
                decoration: BoxDecoration(
                  color: palette.surfaceMuted,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(14),
                  ),
                  border: Border(
                    bottom: BorderSide(color: palette.borderSubtle),
                  ),
                ),
                child: Row(
                  children: [
                    FaIcon(
                      FontAwesomeIcons.graduationCap,
                      size: 16,
                      color: palette.tintBlueText,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              'Escalas, Círculo de Tríadas y Teoría',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w900,
                                color: palette.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: palette.tintBlue,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: palette.tintBlueBorder),
                            ),
                            child: Text(
                              '${names[_selectedRootPc]} · ${activeScale.name}',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: palette.tintBlueText,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Tooltip(
                      message: state.isPlayingScale
                          ? 'Detener secuencia'
                          : 'Reproducir escala (${names[_selectedRootPc]} ${activeScale.name})',
                      child: InkWell(
                        key: const ValueKey('scale_modal_persistent_play_btn'),
                        onTap: () {
                          notifier.setFreeChordRoot(_selectedRootPc);
                          if (state.isPlayingScale) {
                            notifier.stopScaleSequence();
                          } else {
                            notifier.playScaleSequence(fullRange: false);
                          }
                        },
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: state.isPlayingScale
                                ? const Color(0xFFDC2626)
                                : const Color(0xFF16A34A),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FaIcon(
                                state.isPlayingScale
                                    ? FontAwesomeIcons.stop
                                    : FontAwesomeIcons.play,
                                size: 10,
                                color: palette.onSolidAccent,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                state.isPlayingScale ? 'Detener' : 'Play',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: palette.onSolidAccent,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Tooltip(
                      message: 'Explicación teórica de la escala',
                      child: IconButton(
                        key: const ValueKey('scale_modal_info_btn'),
                        onPressed: () {
                          showDialog<void>(
                            context: context,
                            builder: (_) => Dialog(
                              backgroundColor: palette.surface,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: SizedBox(
                                width: 360,
                                height: 360,
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${names[_selectedRootPc]} — ${activeScale.name}',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w900,
                                          color: palette.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Expanded(
                                        child: SingleChildScrollView(
                                          child: Text(
                                            'Fórmula: ${activeScale.formula}\n\n'
                                            '${activeScale.accordionTip}\n\n'
                                            'En el acordeón diatónico cada botón produce dos notas distintas según la dirección del fuelle: '
                                            'Cerrando (rojo) suele formar el acorde de Tónica (I), mientras que Abriendo (verde) '
                                            'da los grados de Subdominante (IV) y Dominante (V7).',
                                            style: TextStyle(
                                              fontSize: 12,
                                              height: 1.45,
                                              color: palette.textSecondary,
                                            ),
                                          ),
                                        ),
                                      ),
                                      Align(
                                        alignment: Alignment.bottomRight,
                                        child: TextButton(
                                          onPressed: () =>
                                              Navigator.of(context).pop(),
                                          child: const Text('Cerrar'),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                        icon: FaIcon(
                          FontAwesomeIcons.circleInfo,
                          size: 15,
                          color: palette.tintBlueText,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: FaIcon(
                        FontAwesomeIcons.xmark,
                        size: 14,
                        color: palette.textMuted,
                      ),
                    ),
                  ],
                ),
              ),

              // Pestañas
              Container(
                color: palette.surfaceSunken,
                child: TabBar(
                  isScrollable: true,
                  labelColor: palette.tintBlueText,
                  unselectedLabelColor: palette.textMuted,
                  indicatorColor: const Color(0xFF0284C7),
                  labelStyle: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                  tabs: const [
                    Tab(text: 'Escalas'),
                    Tab(text: 'Círculo de Tríadas'),
                    Tab(text: 'Variaciones de Acorde'),
                    Tab(text: 'Teoría y Cadencias'),
                  ],
                ),
              ),

              // Contenido
              Expanded(
                child: TabBarView(
                  children: [
                    // 1. Escalas
                    _buildScalesTab(
                      context,
                      palette,
                      names,
                      activeScale,
                      notifier,
                    ),
                    // 2. Círculo de Tríadas
                    _buildCircleOfTriadsTab(
                      context,
                      palette,
                      names,
                      notifier,
                    ),
                    // 3. Variaciones de Acorde
                    _buildChordVariationsTab(
                      context,
                      palette,
                      names,
                      notifier,
                    ),
                    // 4. Teoría Musical y Cadencias enfocadas al Acordeón
                    _buildAccordionTheoryTab(context, palette, names),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildScalesTab(
    BuildContext context,
    AppPalette palette,
    List<String> names,
    _ScaleDef activeScale,
    AccordionSimulatorNotifier notifier,
  ) {
    final scaleNotes = activeScale.intervals
        .map((iv) => names[(_selectedRootPc + iv) % 12])
        .toList();

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Selector de Tónica
          Wrap(
            spacing: 4,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Tónica:',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: palette.textSecondary,
                ),
              ),
              for (var i = 0; i < 12; i++)
                ChoiceChip(
                  label: Text(
                    names[i],
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: _selectedRootPc == i
                          ? palette.onSolidAccent
                          : palette.textPrimary,
                    ),
                  ),
                  selected: _selectedRootPc == i,
                  selectedColor: const Color(0xFF0284C7),
                  backgroundColor: palette.surfaceMuted,
                  onSelected: (_) => setState(() => _selectedRootPc = i),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          const SizedBox(height: 10),

          // Tarjeta de la escala seleccionada
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: palette.tintBlue,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.tintBlueBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${names[_selectedRootPc]} — ${activeScale.name} (${activeScale.formula})',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w900,
                          color: palette.tintBlueText,
                        ),
                      ),
                    ),
                    ElevatedButton.icon(
                      onPressed: () {
                        notifier.setFreeChordRoot(_selectedRootPc);
                        notifier.playScaleSequence(fullRange: false);
                      },
                      icon: const FaIcon(FontAwesomeIcons.play, size: 10),
                      label: const Text(
                        'Aplicar y Escuchar',
                        style: TextStyle(fontSize: 11),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0284C7),
                        foregroundColor: palette.onSolidAccent,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: scaleNotes
                      .map(
                        (n) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: palette.surface,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(color: palette.tintBlueBorder),
                          ),
                          child: Text(
                            n,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              color: palette.textPrimary,
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 6),
                Text(
                  activeScale.accordionTip,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: palette.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Lista de tipos de escala
          Expanded(
            child: ListView.separated(
              itemCount: _scales.length,
              separatorBuilder: (_, _) => const SizedBox(height: 4),
              itemBuilder: (context, idx) {
                final sc = _scales[idx];
                final isSel = sc.id == _selectedScaleId;
                return InkWell(
                  onTap: () => setState(() => _selectedScaleId = sc.id),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: isSel ? palette.tintGreen : palette.surfaceMuted,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isSel
                            ? palette.tintGreenBorder
                            : palette.borderSubtle,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            sc.name,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: isSel
                                  ? palette.tintGreenText
                                  : palette.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          sc.formula,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontFamily: 'monospace',
                            color: palette.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCircleOfTriadsTab(
    BuildContext context,
    AppPalette palette,
    List<String> names,
    AccordionSimulatorNotifier notifier,
  ) {
    final majorDegrees = [
      ('I', 0, ''),
      ('IIm', 2, 'm'),
      ('IIIm', 4, 'm'),
      ('IV', 5, ''),
      ('V', 7, ''),
      ('VIm', 9, 'm'),
      ('VIIdim', 11, 'dim'),
    ];
    final minorDegrees = [
      ('Im', 0, 'm'),
      ('IIdim', 2, 'dim'),
      ('bIII', 3, ''),
      ('IVm', 5, 'm'),
      ('Vm', 7, 'm'),
      ('bVI', 8, ''),
      ('bVII', 10, ''),
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Círculo interactivo
              SizedBox(
                width: 240,
                height: 240,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: const Size(240, 240),
                      painter: _CircleOfTriadsPainter(
                        selectedPc: _selectedRootPc,
                        circleOrderPcs: _circleOrderPcs,
                        surfaceColor: palette.surface,
                        borderColor: palette.border,
                      ),
                    ),
                    for (var i = 0; i < 12; i++)
                      Builder(
                        builder: (_) {
                          final pc = _circleOrderPcs[i];
                          final angle = -math.pi / 2 + (i * 2 * math.pi / 12);
                          final r = 92.0;
                          final dx = r * math.cos(angle);
                          final dy = r * math.sin(angle);
                          final isSel = pc == _selectedRootPc;
                          return Transform.translate(
                            offset: Offset(dx, dy),
                            child: InkWell(
                              onTap: () {
                                setState(() => _selectedRootPc = pc);
                                notifier.setFreeChordRoot(pc);
                                notifier.setFreeChordType('maj');
                                notifier.playFreeChord();
                              },
                              borderRadius: BorderRadius.circular(16),
                              child: Container(
                                width: 32,
                                height: 32,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: isSel
                                      ? const Color(0xFF0F172A)
                                      : Colors.transparent,
                                  shape: BoxShape.circle,
                                ),
                                child: Text(
                                  names[pc],
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w900,
                                    color: isSel || (i >= 4 && i <= 10)
                                        ? Colors.white
                                        : const Color(0xFF0F172A),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          names[_selectedRootPc],
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            color: palette.textPrimary,
                          ),
                        ),
                        Text(
                          'Cuartas / Quintas',
                          style: TextStyle(
                            fontSize: 9,
                            color: palette.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              // Tablas de Acordes de la Escala Mayor y Menor Natural
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Acordes de la Escala Mayor (${names[_selectedRootPc]})',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w900,
                        color: palette.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: majorDegrees
                          .map(
                            (d) => InkWell(
                              onTap: () {
                                final pc = (_selectedRootPc + d.$2) % 12;
                                notifier.setFreeChordRoot(pc);
                                notifier.setFreeChordType(
                                  d.$3.isEmpty ? 'maj' : (d.$3 == 'm' ? 'min' : 'dim'),
                                );
                                notifier.playFreeChord();
                              },
                              borderRadius: BorderRadius.circular(6),
                              child: _DegreeChip(
                                degree: d.$1,
                                chord: '${names[(_selectedRootPc + d.$2) % 12]}${d.$3}',
                                palette: palette,
                              ),
                            ),
                          )
                          .toList(),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Acordes de la Escala Menor Natural (${names[_selectedRootPc]}m)',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w900,
                        color: palette.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: minorDegrees
                          .map(
                            (d) => InkWell(
                              onTap: () {
                                final pc = (_selectedRootPc + d.$2) % 12;
                                notifier.setFreeChordRoot(pc);
                                notifier.setFreeChordType(
                                  d.$3.isEmpty ? 'maj' : (d.$3 == 'm' ? 'min' : 'dim'),
                                );
                                notifier.playFreeChord();
                              },
                              borderRadius: BorderRadius.circular(6),
                              child: _DegreeChip(
                                degree: d.$1,
                                chord: '${names[(_selectedRootPc + d.$2) % 12]}${d.$3}',
                                palette: palette,
                              ),
                            ),
                          )
                          .toList(),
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

  Widget _buildChordVariationsTab(
    BuildContext context,
    AppPalette palette,
    List<String> names,
    AccordionSimulatorNotifier notifier,
  ) {
    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: _chordFormulas.length,
      separatorBuilder: (_, _) => const SizedBox(height: 5),
      itemBuilder: (context, idx) {
        final f = _chordFormulas[idx];
        final spelled = f.semitones
            .map((s) => names[(_selectedRootPc + s) % 12])
            .join(' - ');
        return InkWell(
          onTap: () {
            notifier.setFreeChordRoot(_selectedRootPc);
            final type = switch (f.symbolSuffix) {
              'm' || 'm7' || 'm(maj7)' => 'min',
              'dim' || 'dim7' || 'm7b5' => 'dim',
              'aug' || 'aug7' => 'aug',
              _ => 'maj',
            };
            notifier.setFreeChordType(type);
            notifier.playFreeChord();
          },
          borderRadius: BorderRadius.circular(8),
          child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: palette.surfaceMuted,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: palette.borderSubtle),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 150,
                child: Text(
                  '${names[_selectedRootPc]}${f.symbolSuffix} (${f.name})',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: palette.textPrimary,
                  ),
                ),
              ),
              SizedBox(
                width: 110,
                child: Text(
                  f.formula,
                  style: TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w700,
                    color: palette.tintAmberText,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  spelled,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: palette.tintBlueText,
                  ),
                ),
              ),
              FaIcon(
                FontAwesomeIcons.volumeHigh,
                size: 11,
                color: palette.tintBlueText,
              ),
            ],
          ),
        ),
        );
      },
    );
  }

  Widget _buildAccordionTheoryTab(
    BuildContext context,
    AppPalette palette,
    List<String> names,
  ) {
    final cadences = [
      ('Do Mayor', 'G7 → C', 'F → C', 'G7 → Am'),
      ('Sol Mayor', 'D7 → G', 'C → G', 'D7 → Em'),
      ('Re Mayor', 'A7 → D', 'G → D', 'A7 → Bm'),
      ('Fa Mayor', 'C7 → F', 'Bb → F', 'C7 → Dm'),
      ('Sib Mayor', 'F7 → Bb', 'Eb → Bb', 'F7 → Gm'),
    ];
    final progressionsIVm = [
      'I  →  IV  →  IVm  →  I',
      'I  →  VIm  →  IVm  →  V',
      'VIm  →  IV  →  IVm  →  I',
      'I  →  V  →  IVm  →  I',
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Cadencias en Tonalidades del Acordeón (Auténtica V-I · Plagal IV-I · Rota V-VI)',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w900,
              color: palette.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Table(
            border: TableBorder.all(color: palette.border),
            children: [
              TableRow(
                decoration: BoxDecoration(color: palette.surfaceSunken),
                children: ['Tonalidad', 'Auténtica (V-I)', 'Plagal (IV-I)', 'Rota (V-VI)']
                    .map(
                      (h) => Padding(
                        padding: const EdgeInsets.all(6),
                        child: Text(
                          h,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w900,
                            color: palette.textPrimary,
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
              for (final row in cadences)
                TableRow(
                  children: [row.$1, row.$2, row.$3, row.$4]
                      .map(
                        (cell) => Padding(
                          padding: const EdgeInsets.all(6),
                          child: Text(
                            cell,
                            style: TextStyle(
                              fontSize: 10.5,
                              color: palette.textSecondary,
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'Progresiones con Intercambio Modal (IVm) y Armonía Avanzada',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w900,
              color: palette.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: progressionsIVm
                .map(
                  (p) => Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: palette.tintPurple,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: palette.tintPurpleBorder),
                    ),
                    child: Text(
                      p,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: palette.tintPurpleText,
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 10),
          Text(
            '• Intercambio Modal (IVm, bVI, bVII, bIII, bII): toma prestados acordes del modo paralelo menor para dar color emotivo.\n'
            '• Dominantes Secundarios (V7/II, V7/V, V7/VI) y Sustitución Tritonal (bII7): crean tensión cromática que resuelve medio tono abajo.\n'
            '• En el acordeón diatónico: el grado I suele ejecutarse cerrando fuelle (push) y el V7/IVm abriendo fuelle (pull).',
            style: TextStyle(
              fontSize: 11,
              height: 1.45,
              color: palette.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Esquema del Acordeón Diatónico (3 Hileras y Fuelle)',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w900,
              color: palette.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: palette.surfaceMuted,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final row in const [
                  ('Hilera Afuera (10 btn)', 10, Color(0xFF0284C7)),
                  ('Hilera Medio (11 btn)', 11, Color(0xFF16A34A)),
                  ('Hilera Adentro (10 btn)', 10, Color(0xFFDC2626)),
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 135,
                          child: Text(
                            row.$1,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: palette.textSecondary,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Wrap(
                            spacing: 4,
                            runSpacing: 4,
                            children: List.generate(
                              row.$2,
                              (b) => Container(
                                width: 20,
                                height: 20,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: b == 2 || b == 5
                                      ? row.$3
                                      : palette.surface,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: row.$3,
                                    width: 1.2,
                                  ),
                                ),
                                child: Text(
                                  '${b + 1}',
                                  style: TextStyle(
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                    color: b == 2 || b == 5
                                        ? palette.onSolidAccent
                                        : palette.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 6),
                Text(
                  'Leyenda: Rojo = Cerrando fuelle (Tónica I) · Verde = Abriendo fuelle (IV / V7) · Azul = Notas guía / escala.',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: palette.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Tonalidades y Alteraciones (Armaduras)',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w900,
              color: palette.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Table(
            border: TableBorder.all(color: palette.border),
            columnWidths: const {
              0: FixedColumnWidth(90),
              1: FlexColumnWidth(),
            },
            children: [
              TableRow(
                decoration: BoxDecoration(color: palette.surfaceSunken),
                children: ['Tonalidad', 'Alteraciones']
                    .map(
                      (h) => Padding(
                        padding: const EdgeInsets.all(6),
                        child: Text(
                          h,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w900,
                            color: palette.textPrimary,
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
              for (final row in const [
                ('Do', '— (Sin alteraciones)'),
                ('Sol', 'Fa♯'),
                ('Re', 'Fa♯ Do♯'),
                ('La', 'Fa♯ Do♯ Sol♯'),
                ('Mi', 'Fa♯ Do♯ Sol♯ Re♯'),
                ('Si', 'Fa♯ Do♯ Sol♯ Re♯ La♯'),
                ('Fa♯', 'Fa♯ Do♯ Sol♯ Re♯ La♯ Mi♯'),
                ('Do♯', 'Fa♯ Do♯ Sol♯ Re♯ La♯ Mi♯ Si♯'),
                ('Do♭', 'Si♭ Mi♭ La♭ Re♭ Sol♭ Do♭ Fa♭'),
                ('Sol♭', 'Si♭ Mi♭ La♭ Re♭ Sol♭ Do♭'),
                ('Re♭', 'Si♭ Mi♭ La♭ Re♭ Sol♭'),
                ('La♭', 'Si♭ Mi♭ La♭ Re♭'),
                ('Mi♭', 'Si♭ Mi♭ La♭'),
                ('Si♭', 'Si♭ Mi♭'),
                ('Fa', 'Si♭'),
              ])
                TableRow(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Text(
                        row.$1,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: palette.tintBlueText,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Text(
                        row.$2,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: palette.textSecondary,
                        ),
                      ),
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

class _DegreeChip extends StatelessWidget {
  final String degree;
  final String chord;
  final AppPalette palette;

  const _DegreeChip({
    required this.degree,
    required this.chord,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: palette.surfaceMuted,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            degree,
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              color: palette.tintBlueText,
            ),
          ),
          Text(
            chord,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w900,
              color: palette.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _CircleOfTriadsPainter extends CustomPainter {
  final int selectedPc;
  final List<int> circleOrderPcs;
  final Color surfaceColor;
  final Color borderColor;

  const _CircleOfTriadsPainter({
    required this.selectedPc,
    required this.circleOrderPcs,
    required this.surfaceColor,
    required this.borderColor,
  });

  static const _sectorColors = [
    Color(0xFFFACC15), // C
    Color(0xFFFBBF24), // G
    Color(0xFFF97316), // D
    Color(0xFFEA580C), // A
    Color(0xFFDC2626), // E
    Color(0xFFDB2777), // B
    Color(0xFF7C3AED), // F#/Gb
    Color(0xFF4F46E5), // Db
    Color(0xFF2563EB), // Ab
    Color(0xFF0891B2), // Eb
    Color(0xFF059669), // Bb
    Color(0xFF65A30D), // F
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = size.width * 0.48;
    final innerR = size.width * 0.28;
    const sweep = (2 * math.pi) / 12;

    for (var i = 0; i < 12; i++) {
      final start = -math.pi / 2 - sweep / 2 + i * sweep;
      final path = Path()
        ..arcTo(
          Rect.fromCircle(center: center, radius: outerR),
          start,
          sweep,
          false,
        )
        ..arcTo(
          Rect.fromCircle(center: center, radius: innerR),
          start + sweep,
          -sweep,
          false,
        )
        ..close();

      canvas.drawPath(path, Paint()..color = _sectorColors[i]);
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = borderColor,
      );
    }

    canvas.drawCircle(center, innerR, Paint()..color = surfaceColor);
  }

  @override
  bool shouldRepaint(covariant _CircleOfTriadsPainter oldDelegate) =>
      oldDelegate.selectedPc != selectedPc ||
      oldDelegate.surfaceColor != surfaceColor;
}
