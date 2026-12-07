import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/constants/layout_constants.dart';
import '../controllers/accordion_controller.dart';
import '../widgets/accordion_keyboard_listener.dart';
import '../widgets/app_header_widget.dart';
import '../widgets/bass_panel_widget.dart';
import '../widgets/chord_detector_widget.dart';
import '../widgets/diapason_widget.dart';
import '../widgets/measure_grid_with_chord_quality_widget.dart';
import '../widgets/multi_beat_chord_dialog.dart';
import '../widgets/track_info_card_widget.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final showDiapason1 = ref.watch(
      accordionSimulatorProvider.select((s) => s.showDiapason1),
    );
    final showDiapason2 = ref.watch(
      accordionSimulatorProvider.select((s) => s.showDiapason2),
    );
    final tuning1 = ref.watch(
      accordionSimulatorProvider.select((s) => s.tuning1),
    );
    final tuning2 = ref.watch(
      accordionSimulatorProvider.select((s) => s.tuning2),
    );
    final isCompas1Undocked = ref.watch(
      accordionSimulatorProvider.select((s) => s.isCompas1Undocked),
    );
    final compas1Position = ref.watch(
      accordionSimulatorProvider.select((s) => s.compas1Position),
    );
    final isCompas2Undocked = ref.watch(
      accordionSimulatorProvider.select((s) => s.isCompas2Undocked),
    );
    final compas2Position = ref.watch(
      accordionSimulatorProvider.select((s) => s.compas2Position),
    );
    final isSongBarUndocked = ref.watch(
      accordionSimulatorProvider.select((s) => s.isSongBarUndocked),
    );
    final hasLoadedAudio = ref.watch(
      accordionSimulatorProvider.select((s) => s.loadedAudioFileName != null),
    );
    final songBarPosition = ref.watch(
      accordionSimulatorProvider.select((s) => s.songBarPosition),
    );
    final isChordDetectorUndocked = ref.watch(
      accordionSimulatorProvider.select((s) => s.isChordDetectorUndocked),
    );
    final chordDetectorPosition = ref.watch(
      accordionSimulatorProvider.select((s) => s.chordDetectorPosition),
    );
    final showMultiBeatModal = ref.watch(
      accordionSimulatorProvider.select((s) => s.showMultiBeatModal),
    );

    return Scaffold(
      backgroundColor: context.palette.surfaceSunken,
      // Stack EXTERIOR: separa el contenido scrolleable de los paneles
      // flotantes. Los flotantes NO participan del layout del scroll, así
      // abrir/cerrar la ventana de Compás no desplaza ningún elemento.
      body: AccordionKeyboardListener(
        child: SafeArea(
          left: false,
          child: Stack(
            children: [
              // ─── Capa 1: contenido principal con scroll ───
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AppHeaderWidget(),
                  Expanded(
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(0, 6, 12, 12),
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // DIAPASÓN 1 + BAJOS arriba a la izquierda
                                if (showDiapason1) ...[
                                  _buildDiapasonColumn(
                                    context: context,
                                    accordionNumber: 1,
                                    currentTuning: tuning1,
                                    onTuningChanged: (t) => t != null
                                        ? notifier.setTuning1(t)
                                        : null,
                                  ),
                                  const SizedBox(width: 6),
                                ],

                                // COLUMNA DERECHA: barra de pista + Compás/Constructor/Diapasón 2 debajo
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const TrackInfoCardWidget(),
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (showDiapason1) ...[
                                          if (!isCompas1Undocked)
                                            const MeasureGridWithChordQualityWidget(
                                              accordionNumber: 1,
                                              width:
                                                  CompasCardMetrics.gridWidth * 0.95,
                                            )
                                          else
                                            _buildDockPlaceholder(context, 1, notifier),
                                          const SizedBox(width: 6),
                                        ],
                                      ],
                                    ),
                                  ],
                                ),
                                const SizedBox(width: 10),
                                // DIAPASÓN 2 (Comparativo)
                                        if (showDiapason2) ...[
                                          _buildDiapasonColumn(
                                            context: context,
                                            accordionNumber: 2,
                                            currentTuning: tuning2,
                                            onTuningChanged: (t) => t != null
                                                ? notifier.setTuning2(t)
                                                : null,
                                          ),
                                          const SizedBox(width: 6),
                                          Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const TrackInfoCardWidget(
                                                accordionNumber: 2,
                                              ),
                                              if (!isCompas2Undocked)
                                                const MeasureGridWithChordQualityWidget(
                                                  accordionNumber: 2,
                                                  width:
                                                      CompasCardMetrics.gridWidth *
                                                      0.95,
                                                )
                                              else
                                                _buildDockPlaceholder(
                                                  context,
                                                  2,
                                                  notifier,
                                                ),
                                            ],
                                          ),
                                          const SizedBox(width: 10),
                                        ],
                                      ],
                                    ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              // ─── Capa 2: ventanas flotantes desacopladas (superpuestas) ───
              if (isCompas1Undocked)
                _buildFloatingCompas(
                  context: context,
                  accordionNumber: 1,
                  position: compas1Position,
                  onPositionChanged: (pos) =>
                      notifier.setCompasPosition(1, pos),
                  onDock: () => notifier.toggleUndockCompas(1),
                ),
              if (isCompas2Undocked)
                _buildFloatingCompas(
                  context: context,
                  accordionNumber: 2,
                  position: compas2Position,
                  onPositionChanged: (pos) =>
                      notifier.setCompasPosition(2, pos),
                  onDock: () => notifier.toggleUndockCompas(2),
                ),
              if (isSongBarUndocked && hasLoadedAudio)
                _buildFloatingSongBar(
                  context: context,
                  position: songBarPosition,
                  onPositionChanged: notifier.setSongBarPosition,
                  onDock: notifier.toggleUndockSongBar,
                ),
              if (isChordDetectorUndocked)
                _buildFloatingChordDetector(
                  context: context,
                  position: chordDetectorPosition,
                  onPositionChanged: notifier.setChordDetectorPosition,
                  onDock: notifier.toggleUndockChordDetector,
                ),
              if (showMultiBeatModal) const MultiBeatChordDialog(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDiapasonColumn({
    required BuildContext context,
    required int accordionNumber,
    required dynamic currentTuning,
    required dynamic onTuningChanged,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: context.palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.palette.border),
        boxShadow: [
          BoxShadow(
            color: context.palette.shadow.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Cuerpo: Bajos (solo Diapasón 1) + Diapasón 10-11-10
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 6, 6, 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (accordionNumber == 1)
                  BassPanelWidget(accordionNumber: accordionNumber),
                DiapasonWidget(
                  accordionNumber: accordionNumber,
                  currentTuning: currentTuning,
                  onTuningChanged: onTuningChanged,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDockPlaceholder(
    BuildContext context,
    int accordionNumber,
    AccordionSimulatorNotifier notifier,
  ) {
    final isPrimary = accordionNumber == 1;
    return Container(
      width: CompasCardMetrics.gridWidth,
      height: 140,
      decoration: BoxDecoration(
        color: context.palette.surfaceMuted,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isPrimary ? context.palette.tintBlueBorder : context.palette.tintGreenBorder,
          width: 1.5,
        ),
      ),
      padding: const EdgeInsets.all(10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FaIcon(
            FontAwesomeIcons.arrowUpRightFromSquare,
            size: 18,
            color: isPrimary
                ? const Color(0xFF0284C7)
                : const Color(0xFF059669),
          ),
          const SizedBox(height: 6),
          Text(
            isPrimary ? 'Compás flotante' : 'Compás A2 flotante',
            style: TextStyle(
              fontSize: 10.0,
              fontWeight: FontWeight.w800,
              color: context.palette.textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Ventana móvil activa',
            style: TextStyle(fontSize: 8.0, color: context.palette.textMuted),
          ),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            onPressed: () => notifier.toggleUndockCompas(accordionNumber),
            icon: const FaIcon(FontAwesomeIcons.compress, size: 9),
            label: const Text(
              'Volver a acoplar',
              style: TextStyle(fontSize: 9.0, fontWeight: FontWeight.bold),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor:
                  isPrimary ? const Color(0xFF0284C7) : const Color(0xFF059669),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFloatingCompas({
    required BuildContext context,
    required int accordionNumber,
    required Offset position,
    required ValueChanged<Offset> onPositionChanged,
    required VoidCallback onDock,
  }) {
    final screen = MediaQuery.sizeOf(context);
    final isPrimary = accordionNumber == 1;
    final contentWidth = MeasureGridWithChordQualityWidget.contentWidth(
      CompasCardMetrics.gridWidth,
    );
    final clampedX = position.dx.clamp(
      5.0,
      (screen.width - contentWidth - 40).clamp(5.0, double.infinity),
    );
    final clampedY = position.dy.clamp(
      5.0,
      (screen.height - 350).clamp(5.0, double.infinity),
    );

    return Positioned(
      left: clampedX,
      top: clampedY,
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: contentWidth + 40,
          decoration: BoxDecoration(
            color: context.palette.surface,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: context.palette.shadow.withValues(alpha: 0.25),
                blurRadius: 16,
                spreadRadius: 2,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Barra superior de arrastre / movimiento
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (details) {
                  onPositionChanged(
                    Offset(
                      position.dx + details.delta.dx,
                      position.dy + details.delta.dy,
                    ),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: isPrimary
                        ? const Color(0xFF0284C7)
                        : const Color(0xFF059669),
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(12),
                      topRight: Radius.circular(12),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const FaIcon(
                            FontAwesomeIcons.upDownLeftRight,
                            size: 9,
                            color: Colors.white70,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            isPrimary ? 'Compás (Móvil)' : 'Compás A2 (Móvil)',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: context.palette.onSolidAccent,
                            ),
                          ),
                        ],
                      ),
                      Tooltip(
                        message: 'Volver a acoplar',
                        child: InkWell(
                          onTap: onDock,
                          child: Padding(
                            padding: const EdgeInsets.all(2.0),
                            child: FaIcon(
                              FontAwesomeIcons.compress,
                              size: 10,
                              color: context.palette.onSolidAccent,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              MeasureGridWithChordQualityWidget(
                accordionNumber: accordionNumber,
                width: CompasCardMetrics.gridWidth,
                isUndocked: true,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFloatingChordDetector({
    required BuildContext context,
    required Offset position,
    required ValueChanged<Offset> onPositionChanged,
    required VoidCallback onDock,
  }) {
    final screen = MediaQuery.sizeOf(context);
    final clampedX = position.dx.clamp(
      5.0,
      (screen.width - 220).clamp(5.0, double.infinity),
    );
    final clampedY = position.dy.clamp(
      5.0,
      (screen.height - 300).clamp(5.0, double.infinity),
    );
    return Positioned(
      left: clampedX,
      top: clampedY,
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 220,
          decoration: BoxDecoration(
            color: context.palette.surface,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: context.palette.shadow.withValues(alpha: 0.25),
                blurRadius: 16,
                spreadRadius: 2,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (details) {
                  onPositionChanged(
                    Offset(
                      position.dx + details.delta.dx,
                      position.dy + details.delta.dy,
                    ),
                  );
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: const BoxDecoration(
                    color: Color(0xFF8B5CF6),
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(12),
                      topRight: Radius.circular(12),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FaIcon(
                            FontAwesomeIcons.upDownLeftRight,
                            size: 9,
                            color: Colors.white70,
                          ),
                          SizedBox(width: 5),
                          Text(
                            'Detector (Móvil)',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: context.palette.onSolidAccent,
                            ),
                          ),
                        ],
                      ),
                      Tooltip(
                        message: 'Volver a acoplar',
                        child: InkWell(
                          onTap: onDock,
                          child: Padding(
                            padding: const EdgeInsets.all(2.0),
                            child: FaIcon(
                              FontAwesomeIcons.compress,
                              size: 10,
                              color: context.palette.onSolidAccent,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const ChordDetectorWidget(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFloatingSongBar({
    required BuildContext context,
    required Offset position,
    required ValueChanged<Offset> onPositionChanged,
    required VoidCallback onDock,
  }) {
    final screen = MediaQuery.sizeOf(context);
    final clampedX = position.dx.clamp(
      5.0,
      (screen.width - 360).clamp(5.0, double.infinity),
    );
    final clampedY = position.dy.clamp(
      5.0,
      (screen.height - 120).clamp(5.0, double.infinity),
    );
    return Positioned(
      left: clampedX,
      top: clampedY,
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 360,
          decoration: BoxDecoration(
            color: context.palette.surface,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: context.palette.shadow.withValues(alpha: 0.25),
                blurRadius: 16,
                spreadRadius: 2,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (details) {
                  onPositionChanged(
                    Offset(
                      position.dx + details.delta.dx,
                      position.dy + details.delta.dy,
                    ),
                  );
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: const BoxDecoration(
                    color: Color(0xFF16A34A),
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(12),
                      topRight: Radius.circular(12),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FaIcon(
                            FontAwesomeIcons.upDownLeftRight,
                            size: 9,
                            color: Colors.white70,
                          ),
                          SizedBox(width: 5),
                          Text(
                            'Barra de Canción (Móvil)',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: context.palette.onSolidAccent,
                            ),
                          ),
                        ],
                      ),
                      Tooltip(
                        message: 'Volver a acoplar',
                        child: InkWell(
                          onTap: onDock,
                          child: Padding(
                            padding: const EdgeInsets.all(2.0),
                            child: FaIcon(
                              FontAwesomeIcons.compress,
                              size: 10,
                              color: context.palette.onSolidAccent,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const TrackInfoCardWidget(isFloating: true),
            ],
          ),
        ),
      ),
    );
  }
}
