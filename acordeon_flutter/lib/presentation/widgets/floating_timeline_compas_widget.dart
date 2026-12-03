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
    this.position = const Offset(280, 100),
    this.pixelsPerSecond = 96.0,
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
    pixelsPerSecond: (state.pixelsPerSecond + 20.0).clamp(42.0, 260.0),
  );
  void zoomOut() => state = state.copyWith(
    pixelsPerSecond: (state.pixelsPerSecond - 20.0).clamp(42.0, 260.0),
  );
}

final floatingTimelineProvider =
    NotifierProvider<FloatingTimelineController, FloatingTimelineState>(
      FloatingTimelineController.new,
    );

/// Widget flotante alterno al Grid de Compás:
/// - Ocupa ~1/4 del área de la pantalla.
/// - Fondo blanco por defecto que se colorea según el acorde activo:
///   Verde (Abre), Rojo (Cierra) o Azul (No definido), con texto blanco.
/// - Barra superior con todos los acordes reconocidos en el audio para insertarlos
///   directamente en la posición actual de la línea roja de reproducción.
/// - Banda interactiva con onda del audio, líneas verticales de acordes dragueables,
///   línea roja gruesa de reproducción, slider de desplazamiento y tiempo en s.ms.
class FloatingTimelineCompasWidget extends ConsumerStatefulWidget {
  const FloatingTimelineCompasWidget({super.key});

  @override
  ConsumerState<FloatingTimelineCompasWidget> createState() =>
      _FloatingTimelineCompasWidgetState();
}

