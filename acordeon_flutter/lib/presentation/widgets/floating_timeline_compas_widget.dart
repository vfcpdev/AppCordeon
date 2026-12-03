import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/constants/enums.dart';
import '../../domain/theory/chord_catalog.dart';
import '../controllers/accordion_controller.dart';

/// Estado de visibilidad y posición de la Banda Flotante de Compás (Línea de Tiempo).
class FloatingTimelineState {
  final bool isVisible;
  final Offset position;
  final double pixelsPerSecond;

  const FloatingTimelineState({
    this.isVisible = false,
    this.position = const Offset(360, 120),
    this.pixelsPerSecond = 88.0,
  });

  FloatingTimelineState copyWith({
    bool? isVisible,
    Offset? position,
    double? pixelsPerSecond,
  }) {
    return FloatingTimelineState(
      isVisible: isVisible ?? this.isVisible,
      position: position ?? this.position,
      pixelsPerSecond: pixelsPerSecond ?? this.pixelsPerSecond,
    );
  }
}

class FloatingTimelineController extends Notifier<FloatingTimelineState> {
  @override
  FloatingTimelineState build() => const FloatingTimelineState();

  void toggle() => state = state.copyWith(isVisible: !state.isVisible);
  void close() => state = state.copyWith(isVisible: false);
  void setPosition(Offset pos) => state = state.copyWith(position: pos);
  void zoomIn() => state = state.copyWith(
    pixelsPerSecond: (state.pixelsPerSecond + 18.0).clamp(42.0, 220.0),
  );
  void zoomOut() => state = state.copyWith(
    pixelsPerSecond: (state.pixelsPerSecond - 18.0).clamp(42.0, 220.0),
  );
}

final floatingTimelineProvider =
    NotifierProvider<FloatingTimelineController, FloatingTimelineState>(
      FloatingTimelineController.new,
    );

/// Widget flotante alterno al Grid de Compás:
/// Muestra una banda horizontal con línea de tiempo continua y líneas verticales
/// que indican cada acorde a medida que se reproduce la canción.
class FloatingTimelineCompasWidget extends ConsumerWidget {
  const FloatingTimelineCompasWidget({super.key});

