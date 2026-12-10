import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/constants/enums.dart';
import '../../domain/theory/chord_catalog.dart';
import '../controllers/accordion_controller.dart';
import 'active_chord_banner_widget.dart';

/// Estado de visibilidad, posición, tamaño, maximizado y zoom de la Banda Flotante de Compás.
class FloatingTimelineState {
  final bool isVisible;
  final Offset position;
  final Size? customSize;
  final bool isMaximized;
  final double pixelsPerSecond;

  const FloatingTimelineState({
    this.isVisible = false,
    this.position = const Offset(220, 90),
    this.customSize,
    this.isMaximized = false,
    this.pixelsPerSecond = 104.0,
  });

  FloatingTimelineState copyWith({
    bool? isVisible,
    Offset? position,
    Size? customSize,
    bool? isMaximized,
    double? pixelsPerSecond,
  }) {
    return FloatingTimelineState(
      isVisible: isVisible ?? this.isVisible,
      position: position ?? this.position,
      customSize: customSize ?? this.customSize,
      isMaximized: isMaximized ?? this.isMaximized,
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
  void setCustomSize(Size size) =>
      state = state.copyWith(customSize: size, isMaximized: false);
  void toggleMaximize() =>
      state = state.copyWith(isMaximized: !state.isMaximized);
  void zoomIn() => state = state.copyWith(
    pixelsPerSecond: (state.pixelsPerSecond + 22.0).clamp(48.0, 280.0),
  );
  void zoomOut() => state = state.copyWith(
    pixelsPerSecond: (state.pixelsPerSecond - 22.0).clamp(48.0, 280.0),
  );
}

final floatingTimelineProvider =
    NotifierProvider<FloatingTimelineController, FloatingTimelineState>(
      FloatingTimelineController.new,
    );

/// Widget flotante alterno al Grid de Compás:
/// - Redimensionable desde la esquina inferior derecha y con botón Maximizar/Restaurar.
/// - Fondo blanco general; resalta únicamente el segmento del compás activo en la banda
///   (Verde = Abre, Rojo = Cierra, Azul = No definido) con texto blanco.
/// - Orden vertical: Cabecera → Acordes reconocidos del audio → Slider → Controles → Onda.
/// - El cabezal rojo de la onda concentra el tiempo, Play/Pausa, -5 s y una
///   manija de arrastre; sobre la onda hay una scrollbar horizontal.
/// - La barra espaciadora marca cambios de acorde durante la reproducción
///   (punto rojo) y luego el punto se puede seleccionar para asignarle un acorde.
class FloatingTimelineCompasWidget extends ConsumerStatefulWidget {
  final bool isEmbedded;
  final double? embeddedWidth;
  final double? embeddedHeight;

  const FloatingTimelineCompasWidget({
    super.key,
    this.isEmbedded = false,
    this.embeddedWidth,
    this.embeddedHeight,
  });

  @override
  ConsumerState<FloatingTimelineCompasWidget> createState() =>
      _FloatingTimelineCompasWidgetState();
}

class _FloatingTimelineCompasWidgetState
    extends ConsumerState<FloatingTimelineCompasWidget> {
  int? _dragFromBar;
  int? _dragFromBeat;
  String? _dragChordLabel;
  BellowsMode? _dragBellows;
  double? _dragCurrentX;
  int? _selectedChordBar;
  int? _selectedChordBeat;

  /// Claves planas (`compás * 4 + tiempo`) de las etiquetas de acorde
  /// seleccionadas con Ctrl/Cmd. Se usa para selección múltiple.
  final Set<int> _multiSelectedChordKeys = <int>{};
  bool _isOptimizingSegment = false;
  int _minConfidencePercent = 60;
  double? _waveSelectAnchorSec;
  double? _waveSelectEdgeSec;

  /// Nodo de foco para capturar la barra espaciadora (marcar cambios de acorde)
  /// y Suprimir/Retroceso (borrar acordes marcados) mientras la banda está activa.
  final FocusNode _timelineFocusNode = FocusNode(
    debugLabel: 'floating_timeline_focus',
  );

  /// Tiempos (s) de los cambios de acorde marcados con la barra espaciadora.
  final List<double> _changeMarkerTimes = <double>[];
  double? _selectedChangeMarkerTime;

  /// Ancla del arrastre continuo del cabezal / scrollbar horizontal.
  double? _scrubAnchorTime;

  /// Último tiempo del cabezal calculado en [build], usado por el teclado.
  double _lastPlayheadTime = 0.0;

  @override
  void dispose() {
    _timelineFocusNode.dispose();
    super.dispose();
  }

  int? _changeMarkerIndexAt(double time) {
    for (var i = 0; i < _changeMarkerTimes.length; i++) {
      if ((_changeMarkerTimes[i] - time).abs() <= 0.05) return i;
    }
    return null;
  }

  void _addChangeMarker(double time) {
    final clamped = time.isFinite && time > 0 ? time : 0.0;
    if (_changeMarkerTimes.any((m) => (m - clamped).abs() < 0.12)) return;
    setState(() {
      _changeMarkerTimes.add(clamped);
      _changeMarkerTimes.sort();
    });
  }

  void _removeChangeMarker(double time) {
    setState(() {
      _changeMarkerTimes.removeWhere((m) => (m - time).abs() <= 0.05);
      if (_selectedChangeMarkerTime != null &&
          (_selectedChangeMarkerTime! - time).abs() <= 0.05) {
        _selectedChangeMarkerTime = null;
      }
    });
  }

  KeyEventResult _handleTimelineKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final state = ref.read(accordionSimulatorProvider);

    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (_waveSelectAnchorSec != null || state.hasValidLoopAb) {
        setState(() {
          _waveSelectAnchorSec = null;
          _waveSelectEdgeSec = null;
        });
        ref.read(accordionSimulatorProvider.notifier).clearLoopAb();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (HardwareKeyboard.instance.isShiftPressed &&
        (event.logicalKey == LogicalKeyboardKey.arrowRight ||
            event.logicalKey == LogicalKeyboardKey.arrowLeft)) {
      const stepSec = 0.050; // 50 ms de precisión sobre la onda
      final delta = event.logicalKey == LogicalKeyboardKey.arrowRight
          ? stepSec
          : -stepSec;
      final maxDur = state.totalAudioDuration > 0
          ? state.totalAudioDuration
          : (state.audioReport?.duration ?? 180.0);
      final currentPos = _lastPlayheadTime.clamp(0.0, maxDur);
      final anchor = _waveSelectAnchorSec ?? currentPos;
      final nextEdge =
          ((_waveSelectEdgeSec ?? currentPos) + delta).clamp(0.0, maxDur);

      setState(() {
        _waveSelectAnchorSec = anchor;
        _waveSelectEdgeSec = nextEdge;
      });

      final notifier = ref.read(accordionSimulatorProvider.notifier);
      final a = math.min(anchor, nextEdge);
      final b = math.max(anchor, nextEdge);
      if ((b - a) > 0.005) {
        notifier.setLoopPointA(a);
        notifier.setLoopPointB(b);
      }
      if (state.loadedAudioFileName != null) {
        notifier.seekAudio(nextEdge);
      }
      return KeyEventResult.handled;
    }

    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    if (event.logicalKey == LogicalKeyboardKey.space) {
      // Solo se marcan cambios mientras el audio se está reproduciendo.
      if (!state.isPlayingAudio) return KeyEventResult.ignored;
      final time = state.isAudioCoupled
          ? state.currentAudioTime
          : (state.currentCompasTime ?? state.currentAudioTime);
      _addChangeMarker(time > 0 ? time : _lastPlayheadTime);
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.delete ||
        event.logicalKey == LogicalKeyboardKey.backspace) {
      final notifier = ref.read(accordionSimulatorProvider.notifier);

      // 1) Un punto de cambio seleccionado se elimina primero.
      final markerTime = _selectedChangeMarkerTime;
      if (markerTime != null) {
        _removeChangeMarker(markerTime);
        return KeyEventResult.handled;
      }

      // 2) Acordes marcados con Ctrl/Cmd en la onda.
      final markedEntries = _multiSelectedChordKeys
          .map((key) => (bar: key ~/ 4, beat: key % 4))
          .where(
            (e) =>
                e.bar >= 0 &&
                e.bar < state.measures.length &&
                e.beat >= 0 &&
                e.beat < state.measures[e.bar].beats.length &&
                state.measures[e.bar].beats[e.beat].chord.trim().isNotEmpty,
          )
          .toList();
      if (markedEntries.isNotEmpty) {
        for (final entry in markedEntries) {
          notifier.updateMeasureBeat(entry.bar, entry.beat, '');
        }
        setState(_clearChordSelection);
        return KeyEventResult.handled;
      }

      // 3) Acorde seleccionado individualmente.
      final bar = _selectedChordBar;
      final beat = _selectedChordBeat;
      if (bar != null &&
          beat != null &&
          bar >= 0 &&
          bar < state.measures.length &&
          beat >= 0 &&
          beat < state.measures[bar].beats.length &&
          state.measures[bar].beats[beat].chord.trim().isNotEmpty) {
        notifier.updateMeasureBeat(bar, beat, '');
        setState(_clearChordSelection);
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  Future<void> _openMarkerChordDialog(double markerTime) async {
    final state = ref.read(accordionSimulatorProvider);
    if (state.measures.isEmpty) return;

    final bpm = (state.audioReport?.effectiveBpm ?? state.manualMetronomeBpm)
        .clamp(40.0, 260.0);
    final secondsPerBeat = 60.0 / bpm;
    final firstOffset = state.audioReport?.firstBeatOffset ?? 0.0;
    final flat = ((markerTime - firstOffset) / secondsPerBeat).round().clamp(
      0,
      state.measures.length * 4 - 1,
    );
    final barIdx = flat ~/ 4;
    final beatIdx = flat % 4;
    final cell = state.measures[barIdx].beats[beatIdx];

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => _TimelineChordEditorDialog(
        initialChord: cell.chord.trim(),
        initialBellows: cell.bellows,
        notation: state.notation,
        barNumber: barIdx + 1,
        beatNumber: beatIdx + 1,
        onApply: (newChord, newBellows) {
          ref
              .read(accordionSimulatorProvider.notifier)
              .updateBeatChordAndBellows(
                barIndex: barIdx,
                beatIndex: beatIdx,
                chord: newChord,
                bellows: newBellows,
              );
          if (!mounted) return;
          setState(() {
            _changeMarkerTimes.removeWhere(
              (m) => (m - markerTime).abs() <= 0.05,
            );
            _selectedChangeMarkerTime = null;
            _multiSelectedChordKeys.clear();
            _selectedChordBar = barIdx;
            _selectedChordBeat = beatIdx;
          });
        },
      ),
    );
  }

  /// `true` mientras se mantiene pulsado Ctrl (Windows/Linux) o Cmd (macOS).
  bool get _isMultiSelectModifierPressed =>
      HardwareKeyboard.instance.isControlPressed ||
      HardwareKeyboard.instance.isMetaPressed;

  void _clearChordSelection() {
    _multiSelectedChordKeys.clear();
    _selectedChordBar = null;
    _selectedChordBeat = null;
  }

  static String _formatSecondsMillis(double seconds) {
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
      return '${mins.toString().padLeft(2, '0')}:$wholeSec.$millis';
    }
    return '${s.toStringAsFixed(3)}s';
  }

  /// Color del segmento del compás activo según el fuelle del acorde seleccionado/activo.
  Color _activeSegmentColor(MeasureBeat? activeBeat) {
    if (activeBeat == null || activeBeat.chord.trim().isEmpty) {
      return const Color(0xFF0284C7); // Azul cuando no está definido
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

    for (final row in state.measures) {
      for (final beat in row.beats) {
        final c = beat.chord.trim();
        if (c.isEmpty) continue;
        final formatted = ChordCatalog.formatChordForNotation(
          c,
          state.notation,
        );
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
    if (!widget.isEmbedded && !ui.isVisible) return const SizedBox.shrink();

    final uiCtrl = ref.read(floatingTimelineProvider.notifier);
    final state = ref.watch(accordionSimulatorProvider);
    final notifier = ref.read(accordionSimulatorProvider.notifier);

    final screen = MediaQuery.sizeOf(context);
    final defaultWidth = (screen.width * 0.62).clamp(580.0, 1020.0);
    final defaultHeight = (screen.height * 0.48).clamp(320.0, 480.0);

    final double cardWidth;
    final double cardHeight;
    final double clampedX;
    final double clampedY;

    if (widget.isEmbedded) {
      cardWidth = widget.embeddedWidth ?? 480.0;
      cardHeight = widget.embeddedHeight ?? 500.0;
      clampedX = 0.0;
      clampedY = 0.0;
    } else if (ui.isMaximized) {
      cardWidth = (screen.width - 24.0).clamp(520.0, double.infinity);
      cardHeight = (screen.height - 24.0).clamp(300.0, double.infinity);
      clampedX = 12.0;
      clampedY = 12.0;
    } else {
      cardWidth = (ui.customSize?.width ?? defaultWidth).clamp(
        520.0,
        (screen.width - 16.0).clamp(520.0, double.infinity),
      );
      cardHeight = (ui.customSize?.height ?? defaultHeight).clamp(
        300.0,
        (screen.height - 16.0).clamp(300.0, double.infinity),
      );
      clampedX = ui.position.dx.clamp(
        8.0,
        (screen.width - cardWidth - 8.0).clamp(8.0, double.infinity),
      );
      clampedY = ui.position.dy.clamp(
        8.0,
        (screen.height - cardHeight - 8.0).clamp(8.0, double.infinity),
      );
    }

    final bpm = (state.audioReport?.effectiveBpm ?? state.manualMetronomeBpm)
        .clamp(40.0, 260.0);
    final spb = 60.0 / bpm;
    final firstOffset = state.audioReport?.firstBeatOffset ?? 0.0;

    final measuresDuration = state.measures.isNotEmpty
        ? firstOffset + (state.measures.length * 4) * spb
        : 60.0;
    final totalDuration =
        (state.totalAudioDuration > 0
                ? state.totalAudioDuration
                : (state.audioReport?.duration ?? measuresDuration))
            .clamp(1.0, double.infinity);

    final double playheadTime;
    if (state.isPlayingAudio) {
      playheadTime =
          (state.isAudioCoupled ? state.currentAudioTime : state.compasTime)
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
    _lastPlayheadTime = playheadTime;

    final int currentFlatBeat = ((playheadTime - firstOffset) / spb)
        .floor()
        .clamp(0, (state.measures.length * 4 - 1).clamp(0, 100000));
    final int activeBarIdx = state.isPlayingAudio
        ? (state.measures.isNotEmpty ? currentFlatBeat ~/ 4 : 0)
        : (state.selectedBarIndex != null &&
                  state.selectedBarIndex! >= 0 &&
                  state.selectedBarIndex! < state.measures.length
              ? state.selectedBarIndex!
              : (state.measures.isNotEmpty ? currentFlatBeat ~/ 4 : 0));
    final int activeBeatIdx = state.isPlayingAudio
        ? (currentFlatBeat % 4)
        : (state.selectedBeatIndex != null &&
                  state.selectedBeatIndex! >= 0 &&
                  state.selectedBeatIndex! < 4
              ? state.selectedBeatIndex!
              : (currentFlatBeat % 4));

    final MeasureBeat? activeBeat =
        state.measures.isNotEmpty &&
            activeBarIdx >= 0 &&
            activeBarIdx < state.measures.length
        ? state.measures[activeBarIdx].beats[activeBeatIdx]
        : null;

    // Si la casilla exacta está vacía, buscar el último acorde del compás activo para colorear el segmento
    MeasureBeat? effectiveMeasureBeat = activeBeat;
    if ((effectiveMeasureBeat == null ||
            effectiveMeasureBeat.chord.trim().isEmpty) &&
        state.measures.isNotEmpty &&
        activeBarIdx >= 0 &&
        activeBarIdx < state.measures.length) {
      final rowBeats = state.measures[activeBarIdx].beats;
      for (var i = activeBeatIdx; i >= 0; i--) {
        if (rowBeats[i].chord.trim().isNotEmpty) {
          effectiveMeasureBeat = rowBeats[i];
          break;
        }
      }
      if (effectiveMeasureBeat == null ||
          effectiveMeasureBeat.chord.trim().isEmpty) {
        for (final b in rowBeats) {
          if (b.chord.trim().isNotEmpty) {
            effectiveMeasureBeat = b;
            break;
          }
        }
      }
    }

    final activeSegmentColor = _activeSegmentColor(effectiveMeasureBeat);

    final reportChords = state.audioReport?.chords;
    final recognized = reportChords != null
        ? reportChords
            .where((c) => (c.confidence * 100.0) >= _minConfidencePercent)
            .map((c) => c.chordName)
            .toSet()
            .toList()
        : _recognizedChords(state);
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

    void insertChordAtPlayhead(String chordSymbol) {
      if (state.measures.isEmpty) return;
      final totalBeats = state.measures.length * 4;
      if (state.hasValidLoopAb) {
        final startFlat = ((state.loopStartSec! - firstOffset) / spb)
            .floor()
            .clamp(0, totalBeats - 1);
        final endFlat = ((state.loopEndSec! - firstOffset) / spb)
            .floor()
            .clamp(startFlat, totalBeats - 1);
        final targetBar = startFlat ~/ 4;
        final targetBeat = startFlat % 4;
        notifier.updateMeasureBeat(targetBar, targetBeat, chordSymbol);
        for (var f = startFlat + 1; f <= endFlat; f++) {
          notifier.updateMeasureBeat(f ~/ 4, f % 4, '');
        }
        notifier.selectBeat(targetBar, targetBeat);
        notifier.auditionBeatChord(targetBar, targetBeat);
        setState(() {
          _selectedChordBar = targetBar;
          _selectedChordBeat = targetBeat;
        });
        return;
      }

      final flat = ((playheadTime - firstOffset) / spb).floor().clamp(
        0,
        totalBeats - 1,
      );
      final targetBar = flat ~/ 4;
      final targetBeat = flat % 4;
      notifier.updateMeasureBeat(targetBar, targetBeat, chordSymbol);
      notifier.selectBeat(targetBar, targetBeat);
      notifier.auditionBeatChord(targetBar, targetBeat);
      setState(() {
        // Al asignar el acorde, el punto rojo del cambio ya no es necesario.
        _changeMarkerTimes.removeWhere(
          (m) => (m - playheadTime).abs() <= spb * 0.5,
        );
        if (_selectedChangeMarkerTime != null &&
            (_selectedChangeMarkerTime! - playheadTime).abs() <= spb * 0.5) {
          _selectedChangeMarkerTime = null;
        }
        _multiSelectedChordKeys.clear();
        _selectedChordBar = targetBar;
        _selectedChordBeat = targetBeat;
      });
    }

    final sliderRatio = totalDuration > 0
        ? (playheadTime / totalDuration).clamp(0.0, 1.0)
        : 0.0;

    // Etiquetas seleccionadas con Ctrl: solo cuentan las casillas que siguen
    // existiendo y que tienen un acorde no vacío.
    final multiSelectedEntries =
        _multiSelectedChordKeys
            .map((key) => (bar: key ~/ 4, beat: key % 4))
            .where(
              (e) =>
                  e.bar >= 0 &&
                  e.bar < state.measures.length &&
                  e.beat >= 0 &&
                  e.beat < state.measures[e.bar].beats.length &&
                  state.measures[e.bar].beats[e.beat].chord.trim().isNotEmpty,
            )
            .toList()
          ..sort((a, b) => (a.bar * 4 + a.beat).compareTo(b.bar * 4 + b.beat));
    final bool hasMultiSelection = multiSelectedEntries.length > 1;

    String multiSelectionSummary() {
      final labels = multiSelectedEntries
          .map(
            (e) => ChordCatalog.formatChordForNotation(
              state.measures[e.bar].beats[e.beat].chord.trim(),
              state.notation,
            ),
          )
          .toList();
      final visible = labels.take(3).join(', ');
      final suffix = labels.length > 3 ? '…' : '';
      return '$visible$suffix';
    }

    void deleteSelectedChords() {
      if (multiSelectedEntries.isEmpty) return;
      for (final entry in multiSelectedEntries) {
        notifier.updateMeasureBeat(entry.bar, entry.beat, '');
      }
      setState(_clearChordSelection);
    }

    // Resolver acorde seleccionado en la línea de tiempo para el panel contextual
    int? ctxBar = _selectedChordBar ?? state.selectedBarIndex;
    int? ctxBeat = _selectedChordBeat ?? state.selectedBeatIndex;
    MeasureBeat? selectedChordCell;
    if (ctxBar != null &&
        ctxBeat != null &&
        ctxBar >= 0 &&
        ctxBar < state.measures.length &&
        ctxBeat >= 0 &&
        ctxBeat < 4) {
      final candidate = state.measures[ctxBar].beats[ctxBeat];
      if (candidate.chord.trim().isNotEmpty) {
        selectedChordCell = candidate;
      } else {
        ctxBar = null;
        ctxBeat = null;
      }
    } else {
      ctxBar = null;
      ctxBeat = null;
    }

    final bool canOptimizeSegment =
        state.hasValidLoopAb || selectedChordCell != null || hasMultiSelection;
    final bool hasAudio =
        state.loadedAudioFileName != null || state.audioReport != null;

    /// Toggle de detección automática de acordes al cargar/emitir audio.
    ///
    /// {P}: no hay escaneo en curso.
    /// {Q}: alterna `isAutoChordScanOnLoadEnabled`; al activar con audio cargado
    /// dispara escaneo en segundo plano; al desactivar borra resultados.
    Future<void> handleToggleAutoChordScan() async {
      if (state.isScanningChords) return;
      final wasEnabled = state.isAutoChordScanOnLoadEnabled;
      final result = await notifier.toggleAutoChordScanOnLoad();
      if (!context.mounted) return;
      final String message;
      if (wasEnabled) {
        message = 'Detección automática desactivada y acordes escaneados borrados.';
      } else if (result is AudioAnalysisSuccess) {
        message =
            'Detección automática activada: ${result.report.chords.length} acordes detectados.';
      } else if (result is AudioLoadFailure) {
        message = 'Detección automática activada, pero no se pudo escanear: ${result.message}';
      } else {
        message = hasAudio
            ? 'Detección automática activada.'
            : 'Detección automática activada: se escaneará al cargar audio.';
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(message), duration: const Duration(seconds: 3)),
        );
    }

    Future<void> handleOptimizeSegment() async {
      if (_isOptimizingSegment || !canOptimizeSegment) return;
      final double segStart;
      final double segEnd;
      if (state.hasValidLoopAb) {
        segStart = state.loopStartSec!;
        segEnd = state.loopEndSec!;
      } else if (hasMultiSelection) {
        final first = multiSelectedEntries.first;
        final last = multiSelectedEntries.last;
        segStart = firstOffset + (first.bar * 4 + first.beat) * spb;
        segEnd = firstOffset + ((last.bar * 4 + last.beat) + 1) * spb;
      } else if (ctxBar != null) {
        segStart = firstOffset + (ctxBar * 4) * spb;
        segEnd = firstOffset + ((ctxBar + 1) * 4) * spb;
      } else {
        return;
      }
      setState(() => _isOptimizingSegment = true);
      try {
        await notifier.optimizeChordsInInterval(segStart, segEnd);
      } finally {
        if (mounted) {
          setState(() => _isOptimizingSegment = false);
        }
      }
    }

    Future<void> openChordEditorDialog(
      int barIdx,
      int beatIdx,
      MeasureBeat cell,
    ) async {
      await showDialog<void>(
        context: context,
        builder: (dialogCtx) => _TimelineChordEditorDialog(
          initialChord: cell.chord.trim(),
          initialBellows: cell.bellows,
          notation: state.notation,
          barNumber: barIdx + 1,
          beatNumber: beatIdx + 1,
          onApply: (newChord, newBellows) {
            notifier.updateBeatChordAndBellows(
              barIndex: barIdx,
              beatIndex: beatIdx,
              chord: newChord,
              bellows: newBellows,
            );
            notifier.auditionBeatChord(barIdx, beatIdx);
          },
        ),
      );
    }

    final cardWidget = Material(
        color: Colors.transparent,
        child: Container(
          key: const ValueKey('floating_timeline_compas_card'),
          width: widget.isEmbedded ? double.infinity : cardWidth,
          height: cardHeight,
          decoration: BoxDecoration(
            color: context.palette.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: context.palette.border, width: 1.4),
            boxShadow: [
              BoxShadow(
                color: context.palette.shadow.withValues(alpha: 0.24),
                blurRadius: 20,
                spreadRadius: 2,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Listener(
            onPointerDown: (_) => _timelineFocusNode.requestFocus(),
            child: Focus(
              focusNode: _timelineFocusNode,
              onKeyEvent: _handleTimelineKey,
              child: Stack(
                children: [
                  Column(
                    children: [
                      // ── 1. Cabecera arrastrable con Maximizar y Cerrar ──
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onDoubleTap: uiCtrl.toggleMaximize,
                        onPanUpdate: ui.isMaximized
                            ? null
                            : (details) {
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
                            color: context.palette.surfaceMuted,
                            borderRadius: BorderRadius.vertical(
                              top: Radius.circular(13),
                            ),
                            border: Border(
                              bottom: BorderSide(color: context.palette.borderSubtle),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'Banda de Compás',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w900,
                                        color: context.palette.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'C${activeBarIdx + 1}.${activeBeatIdx + 1} [${_formatSecondsMillis(playheadTime)}] · ${bpm.round()} BPM',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        color: context.palette.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              // Zoom - / + (ocupan el alto de ambas filas)
                              Tooltip(
                                message: 'Alejar línea de tiempo',
                                child: InkWell(
                                  onTap: uiCtrl.zoomOut,
                                  borderRadius: BorderRadius.circular(8),
                                  child: Container(
                                    width: 48,
                                    height: 48,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: context.palette.borderSubtle,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: FaIcon(
                                      FontAwesomeIcons.magnifyingGlassMinus,
                                      size: 16,
                                      color: context.palette.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Tooltip(
                                message: 'Acercar línea de tiempo',
                                child: InkWell(
                                  onTap: uiCtrl.zoomIn,
                                  borderRadius: BorderRadius.circular(8),
                                  child: Container(
                                    width: 48,
                                    height: 48,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: context.palette.borderSubtle,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: FaIcon(
                                      FontAwesomeIcons.magnifyingGlassPlus,
                                      size: 16,
                                      color: context.palette.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // ── 3. Barra de desplazamiento (Slider) debajo de los acordes y SOBRE los controles ──
                      Container(
                        height: 46,
                        padding: const EdgeInsets.fromLTRB(10, 2, 10, 2),
                        decoration: BoxDecoration(
                          color: context.palette.surfaceMuted,
                          border: Border(
                            bottom: BorderSide(color: context.palette.borderSubtle),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(bottom: 5),
                              child: Text(
                                '0.000s',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w700,
                                  color: context.palette.textMuted,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: LayoutBuilder(
                                builder: (context, sliderConstraints) {
                                  const thumbMargin = 10.0;
                                  const pillWidth = 66.0;
                                  final usableW =
                                      (sliderConstraints.maxWidth -
                                              thumbMargin * 2)
                                          .clamp(1.0, double.infinity);
                                  final thumbCenterX =
                                      thumbMargin + sliderRatio * usableW;
                                  final pillLeft =
                                      (thumbCenterX - pillWidth / 2).clamp(
                                        0.0,
                                        (sliderConstraints.maxWidth - pillWidth)
                                            .clamp(0.0, double.infinity),
                                      );

                                  final loopA = state.loopStartSec;
                                  final loopB = state.loopEndSec;

                                  return Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      if (loopA != null &&
                                          loopB != null &&
                                          loopB > loopA &&
                                          totalDuration > 0)
                                        Positioned(
                                          left:
                                              thumbMargin +
                                              (loopA / totalDuration).clamp(
                                                    0.0,
                                                    1.0,
                                                  ) *
                                                  usableW,
                                          width:
                                              (((loopB - loopA) / totalDuration)
                                                  .clamp(0.0, 1.0)) *
                                              usableW,
                                          bottom: 9,
                                          height: 4,
                                          child: IgnorePointer(
                                            child: Container(
                                              decoration: BoxDecoration(
                                                color: state.isLoopAbEnabled
                                                    ? const Color(0xFFF59E0B)
                                                    : const Color(
                                                        0xFF0284C7,
                                                      ).withValues(alpha: 0.45),
                                                borderRadius:
                                                    BorderRadius.circular(2),
                                              ),
                                            ),
                                          ),
                                        ),
                                      // Cabezal rojo móvil sobre el pulgar del slider:
                                      // muestra solo el tiempo; el transporte vive en
                                      // el cabezal de la línea roja de la onda.
                                      Positioned(
                                        left: pillLeft,
                                        top: 0,
                                        child: Container(
                                          key: const ValueKey(
                                            'floating_timeline_slider_head',
                                          ),
                                          width: pillWidth,
                                          height: 20,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFDC2626),
                                            borderRadius: BorderRadius.circular(
                                              5,
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: context.palette.shadow.withValues(
                                                  alpha: 0.18,
                                                ),
                                                blurRadius: 3,
                                                offset: const Offset(0, 1),
                                              ),
                                            ],
                                          ),
                                          child: Text(
                                            _formatSecondsMillis(playheadTime),
                                            maxLines: 1,
                                            style: TextStyle(
                                              fontSize: 8.5,
                                              fontFamily: 'monospace',
                                              fontWeight: FontWeight.w900,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        left: 0,
                                        right: 0,
                                        bottom: 0,
                                        height: 22,
                                        child: SliderTheme(
                                          data: const SliderThemeData(
                                            trackHeight: 4.0,
                                            thumbShape: RoundSliderThumbShape(
                                              enabledThumbRadius: 6.5,
                                            ),
                                            overlayShape:
                                                RoundSliderOverlayShape(
                                                  overlayRadius: 10,
                                                ),
                                            activeTrackColor: Color(0xFFDC2626),
                                            inactiveTrackColor: Color(
                                              0xFFCBD5E1,
                                            ),
                                            thumbColor: Color(0xFFDC2626),
                                          ),
                                          child: Slider(
                                            key: const ValueKey(
                                              'floating_timeline_slider',
                                            ),
                                            value: playheadTime.clamp(
                                              0.0,
                                              totalDuration,
                                            ),
                                            min: 0.0,
                                            max: totalDuration,
                                            onChanged: seekToTime,
                                          ),
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ),
                            const SizedBox(width: 6),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 5),
                              child: Text(
                                _formatSecondsMillis(totalDuration),
                                style: TextStyle(
                                  fontSize: 9,
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w700,
                                  color: context.palette.textMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      // ── 3b. Fila inferior al slider: Controles de transporte alineados a la izquierda + Deshacer/Rehacer + Loop A-B + Optimizar + Edición contextual ──
                      Container(
                        key: const ValueKey('floating_timeline_controls_row'),
                        width: double.infinity,
                        height: 42.0,
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: context.palette.surfaceSunken,
                          border: Border(
                            bottom: BorderSide(color: context.palette.border),
                          ),
                        ),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.start,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              _TransportChipButton(
                                key: const ValueKey(
                                  'floating_timeline_stop_btn',
                                ),
                                tooltip: 'Detener y volver al inicio',
                                icon: FontAwesomeIcons.stop,
                                active: false,
                                onTap: () {
                                  notifier.stopAudio();
                                  setState(_clearChordSelection);
                                },
                              ),
                              Container(
                                width: 1,
                                height: 18,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                color: context.palette.border,
                              ),
                              _TransportChipButton(
                                key: const ValueKey(
                                  'floating_timeline_undo_btn',
                                ),
                                tooltip: 'Deshacer último cambio',
                                icon: FontAwesomeIcons.arrowRotateLeft,
                                label: '',
                                active: false,
                                enabled: state.canUndoGrid,
                                onTap: notifier.undoGrid,
                              ),
                              const SizedBox(width: 4),
                              _TransportChipButton(
                                key: const ValueKey(
                                  'floating_timeline_redo_btn',
                                ),
                                tooltip: 'Rehacer cambio',
                                icon: FontAwesomeIcons.arrowRotateRight,
                                label: '',
                                active: false,
                                enabled: state.canRedoGrid,
                                onTap: notifier.redoGrid,
                              ),
                              Container(
                                width: 1,
                                height: 18,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                color: context.palette.border,
                              ),
                              _TransportChipButton(
                                key: const ValueKey(
                                  'floating_timeline_set_a_btn',
                                ),
                                tooltip:
                                    'Fijar inicio A del bucle en el cabezal',
                                label: state.loopStartSec != null
                                    ? 'A ${state.loopStartSec!.toStringAsFixed(1)}s'
                                    : 'A',
                                active: state.loopStartSec != null,
                                activeColor: const Color(0xFF0284C7),
                                onTap: () =>
                                    notifier.setLoopPointA(playheadTime),
                              ),
                              const SizedBox(width: 4),
                              _TransportChipButton(
                                key: const ValueKey(
                                  'floating_timeline_set_b_btn',
                                ),
                                tooltip: 'Fijar fin B del bucle en el cabezal',
                                label: state.loopEndSec != null
                                    ? 'B ${state.loopEndSec!.toStringAsFixed(1)}s'
                                    : 'B',
                                active: state.loopEndSec != null,
                                activeColor: const Color(0xFF0284C7),
                                onTap: () =>
                                    notifier.setLoopPointB(playheadTime),
                              ),
                              const SizedBox(width: 4),
                              _TransportChipButton(
                                key: const ValueKey(
                                  'floating_timeline_loop_ab_btn',
                                ),
                                tooltip: state.hasValidLoopAb
                                    ? (state.isLoopAbEnabled
                                          ? 'Desactivar bucle A-B'
                                          : 'Activar bucle A-B')
                                    : 'Define puntos A y B (A < B) para activar el bucle',
                                icon: FontAwesomeIcons.repeat,
                                label: '',
                                active: state.isLoopAbEnabled,
                                enabled: state.hasValidLoopAb,
                                activeColor: const Color(0xFFD97706),
                                onTap: notifier.toggleLoopAb,
                              ),
                              if (state.loopStartSec != null ||
                                  state.loopEndSec != null) ...[
                                const SizedBox(width: 4),
                                _TransportChipButton(
                                  key: const ValueKey(
                                    'floating_timeline_clear_ab_btn',
                                  ),
                                  tooltip: 'Limpiar intervalo A-B',
                                  icon: FontAwesomeIcons.xmark,
                                  active: false,
                                  onTap: notifier.clearLoopAb,
                                ),
                              ],
                              const SizedBox(width: 6),
                              _TransportChipButton(
                                key: const ValueKey(
                                  'floating_timeline_optimize_segment_btn',
                                ),
                                tooltip: canOptimizeSegment
                                    ? 'Detectar y optimizar acordes solo en el intervalo seleccionado'
                                    : 'Define un intervalo A-B o selecciona un acorde',
                                icon: _isOptimizingSegment
                                    ? FontAwesomeIcons.spinner
                                    : FontAwesomeIcons.wandMagicSparkles,
                                label: '',
                                active: canOptimizeSegment,
                                enabled:
                                    canOptimizeSegment && !_isOptimizingSegment,
                                activeColor: const Color(0xFF7C3AED),
                                onTap: handleOptimizeSegment,
                              ),
                              const SizedBox(width: 4),
                              _TransportChipButton(
                                key: const ValueKey(
                                  'floating_timeline_auto_chord_btn',
                                ),
                                tooltip: state.isPlaybackAutoChordDetectEnabled
                                    ? 'Escaneo activo: aplica acordes automáticamente al reproducir (clic para desactivar)'
                                    : 'Escanear durante la reproducción: activa la aplicación automática de acordes (clic para activar)',
                                icon: state.isPlaybackAutoChordDetectEnabled
                                    ? FontAwesomeIcons.toggleOn
                                    : FontAwesomeIcons.toggleOff,
                                label: state.isPlaybackAutoChordDetectEnabled
                                    ? 'Escaneo ON'
                                    : 'Escaneo',
                                active: state.isPlaybackAutoChordDetectEnabled,
                                activeColor: const Color(0xFF0284C7),
                                onTap: notifier.togglePlaybackAutoChordDetect,
                              ),
                              const SizedBox(width: 4),
                              // Detección automática al cargar/emitir audio (on/off).
                              _TransportChipButton(
                                key: const ValueKey(
                                  'floating_timeline_auto_scan_load_btn',
                                ),
                                tooltip: state.isAutoChordScanOnLoadEnabled
                                    ? 'Detección automática al cargar audio ACTIVADA (clic para desactivar y borrar)'
                                    : 'Detección automática al cargar audio DESACTIVADA (clic para activar)',
                                icon: state.isScanningChords
                                    ? FontAwesomeIcons.spinner
                                    : (state.isAutoChordScanOnLoadEnabled
                                        ? FontAwesomeIcons.toggleOn
                                        : FontAwesomeIcons.toggleOff),
                                label: state.isAutoChordScanOnLoadEnabled
                                    ? 'Auto acordes'
                                    : 'Auto off',
                                active: state.isAutoChordScanOnLoadEnabled,
                                enabled: !state.isScanningChords,
                                activeColor: const Color(0xFF059669),
                                onTap: handleToggleAutoChordScan,
                              ),
                              if (state.scannedChordCount > 0) ...[
                                const SizedBox(width: 4),
                                _TransportChipButton(
                                  key: const ValueKey(
                                    'floating_timeline_clear_scan_btn',
                                  ),
                                  tooltip:
                                      'Borrar los ${state.scannedChordCount} acordes escaneados de la cuadrícula',
                                  icon: FontAwesomeIcons.broom,
                                  label: 'Borrar',
                                  active: false,
                                  activeColor: const Color(0xFFDC2626),
                                  onTap: () {
                                    notifier.clearScannedChords();
                                    ScaffoldMessenger.of(context)
                                      ..hideCurrentSnackBar()
                                      ..showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Acordes escaneados borrados de la cuadrícula.',
                                          ),
                                          duration: Duration(seconds: 2),
                                        ),
                                      );
                                  },
                                ),
                              ],
                              const SizedBox(width: 6),
                              // Nivel de confiabilidad (%) personalizable
                              Tooltip(
                                message: 'Nivel mínimo de confianza IA (%)',
                                child: Container(
                                  width: 64,
                                  height: 28,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: context.palette.surface,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: context.palette.border,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Text(
                                        'IA%',
                                        style: TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.w800,
                                          color: context.palette.textMuted,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Expanded(
                                        child: TextFormField(
                                          key: const ValueKey(
                                            'floating_timeline_conf_input',
                                          ),
                                          initialValue: '$_minConfidencePercent',
                                          keyboardType: TextInputType.number,
                                          textAlign: TextAlign.center,
                                          onChanged: (v) {
                                            final parsed = int.tryParse(v.trim());
                                            if (parsed != null) {
                                              setState(() {
                                                _minConfidencePercent =
                                                    parsed.clamp(0, 100);
                                              });
                                            }
                                          },
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            color: context.palette.textPrimary,
                                          ),
                                          decoration: const InputDecoration(
                                            isDense: true,
                                            contentPadding: EdgeInsets.zero,
                                            border: InputBorder.none,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (state.hasValidLoopAb) ...[
                                const SizedBox(width: 4),
                                _TransportChipButton(
                                  key: const ValueKey(
                                    'floating_timeline_apply_chord_to_selection_btn',
                                  ),
                                  tooltip:
                                      'Aplicar un acorde al rango seleccionado [${_formatSecondsMillis(state.loopStartSec!)} – ${_formatSecondsMillis(state.loopEndSec!)}]',
                                  icon: FontAwesomeIcons.music,
                                  label: 'Aplicar acorde',
                                  active: true,
                                  activeColor: const Color(0xFF059669),
                                  onTap: () {
                                    final totalBeats =
                                        state.measures.length * 4;
                                    if (totalBeats == 0) return;
                                    final startFlat =
                                        ((state.loopStartSec! - firstOffset) /
                                                spb)
                                            .floor()
                                            .clamp(0, totalBeats - 1);
                                    final targetBar = startFlat ~/ 4;
                                    final targetBeat = startFlat % 4;
                                    final cell = state
                                        .measures[targetBar]
                                        .beats[targetBeat];
                                    showDialog<void>(
                                      context: context,
                                      builder: (_) =>
                                          _TimelineChordEditorDialog(
                                        initialChord: cell.chord.trim().isEmpty
                                            ? 'Do'
                                            : cell.chord.trim(),
                                        initialBellows: cell.bellows,
                                        notation: state.notation,
                                        barNumber: targetBar + 1,
                                        beatNumber: targetBeat + 1,
                                        onApply: (newChord, newBellows) {
                                          final endFlat =
                                              ((state.loopEndSec! -
                                                          firstOffset) /
                                                      spb)
                                                  .floor()
                                                  .clamp(
                                                    startFlat,
                                                    totalBeats - 1,
                                                  );
                                          notifier.updateBeatChordAndBellows(
                                            barIndex: targetBar,
                                            beatIndex: targetBeat,
                                            chord: newChord,
                                            bellows: newBellows,
                                          );
                                          for (var f = startFlat + 1;
                                              f <= endFlat;
                                              f++) {
                                            notifier.updateMeasureBeat(
                                              f ~/ 4,
                                              f % 4,
                                              '',
                                            );
                                          }
                                          notifier.auditionBeatChord(
                                            targetBar,
                                            targetBeat,
                                          );
                                        },
                                      ),
                                    );
                                  },
                                ),
                              ],

                              // Panel contextual de selección múltiple (Ctrl+Clic)
                              if (hasMultiSelection) ...[
                                const SizedBox(width: 10),
                                Container(
                                  key: const ValueKey(
                                    'floating_timeline_multi_selection_chip',
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: context.palette.tintAmber,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: const Color(0xFFF59E0B),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const FaIcon(
                                        FontAwesomeIcons.checkDouble,
                                        size: 10,
                                        color: Color(0xFFB45309),
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        '${multiSelectedEntries.length} acordes: ${multiSelectionSummary()}',
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w900,
                                          color: Color(0xFF92400E),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      _TransportChipButton(
                                        key: const ValueKey(
                                          'floating_timeline_delete_selected_chords_btn',
                                        ),
                                        tooltip:
                                            'Eliminar los ${multiSelectedEntries.length} acordes seleccionados',
                                        icon: FontAwesomeIcons.trashCan,
                                        label: 'Eliminar',
                                        active: true,
                                        activeColor: const Color(0xFFDC2626),
                                        onTap: deleteSelectedChords,
                                      ),
                                      const SizedBox(width: 4),
                                      _TransportChipButton(
                                        key: const ValueKey(
                                          'floating_timeline_clear_multi_selection_btn',
                                        ),
                                        tooltip: 'Limpiar selección múltiple',
                                        icon: FontAwesomeIcons.xmark,
                                        active: false,
                                        onTap: () =>
                                            setState(_clearChordSelection),
                                      ),
                                    ],
                                  ),
                                ),
                              ],

                              // Panel contextual de edición de acorde seleccionado
                              if (!hasMultiSelection &&
                                  selectedChordCell != null &&
                                  ctxBar != null &&
                                  ctxBeat != null) ...[
                                const SizedBox(width: 10),
                                Container(
                                  key: const ValueKey(
                                    'floating_timeline_chord_context_panel',
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: context.palette.surface,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: context.palette.textFaint,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'C${ctxBar + 1}.${ctxBeat + 1}: ${ChordCatalog.formatChordForNotation(selectedChordCell.chord.trim(), state.notation)}',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w900,
                                          color: context.palette.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      _TransportChipButton(
                                        key: const ValueKey(
                                          'floating_timeline_edit_chord_btn',
                                        ),
                                        tooltip: 'Editar atributos del acorde',
                                        icon: FontAwesomeIcons.penToSquare,
                                        label: 'Editar',
                                        active: true,
                                        activeColor: const Color(0xFF0284C7),
                                        onTap: () => openChordEditorDialog(
                                          ctxBar!,
                                          ctxBeat!,
                                          selectedChordCell!,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      _TransportChipButton(
                                        key: const ValueKey(
                                          'floating_timeline_delete_chord_btn',
                                        ),
                                        tooltip:
                                            'Eliminar acorde de la secuencia',
                                        icon: FontAwesomeIcons.trashCan,
                                        label: 'Eliminar',
                                        active: true,
                                        activeColor: const Color(0xFFDC2626),
                                        onTap: () {
                                          notifier.updateMeasureBeat(
                                            ctxBar!,
                                            ctxBeat!,
                                            '',
                                          );
                                          setState(_clearChordSelection);
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),

                      // ── 4. Banda blanca con segmento de compás activo coloreado, onda, acordes dragueables y línea roja ──
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final trackWidth = constraints.maxWidth;
                            final trackHeight = constraints.maxHeight;
                            final playheadX = trackWidth * 0.24;

                            final minTime =
                                playheadTime -
                                (playheadX / ui.pixelsPerSecond) -
                                spb;
                            final maxTime =
                                playheadTime +
                                ((trackWidth - playheadX) /
                                    ui.pixelsPerSecond) +
                                spb;
                            final totalBeats = state.measures.length * 4;
                            final firstVis = totalBeats > 0
                                ? ((minTime - firstOffset) / spb).floor().clamp(
                                    0,
                                    totalBeats - 1,
                                  )
                                : 0;
                            final lastVis = totalBeats > 0
                                ? ((maxTime - firstOffset) / spb).ceil().clamp(
                                    0,
                                    totalBeats - 1,
                                  )
                                : -1;

                            final draggableBadges = <Widget>[];
                            for (var flat = firstVis; flat <= lastVis; flat++) {
                              final bIdx = flat ~/ 4;
                              final sIdx = flat % 4;
                              if (bIdx < 0 || bIdx >= state.measures.length) {
                                continue;
                              }
                              final beat = state.measures[bIdx].beats[sIdx];
                              final raw = beat.chord.trim();
                              if (raw.isEmpty) continue;

                              final beatTime = firstOffset + flat * spb;
                              final x =
                                  playheadX +
                                  (beatTime - playheadTime) *
                                      ui.pixelsPerSecond;
                              final label = ChordCatalog.formatChordForNotation(
                                raw,
                                state.notation,
                              );
                              final isBeingDragged =
                                  _dragFromBar == bIdx && _dragFromBeat == sIdx;
                              final isSelectedBadge =
                                  ctxBar == bIdx && ctxBeat == sIdx;
                              final isMultiSelectedBadge =
                                  _multiSelectedChordKeys.contains(flat);

                              final Color badgeBg = switch (beat.bellows) {
                                BellowsMode.pull => const Color(0xFF16A34A),
                                BellowsMode.push => const Color(0xFFDC2626),
                                BellowsMode.both => const Color(0xFF0284C7),
                              };

                              draggableBadges.add(
                                Positioned(
                                  left: (x - 2).clamp(-40.0, trackWidth + 40.0),
                                  top: 48,
                                  child: GestureDetector(
                                    key: ValueKey(
                                      'floating_timeline_chord_badge_${bIdx}_$sIdx',
                                    ),
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () {
                                      final flatKey = bIdx * 4 + sIdx;
                                      final isMultiSelect =
                                          _isMultiSelectModifierPressed;
                                      setState(() {
                                        _selectedChangeMarkerTime = null;
                                        if (isMultiSelect) {
                                          // Ctrl+Clic: agrega o quita la etiqueta
                                          // de la selección múltiple.
                                          if (!_multiSelectedChordKeys.add(
                                            flatKey,
                                          )) {
                                            _multiSelectedChordKeys.remove(
                                              flatKey,
                                            );
                                          }
                                          if (_multiSelectedChordKeys.isEmpty) {
                                            _selectedChordBar = null;
                                            _selectedChordBeat = null;
                                          } else {
                                            final anchor =
                                                _multiSelectedChordKeys
                                                    .contains(flatKey)
                                                ? flatKey
                                                : _multiSelectedChordKeys.last;
                                            _selectedChordBar = anchor ~/ 4;
                                            _selectedChordBeat = anchor % 4;
                                          }
                                        } else {
                                          _multiSelectedChordKeys.clear();
                                          _selectedChordBar = bIdx;
                                          _selectedChordBeat = sIdx;
                                        }
                                      });
                                      // En Ctrl+Clic no movemos el cabezal ni la
                                      // selección simple de la cuadrícula.
                                      if (!isMultiSelect) {
                                        seekToTime(beatTime);
                                        notifier.selectBeat(bIdx, sIdx);
                                      }
                                    },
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
                                        _dragCurrentX =
                                            ((_dragCurrentX ?? x) +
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
                                        final dest = beatAtLocalX(
                                          dropX,
                                          trackWidth,
                                        );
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
                                          'Arrastra $label para moverlo en la línea de tiempo · Ctrl+Clic para seleccionar varios',
                                      child: Opacity(
                                        opacity: isBeingDragged ? 0.35 : 1.0,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: badgeBg,
                                            borderRadius: BorderRadius.circular(
                                              5,
                                            ),
                                            border: Border.all(
                                              color: isMultiSelectedBadge
                                                  ? const Color(0xFFF59E0B)
                                                  : (isSelectedBadge
                                                        ? const Color(
                                                            0xFF0F172A,
                                                          )
                                                        : context.palette.onSolidAccent),
                                              width:
                                                  (isMultiSelectedBadge ||
                                                      isSelectedBadge)
                                                  ? 2.2
                                                  : 1.3,
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: context.palette.shadow.withValues(
                                                  alpha: 0.22,
                                                ),
                                                blurRadius: 3,
                                                offset: const Offset(0, 1),
                                              ),
                                            ],
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (isMultiSelectedBadge) ...[
                                                Container(
                                                  key: ValueKey(
                                                    'floating_timeline_chord_selected_marker_${bIdx}_$sIdx',
                                                  ),
                                                  width: 5,
                                                  height: 5,
                                                  decoration:
                                                      const BoxDecoration(
                                                        color: Color(
                                                          0xFFFDE68A,
                                                        ),
                                                        shape: BoxShape.circle,
                                                      ),
                                                ),
                                                const SizedBox(width: 3),
                                              ],
                                              Text(
                                                label,
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w900,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }

                            final dragPreviewX = _dragCurrentX;
                            final dragPreviewDest = dragPreviewX != null
                                ? beatAtLocalX(dragPreviewX, trackWidth)
                                : null;

                            // Ventana temporal visible de la onda para la scrollbar
                            // horizontal superior.
                            final double waveWindowStart =
                                (playheadTime - playheadX / ui.pixelsPerSecond)
                                    .clamp(0.0, totalDuration);
                            final double waveWindowEnd =
                                (playheadTime +
                                        (trackWidth - playheadX) /
                                            ui.pixelsPerSecond)
                                    .clamp(0.0, totalDuration);
                            final double waveWindowFrac =
                                ((waveWindowEnd - waveWindowStart) /
                                        totalDuration)
                                    .clamp(0.08, 1.0);
                            var waveScrollThumbLeft =
                                (waveWindowStart / totalDuration) * trackWidth;
                            var waveScrollThumbWidth =
                                waveWindowFrac * trackWidth;
                            if (waveScrollThumbLeft + waveScrollThumbWidth >
                                trackWidth) {
                              waveScrollThumbLeft =
                                  (trackWidth - waveScrollThumbWidth).clamp(
                                    0.0,
                                    trackWidth,
                                  );
                            }

                            const double waveHeadWidth = 116.0;
                            final double waveHeadLeft =
                                (playheadX - waveHeadWidth / 2).clamp(
                                  2.0,
                                  (trackWidth - waveHeadWidth - 2).clamp(
                                    2.0,
                                    trackWidth,
                                  ),
                                );

                            final int? selectedMarkerIndex =
                                _selectedChangeMarkerTime != null
                                ? _changeMarkerIndexAt(
                                    _selectedChangeMarkerTime!,
                                  )
                                : null;
                            var markerBar = 0;
                            var markerBeat = 0;
                            if (_selectedChangeMarkerTime != null &&
                                state.measures.isNotEmpty) {
                              final markerFlat =
                                  ((_selectedChangeMarkerTime! - firstOffset) /
                                          spb)
                                      .round()
                                      .clamp(0, state.measures.length * 4 - 1);
                              markerBar = markerFlat ~/ 4;
                              markerBeat = markerFlat % 4;
                            }

                            // Puntos rojos de cambios de acorde marcados con la
                            // barra espaciadora (tocables para asignar acorde).
                            final changeMarkerWidgets = <Widget>[];
                            for (
                              var markerIdx = 0;
                              markerIdx < _changeMarkerTimes.length;
                              markerIdx++
                            ) {
                              final markerTime = _changeMarkerTimes[markerIdx];
                              final markerX =
                                  playheadX +
                                  (markerTime - playheadTime) *
                                      ui.pixelsPerSecond;
                              if (markerX < -12 || markerX > trackWidth + 12) {
                                continue;
                              }
                              final bool isMarkerSelected =
                                  selectedMarkerIndex == markerIdx;
                              changeMarkerWidgets.add(
                                Positioned(
                                  left: markerX - 10,
                                  bottom: 18,
                                  child: GestureDetector(
                                    key: ValueKey(
                                      'floating_timeline_change_marker_$markerIdx',
                                    ),
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () {
                                      setState(() {
                                        _selectedChangeMarkerTime = markerTime;
                                        _multiSelectedChordKeys.clear();
                                        _selectedChordBar = null;
                                        _selectedChordBeat = null;
                                      });
                                      seekToTime(markerTime);
                                    },
                                    child: Tooltip(
                                      message:
                                          'Cambio de acorde en ${_formatSecondsMillis(markerTime)} · toca para asignar un acorde',
                                      // Área táctil de 20 px con el punto visual
                                      // centrado para que sea fácil de pulsar.
                                      child: SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: Center(
                                          child: Container(
                                            width: isMarkerSelected ? 14 : 12,
                                            height: isMarkerSelected ? 14 : 12,
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFDC2626),
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: context.palette.surface,
                                                width: isMarkerSelected
                                                    ? 2.4
                                                    : 1.5,
                                              ),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: context.palette.textPrimary
                                                      .withValues(alpha: 0.30),
                                                  blurRadius: 4,
                                                  offset: const Offset(0, 1),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }

                            return Listener(
                              onPointerSignal: (event) {
                                if (event is PointerScrollEvent &&
                                    !state.isPlayingAudio) {
                                  final deltaSec =
                                      (event.scrollDelta.dy /
                                          ui.pixelsPerSecond) *
                                      0.8;
                                  seekToTime(playheadTime + deltaSec);
                                }
                              },
                              // La base de la onda (painter y etiquetas) tiene
                              // su propio detector; los controles superpuestos
                              // (scrollbar, cabezal, puntos) son hermanos para
                              // que sus toques no disparen el seek de la base.
                              child: Stack(
                                children: [
                                  Positioned.fill(
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.translucent,
                                      onTapDown: (d) {
                                        // Buscar en la onda cierra el panel del
                                        // punto de cambio seleccionado.
                                        if (_selectedChangeMarkerTime != null) {
                                          setState(
                                            () => _selectedChangeMarkerTime =
                                                null,
                                          );
                                        }
                                        final targetSec =
                                            playheadTime +
                                            (d.localPosition.dx - playheadX) /
                                                ui.pixelsPerSecond;
                                        seekToTime(targetSec);
                                      },
                                      child: ClipRRect(
                                        borderRadius:
                                            const BorderRadius.vertical(
                                              bottom: Radius.circular(13),
                                            ),
                                        child: Stack(
                                          children: [
                                            Positioned.fill(
                                              child: CustomPaint(
                                                size: Size(
                                                  trackWidth,
                                                  trackHeight,
                                                ),
                                                painter: _TimelineBandPainter(
                                                  palette: context.palette,
                                                  measures: state.measures,
                                                  waveformPeaks: waveformPeaks,
                                                  totalDuration: totalDuration,
                                                  playheadTime: playheadTime,
                                                  secondsPerBeat: spb,
                                                  firstBeatOffset: firstOffset,
                                                  pixelsPerSecond:
                                                      ui.pixelsPerSecond,
                                                  activeBarIndex: activeBarIdx,
                                                  activeSegmentColor:
                                                      activeSegmentColor,
                                                  dragPreviewX: dragPreviewX,
                                                  loopStartSec:
                                                      state.loopStartSec,
                                                  loopEndSec: state.loopEndSec,
                                                  isLoopAbEnabled:
                                                      state.isLoopAbEnabled,
                                                ),
                                              ),
                                            ),
                                            ...draggableBadges,
                                            if (dragPreviewX != null &&
                                                _dragChordLabel != null)
                                              Positioned(
                                                left: (dragPreviewX - 2).clamp(
                                                  0.0,
                                                  (trackWidth - 78).clamp(
                                                    0.0,
                                                    trackWidth,
                                                  ),
                                                ),
                                                top: 48,
                                                child: IgnorePointer(
                                                  child: Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 8,
                                                          vertical: 3,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color:
                                                          switch (_dragBellows) {
                                                            BellowsMode.pull =>
                                                              const Color(
                                                                0xFF16A34A,
                                                              ),
                                                            BellowsMode.push =>
                                                              const Color(
                                                                0xFFDC2626,
                                                              ),
                                                            _ => const Color(
                                                              0xFF0284C7,
                                                            ),
                                                          },
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            5,
                                                          ),
                                                      border: Border.all(
                                                        color: context.palette.surface,
                                                        width: 1.8,
                                                      ),
                                                      boxShadow: [
                                                        BoxShadow(
                                                          color: context.palette.textPrimary
                                                              .withValues(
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
                                                      style: TextStyle(
                                                        fontSize: 10.5,
                                                        fontWeight:
                                                            FontWeight.w900,
                                                        color: context.palette.surface,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),

                                  // ── Scrollbar horizontal de la onda ──
                                  Positioned(
                                    top: 0,
                                    left: 0,
                                    width: trackWidth,
                                    height: 8,
                                    child: GestureDetector(
                                      key: const ValueKey(
                                        'floating_timeline_wave_scrollbar',
                                      ),
                                      behavior: HitTestBehavior.opaque,
                                      onHorizontalDragStart: (_) {
                                        _scrubAnchorTime = playheadTime;
                                      },
                                      onHorizontalDragUpdate: (details) {
                                        final anchor =
                                            _scrubAnchorTime ?? playheadTime;
                                        final next =
                                            anchor +
                                            details.delta.dx /
                                                ui.pixelsPerSecond;
                                        _scrubAnchorTime = next;
                                        seekToTime(next);
                                      },
                                      onHorizontalDragEnd: (_) {
                                        _scrubAnchorTime = null;
                                      },
                                      onHorizontalDragCancel: () {
                                        _scrubAnchorTime = null;
                                      },
                                      onTapDown: (details) {
                                        if (trackWidth <= 0) return;
                                        final ratio =
                                            (details.localPosition.dx /
                                                    trackWidth)
                                                .clamp(0.0, 1.0);
                                        seekToTime(ratio * totalDuration);
                                      },
                                      child: Stack(
                                        children: [
                                          Positioned(
                                            left: 0,
                                            right: 0,
                                            top: 2,
                                            height: 3,
                                            child: DecoratedBox(
                                              decoration: BoxDecoration(
                                                color: context.palette.borderSubtle,
                                                borderRadius:
                                                    BorderRadius.circular(2),
                                              ),
                                            ),
                                          ),
                                          Positioned(
                                            top: 0,
                                            left: waveScrollThumbLeft,
                                            width: waveScrollThumbWidth,
                                            height: 7,
                                            child: DecoratedBox(
                                              key: const ValueKey(
                                                'floating_timeline_wave_scrollbar_thumb',
                                              ),
                                              decoration: BoxDecoration(
                                                color: context.palette.textMuted,
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),

                                  // ── Cabezal del cabezal rojo de la onda ──
                                  // Concentra tiempo, -5s, Play/Pausa y una
                                  // manija inferior para arrastrar el cabezal.
                                  Positioned(
                                    top: 9,
                                    left: waveHeadLeft,
                                    width: waveHeadWidth,
                                    child: Container(
                                      key: const ValueKey(
                                        'floating_timeline_wave_head',
                                      ),
                                      padding: const EdgeInsets.fromLTRB(
                                        3,
                                        2,
                                        3,
                                        3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFDC2626),
                                        borderRadius: BorderRadius.circular(5),
                                        boxShadow: [
                                          BoxShadow(
                                            color: context.palette.shadow.withValues(
                                              alpha: 0.22,
                                            ),
                                            blurRadius: 4,
                                            offset: const Offset(0, 1),
                                          ),
                                        ],
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  _formatSecondsMillis(
                                                    playheadTime,
                                                  ),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.fade,
                                                  softWrap: false,
                                                  style: TextStyle(
                                                    fontSize: 8.5,
                                                    fontFamily: 'monospace',
                                                    fontWeight: FontWeight.w900,
                                                    color: context.palette.surface,
                                                  ),
                                                ),
                                              ),
                                              _HeadTransportButton(
                                                key: const ValueKey(
                                                  'floating_timeline_rewind_5s_btn',
                                                ),
                                                tooltip:
                                                    'Retroceder 5 segundos',
                                                icon: FontAwesomeIcons.backward,
                                                onTap: () {
                                                  final target =
                                                      (playheadTime - 5.0)
                                                          .clamp(
                                                            0.0,
                                                            totalDuration,
                                                          );
                                                  seekToTime(target);
                                                },
                                              ),
                                              const SizedBox(width: 1),
                                              _HeadTransportButton(
                                                key: const ValueKey(
                                                  'floating_timeline_play_pause_btn',
                                                ),
                                                tooltip: state.isPlayingAudio
                                                    ? 'Pausar'
                                                    : 'Reproducir',
                                                icon: state.isPlayingAudio
                                                    ? FontAwesomeIcons.pause
                                                    : FontAwesomeIcons.play,
                                                highlight: state.isPlayingAudio,
                                                onTap: notifier.togglePlayAudio,
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          MouseRegion(
                                            cursor: SystemMouseCursors
                                                .resizeLeftRight,
                                            child: GestureDetector(
                                              key: const ValueKey(
                                                'floating_timeline_wave_head_drag_handle',
                                              ),
                                              behavior: HitTestBehavior.opaque,
                                              onHorizontalDragStart: (_) {
                                                _scrubAnchorTime = playheadTime;
                                              },
                                              onHorizontalDragUpdate:
                                                  (details) {
                                                    final anchor =
                                                        _scrubAnchorTime ??
                                                        playheadTime;
                                                    final next =
                                                        anchor +
                                                        details.delta.dx /
                                                            ui.pixelsPerSecond;
                                                    _scrubAnchorTime = next;
                                                    seekToTime(next);
                                                  },
                                              onHorizontalDragEnd: (_) {
                                                _scrubAnchorTime = null;
                                              },
                                              onHorizontalDragCancel: () {
                                                _scrubAnchorTime = null;
                                              },
                                              child: Container(
                                                width: 46,
                                                height: 9,
                                                alignment: Alignment.center,
                                                decoration: BoxDecoration(
                                                  color: context.palette.onSolidAccent
                                                      .withValues(alpha: 0.28),
                                                  borderRadius:
                                                      BorderRadius.circular(3),
                                                  border: Border.all(
                                                    color: context.palette.onSolidAccent
                                                        .withValues(alpha: 0.6),
                                                    width: 0.7,
                                                  ),
                                                ),
                                                child: Row(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.center,
                                                  children: List.generate(
                                                    3,
                                                    (_) => Container(
                                                      width: 1.2,
                                                      height: 5,
                                                      margin:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 1,
                                                          ),
                                                      color: context.palette.onSolidAccent
                                                          .withValues(
                                                            alpha: 0.9,
                                                          ),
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

                                  // ── Puntos rojos de cambios de acorde ──
                                  ...changeMarkerWidgets,

                                  // ── Panel para asignar acorde al punto rojo ──
                                  if (_selectedChangeMarkerTime != null)
                                    Positioned(
                                      right: 8,
                                      top: 9,
                                      child: Container(
                                        key: const ValueKey(
                                          'floating_timeline_change_marker_panel',
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: context.palette.surface,
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                          border: Border.all(
                                            color: const Color(0xFFDC2626),
                                            width: 1.0,
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: context.palette.shadow.withValues(
                                                alpha: 0.18,
                                              ),
                                              blurRadius: 6,
                                              offset: const Offset(0, 2),
                                            ),
                                          ],
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              'Cambio ${_formatSecondsMillis(_selectedChangeMarkerTime!)} → C${markerBar + 1}.${markerBeat + 1}',
                                              style: TextStyle(
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w900,
                                                color: context.palette.textPrimary,
                                              ),
                                            ),
                                            const SizedBox(width: 5),
                                            _WaveActionChip(
                                              key: const ValueKey(
                                                'floating_timeline_assign_chord_to_marker_btn',
                                              ),
                                              icon:
                                                  FontAwesomeIcons.penToSquare,
                                              label: 'Asignar acorde',
                                              color: const Color(0xFF0284C7),
                                              onTap: () =>
                                                  _openMarkerChordDialog(
                                                    _selectedChangeMarkerTime!,
                                                  ),
                                            ),
                                            const SizedBox(width: 4),
                                            _WaveActionChip(
                                              key: const ValueKey(
                                                'floating_timeline_remove_change_marker_btn',
                                              ),
                                              icon: FontAwesomeIcons.xmark,
                                              label: 'Quitar',
                                              color: const Color(0xFFDC2626),
                                              onTap: () => _removeChangeMarker(
                                                _selectedChangeMarkerTime!,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),

                                  // ── Borrar todos los acordes marcados ──
                                  if (multiSelectedEntries.isNotEmpty ||
                                      ctxBar != null)
                                    Positioned(
                                      left: 8,
                                      bottom: 4,
                                      child: _WaveActionChip(
                                        key: const ValueKey(
                                          'floating_timeline_wave_delete_marked_btn',
                                        ),
                                        icon: FontAwesomeIcons.trashCan,
                                        label: multiSelectedEntries.isNotEmpty
                                            ? 'Eliminar ${multiSelectedEntries.length} marcados'
                                            : 'Eliminar acorde',
                                        color: const Color(0xFFDC2626),
                                        onTap: () {
                                          if (multiSelectedEntries.isNotEmpty) {
                                            deleteSelectedChords();
                                          } else if (ctxBar != null &&
                                              ctxBeat != null) {
                                            notifier.updateMeasureBeat(
                                              ctxBar,
                                              ctxBeat,
                                              '',
                                            );
                                            setState(_clearChordSelection);
                                          }
                                        },
                                      ),
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),

                      // ── 2. Acordes reconocidos en el audio (solo visible cuando hay acordes) ──
                      if (recognized.isNotEmpty)
                        Container(
                          height: 32,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: context.palette.surfaceSunken,
                            border: Border(
                              bottom: BorderSide(
                                color: context.palette.borderSubtle,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: LayoutBuilder(
                                  builder: (context, constraints) {
                                    final sorted = List<String>.from(recognized)
                                      ..sort();
                                    const spacing = 5.0;
                                    final maxW = constraints.maxWidth.isFinite
                                        ? constraints.maxWidth
                                        : 600.0;
                                    final cols = (maxW / 86.0)
                                        .floor()
                                        .clamp(2, 10);
                                    final cellW =
                                        (maxW - spacing * (cols - 1)) / cols;
                                    return SingleChildScrollView(
                                      child: Wrap(
                                        spacing: spacing,
                                        runSpacing: spacing,
                                        children: sorted.map((chord) {
                                          return Tooltip(
                                            message:
                                                'Insertar $chord en la línea roja (C${activeBarIdx + 1}.${activeBeatIdx + 1})',
                                            child: InkWell(
                                              key: ValueKey(
                                                'timeline_insert_chord_$chord',
                                              ),
                                              onTap: () =>
                                                  insertChordAtPlayhead(chord),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                              child: Container(
                                                width: cellW,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 4,
                                                    ),
                                                alignment: Alignment.center,
                                                decoration: BoxDecoration(
                                                  color:
                                                      context.palette.surface,
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                  border: Border.all(
                                                    color: Theme.of(
                                                      context,
                                                    ).colorScheme.primary,
                                                    width: 0.9,
                                                  ),
                                                ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    FaIcon(
                                                      FontAwesomeIcons.plus,
                                                      size: 8,
                                                      color: Theme.of(
                                                        context,
                                                      ).colorScheme.primary,
                                                    ),
                                                    const SizedBox(width: 3),
                                                    Flexible(
                                                      child: Text(
                                                        chord,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 10.5,
                                                          fontWeight:
                                                              FontWeight.w900,
                                                          color: context
                                                              .palette
                                                              .textPrimary,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          );
                                        }).toList(),
                                      ),
                                    );
                                  },
                                ),
                            ),
                          ],
                        ),
                      ),

                      // ── 5. Estado del Acorde heredado debajo de la onda ──
                      if (!widget.isEmbedded)
                        Container(
                          key: const ValueKey(
                            'floating_timeline_active_chord_banner',
                          ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: context.palette.surfaceMuted,
                          border: Border(
                            top: BorderSide(
                              color: context.palette.borderSubtle,
                            ),
                          ),
                          borderRadius: const BorderRadius.vertical(
                            bottom: Radius.circular(13),
                          ),
                        ),
                        child: const ActiveChordBannerWidget(
                          accordionNumber: 1,
                          height: 32.0,
                        ),
                      ),
                    ],
                  ),

                  // ── Asa de redimensionamiento en la esquina inferior derecha ──
                  if (!widget.isEmbedded && !ui.isMaximized)
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.resizeUpLeftDownRight,
                        child: GestureDetector(
                          key: const ValueKey(
                            'resize_floating_timeline_handle',
                          ),
                          behavior: HitTestBehavior.opaque,
                          onPanUpdate: (details) {
                            final nextW = (cardWidth + details.delta.dx).clamp(
                              520.0,
                              (screen.width - clampedX - 8.0).clamp(
                                520.0,
                                double.infinity,
                              ),
                            );
                            final nextH = (cardHeight + details.delta.dy).clamp(
                              300.0,
                              (screen.height - clampedY - 8.0).clamp(
                                300.0,
                                double.infinity,
                              ),
                            );
                            uiCtrl.setCustomSize(Size(nextW, nextH));
                          },
                          child: Container(
                            width: 20,
                            height: 20,
                            alignment: Alignment.bottomRight,
                            padding: const EdgeInsets.all(3),
                            child: FaIcon(
                              FontAwesomeIcons.upRightAndDownLeftFromCenter,
                              size: 9,
                              color: context.palette.textMuted,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
    );

    if (widget.isEmbedded) {
      return cardWidget;
    }
    if (widget.isEmbedded) {
      return Positioned.fill(child: cardWidget);
    }
    return Positioned(
      left: clampedX,
      top: clampedY,
      child: cardWidget,
    );
  }
}

class _TimelineBandPainter extends CustomPainter {
  final AppPalette palette;
  final List<MeasureRow> measures;
  final List<double> waveformPeaks;
  final double totalDuration;
  final double playheadTime;
  final double secondsPerBeat;
  final double firstBeatOffset;
  final double pixelsPerSecond;
  final int activeBarIndex;
  final Color activeSegmentColor;
  final double? dragPreviewX;
  final double? loopStartSec;
  final double? loopEndSec;
  final bool isLoopAbEnabled;

  const _TimelineBandPainter({
    required this.palette,
    required this.measures,
    required this.waveformPeaks,
    required this.totalDuration,
    required this.playheadTime,
    required this.secondsPerBeat,
    required this.firstBeatOffset,
    required this.pixelsPerSecond,
    required this.activeBarIndex,
    required this.activeSegmentColor,
    required this.dragPreviewX,
    this.loopStartSec,
    this.loopEndSec,
    this.isLoopAbEnabled = false,
  });

  static String _formatBarTime(double seconds) {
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
      return '${mins.toString().padLeft(2, '0')}:$wholeSec.$millis';
    }
    return '${s.toStringAsFixed(3)}s';
  }

  @override
  void paint(Canvas canvas, Size size) {
    final playheadX = size.width * 0.24;
    const rulerTop = 26.0;
    final baselineY = size.height - 14.0;
    final waveCenterY = (rulerTop + 28.0 + baselineY) * 0.5;
    final waveMaxHalfH = ((baselineY - (rulerTop + 28.0)) * 0.44).clamp(
      12.0,
      64.0,
    );

    // Fondo blanco limpio de toda la banda
    canvas.drawRect(Offset.zero & size, Paint()..color = palette.surface);

    // 1. Segmento del compás activo coloreado (Verde / Rojo / Azul)
    double activeSegLeft = -1;
    double activeSegRight = -1;
    if (measures.isNotEmpty &&
        activeBarIndex >= 0 &&
        activeBarIndex < measures.length &&
        secondsPerBeat > 0) {
      final segStartT = firstBeatOffset + (activeBarIndex * 4) * secondsPerBeat;
      final segEndT =
          firstBeatOffset + ((activeBarIndex + 1) * 4) * secondsPerBeat;
      activeSegLeft = playheadX + (segStartT - playheadTime) * pixelsPerSecond;
      activeSegRight = playheadX + (segEndT - playheadTime) * pixelsPerSecond;

      final clampedLeft = activeSegLeft.clamp(0.0, size.width);
      final clampedRight = activeSegRight.clamp(0.0, size.width);
      if (clampedRight > clampedLeft) {
        canvas.drawRect(
          Rect.fromLTRB(clampedLeft, 0, clampedRight, size.height),
          Paint()..color = activeSegmentColor,
        );
      }
    }

    // 1b. Intervalo de bucle A-B sombreado y marcadores verticales
    if (loopStartSec != null || loopEndSec != null) {
      final loopColor = isLoopAbEnabled
          ? const Color(0xFFF59E0B)
          : const Color(0xFF0284C7);
      final ax = loopStartSec != null
          ? playheadX + (loopStartSec! - playheadTime) * pixelsPerSecond
          : null;
      final bx = loopEndSec != null
          ? playheadX + (loopEndSec! - playheadTime) * pixelsPerSecond
          : null;

      if (ax != null && bx != null && bx > ax) {
        final l = ax.clamp(0.0, size.width);
        final r = bx.clamp(0.0, size.width);
        if (r > l) {
          canvas.drawRect(
            Rect.fromLTRB(l, rulerTop, r, baselineY),
            Paint()..color = loopColor.withValues(alpha: 0.16),
          );
        }
      }

      void drawMarker(double mx, String tag) {
        if (mx < -10 || mx > size.width + 10) return;
        canvas.drawLine(
          Offset(mx, rulerTop),
          Offset(mx, baselineY),
          Paint()
            ..color = loopColor
            ..strokeWidth = 2.0,
        );
        final tp = TextPainter(
          text: TextSpan(
            text: tag,
            style: TextStyle(
              fontSize: 8.5,
              fontWeight: FontWeight.w900,
              color: palette.onSolidAccent,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final r = RRect.fromRectAndRadius(
          Rect.fromLTWH(mx - 7, rulerTop + 1, 14, 13),
          const Radius.circular(3),
        );
        canvas.drawRRect(r, Paint()..color = loopColor);
        tp.paint(canvas, Offset(mx - tp.width / 2, rulerTop + 2));
      }

      if (ax != null) drawMarker(ax, 'A');
      if (bx != null) drawMarker(bx, 'B');
    }

    // 2. Onda del audio sincronizada (blanca dentro del segmento activo, azul/gris fuera)
    if (waveformPeaks.isNotEmpty && totalDuration > 0) {
      final nBins = waveformPeaks.length;
      final wavePaintNormal = Paint()
        ..color = palette.textFaint.withValues(alpha: 0.50)
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round;
      final wavePaintPlayed = Paint()
        ..color = const Color(0xFF0284C7).withValues(alpha: 0.52)
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round;
      final wavePaintActiveSeg = Paint()
        ..color = palette.onSolidAccent.withValues(alpha: 0.65)
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round;

      const stepPx = 3.0;
      for (double x = 0; x <= size.width; x += stepPx) {
        final t = playheadTime + (x - playheadX) / pixelsPerSecond;
        if (t < 0 || t > totalDuration) continue;
        final binIdx = ((t / totalDuration) * (nBins - 1)).round().clamp(
          0,
          nBins - 1,
        );
        final amp = waveformPeaks[binIdx];
        final halfH = (amp * waveMaxHalfH).clamp(2.0, waveMaxHalfH);
        final inActiveSeg = x >= activeSegLeft && x <= activeSegRight;
        canvas.drawLine(
          Offset(x, waveCenterY - halfH),
          Offset(x, waveCenterY + halfH),
          inActiveSeg
              ? wavePaintActiveSeg
              : (x <= playheadX ? wavePaintPlayed : wavePaintNormal),
        );
      }
    }

    // Líneas guía horizontales
    canvas.drawLine(
      Offset(0, rulerTop),
      Offset(size.width, rulerTop),
      Paint()
        ..color = palette.borderSubtle
        ..strokeWidth = 1.0,
    );
    canvas.drawLine(
      Offset(0, baselineY),
      Offset(size.width, baselineY),
      Paint()
        ..color = palette.border
        ..strokeWidth = 1.4,
    );

    // 3. Compases (`N [tiempo]`), marcas de pulso y líneas verticales de acordes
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

      for (var flat = firstVisibleBeat; flat <= lastVisibleBeat; flat++) {
        final barIdx = flat ~/ 4;
        final beatIdx = flat % 4;
        if (barIdx < 0 || barIdx >= measures.length) continue;

        final beatTime = firstBeatOffset + flat * secondsPerBeat;
        final x = playheadX + (beatTime - playheadTime) * pixelsPerSecond;
        final inActiveBar = barIdx == activeBarIndex;

        if (beatIdx == 0) {
          canvas.drawLine(
            Offset(x, rulerTop),
            Offset(x, baselineY + 4),
            Paint()
              ..color = inActiveBar
                  ? palette.onSolidAccent.withValues(alpha: 0.65)
                  : palette.border
              ..strokeWidth = 1.2,
          );
          final barTp = TextPainter(
            text: TextSpan(
              text:
                  '${measures[barIdx].barNumber} [${_formatBarTime(beatTime)}]',
              style: TextStyle(
                fontSize: 9.0,
                fontWeight: FontWeight.w800,
                color: inActiveBar ? palette.onSolidAccent : palette.textSecondary,
                fontFamily: 'monospace',
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          barTp.paint(canvas, Offset(x + 4, 8));
        } else {
          canvas.drawLine(
            Offset(x, baselineY - 5),
            Offset(x, baselineY + 3),
            Paint()
              ..color = inActiveBar
                  ? palette.onSolidAccent.withValues(alpha: 0.45)
                  : palette.borderSubtle
              ..strokeWidth = 0.9,
          );
        }

        // Línea vertical de acorde
        final beat = measures[barIdx].beats[beatIdx];
        if (beat.chord.trim().isEmpty) continue;

        final Color lineColor = inActiveBar
            ? palette.onSolidAccent
            : switch (beat.bellows) {
                BellowsMode.pull => const Color(0xFF16A34A),
                BellowsMode.push => const Color(0xFFDC2626),
                BellowsMode.both => const Color(0xFF0284C7),
              };

        canvas.drawLine(
          Offset(x, rulerTop + 18),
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
          ..color = palette.textPrimary
          ..strokeWidth = 2.0,
      );
    }

    // 4. Línea vertical GRUESA ROJA (el cabezal interactivo se dibuja como
    // widget superpuesto en la banda).
    const redPlayhead = Color(0xFFDC2626);
    canvas.drawLine(
      Offset(playheadX, 0),
      Offset(playheadX, size.height),
      Paint()
        ..color = palette.surface.withValues(alpha: 0.78)
        ..strokeWidth = 6.2,
    );
    canvas.drawLine(
      Offset(playheadX, 0),
      Offset(playheadX, size.height),
      Paint()
        ..color = redPlayhead
        ..strokeWidth = 3.8,
    );
  }

  @override
  bool shouldRepaint(covariant _TimelineBandPainter oldDelegate) {
    return oldDelegate.playheadTime != playheadTime ||
        oldDelegate.measures != measures ||
        oldDelegate.waveformPeaks != waveformPeaks ||
        oldDelegate.pixelsPerSecond != pixelsPerSecond ||
        oldDelegate.activeBarIndex != activeBarIndex ||
        oldDelegate.activeSegmentColor != activeSegmentColor ||
        oldDelegate.dragPreviewX != dragPreviewX ||
        oldDelegate.loopStartSec != loopStartSec ||
        oldDelegate.loopEndSec != loopEndSec ||
        oldDelegate.isLoopAbEnabled != isLoopAbEnabled;
  }
}

class _HeadTransportButton extends StatelessWidget {
  final String tooltip;
  final FaIconData icon;
  final VoidCallback onTap;
  final bool highlight;

  const _HeadTransportButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        // El foco permanece en la banda para que la barra espaciadora siga
        // marcando cambios de acorde durante la reproducción.
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(4),
        child: Container(
          width: 22,
          height: 18,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: highlight
                ? Colors.white.withValues(alpha: 0.24)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: context.palette.surface.withValues(alpha: 0.35),
              width: 0.7,
            ),
          ),
          child: FaIcon(icon, size: 9, color: Colors.white),
        ),
      ),
    );
  }
}

class _WaveActionChip extends StatelessWidget {
  final String label;
  final FaIconData icon;
  final Color color;
  final VoidCallback onTap;

  const _WaveActionChip({
    super.key,
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(5),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: context.palette.surface,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: color, width: 0.9),
            boxShadow: [
              BoxShadow(
                color: context.palette.shadow.withValues(alpha: 0.12),
                blurRadius: 3,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FaIcon(icon, size: 8, color: color),
              const SizedBox(width: 3),
              Text(
                label,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w900,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TransportChipButton extends StatelessWidget {
  final String tooltip;
  final FaIconData? icon;
  final String? label;
  final bool active;
  final bool enabled;
  final Color activeColor;
  final VoidCallback onTap;

  const _TransportChipButton({
    super.key,
    required this.tooltip,
    this.icon,
    this.label,
    required this.active,
    this.enabled = true,
    this.activeColor = const Color(0xFF0284C7),
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = !enabled
        ? context.palette.borderSubtle
        : (active ? activeColor : context.palette.surface);
    final fg = !enabled
        ? context.palette.textFaint
        : (active ? context.palette.onSolidAccent : context.palette.textPrimary);
    final border = !enabled
        ? context.palette.border
        : (active ? activeColor : context.palette.border);

    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(5),
        child: Container(
          height: 24,
          padding: EdgeInsets.symmetric(horizontal: label != null ? 7 : 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) FaIcon(icon, size: 10, color: fg),
              if (icon != null && label != null) const SizedBox(width: 4),
              if (label != null)
                Text(
                  label!,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: fg,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TimelineChordEditorDialog extends StatefulWidget {
  final String initialChord;
  final BellowsMode initialBellows;
  final NotationMode notation;
  final int barNumber;
  final int beatNumber;
  final void Function(String chord, BellowsMode bellows) onApply;

  const _TimelineChordEditorDialog({
    required this.initialChord,
    required this.initialBellows,
    required this.notation,
    required this.barNumber,
    required this.beatNumber,
    required this.onApply,
  });

  @override
  State<_TimelineChordEditorDialog> createState() =>
      _TimelineChordEditorDialogState();
}

class _TimelineChordEditorDialogState
    extends State<_TimelineChordEditorDialog> {
  static const _rootsAle = [
    'C',
    'C#',
    'D',
    'Eb',
    'E',
    'F',
    'F#',
    'G',
    'G#',
    'A',
    'Bb',
    'B',
  ];
  static const _rootsLat = [
    'Do',
    'Do#',
    'Re',
    'Mib',
    'Mi',
    'Fa',
    'Fa#',
    'Sol',
    'Sol#',
    'La',
    'Sib',
    'Si',
  ];
  static const _qualities = <({String code, String label})>[
    (code: '', label: 'Mayor'),
    (code: 'm', label: 'Menor (m)'),
    (code: '7', label: '7ma (7)'),
    (code: 'm7', label: 'Menor 7ma (m7)'),
    (code: 'maj7', label: 'Maj7'),
    (code: 'dim', label: 'Disminuido (dim)'),
    (code: 'aug', label: 'Aumentado (aug)'),
    (code: 'sus2', label: 'Sus2'),
    (code: 'sus4', label: 'Sus4'),
  ];

  late int _rootIdx;
  late String _qualityCode;
  int? _bassIdx;
  late BellowsMode _bellows;

  @override
  void initState() {
    super.initState();
    _bellows = widget.initialBellows;
    final parsed = ChordCatalog.constructorSelectionForSymbol(
      widget.initialChord,
    );
    if (parsed != null) {
      _rootIdx = parsed.root % 12;
      _qualityCode = switch (parsed.type) {
        'min' => parsed.extension == 'min7' ? 'm7' : 'm',
        'dim' => 'dim',
        'aug' => 'aug',
        'sus2' => 'sus2',
        'sus4' => 'sus4',
        _ => switch (parsed.extension) {
          'dom7' => '7',
          'maj7' => 'maj7',
          _ => '',
        },
      };
      _bassIdx = parsed.bass.isNotEmpty
          ? ChordCatalog.rootPitchClasses[parsed.bass]
          : null;
    } else {
      _rootIdx = 0;
      _qualityCode = '';
      _bassIdx = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final names = widget.notation == NotationMode.alemana
        ? _rootsAle
        : _rootsLat;
    final rawSymbol =
        '${_rootsAle[_rootIdx]}$_qualityCode${_bassIdx != null ? '/${_rootsAle[_bassIdx!]}' : ''}';
    final preview = ChordCatalog.formatChordForNotation(
      rawSymbol,
      widget.notation,
    );

    return AlertDialog(
      title: Text(
        'Editar acorde (C${widget.barNumber}.${widget.beatNumber})',
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
      ),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: context.palette.textPrimary,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  preview,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: context.palette.onSolidAccent,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Nota fundamental',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            DropdownButtonFormField<int>(
              initialValue: _rootIdx,
              isDense: true,
              isExpanded: true,
              dropdownColor: context.palette.surface,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: context.palette.textPrimary,
              ),
              items: List.generate(
                12,
                (i) => DropdownMenuItem(value: i, child: Text(names[i])),
              ),
              onChanged: (v) {
                if (v != null) setState(() => _rootIdx = v);
              },
            ),
            const SizedBox(height: 10),
            const Text(
              'Cualidad / Tipo',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            DropdownButtonFormField<String>(
              initialValue: _qualityCode,
              isDense: true,
              isExpanded: true,
              dropdownColor: context.palette.surface,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: context.palette.textPrimary,
              ),
              items: _qualities
                  .map(
                    (q) =>
                        DropdownMenuItem(value: q.code, child: Text(q.label)),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _qualityCode = v);
              },
            ),
            const SizedBox(height: 10),
            const Text(
              'Bajo / Inversión',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            DropdownButtonFormField<int?>(
              initialValue: _bassIdx,
              isDense: true,
              isExpanded: true,
              dropdownColor: context.palette.surface,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: context.palette.textPrimary,
              ),
              items: [
                const DropdownMenuItem<int?>(
                  value: null,
                  child: Text('Fundamental (sin inversión)'),
                ),
                ...List.generate(
                  12,
                  (i) => DropdownMenuItem<int?>(
                    value: i,
                    child: Text('/${names[i]}'),
                  ),
                ),
              ],
              onChanged: (v) => setState(() => _bassIdx = v),
            ),
            const SizedBox(height: 12),
            const Text(
              'Fuelle',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            SegmentedButton<BellowsMode>(
              segments: const [
                ButtonSegment(value: BellowsMode.pull, label: Text('Abre')),
                ButtonSegment(value: BellowsMode.push, label: Text('Cierra')),
                ButtonSegment(value: BellowsMode.both, label: Text('N/D')),
              ],
              selected: {_bellows},
              onSelectionChanged: (s) => setState(() => _bellows = s.first),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          onPressed: () {
            widget.onApply(preview, _bellows);
            Navigator.of(context).pop();
          },
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}