class _FloatingTimelineCompasWidgetState
    extends ConsumerState<FloatingTimelineCompasWidget> {
  // Estado local del arrastre de un acorde sobre la línea de tiempo
  int? _dragFromBar;
  int? _dragFromBeat;
  String? _dragChordLabel;
  BellowsMode? _dragBellows;
  double? _dragCurrentX;

  String _formatSecondsMillis(double seconds) {
    final s = seconds.isFinite && seconds >= 0 ? seconds : 0.0;
    final mins = s ~/ 60;
    final remSec = s - mins * 60;
    final wholeSec = remSec.floor().toString().padLeft(2, '0');
    final millis = ((remSec - remSec.floor()) * 1000)
        .round()
        .clamp(0, 999)
        .toString()
        .padLeft(3, '0');
    if (mins > 0) {
      return '${mins.toString().padLeft(2, '0')}:$wholeSec.$millis s';
    }
    return '${s.toStringAsFixed(3)} s';
  }

  /// Devuelve el color de fondo según el fuelle del acorde activo (o blanco si no hay acorde).
  Color _bandBackgroundFor(MeasureBeat? activeBeat) {
    if (activeBeat == null || activeBeat.chord.trim().isEmpty) {
      return Colors.white;
    }
    switch (activeBeat.bellows) {
      case BellowsMode.pull:
        return const Color(0xFF16A34A); // Verde: Abre
      case BellowsMode.push:
        return const Color(0xFFDC2626); // Rojo: Cierra
      case BellowsMode.both:
        return const Color(0xFF0284C7); // Azul: No definido
    }
  }

  /// Extrae la lista ordenada de acordes únicos reconocidos en el audio (o usados en compases).
  List<String> _recognizedChords(AccordionSimulatorState state) {
    final seen = <String>{};
    final out = <String>[];

    final report = state.audioReport;
    if (report != null && report.chords.isNotEmpty) {
      for (final seg in report.chords) {
        final sym = seg.chordSymbol.trim();
        if (sym.isEmpty || sym == 'N.C.' || seg.quality == 'nc') continue;
        final formatted = ChordCatalog.formatChordForNotation(
          sym,
          state.notation,
        );
        if (seen.add(formatted)) {
          out.add(formatted);
        }
      }
    }

    // Incluir también cualquier acorde ya escrito en los compases que no esté en la lista
    for (final row in state.measures) {
      for (final beat in row.beats) {
        final c = beat.chord.trim();
        if (c.isEmpty) continue;
        final formatted = ChordCatalog.formatChordForNotation(c, state.notation);
        if (seen.add(formatted)) {
          out.add(formatted);
        }
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(floatingTimelineProvider);
    if (!ui.isVisible) return const SizedBox.shrink();

    final uiCtrl = ref.read(floatingTimelineProvider.notifier);
    final state = ref.watch(accordionSimulatorProvider);
    final notifier = ref.read(accordionSimulatorProvider.notifier);

    // ~1/4 de la dimensión de la pantalla (ancho ~56% × alto ~44% ≈ 25% del área)
    final screen = MediaQuery.sizeOf(context);
    final cardWidth = (screen.width * 0.56).clamp(520.0, 920.0);
    final cardHeight = (screen.height * 0.44).clamp(275.0, 420.0);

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

    final measuresDuration = state.measures.isNotEmpty
        ? firstOffset + (state.measures.length * 4) * spb
        : 60.0;
    final totalDuration = (state.totalAudioDuration > 0
            ? state.totalAudioDuration
            : (state.audioReport?.duration ?? measuresDuration))
        .clamp(1.0, double.infinity);

    // Tiempo actual de reproducción / compás
    final double playheadTime;
    if (state.isPlayingAudio) {
      playheadTime = (state.isAudioCoupled
              ? state.currentAudioTime
              : state.compasTime)
          .clamp(0.0, totalDuration);
    } else if (state.selectedBarIndex != null && state.measures.isNotEmpty) {
      final bIdx = state.selectedBarIndex!.clamp(0, state.measures.length - 1);
      final sIdx = (state.selectedBeatIndex ?? 0).clamp(0, 3);
      playheadTime = (firstOffset + (bIdx * 4 + sIdx) * spb).clamp(
        0.0,
        totalDuration,
      );
    } else {
      playheadTime = state.compasTime.clamp(0.0, totalDuration);
    }

    // Calcular beat activo bajo la línea roja
    final int currentFlatBeat =
        ((playheadTime - firstOffset) / spb).floor().clamp(
          0,
          (state.measures.length * 4 - 1).clamp(0, 100000),
        );
    final int activeBarIdx = state.selectedBarIndex != null &&
            state.selectedBarIndex! >= 0 &&
            state.selectedBarIndex! < state.measures.length
        ? state.selectedBarIndex!
        : (state.measures.isNotEmpty ? currentFlatBeat ~/ 4 : 0);
    final int activeBeatIdx = state.selectedBeatIndex != null &&
            state.selectedBeatIndex! >= 0 &&
            state.selectedBeatIndex! < 4
        ? state.selectedBeatIndex!
        : (currentFlatBeat % 4);

    final MeasureBeat? activeBeat =
        state.measures.isNotEmpty &&
            activeBarIdx >= 0 &&
            activeBarIdx < state.measures.length
        ? state.measures[activeBarIdx].beats[activeBeatIdx]
        : null;

    final bandBg = _bandBackgroundFor(activeBeat);
    final isColoredBand = bandBg != Colors.white;
    final bandTextColor = isColoredBand ? Colors.white : const Color(0xFF0F172A);
    final bandSubtleColor = isColoredBand
        ? Colors.white.withValues(alpha: 0.72)
        : const Color(0xFF64748B);

    final activeChordLabel =
        activeBeat != null && activeBeat.chord.trim().isNotEmpty
            ? ChordCatalog.formatChordForNotation(
                activeBeat.chord.trim(),
                state.notation,
              )
            : '—';

    final recognized = _recognizedChords(state);
    final waveformPeaks = notifier.getAudioWaveformPeaks(bins: 720);

    void seekToTime(double targetSec) {
      final clamped = targetSec.clamp(0.0, totalDuration);
      if (state.measures.isNotEmpty) {
        final flat = ((clamped - firstOffset) / spb).floor().clamp(
          0,
          state.measures.length * 4 - 1,
        );
        notifier.selectBeat(flat ~/ 4, flat % 4);
      }
      if (state.loadedAudioFileName != null) {
        notifier.seekAudio(clamped);
      }
    }

    ({int bar, int beat})? beatAtLocalX(double localX, double trackWidth) {
      if (state.measures.isEmpty || spb <= 0) return null;
      final playheadX = trackWidth * 0.24;
      final t = playheadTime + (localX - playheadX) / ui.pixelsPerSecond;
      final flat = ((t - firstOffset) / spb).round().clamp(
        0,
        state.measures.length * 4 - 1,
      );
      return (bar: flat ~/ 4, beat: flat % 4);
    }

    /// Inserta un acorde reconocido exactamente en el compás/pulso de la línea roja.
    void insertChordAtPlayhead(String chordSymbol) {
      if (state.measures.isEmpty) return;
      final flat = ((playheadTime - firstOffset) / spb).floor().clamp(
        0,
        state.measures.length * 4 - 1,
      );
      final targetBar = flat ~/ 4;
      final targetBeat = flat % 4;
      notifier.updateMeasureBeat(targetBar, targetBeat, chordSymbol);
      notifier.selectBeat(targetBar, targetBeat);
    }

    return Positioned(
      left: clampedX,
      top: clampedY,
      child: Material(
        color: Colors.transparent,
        child: AnimatedContainer(
          key: const ValueKey('floating_timeline_compas_card'),
          duration: const Duration(milliseconds: 160),
          width: cardWidth,
          height: cardHeight,
          decoration: BoxDecoration(
            color: bandBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isColoredBand
                  ? Colors.white.withValues(alpha: 0.45)
                  : const Color(0xFFCBD5E1),
              width: 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.24),
                blurRadius: 20,
                spreadRadius: 2,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            children: [
              // ── 1. Cabecera arrastrable ──
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (details) {
                  uiCtrl.setPosition(
                    Offset(
                      clampedX + details.delta.dx,
                      clampedY + details.delta.dy,
                    ),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: isColoredBand
                        ? Colors.black.withValues(alpha: 0.18)
                        : const Color(0xFFF8FAFC),
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(13),
                    ),
                    border: Border(
                      bottom: BorderSide(
                        color: isColoredBand
                            ? Colors.white.withValues(alpha: 0.25)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      FaIcon(
                        FontAwesomeIcons.gripVertical,
                        size: 11,
                        color: bandSubtleColor,
                      ),
                      const SizedBox(width: 7),
                      Text(
                        'Banda de Compás',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                          color: bandTextColor,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: isColoredBand
                              ? Colors.black.withValues(alpha: 0.35)
                              : const Color(0xFF0F172A),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          activeChordLabel,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'C${activeBarIdx + 1}.${activeBeatIdx + 1}  ·  ${_formatSecondsMillis(playheadTime)}  ·  ${bpm.round()} BPM',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w800,
                          color: bandTextColor,
                        ),
                      ),
                      const Spacer(),
                      // Play / Pausa
                      Tooltip(
                        message: state.isPlayingAudio
                            ? 'Pausar reproducción'
                            : 'Reproducir',
                        child: InkWell(
                          onTap: notifier.togglePlayAudio,
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            width: 26,
                            height: 26,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isColoredBand
                                  ? Colors.white.withValues(alpha: 0.22)
                                  : const Color(0xFF0284C7),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: FaIcon(
                              state.isPlayingAudio
                                  ? FontAwesomeIcons.pause
                                  : FontAwesomeIcons.play,
                              size: 11,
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
                              color: isColoredBand
                                  ? Colors.white.withValues(alpha: 0.16)
                                  : const Color(0xFFE2E8F0),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: FaIcon(
                              FontAwesomeIcons.magnifyingGlassMinus,
                              size: 10,
                              color: bandTextColor,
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
                              color: isColoredBand
                                  ? Colors.white.withValues(alpha: 0.16)
                                  : const Color(0xFFE2E8F0),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: FaIcon(
                              FontAwesomeIcons.magnifyingGlassPlus,
                              size: 10,
                              color: bandTextColor,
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
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: FaIcon(
                              FontAwesomeIcons.xmark,
                              size: 13,
                              color: bandTextColor,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // ── 2. Barra superior de acordes reconocidos en el audio (clic para insertar en la línea roja) ──
              Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: isColoredBand
                      ? Colors.black.withValues(alpha: 0.10)
                      : const Color(0xFFF1F5F9),
                  border: Border(
                    bottom: BorderSide(
                      color: isColoredBand
                          ? Colors.white.withValues(alpha: 0.22)
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Text(
                      'Acordes del audio:',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        color: bandSubtleColor,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: recognized.isEmpty
                          ? Text(
                              'Analiza un audio para ver sus acordes aquí y tocarlos para insertarlos en la línea roja.',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                fontStyle: FontStyle.italic,
                                color: bandSubtleColor,
                              ),
                            )
                          : ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: recognized.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 5),
                              itemBuilder: (context, idx) {
                                final chord = recognized[idx];
                                return Tooltip(
                                  message:
                                      'Insertar $chord en la línea roja (C${activeBarIdx + 1}.${activeBeatIdx + 1})',
                                  child: InkWell(
                                    key: ValueKey(
                                      'timeline_insert_chord_$chord',
                                    ),
                                    onTap: () => insertChordAtPlayhead(chord),
                                    borderRadius: BorderRadius.circular(6),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: isColoredBand
                                            ? Colors.white.withValues(
                                                alpha: 0.92,
                                              )
                                            : Colors.white,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: const Color(0xFF0284C7),
                                          width: 0.9,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const FaIcon(
                                            FontAwesomeIcons.plus,
                                            size: 8,
                                            color: Color(0xFF0284C7),
                                          ),
                                          const SizedBox(width: 3),
                                          Text(
                                            chord,
                                            style: const TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w900,
                                              color: Color(0xFF0F172A),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),

              // ── 3. Banda principal: Onda del audio + Líneas verticales + Acordes dragueables + Línea roja gruesa ──
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final trackWidth = constraints.maxWidth;
                    final trackHeight = constraints.maxHeight;
                    final playheadX = trackWidth * 0.24;

                    // Rango visible de acordes para renderizar sus badges dragueables
                    final minTime =
                        playheadTime -
                        (playheadX / ui.pixelsPerSecond) -
                        spb;
                    final maxTime =
                        playheadTime +
                        ((trackWidth - playheadX) / ui.pixelsPerSecond) +
                        spb;
                    final totalBeats = state.measures.length * 4;
                    final firstVis = totalBeats > 0
                        ? ((minTime - firstOffset) / spb)
                            .floor()
                            .clamp(0, totalBeats - 1)
                        : 0;
                    final lastVis = totalBeats > 0
                        ? ((maxTime - firstOffset) / spb)
                            .ceil()
                            .clamp(0, totalBeats - 1)
                        : -1;

                    final draggableBadges = <Widget>[];
                    for (var flat = firstVis; flat <= lastVis; flat++) {
                      final bIdx = flat ~/ 4;
                      final sIdx = flat % 4;
                      if (bIdx < 0 || bIdx >= state.measures.length) continue;
                      final beat = state.measures[bIdx].beats[sIdx];
                      final raw = beat.chord.trim();
                      if (raw.isEmpty) continue;

                      final beatTime = firstOffset + flat * spb;
                      final x =
                          playheadX + (beatTime - playheadTime) * ui.pixelsPerSecond;
                      final label = ChordCatalog.formatChordForNotation(
                        raw,
                        state.notation,
                      );
                      final isBeingDragged =
                          _dragFromBar == bIdx && _dragFromBeat == sIdx;

                      final Color badgeBg = switch (beat.bellows) {
                        BellowsMode.pull => const Color(0xFF16A34A),
                        BellowsMode.push => const Color(0xFFDC2626),
                        BellowsMode.both => const Color(0xFF0284C7),
                      };

                      draggableBadges.add(
                        Positioned(
                          left: (x - 2).clamp(-40.0, trackWidth + 40.0),
                          top: 24,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => seekToTime(beatTime),
                            onPanStart: (_) {
                              setState(() {
                                _dragFromBar = bIdx;
                                _dragFromBeat = sIdx;
                                _dragChordLabel = label;
                                _dragBellows = beat.bellows;
                                _dragCurrentX = x;
                              });
                            },
                            onPanUpdate: (details) {
                              setState(() {
                                _dragCurrentX = ((_dragCurrentX ?? x) +
                                        details.delta.dx)
                                    .clamp(0.0, trackWidth);
                              });
                            },
                            onPanEnd: (_) {
                              final dropX = _dragCurrentX;
                              final fromBar = _dragFromBar;
                              final fromBeat = _dragFromBeat;
                              setState(() {
                                _dragFromBar = null;
                                _dragFromBeat = null;
                                _dragChordLabel = null;
                                _dragBellows = null;
                                _dragCurrentX = null;
                              });
                              if (dropX != null &&
                                  fromBar != null &&
                                  fromBeat != null) {
                                final dest = beatAtLocalX(dropX, trackWidth);
                                if (dest != null) {
                                  notifier.moveMeasureBeatChord(
                                    fromBar: fromBar,
                                    fromBeat: fromBeat,
                                    toBar: dest.bar,
                                    toBeat: dest.beat,
                                  );
                                }
                              }
                            },
                            child: Tooltip(
                              message:
                                  'Arrastra $label para moverlo en la línea de tiempo',
                              child: Opacity(
                                opacity: isBeingDragged ? 0.35 : 1.0,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: badgeBg,
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: Colors.white,
                                      width: 1.2,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: 0.18,
                                        ),
                                        blurRadius: 3,
                                        offset: const Offset(0, 1),
                                      ),
                                    ],
                                  ),
                                  child: Text(
                                    label,
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }

                    // Previsualización flotante mientras se arrastra un acorde
                    final dragPreviewX = _dragCurrentX;
                    final dragPreviewDest = dragPreviewX != null
                        ? beatAtLocalX(dragPreviewX, trackWidth)
                        : null;

                    return Listener(
                      onPointerSignal: (event) {
                        if (event is PointerScrollEvent &&
                            !state.isPlayingAudio) {
                          final deltaSec =
                              (event.scrollDelta.dy / ui.pixelsPerSecond) * 0.8;
                          seekToTime(playheadTime + deltaSec);
                        }
                      },
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTapDown: (d) {
                          final targetSec =
                              playheadTime +
                              (d.localPosition.dx - playheadX) /
                                  ui.pixelsPerSecond;
                          seekToTime(targetSec);
                        },
                        child: ClipRect(
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: CustomPaint(
                                  size: Size(trackWidth, trackHeight),
                                  painter: _TimelineBandPainter(
                                    measures: state.measures,
                                    waveformPeaks: waveformPeaks,
                                    totalDuration: totalDuration,
                                    playheadTime: playheadTime,
                                    secondsPerBeat: spb,
                                    firstBeatOffset: firstOffset,
                                    pixelsPerSecond: ui.pixelsPerSecond,
                                    isColoredBand: isColoredBand,
                                    dragPreviewX: dragPreviewX,
                                  ),
                                ),
                              ),
                              ...draggableBadges,
                              if (dragPreviewX != null &&
                                  _dragChordLabel != null)
                                Positioned(
                                  left: (dragPreviewX - 2).clamp(
                                    0.0,
                                    (trackWidth - 70).clamp(0.0, trackWidth),
                                  ),
                                  top: 18,
                                  child: IgnorePointer(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: switch (_dragBellows) {
                                          BellowsMode.pull => const Color(
                                            0xFF16A34A,
                                          ),
                                          BellowsMode.push => const Color(
                                            0xFFDC2626,
                                          ),
                                          _ => const Color(0xFF0284C7),
                                        },
                                        borderRadius: BorderRadius.circular(5),
                                        border: Border.all(
                                          color: Colors.white,
                                          width: 1.8,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withValues(
                                              alpha: 0.35,
                                            ),
                                            blurRadius: 8,
                                          ),
                                        ],
                                      ),
                                      child: Text(
                                        dragPreviewDest != null
                                            ? '$_dragChordLabel → C${dragPreviewDest.bar + 1}.${dragPreviewDest.beat + 1}'
                                            : _dragChordLabel!,
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w900,
                                          color: Colors.white,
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
                  },
                ),
              ),

              // ── 4. Barra inferior con Slider de desplazamiento y tiempo en s.ms ──
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: isColoredBand
                      ? Colors.black.withValues(alpha: 0.18)
                      : const Color(0xFFF8FAFC),
                  borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(13),
                  ),
                  border: Border(
                    top: BorderSide(
                      color: isColoredBand
                          ? Colors.white.withValues(alpha: 0.25)
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 78,
                      child: Text(
                        _formatSecondsMillis(playheadTime),
                        style: TextStyle(
                          fontSize: 10,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w800,
                          color: bandTextColor,
                        ),
                      ),
                    ),
                    Expanded(
                      child: SizedBox(
                        height: 22,
                        child: SliderTheme(
                          data: SliderThemeData(
                            trackHeight: 4.0,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 6.5,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 11,
                            ),
                            activeTrackColor: isColoredBand
                                ? Colors.white
                                : const Color(0xFFDC2626),
                            inactiveTrackColor: isColoredBand
                                ? Colors.white.withValues(alpha: 0.30)
                                : const Color(0xFFCBD5E1),
                            thumbColor: isColoredBand
                                ? Colors.white
                                : const Color(0xFFDC2626),
                          ),
                          child: Slider(
                            key: const ValueKey('floating_timeline_slider'),
                            value: playheadTime.clamp(0.0, totalDuration),
                            min: 0.0,
                            max: totalDuration,
                            onChanged: seekToTime,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 78,
                      child: Text(
                        _formatSecondsMillis(totalDuration),
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 10,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w700,
                          color: bandSubtleColor,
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
}

class _TimelineBandPainter extends CustomPainter {
  final List<MeasureRow> measures;
  final List<double> waveformPeaks;
  final double totalDuration;
  final double playheadTime;
  final double secondsPerBeat;
  final double firstBeatOffset;
  final double pixelsPerSecond;
  final bool isColoredBand;
  final double? dragPreviewX;

  const _TimelineBandPainter({
    required this.measures,
    required this.waveformPeaks,
    required this.totalDuration,
    required this.playheadTime,
    required this.secondsPerBeat,
    required this.firstBeatOffset,
    required this.pixelsPerSecond,
    required this.isColoredBand,
    required this.dragPreviewX,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final playheadX = size.width * 0.24;
    const rulerTop = 20.0;
    final baselineY = size.height - 14.0;
    final waveCenterY = (rulerTop + 26.0 + baselineY) * 0.5;
    final waveMaxHalfH = ((baselineY - (rulerTop + 26.0)) * 0.44).clamp(
      12.0,
      58.0,
    );

    // Zona ya reproducida ligeramente sombreada
    canvas.drawRect(
      Rect.fromLTWH(0, 0, playheadX, size.height),
      Paint()
        ..color = isColoredBand
            ? Colors.black.withValues(alpha: 0.14)
            : const Color(0xFFF1F5F9).withValues(alpha: 0.72),
    );

    // 1. Onda del audio sincronizada con la línea de tiempo
    if (waveformPeaks.isNotEmpty && totalDuration > 0) {
      final nBins = waveformPeaks.length;
      final wavePaint = Paint()
        ..color = isColoredBand
            ? Colors.white.withValues(alpha: 0.34)
            : const Color(0xFF94A3B8).withValues(alpha: 0.50)
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round;

      final playedWavePaint = Paint()
        ..color = isColoredBand
            ? Colors.white.withValues(alpha: 0.58)
            : const Color(0xFF0284C7).withValues(alpha: 0.55)
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round;

      final stepPx = 3.0;
      for (double x = 0; x <= size.width; x += stepPx) {
        final t = playheadTime + (x - playheadX) / pixelsPerSecond;
        if (t < 0 || t > totalDuration) continue;
        final binIdx = ((t / totalDuration) * (nBins - 1))
            .round()
            .clamp(0, nBins - 1);
        final amp = waveformPeaks[binIdx];
        final halfH = (amp * waveMaxHalfH).clamp(2.0, waveMaxHalfH);
        canvas.drawLine(
          Offset(x, waveCenterY - halfH),
          Offset(x, waveCenterY + halfH),
          x <= playheadX ? playedWavePaint : wavePaint,
        );
      }
    }

    // Líneas horizontales guía
    final guideColor = isColoredBand
        ? Colors.white.withValues(alpha: 0.25)
        : const Color(0xFFE2E8F0);
    canvas.drawLine(
      Offset(0, rulerTop),
      Offset(size.width, rulerTop),
      Paint()
        ..color = guideColor
        ..strokeWidth = 1.0,
    );
    canvas.drawLine(
      Offset(0, baselineY),
      Offset(size.width, baselineY),
      Paint()
        ..color = isColoredBand
            ? Colors.white.withValues(alpha: 0.45)
            : const Color(0xFFCBD5E1)
        ..strokeWidth = 1.4,
    );

    if (measures.isNotEmpty && secondsPerBeat > 0) {
      final minTime =
          playheadTime - (playheadX / pixelsPerSecond) - secondsPerBeat;
      final maxTime =
          playheadTime +
          ((size.width - playheadX) / pixelsPerSecond) +
          secondsPerBeat;

      final totalBeats = measures.length * 4;
      final firstVisibleBeat = ((minTime - firstBeatOffset) / secondsPerBeat)
          .floor()
          .clamp(0, totalBeats - 1);
      final lastVisibleBeat = ((maxTime - firstBeatOffset) / secondsPerBeat)
          .ceil()
          .clamp(0, totalBeats - 1);

      final barLinePaint = Paint()
        ..color = isColoredBand
            ? Colors.white.withValues(alpha: 0.32)
            : const Color(0xFFCBD5E1)
        ..strokeWidth = 1.1;
      final beatTickPaint = Paint()
        ..color = isColoredBand
            ? Colors.white.withValues(alpha: 0.18)
            : const Color(0xFFE2E8F0)
        ..strokeWidth = 0.9;

      for (var flat = firstVisibleBeat; flat <= lastVisibleBeat; flat++) {
        final barIdx = flat ~/ 4;
        final beatIdx = flat % 4;
        if (barIdx < 0 || barIdx >= measures.length) continue;

        final beatTime = firstBeatOffset + flat * secondsPerBeat;
        final x = playheadX + (beatTime - playheadTime) * pixelsPerSecond;

        if (beatIdx == 0) {
          canvas.drawLine(
            Offset(x, rulerTop),
            Offset(x, baselineY + 4),
            barLinePaint,
          );
          final barTp = TextPainter(
            text: TextSpan(
              text: '${measures[barIdx].barNumber}',
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                color: isColoredBand
                    ? Colors.white.withValues(alpha: 0.85)
                    : const Color(0xFF475569),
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

        // Línea vertical para cada acorde registrado
        final beat = measures[barIdx].beats[beatIdx];
        if (beat.chord.trim().isEmpty) continue;

        final Color lineColor = isColoredBand
            ? Colors.white.withValues(alpha: 0.92)
            : switch (beat.bellows) {
                BellowsMode.pull => const Color(0xFF16A34A),
                BellowsMode.push => const Color(0xFFDC2626),
                BellowsMode.both => const Color(0xFF0284C7),
              };

        canvas.drawLine(
          Offset(x, rulerTop + 16),
          Offset(x, baselineY),
          Paint()
            ..color = lineColor
            ..strokeWidth = 2.2,
        );
        canvas.drawCircle(
          Offset(x, baselineY),
          3.4,
          Paint()..color = lineColor,
        );
      }
    }

    // Guía vertical de destino durante el arrastre de un acorde
    if (dragPreviewX != null) {
      canvas.drawLine(
        Offset(dragPreviewX!, rulerTop),
        Offset(dragPreviewX!, baselineY),
        Paint()
          ..color = isColoredBand ? Colors.white : const Color(0xFF0F172A)
          ..strokeWidth = 2.0,
      );
    }

    // Línea vertical GRUESA de color ROJO para el cursor de reproducción
    const redPlayhead = Color(0xFFDC2626);
    canvas.drawLine(
      Offset(playheadX, 0),
      Offset(playheadX, size.height),
      Paint()
        ..color = Colors.white.withValues(alpha: isColoredBand ? 0.85 : 0.0)
        ..strokeWidth = 6.0,
    );
    canvas.drawLine(
      Offset(playheadX, 0),
      Offset(playheadX, size.height),
      Paint()
        ..color = redPlayhead
        ..strokeWidth = 3.8,
    );
    final headPath = Path()
      ..moveTo(playheadX - 7, 0)
      ..lineTo(playheadX + 7, 0)
      ..lineTo(playheadX, 11)
      ..close();
    canvas.drawPath(headPath, Paint()..color = redPlayhead);
  }

  @override
  bool shouldRepaint(covariant _TimelineBandPainter oldDelegate) {
    return oldDelegate.playheadTime != playheadTime ||
        oldDelegate.measures != measures ||
        oldDelegate.waveformPeaks != waveformPeaks ||
        oldDelegate.pixelsPerSecond != pixelsPerSecond ||
        oldDelegate.isColoredBand != isColoredBand ||
        oldDelegate.dragPreviewX != dragPreviewX;
  }
}