  String _formatTime(double seconds) {
    final s = seconds.isFinite && seconds >= 0 ? seconds : 0.0;
    final total = s.floor();
    final mins = (total ~/ 60).toString().padLeft(2, '0');
    final secs = (total % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(floatingTimelineProvider);
    if (!ui.isVisible) return const SizedBox.shrink();

    final uiCtrl = ref.read(floatingTimelineProvider.notifier);
    final state = ref.watch(accordionSimulatorProvider);
    final notifier = ref.read(accordionSimulatorProvider.notifier);

    final screen = MediaQuery.sizeOf(context);
    final cardWidth = (screen.width * 0.56).clamp(440.0, 760.0);
    const cardHeight = 148.0;

    final clampedX = ui.position.dx.clamp(
      8.0,
      (screen.width - cardWidth - 8.0).clamp(8.0, double.infinity),
    );
    final clampedY = ui.position.dy.clamp(
      8.0,
      (screen.height - cardHeight - 8.0).clamp(8.0, double.infinity),
    );

    final bpm = (state.audioReport?.effectiveBpm ?? state.manualMetronomeBpm)
        .clamp(40.0, 260.0);
    final spb = 60.0 / bpm;
    final firstOffset = state.audioReport?.firstBeatOffset ?? 0.0;

    // Tiempo actual de reproducción / compás
    final double playheadTime;
    if (state.isPlayingAudio) {
      playheadTime = state.isAudioCoupled
          ? state.currentAudioTime
          : state.compasTime;
    } else if (state.selectedBarIndex != null) {
      final bIdx = state.selectedBarIndex!.clamp(
        0,
        (state.measures.length - 1).clamp(0, 10000),
      );
      final sIdx = (state.selectedBeatIndex ?? 0).clamp(0, 3);
      playheadTime = firstOffset + (bIdx * 4 + sIdx) * spb;
    } else {
      playheadTime = state.compasTime;
    }

    final activeChordRaw = state.activeCompasChord;
    final activeChordFormatted = activeChordRaw.isNotEmpty
        ? ChordCatalog.formatChordForNotation(activeChordRaw, state.notation)
        : '—';

    final currentBarLabel = state.selectedBarIndex != null
        ? 'C${state.selectedBarIndex! + 1}.${(state.selectedBeatIndex ?? 0) + 1}'
        : 'C1.1';

    void seekFromTimelineX(double localX, double trackWidth) {
      final playheadX = trackWidth * 0.24;
      final clickedTime =
          (playheadTime + (localX - playheadX) / ui.pixelsPerSecond).clamp(
            0.0,
            double.infinity,
          );
      final totalBeats = ((clickedTime - firstOffset) / spb).floor();
      if (state.measures.isNotEmpty) {
        final safeBeat = totalBeats.clamp(0, state.measures.length * 4 - 1);
        final barIdx = safeBeat ~/ 4;
        final beatIdx = safeBeat % 4;
        notifier.selectBeat(barIdx, beatIdx);
      }
      if (state.loadedAudioFileName != null) {
        notifier.seekAudio(clickedTime);
      }
    }

    return Positioned(
      left: clampedX,
      top: clampedY,
      child: Material(
        color: Colors.transparent,
        child: Container(
          key: const ValueKey('floating_timeline_compas_card'),
          width: cardWidth,
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF334155), width: 1.2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.38),
                blurRadius: 18,
                spreadRadius: 2,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // ── Barra superior arrastrable ──
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (details) {
                  uiCtrl.setPosition(
                    Offset(clampedX + details.delta.dx, clampedY + details.delta.dy),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: const BoxDecoration(
                    color: Color(0xFF1E293B),
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(13),
                    ),
                    border: Border(
                      bottom: BorderSide(color: Color(0xFF334155), width: 0.8),
                    ),
                  ),
                  child: Row(
                    children: [
                      const FaIcon(
                        FontAwesomeIcons.gripVertical,
                        size: 11,
                        color: Color(0xFF64748B),
                      ),
                      const SizedBox(width: 7),
                      const Text(
                        'Banda de Compás',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Pill de acorde activo (negro + blanco)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black,
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                            color: const Color(0xFF38BDF8),
                            width: 0.9,
                          ),
                        ),
                        child: Text(
                          activeChordFormatted,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '$currentBarLabel · ${_formatTime(playheadTime)} · ${bpm.round()} BPM',
                        style: const TextStyle(
                          fontSize: 10,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF94A3B8),
                        ),
                      ),
                      const Spacer(),
                      // Play / Pausa rápido
                      Tooltip(
                        message: state.isPlayingAudio
                            ? 'Pausar reproducción'
                            : 'Reproducir',
                        child: InkWell(
                          onTap: notifier.togglePlayAudio,
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            width: 24,
                            height: 24,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: state.isPlayingAudio
                                  ? const Color(0xFF0284C7)
                                  : const Color(0xFF334155),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: FaIcon(
                              state.isPlayingAudio
                                  ? FontAwesomeIcons.pause
                                  : FontAwesomeIcons.play,
                              size: 10,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      // Zoom - / +
                      Tooltip(
                        message: 'Alejar línea de tiempo',
                        child: InkWell(
                          onTap: uiCtrl.zoomOut,
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            width: 24,
                            height: 24,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: const Color(0xFF334155),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: const FaIcon(
                              FontAwesomeIcons.magnifyingGlassMinus,
                              size: 10,
                              color: Color(0xFFCBD5E1),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 3),
                      Tooltip(
                        message: 'Acercar línea de tiempo',
                        child: InkWell(
                          onTap: uiCtrl.zoomIn,
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            width: 24,
                            height: 24,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: const Color(0xFF334155),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: const FaIcon(
                              FontAwesomeIcons.magnifyingGlassPlus,
                              size: 10,
                              color: Color(0xFFCBD5E1),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Tooltip(
                        message: 'Cerrar banda flotante',
                        child: InkWell(
                          key: const ValueKey('close_floating_timeline_btn'),
                          onTap: uiCtrl.close,
                          borderRadius: BorderRadius.circular(5),
                          child: const Padding(
                            padding: EdgeInsets.all(4),
                            child: FaIcon(
                              FontAwesomeIcons.xmark,
                              size: 12,
                              color: Color(0xFF94A3B8),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // ── Banda interactiva con línea de tiempo y líneas verticales de acordes ──
              SizedBox(
                height: 108,
                width: cardWidth,
                child: Listener(
                  onPointerSignal: (event) {
                    if (event is PointerScrollEvent && !state.isPlayingAudio) {
                      final deltaSec =
                          (event.scrollDelta.dy / ui.pixelsPerSecond) * 0.8;
                      final nextTime = (playheadTime + deltaSec).clamp(
                        0.0,
                        double.infinity,
                      );
                      final beat = ((nextTime - firstOffset) / spb).floor();
                      if (state.measures.isNotEmpty) {
                        final safe = beat.clamp(
                          0,
                          state.measures.length * 4 - 1,
                        );
                        notifier.selectBeat(safe ~/ 4, safe % 4);
                      }
                      if (state.loadedAudioFileName != null) {
                        notifier.seekAudio(nextTime);
                      }
                    }
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) =>
                        seekFromTimelineX(d.localPosition.dx, cardWidth),
                    child: ClipRRect(
                      borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(13),
                      ),
                      child: CustomPaint(
                        size: Size(cardWidth, 108),
                        painter: _TimelineBandPainter(
                          measures: state.measures,
                          notation: state.notation,
                          playheadTime: playheadTime,
                          secondsPerBeat: spb,
                          firstBeatOffset: firstOffset,
                          pixelsPerSecond: ui.pixelsPerSecond,
                          isPlaying: state.isPlayingAudio,
                          selectedBarIndex: state.selectedBarIndex,
                          selectedBeatIndex: state.selectedBeatIndex,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TimelineBandPainter extends CustomPainter {
  final List<MeasureRow> measures;
  final NotationMode notation;
  final double playheadTime;
  final double secondsPerBeat;
  final double firstBeatOffset;
  final double pixelsPerSecond;
  final bool isPlaying;
  final int? selectedBarIndex;
  final int? selectedBeatIndex;

  const _TimelineBandPainter({
    required this.measures,
    required this.notation,
    required this.playheadTime,
    required this.secondsPerBeat,
    required this.firstBeatOffset,
    required this.pixelsPerSecond,
    required this.isPlaying,
    required this.selectedBarIndex,
    required this.selectedBeatIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final playheadX = size.width * 0.24;
    const rulerTop = 20.0;
    final baselineY = size.height - 16.0;

    // Fondo principal oscuro + zona pasada ligeramente sombreada
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF0F172A),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, 0, playheadX, size.height),
      Paint()..color = Colors.black.withValues(alpha: 0.22),
    );

    // Línea horizontal base de tiempo
    canvas.drawLine(
      Offset(0, rulerTop),
      Offset(size.width, rulerTop),
      Paint()
        ..color = const Color(0xFF1E293B)
        ..strokeWidth = 1.0,
    );
    canvas.drawLine(
      Offset(0, baselineY),
      Offset(size.width, baselineY),
      Paint()
        ..color = const Color(0xFF334155)
        ..strokeWidth = 1.4,
    );

    if (measures.isEmpty || secondsPerBeat <= 0) return;

    // Rango visible de beats para dibujar solo lo necesario (60 fps fluidos)
    final minTime = playheadTime - (playheadX / pixelsPerSecond) - secondsPerBeat;
    final maxTime =
        playheadTime + ((size.width - playheadX) / pixelsPerSecond) + secondsPerBeat;

    final totalBeats = measures.length * 4;
    final firstVisibleBeat = ((minTime - firstBeatOffset) / secondsPerBeat)
        .floor()
        .clamp(0, totalBeats);
    final lastVisibleBeat = ((maxTime - firstBeatOffset) / secondsPerBeat)
        .ceil()
        .clamp(0, totalBeats - 1);

    final barLinePaint = Paint()
      ..color = const Color(0xFF334155)
      ..strokeWidth = 1.1;
    final beatTickPaint = Paint()
      ..color = const Color(0xFF1E293B)
      ..strokeWidth = 0.9;

    for (var flatBeat = firstVisibleBeat; flatBeat <= lastVisibleBeat; flatBeat++) {
      final barIdx = flatBeat ~/ 4;
      final beatIdx = flatBeat % 4;
      if (barIdx < 0 || barIdx >= measures.length) continue;

      final beatTime = firstBeatOffset + flatBeat * secondsPerBeat;
      final x = playheadX + (beatTime - playheadTime) * pixelsPerSecond;

      // Líneas de compás y marcas de pulso
      if (beatIdx == 0) {
        canvas.drawLine(
          Offset(x, rulerTop),
          Offset(x, baselineY + 5),
          barLinePaint,
        );
        final barTp = TextPainter(
          text: TextSpan(
            text: '${measures[barIdx].barNumber}',
            style: const TextStyle(
              fontSize: 9.0,
              fontWeight: FontWeight.w800,
              color: Color(0xFF64748B),
              fontFamily: 'monospace',
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        barTp.paint(canvas, Offset(x + 3, 4));
      } else {
        canvas.drawLine(
          Offset(x, baselineY - 5),
          Offset(x, baselineY + 3),
          beatTickPaint,
        );
      }

      // Línea vertical y etiqueta del acorde si existe en este pulso
      final beat = measures[barIdx].beats[beatIdx];
      final rawChord = beat.chord.trim();
      if (rawChord.isEmpty) continue;

      final isActiveCell =
          selectedBarIndex == barIdx && selectedBeatIndex == beatIdx;
      final isPlayingNow = isPlaying && isActiveCell;

      final Color accentColor;
      if (isPlayingNow) {
        accentColor = Colors.white;
      } else if (beat.bellows == BellowsMode.pull) {
        accentColor = const Color(0xFF22C55E);
      } else if (beat.bellows == BellowsMode.push) {
        accentColor = const Color(0xFFEF4444);
      } else {
        accentColor = const Color(0xFFFACC15);
      }

      // Línea vertical marcada indicando el instante exacto del acorde
      canvas.drawLine(
        Offset(x, rulerTop + 8),
        Offset(x, baselineY),
        Paint()
          ..color = accentColor
          ..strokeWidth = isPlayingNow ? 2.6 : 1.8,
      );

      // Punto de anclaje sobre la línea base
      canvas.drawCircle(
        Offset(x, baselineY),
        isPlayingNow ? 4.0 : 2.8,
        Paint()..color = accentColor,
      );

      // Etiqueta/badge del acorde
      final label = ChordCatalog.formatChordForNotation(rawChord, notation);
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontSize: isPlayingNow ? 12.0 : 10.5,
            fontWeight: FontWeight.w900,
            color: isPlayingNow
                ? Colors.white
                : (beat.bellows == BellowsMode.both
                    ? const Color(0xFF0F172A)
                    : Colors.white),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      final pillW = tp.width + 12;
      final pillH = tp.height + 6;
      final pillRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x - 2, rulerTop + 14, pillW, pillH),
        const Radius.circular(5),
      );

      canvas.drawRRect(
        pillRect,
        Paint()
          ..color = isPlayingNow
              ? Colors.black
              : (beat.bellows == BellowsMode.pull
                  ? const Color(0xFF16A34A)
                  : (beat.bellows == BellowsMode.push
                      ? const Color(0xFFDC2626)
                      : const Color(0xFFFEF08A))),
      );

      if (isPlayingNow || isActiveCell) {
        canvas.drawRRect(
          pillRect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..color = isPlayingNow ? Colors.white : const Color(0xFF38BDF8),
        );
      }

      tp.paint(canvas, Offset(x + 4, rulerTop + 17));
    }

    // Cursor vertical fijo de reproducción (Playhead)
    canvas.drawLine(
      Offset(playheadX, 0),
      Offset(playheadX, size.height),
      Paint()
        ..color = const Color(0xFF38BDF8)
        ..strokeWidth = 2.2,
    );
    final headPath = Path()
      ..moveTo(playheadX - 6, 0)
      ..lineTo(playheadX + 6, 0)
      ..lineTo(playheadX, 9)
      ..close();
    canvas.drawPath(headPath, Paint()..color = const Color(0xFF38BDF8));
  }

  @override
  bool shouldRepaint(covariant _TimelineBandPainter oldDelegate) {
    return oldDelegate.playheadTime != playheadTime ||
        oldDelegate.measures != measures ||
        oldDelegate.pixelsPerSecond != pixelsPerSecond ||
        oldDelegate.isPlaying != isPlaying ||
        oldDelegate.selectedBarIndex != selectedBarIndex ||
        oldDelegate.selectedBeatIndex != selectedBeatIndex ||
        oldDelegate.notation != notation;
  }
}
