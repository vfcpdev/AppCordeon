import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../domain/models/score_models.dart';
import '../../domain/services/musicxml_score_parser.dart';
import '../controllers/accordion_controller.dart';

/// Visor interactivo de partitura y tablatura para Acordeón Diatónico (`MusicXML 4.0`).
/// Soporta conmutación en vivo entre modo Instrumental y Supresión Vocal, cursor sincronizado
/// con el audio, clic sobre cualquier compás para saltar/escuchar (`seekAudio`), zoom y guardado.
class ScoreViewerDialog extends ConsumerStatefulWidget {
  final String? initialXml;
  final bool initialVocalSuppression;

  const ScoreViewerDialog({
    super.key,
    this.initialXml,
    this.initialVocalSuppression = false,
  });

  @override
  ConsumerState<ScoreViewerDialog> createState() => _ScoreViewerDialogState();
}

class _ScoreViewerDialogState extends ConsumerState<ScoreViewerDialog> {
  static const _parser = MusicXmlScoreParser();

  late bool _vocalSuppression;
  String? _rawXml;
  ScoreDocument? _score;
  String? _errorMessage;
  bool _showTablature = true;
  double _zoom = 1.0;
  bool _isExternalFile = false;
  final ScrollController _sheetScrollController = ScrollController();
  int? _lastAutoScrolledSystem;

  @override
  void dispose() {
    _sheetScrollController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _vocalSuppression = widget.initialVocalSuppression;
    if (widget.initialXml != null && widget.initialXml!.trim().isNotEmpty) {
      _loadFromXml(widget.initialXml!, isExternal: true);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _regenerateFromAudio();
      });
    }
  }

  void _regenerateFromAudio() {
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final st = ref.read(accordionSimulatorProvider);
    final xml = notifier.generateAudioMelodyMusicXml(
      vocalSuppression: _vocalSuppression,
    );
    if (xml == null || xml.trim().isEmpty) {
      setState(() {
        _errorMessage =
            'Primero analiza una pista de audio o abre un archivo .musicxml desde disco.';
        _score = null;
        _rawXml = null;
      });
      return;
    }
    _loadFromXml(
      xml,
      fallbackBpm: st.audioReport?.effectiveBpm ?? 120.0,
      startOffsetSec: st.audioStartOffset,
      isExternal: false,
    );
  }

  void _loadFromXml(
    String xml, {
    double fallbackBpm = 120.0,
    double startOffsetSec = 0.0,
    required bool isExternal,
  }) {
    try {
      final parsed = _parser.parse(
        xml,
        fallbackBpm: fallbackBpm,
        startOffsetSec: startOffsetSec,
      );
      setState(() {
        _rawXml = xml;
        _score = parsed;
        _errorMessage = null;
        _isExternalFile = isExternal;
      });
    } catch (e) {
      setState(() {
        _errorMessage = 'No se pudo interpretar el documento MusicXML: $e';
        _score = null;
      });
    }
  }

  Future<void> _openExternalFile() async {
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final content = await notifier.pickExternalMusicXmlFile();
    if (!mounted || content == null || content.trim().isEmpty) return;
    _loadFromXml(content, isExternal: true);
  }

  Future<void> _saveCurrentXml() async {
    final xml = _rawXml;
    if (xml == null) return;
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    await notifier.exportAudioMelodyMusicXml(
      vocalSuppression: _vocalSuppression,
      precomputedXml: xml,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Partitura guardada en formato .musicxml.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AccordionSimulatorState>(accordionSimulatorProvider, (prev, next) {
      if (!_isExternalFile &&
          prev != null &&
          (prev.tuning1 != next.tuning1 ||
              prev.audioPitchSemitones != next.audioPitchSemitones ||
              prev.audioReport?.keyResult.rootMod !=
                  next.audioReport?.keyResult.rootMod ||
              prev.audioReport?.keyResult.mode !=
                  next.audioReport?.keyResult.mode ||
              prev.audioReport?.bpm != next.audioReport?.bpm)) {
        _regenerateFromAudio();
      }
    });

    final simState = ref.watch(accordionSimulatorProvider);
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final hasAudioReport = simState.audioReport != null;

    return Dialog(
      backgroundColor: context.palette.surfaceSunken,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: 1140,
          maxHeight: 820,
          minWidth: 680,
          minHeight: 480,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildToolbar(context, simState, notifier, hasAudioReport),
            if (_score != null) _buildLegendBar(_score!),
            Expanded(
              child: _buildBody(simState, notifier),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildToolbar(
    BuildContext context,
    AccordionSimulatorState simState,
    AccordionSimulatorNotifier notifier,
    bool hasAudioReport,
  ) {
    final doc = _score;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: context.palette.textPrimary,
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 8,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            runSpacing: 6,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF0284C7).withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const FaIcon(
                  FontAwesomeIcons.music,
                  color: Color(0xFF38BDF8),
                  size: 15,
                ),
              ),
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 280),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      doc?.title ?? 'Visor de Partitura y Tablatura',
                      style: TextStyle(
                        color: context.palette.surface,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      doc != null
                          ? '${doc.partName}${!_isExternalFile && !doc.partName.contains(simState.tuning1.name) ? ' (${simState.tuning1.name})' : ''} · ${doc.bpm.round()} BPM · ${doc.beatsPerBar}/${doc.beatType} · ${doc.totalNoteCount} notas'
                          : 'MusicXML 4.0 · Acordeón Diatónico (${simState.tuning1.name})',
                      style: TextStyle(
                        color: context.palette.textFaint,
                        fontSize: 11,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            runSpacing: 6,
            children: [
              if (hasAudioReport && !_isExternalFile) ...[
                _ModeChipButton(
                  buttonKey: const ValueKey('score_mode_instrumental_btn'),
                  icon: FontAwesomeIcons.sliders,
                  label: 'Solista / Inst.',
                  active: !_vocalSuppression,
                  onTap: () {
                    if (_vocalSuppression) {
                      setState(() => _vocalSuppression = false);
                      _regenerateFromAudio();
                    }
                  },
                ),
                const SizedBox(width: 4),
                _ModeChipButton(
                  buttonKey: const ValueKey('score_mode_vocal_btn'),
                  icon: FontAwesomeIcons.microphoneSlash,
                  label: 'Con Voz',
                  active: _vocalSuppression,
                  onTap: () {
                    if (!_vocalSuppression) {
                      setState(() => _vocalSuppression = true);
                      _regenerateFromAudio();
                    }
                  },
                ),
                const SizedBox(width: 10),
              ],
              if (hasAudioReport) ...[
                IconButton(
                  key: const ValueKey('score_play_pause_btn'),
                  tooltip: simState.isPlayingAudio ? 'Pausar audio' : 'Reproducir siguiendo la partitura',
                  onPressed: notifier.togglePlayAudio,
                  icon: FaIcon(
                    simState.isPlayingAudio ? FontAwesomeIcons.pause : FontAwesomeIcons.play,
                    color: const Color(0xFF34D399),
                    size: 14,
                  ),
                ),
                IconButton(
                  tooltip: 'Volver al inicio',
                  onPressed: notifier.stopAudio,
                  icon: FaIcon(
                    FontAwesomeIcons.backwardStep,
                    color: context.palette.border,
                    size: 14,
                  ),
                ),
              ],
              TextButton.icon(
                key: const ValueKey('score_toggle_tab_btn'),
                style: TextButton.styleFrom(
                  foregroundColor: _showTablature ? const Color(0xFFFBBF24) : context.palette.textFaint,
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => setState(() => _showTablature = !_showTablature),
                icon: const FaIcon(FontAwesomeIcons.gripVertical, size: 12),
                label: const Text('Tablatura', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
              ),
              IconButton(
                tooltip: 'Alejar partitura',
                onPressed: () => setState(() => _zoom = (_zoom - 0.12).clamp(0.72, 1.60)),
                icon: FaIcon(FontAwesomeIcons.magnifyingGlassMinus, color: context.palette.border, size: 13),
              ),
              Text(
                '${(_zoom * 100).round()}%',
                style: TextStyle(color: context.palette.borderSubtle, fontSize: 11, fontWeight: FontWeight.bold),
              ),
              IconButton(
                tooltip: 'Acercar partitura',
                onPressed: () => setState(() => _zoom = (_zoom + 0.12).clamp(0.72, 1.60)),
                icon: FaIcon(FontAwesomeIcons.magnifyingGlassPlus, color: context.palette.border, size: 13),
              ),
              OutlinedButton.icon(
                key: const ValueKey('score_open_file_btn'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: context.palette.textSecondary),
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
                onPressed: _openExternalFile,
                icon: const FaIcon(FontAwesomeIcons.folderOpen, size: 11),
                label: const Text('Abrir', style: TextStyle(fontSize: 11.5)),
              ),
              const SizedBox(width: 6),
              if (_rawXml != null)
                ElevatedButton.icon(
                  key: const ValueKey('score_save_file_btn'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7),
                    foregroundColor: Colors.white,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                  onPressed: _saveCurrentXml,
                  icon: const FaIcon(FontAwesomeIcons.download, size: 11),
                  label: const Text('Guardar .musicxml', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                ),
              const SizedBox(width: 4),
              IconButton(
                key: const ValueKey('score_close_btn'),
                tooltip: 'Cerrar visor',
                onPressed: () => Navigator.of(context).pop(),
                icon: const FaIcon(FontAwesomeIcons.xmark, color: Colors.white, size: 16),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLegendBar(ScoreDocument doc) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: context.palette.borderSubtle,
        border: Border(bottom: BorderSide(color: context.palette.border)),
      ),
      child: Wrap(
        spacing: 16,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FaIcon(FontAwesomeIcons.handPointer, size: 11, color: context.palette.textSecondary),
              SizedBox(width: 5),
              Text(
                'Haz clic en cualquier compás para posicionar el reproductor en ese punto.',
                style: TextStyle(fontSize: 11, color: context.palette.textSecondary, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          if (_showTablature) ...[
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: const Color(0xFFDC2626),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 5),
                const Text(
                  '▼ Cerrando fuelle (Hilera-Botón)',
                  style: TextStyle(fontSize: 11, color: Color(0xFF991B1B), fontWeight: FontWeight.bold),
                ),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: const Color(0xFF059669),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 5),
                const Text(
                  '▲ Abriendo fuelle (Hilera-Botón)',
                  style: TextStyle(fontSize: 11, color: Color(0xFF065F46), fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBody(
    AccordionSimulatorState simState,
    AccordionSimulatorNotifier notifier,
  ) {
    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FaIcon(FontAwesomeIcons.fileCircleExclamation, size: 36, color: context.palette.textMuted),
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: context.palette.textSecondary, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _openExternalFile,
                icon: const FaIcon(FontAwesomeIcons.folderOpen, size: 13),
                label: const Text('Abrir archivo .musicxml'),
              ),
            ],
          ),
        ),
      );
    }

    final doc = _score;
    if (doc == null) {
      return const Center(child: CircularProgressIndicator());
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final pageWidth = math.max(580.0, constraints.maxWidth - 32.0);
        final layout = _ScorePageGeometry.compute(
          doc: doc,
          pageWidth: pageWidth,
          zoom: _zoom,
          showTablature: _showTablature,
        );

        // Auto-scroll fluido al sistema (renglón) activo de la melodía durante la reproducción
        if (simState.isPlayingAudio && doc.measures.isNotEmpty) {
          var activeMeasureIdx = 0;
          final t = simState.currentAudioTime;
          for (var i = 0; i < doc.measures.length; i++) {
            final m = doc.measures[i];
            if (t >= m.startTimeSec && t < m.endTimeSec) {
              activeMeasureIdx = i;
              break;
            }
            if (t >= m.endTimeSec) {
              activeMeasureIdx = i;
            }
          }
          final sysIdx = activeMeasureIdx ~/ layout.measuresPerRow;
          if (sysIdx != _lastAutoScrolledSystem) {
            _lastAutoScrolledSystem = sysIdx;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || !_sheetScrollController.hasClients) return;
              final pos = _sheetScrollController.position;
              final targetY = (layout.topHeaderHeight +
                      sysIdx * layout.systemHeight -
                      36.0)
                  .clamp(0.0, pos.maxScrollExtent);
              if ((targetY - pos.pixels).abs() > 12.0) {
                _sheetScrollController.animateTo(
                  targetY,
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                );
              }
            });
          }
        } else if (!simState.isPlayingAudio) {
          _lastAutoScrolledSystem = null;
        }

        return Scrollbar(
          controller: _sheetScrollController,
          thumbVisibility: true,
          child: SingleChildScrollView(
            controller: _sheetScrollController,
            padding: const EdgeInsets.all(16),
            child: Center(
              child: Container(
                width: pageWidth,
                height: layout.totalHeight,
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFEF9),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: context.palette.border),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x14000000),
                      blurRadius: 12,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: GestureDetector(
                  key: const ValueKey('score_sheet_canvas'),
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (details) {
                    final targetSec = layout.timeAtOffset(details.localPosition, doc);
                    if (targetSec != null && simState.audioReport != null) {
                      notifier.seekAudio(targetSec, audition: true);
                    }
                  },
                  child: CustomPaint(
                    size: Size(pageWidth, layout.totalHeight),
                    painter: _SheetMusicPainter(
                      doc: doc,
                      geometry: layout,
                      currentAudioTime: simState.currentAudioTime,
                      isPlaying: simState.isPlayingAudio,
                      showTablature: _showTablature,
                      tuningName: _isExternalFile ? null : simState.tuning1.name,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ModeChipButton extends StatelessWidget {
  final Key? buttonKey;
  final FaIconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _ModeChipButton({
    this.buttonKey,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: buttonKey,
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF0284C7) : context.palette.surfaceMuted,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active ? const Color(0xFF38BDF8) : context.palette.textSecondary,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            FaIcon(icon, size: 11, color: Colors.white),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: context.palette.surface,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScorePageGeometry {
  final double pageWidth;
  final double zoom;
  final int measuresPerRow;
  final int systemCount;
  final double horizontalMargin;
  final double topHeaderHeight;
  final double systemHeight;
  final double lineSpacing;
  final double totalHeight;

  const _ScorePageGeometry({
    required this.pageWidth,
    required this.zoom,
    required this.measuresPerRow,
    required this.systemCount,
    required this.horizontalMargin,
    required this.topHeaderHeight,
    required this.systemHeight,
    required this.lineSpacing,
    required this.totalHeight,
  });

  factory _ScorePageGeometry.compute({
    required ScoreDocument doc,
    required double pageWidth,
    required double zoom,
    required bool showTablature,
  }) {
    final targetBarWidth = 225.0 * zoom;
    final usable = math.max(320.0, pageWidth - 64.0);
    final mpr = (usable / targetBarWidth).floor().clamp(1, 4);
    final sysCount = math.max(1, (doc.measures.length + mpr - 1) ~/ mpr);
    final lineSp = 10.5 * zoom;
    final sysH = (showTablature ? 158.0 : 128.0) * zoom;
    final headerH = 68.0 * zoom;
    final totalH = headerH + sysCount * sysH + 36.0;

    return _ScorePageGeometry(
      pageWidth: pageWidth,
      zoom: zoom,
      measuresPerRow: mpr,
      systemCount: sysCount,
      horizontalMargin: 28.0,
      topHeaderHeight: headerH,
      systemHeight: sysH,
      lineSpacing: lineSp,
      totalHeight: totalH,
    );
  }

  double systemPrefixWidth(int sysIdx, int fifths) {
    final keyWidth = fifths.abs() * 9.5 * zoom;
    final timeWidth = sysIdx == 0 ? 22.0 * zoom : 0.0;
    return (38.0 * zoom) + keyWidth + timeWidth;
  }

  double? timeAtOffset(Offset pos, ScoreDocument doc) {
    if (doc.measures.isEmpty) return null;
    final relY = pos.dy - topHeaderHeight;
    if (relY < 0) return null;
    final sysIdx = (relY ~/ systemHeight).clamp(0, systemCount - 1);
    final firstMeasureIdx = sysIdx * measuresPerRow;
    if (firstMeasureIdx >= doc.measures.length) return null;
    final countInRow = math.min(measuresPerRow, doc.measures.length - firstMeasureIdx);

    final prefixW = systemPrefixWidth(sysIdx, doc.fifths);
    final contentStartX = horizontalMargin + prefixW;
    final contentEndX = pageWidth - horizontalMargin;
    if (pos.dx < contentStartX || pos.dx > contentEndX || contentEndX <= contentStartX) {
      return doc.measures[firstMeasureIdx].startTimeSec;
    }

    final barW = (contentEndX - contentStartX) / countInRow;
    final mOffset = ((pos.dx - contentStartX) ~/ barW).clamp(0, countInRow - 1);
    final measure = doc.measures[firstMeasureIdx + mOffset];
    final localFrac = (((pos.dx - contentStartX) - mOffset * barW) / barW).clamp(0.0, 1.0);
    return measure.startTimeSec + localFrac * (measure.endTimeSec - measure.startTimeSec);
  }
}

class _SheetMusicPainter extends CustomPainter {
  final ScoreDocument doc;
  final _ScorePageGeometry geometry;
  final double currentAudioTime;
  final bool isPlaying;
  final bool showTablature;
  final String? tuningName;

  const _SheetMusicPainter({
    required this.doc,
    required this.geometry,
    required this.currentAudioTime,
    required this.isPlaying,
    required this.showTablature,
    this.tuningName,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final z = geometry.zoom;

    // 1. Título centrado estilo hoja grabada
    _drawText(
      canvas,
      doc.title,
      Offset(size.width / 2, 16 * z),
      fontSize: 17 * z,
      fontWeight: FontWeight.w900,
      color: context.palette.textPrimary,
      center: true,
    );
    _drawText(
      canvas,
      '${doc.partName}${tuningName != null && !doc.partName.contains(tuningName!) ? ' ($tuningName)' : ''}   ·   ♩ = ${doc.bpm.round()} BPM',
      Offset(size.width / 2, 39 * z),
      fontSize: 11 * z,
      fontWeight: FontWeight.w600,
      color: context.palette.textSecondary,
      center: true,
    );

    final staffLinePaint = Paint()
      ..color = context.palette.textSecondary
      ..strokeWidth = 1.05;
    final barLinePaint = Paint()
      ..color = context.palette.textPrimary
      ..strokeWidth = 1.35;

    final sp = geometry.lineSpacing;

    for (var sys = 0; sys < geometry.systemCount; sys++) {
      final firstIdx = sys * geometry.measuresPerRow;
      if (firstIdx >= doc.measures.length) break;
      final countInRow = math.min(geometry.measuresPerRow, doc.measures.length - firstIdx);

      final sysTop = geometry.topHeaderHeight + sys * geometry.systemHeight;
      final staffTopY = sysTop + 36.0 * z;
      final staffBottomY = staffTopY + 4.0 * sp;

      final leftX = geometry.horizontalMargin;
      final rightX = size.width - geometry.horizontalMargin;

      // Número de primer compás del sistema
      _drawText(
        canvas,
        '${doc.measures[firstIdx].number}',
        Offset(leftX, staffTopY - 16 * z),
        fontSize: 9.5 * z,
        fontWeight: FontWeight.w700,
        color: context.palette.textMuted,
      );

      // Dibujar las 5 líneas del pentagrama
      for (var l = 0; l < 5; l++) {
        final y = staffTopY + l * sp;
        canvas.drawLine(Offset(leftX, y), Offset(rightX, y), staffLinePaint);
      }

      // Barra inicial del sistema
      canvas.drawLine(Offset(leftX, staffTopY), Offset(leftX, staffBottomY), barLinePaint);

      // Clave de Sol + Armadura + Compás
      _drawClefKeyAndTime(
        canvas,
        sysIdx: sys,
        leftX: leftX,
        staffTopY: staffTopY,
        staffBottomY: staffBottomY,
        sp: sp,
        z: z,
      );

      final prefixW = geometry.systemPrefixWidth(sys, doc.fifths);
      final barsStartX = leftX + prefixW;
      final barW = (rightX - barsStartX) / countInRow;

      for (var m = 0; m < countInRow; m++) {
        final mIdx = firstIdx + m;
        final measure = doc.measures[mIdx];
        final mLeft = barsStartX + m * barW;
        final mRight = mLeft + barW;
        final isLastGlobal = mIdx + 1 == doc.measures.length;

        final isMeasureActive = currentAudioTime >= measure.startTimeSec &&
            currentAudioTime < measure.endTimeSec &&
            (isPlaying || currentAudioTime > 0.0);

        if (isMeasureActive) {
          final hiPaint = Paint()
            ..color = const Color(0xFF0284C7).withValues(alpha: 0.08);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTRB(mLeft + 1, staffTopY - 22 * z, mRight - 1, staffBottomY + 26 * z),
              const Radius.circular(4),
            ),
            hiPaint,
          );
        }

        _drawMeasureContents(
          canvas,
          measure: measure,
          mLeft: mLeft,
          mRight: mRight,
          staffTopY: staffTopY,
          staffBottomY: staffBottomY,
          sp: sp,
          z: z,
        );

        // Cursor vertical en tiempo real
        if (isMeasureActive && measure.endTimeSec > measure.startTimeSec) {
          final frac = ((currentAudioTime - measure.startTimeSec) /
                  (measure.endTimeSec - measure.startTimeSec))
              .clamp(0.0, 1.0);
          final padLeft = 14.0 * z;
          final padRight = 10.0 * z;
          final cursorX = mLeft + padLeft + frac * math.max(8.0, (barW - padLeft - padRight));
          final cursorPaint = Paint()
            ..color = const Color(0xFFDC2626)
            ..strokeWidth = 2.0 * z;
          canvas.drawLine(
            Offset(cursorX, staffTopY - 18 * z),
            Offset(cursorX, staffBottomY + 22 * z),
            cursorPaint,
          );
        }

        // Barra divisoria derecha (doble barra final en el último compás)
        if (isLastGlobal) {
          final heavyPaint = Paint()
            ..color = context.palette.textPrimary
            ..strokeWidth = 3.2 * z;
          canvas.drawLine(Offset(mRight - 4.5 * z, staffTopY), Offset(mRight - 4.5 * z, staffBottomY), barLinePaint);
          canvas.drawLine(Offset(mRight, staffTopY), Offset(mRight, staffBottomY), heavyPaint);
        } else {
          canvas.drawLine(Offset(mRight, staffTopY), Offset(mRight, staffBottomY), barLinePaint);
        }
      }
    }
  }

  void _drawClefKeyAndTime(
    Canvas canvas, {
    required int sysIdx,
    required double leftX,
    required double staffTopY,
    required double staffBottomY,
    required double sp,
    required double z,
  }) {
    // Clave de Sol estilizada vectorial + glifo Unicode de alta legibilidad
    _drawTrebleClefVector(canvas, Offset(leftX + 16 * z, staffBottomY - sp), sp, z);

    // Armadura: sostenidos (F5, C5, G5, D5, A4, E5, B4) o bemoles (B4, E5, A4, D5, G4, C5, F4)
    const sharpSteps = [38, 35, 39, 36, 33, 37, 34];
    const flatSteps = [34, 37, 33, 36, 32, 35, 31];
    var cursorX = leftX + 34.0 * z;

    if (doc.fifths > 0) {
      final count = doc.fifths.clamp(0, 7);
      for (var i = 0; i < count; i++) {
        final y = _yForDiatonicStep(sharpSteps[i], staffBottomY, sp);
        _drawText(
          canvas,
          '♯',
          Offset(cursorX, y - 9 * z),
          fontSize: 13.5 * z,
          fontWeight: FontWeight.w800,
          color: context.palette.textPrimary,
        );
        cursorX += 9.2 * z;
      }
    } else if (doc.fifths < 0) {
      final count = (-doc.fifths).clamp(0, 7);
      for (var i = 0; i < count; i++) {
        final y = _yForDiatonicStep(flatSteps[i], staffBottomY, sp);
        _drawText(
          canvas,
          '♭',
          Offset(cursorX, y - 10 * z),
          fontSize: 14.0 * z,
          fontWeight: FontWeight.w800,
          color: context.palette.textPrimary,
        );
        cursorX += 9.2 * z;
      }
    }

    if (sysIdx == 0) {
      final tsX = cursorX + 9 * z;
      _drawText(
        canvas,
        '${doc.beatsPerBar}',
        Offset(tsX, staffTopY - 1 * z),
        fontSize: 15.5 * z,
        fontWeight: FontWeight.w900,
        color: context.palette.textPrimary,
        center: true,
      );
      _drawText(
        canvas,
        '${doc.beatType}',
        Offset(tsX, staffTopY + 2.0 * sp - 1 * z),
        fontSize: 15.5 * z,
        fontWeight: FontWeight.w900,
        color: context.palette.textPrimary,
        center: true,
      );
    }
  }

  void _drawTrebleClefVector(Canvas canvas, Offset gLineCenter, double sp, double z) {
    final paint = Paint()
      ..color = context.palette.textPrimary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.85 * z
      ..strokeCap = StrokeCap.round;

    final x = gLineCenter.dx;
    final yG = gLineCenter.dy; // Línea 2 (Sol4)
    final path = Path()
      ..moveTo(x - 2 * z, yG + 1.85 * sp)
      ..cubicTo(x + 4 * z, yG + 1.9 * sp, x + 2 * z, yG - 3.6 * sp, x + 1 * z, yG - 4.1 * sp)
      ..cubicTo(x - 5 * z, yG - 3.3 * sp, x - 7 * z, yG - 0.6 * sp, x + 1 * z, yG + 0.8 * sp)
      ..cubicTo(x + 8.5 * z, yG + 0.8 * sp, x + 8.0 * z, yG - 1.1 * sp, x + 0.5 * z, yG - 1.0 * sp)
      ..cubicTo(x - 4.5 * z, yG - 0.9 * sp, x - 4.2 * z, yG + 0.5 * sp, x - 0.5 * z, yG + 0.45 * sp);
    canvas.drawPath(path, paint);
    canvas.drawCircle(
      Offset(x - 3.2 * z, yG + 1.85 * sp),
      2.1 * z,
      Paint()..color = context.palette.textPrimary,
    );
  }

  void _drawMeasureContents(
    Canvas canvas, {
    required ScoreMeasure measure,
    required double mLeft,
    required double mRight,
    required double staffTopY,
    required double staffBottomY,
    required double sp,
    required double z,
  }) {
    final padLeft = 15.0 * z;
    final padRight = 12.0 * z;
    final usableW = math.max(24.0, (mRight - mLeft) - padLeft - padRight);
    final totalTicks = math.max(1, measure.totalTicks);

    // 1. Cifrado armónico (<harmony>) posicionado exactamente en el pulso de cambio
    for (final h in measure.harmonies) {
      final hx = mLeft + padLeft + (h.tickInMeasure / totalTicks) * usableW;
      final tp = _buildTextPainter(
        h.symbol,
        fontSize: 11.0 * z,
        fontWeight: FontWeight.w900,
        color: const Color(0xFF0369A1),
      );
      final boxRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(hx - 4 * z, staffTopY - 27 * z, tp.width + 8 * z, tp.height + 3 * z),
        Radius.circular(4 * z),
      );
      canvas.drawRRect(boxRect, Paint()..color = context.palette.tintBlue);
      canvas.drawRRect(
        boxRect,
        Paint()
          ..color = const Color(0xFF7DD3FC)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9,
      );
      tp.paint(canvas, Offset(hx, staffTopY - 25.5 * z));
    }

    // 2. Eventos musicales (notas, dobles cuerdas, apoyaturas, silencios y tablatura)
    for (var idx = 0; idx < measure.events.length; idx++) {
      final ev = measure.events[idx];
      final x = mLeft + padLeft + (ev.startTickInMeasure / totalTicks) * usableW;
      final isEventActive = (isPlaying || currentAudioTime > 0.0) &&
          currentAudioTime >= ev.startTimeSec &&
          currentAudioTime < ev.endTimeSec;

      if (ev.isRest) {
        _drawRest(canvas, ev.noteType, ev.isDotted, x, staffTopY, sp, z);
        continue;
      }

      if (ev.pitches.isEmpty) continue;

      final noteColor = isEventActive ? const Color(0xFF0284C7) : context.palette.textPrimary;

      // Apoyaturas previas (<grace slash="yes"/>)
      if (ev.graceNotes.isNotEmpty) {
        final gp = ev.graceNotes.last;
        final gx = x - 9.5 * z;
        final gy = _yForDiatonicStep(gp.diatonicStepIndex, staffBottomY, sp);
        _drawNoteHead(canvas, Offset(gx, gy), filled: true, rx: 3.4 * z, ry: 2.5 * z, color: noteColor);
        final gStem = Paint()
          ..color = noteColor
          ..strokeWidth = 1.0 * z;
        canvas.drawLine(Offset(gx + 3.0 * z, gy), Offset(gx + 3.0 * z, gy - 14 * z), gStem);
        // Barra diagonal de apoyatura (slash)
        canvas.drawLine(Offset(gx - 1 * z, gy - 6 * z), Offset(gx + 6 * z, gy - 12 * z), gStem);
      }

      // Ordenar alturas del acorde ascendentemente
      final sorted = List<ScorePitch>.from(ev.pitches)
        ..sort((a, b) => a.diatonicStepIndex.compareTo(b.diatonicStepIndex));

      final minStep = sorted.first.diatonicStepIndex;
      final maxStep = sorted.last.diatonicStepIndex;

      // Líneas adicionales (ledger lines) inferiores (<= C4 = 28) y superiores (>= A5 = 40)
      final ledgerPaint = Paint()
        ..color = context.palette.textSecondary
        ..strokeWidth = 1.15 * z;
      if (minStep <= 28) {
        for (var s = 28; s >= minStep; s -= 2) {
          final ly = _yForDiatonicStep(s, staffBottomY, sp);
          canvas.drawLine(Offset(x - 8.5 * z, ly), Offset(x + 8.5 * z, ly), ledgerPaint);
        }
      }
      if (maxStep >= 40) {
        for (var s = 40; s <= maxStep; s += 2) {
          final ly = _yForDiatonicStep(s, staffBottomY, sp);
          canvas.drawLine(Offset(x - 8.5 * z, ly), Offset(x + 8.5 * z, ly), ledgerPaint);
        }
      }

      final isFilled = ev.noteType != 'whole' && ev.noteType != 'half';
      final hasStem = ev.noteType != 'whole';
      final avgStep = (minStep + maxStep) / 2.0;
      final stemUp = avgStep < 34.0; // Debajo de Si4 (línea central) -> plica hacia arriba

      for (final p in sorted) {
        final ny = _yForDiatonicStep(p.diatonicStepIndex, staffBottomY, sp);
        _drawNoteHead(
          canvas,
          Offset(x, ny),
          filled: isFilled,
          rx: 5.2 * z,
          ry: 3.8 * z,
          color: noteColor,
        );

        // Alteración accidental explícita cuando no está cubierta por la armadura o por claridad
        if (_needsExplicitAccidental(p, doc.fifths)) {
          final accStr = p.alter > 0 ? '♯' : (p.alter < 0 ? '♭' : '♮');
          _drawText(
            canvas,
            accStr,
            Offset(x - 13.5 * z, ny - 8.0 * z),
            fontSize: 11.5 * z,
            fontWeight: FontWeight.w800,
            color: noteColor,
          );
        }

        if (ev.isDotted) {
          // Si cae sobre línea (par respecto a 30), desplazar el puntillo ligeramente al espacio superior
          final onLine = (p.diatonicStepIndex - 30) % 2 == 0;
          final dotY = onLine ? ny - 0.25 * sp : ny;
          canvas.drawCircle(
            Offset(x + 8.5 * z, dotY),
            1.7 * z,
            Paint()..color = noteColor,
          );
        }
      }

      // Plica (stem) y corchetes (flags para corchea y semicorchea)
      if (hasStem) {
        final stemPaint = Paint()
          ..color = noteColor
          ..strokeWidth = 1.35 * z;
        final topNoteY = _yForDiatonicStep(maxStep, staffBottomY, sp);
        final botNoteY = _yForDiatonicStep(minStep, staffBottomY, sp);

        if (stemUp) {
          final sx = x + 4.6 * z;
          final stemTop = topNoteY - 3.2 * sp;
          canvas.drawLine(Offset(sx, botNoteY), Offset(sx, stemTop), stemPaint);
          if (ev.noteType == 'eighth' || ev.noteType == '16th') {
            _drawFlag(canvas, Offset(sx, stemTop), up: true, doubleFlag: ev.noteType == '16th', sp: sp, z: z, color: noteColor);
          }
        } else {
          final sx = x - 4.6 * z;
          final stemBot = botNoteY + 3.2 * sp;
          canvas.drawLine(Offset(sx, topNoteY), Offset(sx, stemBot), stemPaint);
          if (ev.noteType == 'eighth' || ev.noteType == '16th') {
            _drawFlag(canvas, Offset(sx, stemBot), up: false, doubleFlag: ev.noteType == '16th', sp: sp, z: z, color: noteColor);
          }
        }
      }

      // Ligadura de prolongación (<tie type="start"/>)
      if (ev.tieStart) {
        final nextX = (idx + 1 < measure.events.length)
            ? mLeft + padLeft + (measure.events[idx + 1].startTickInMeasure / totalTicks) * usableW
            : mRight + 8 * z;
        final refY = _yForDiatonicStep(maxStep, staffBottomY, sp);
        final arcDir = stemUp ? 1.0 : -1.0;
        final tiePath = Path()
          ..moveTo(x + 4 * z, refY + arcDir * 5 * z)
          ..quadraticBezierTo(
            (x + nextX) * 0.5,
            refY + arcDir * 13 * z,
            nextX - 4 * z,
            refY + arcDir * 5 * z,
          );
        canvas.drawPath(
          tiePath,
          Paint()
            ..color = noteColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.25 * z,
        );
      }

      // Píldora de tablatura física de acordeón (▼ Cerrando rojo / ▲ Abriendo verde)
      if (showTablature && ev.buttonTab != null && ev.buttonTab!.isNotEmpty) {
        final isPush = ev.isClosingBellows;
        final bg = isPush ? context.palette.tintRed : context.palette.tintGreen;
        final border = isPush ? const Color(0xFFF87171) : const Color(0xFF34D399);
        final fg = isPush ? const Color(0xFF991B1B) : const Color(0xFF065F46);

        final tp = _buildTextPainter(
          ev.buttonTab!,
          fontSize: 8.8 * z,
          fontWeight: FontWeight.w800,
          color: fg,
        );
        final tabY = staffBottomY + 22.0 * z;
        final pill = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(x, tabY),
            width: tp.width + 8 * z,
            height: tp.height + 4 * z,
          ),
          Radius.circular(4 * z),
        );
        canvas.drawRRect(pill, Paint()..color = bg);
        canvas.drawRRect(
          pill,
          Paint()
            ..color = border
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.85,
        );
        tp.paint(canvas, Offset(x - tp.width / 2, tabY - tp.height / 2));
      }
    }
  }

  bool _needsExplicitAccidental(ScorePitch p, int fifths) {
    const sharpOrder = ['F', 'C', 'G', 'D', 'A', 'E', 'B'];
    const flatOrder = ['B', 'E', 'A', 'D', 'G', 'C', 'F'];
    int keyAlter = 0;
    if (fifths > 0) {
      if (sharpOrder.take(fifths.clamp(0, 7)).contains(p.step)) keyAlter = 1;
    } else if (fifths < 0) {
      if (flatOrder.take((-fifths).clamp(0, 7)).contains(p.step)) keyAlter = -1;
    }
    return p.alter != keyAlter;
  }

  void _drawNoteHead(
    Canvas canvas,
    Offset center, {
    required bool filled,
    required double rx,
    required double ry,
    required Color color,
  }) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-0.32); // Inclinación elíptica clásica de grabado musical
    final rect = Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2);
    if (filled) {
      canvas.drawOval(rect, Paint()..color = color);
    } else {
      canvas.drawOval(
        rect,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.75,
      );
    }
    canvas.restore();
  }

  void _drawFlag(
    Canvas canvas,
    Offset tip, {
    required bool up,
    required bool doubleFlag,
    required double sp,
    required double z,
    required Color color,
  }) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.55 * z
      ..strokeCap = StrokeCap.round;

    final dir = up ? 1.0 : -1.0;
    final p1 = Path()
      ..moveTo(tip.dx, tip.dy)
      ..quadraticBezierTo(tip.dx + 8 * z, tip.dy + dir * 6 * z, tip.dx + 5.5 * z, tip.dy + dir * 14 * z);
    canvas.drawPath(p1, paint);

    if (doubleFlag) {
      final dy = dir * 5.5 * z;
      final p2 = Path()
        ..moveTo(tip.dx, tip.dy + dy)
        ..quadraticBezierTo(tip.dx + 8 * z, tip.dy + dy + dir * 6 * z, tip.dx + 5.5 * z, tip.dy + dy + dir * 14 * z);
      canvas.drawPath(p2, paint);
    }
  }

  void _drawRest(
    Canvas canvas,
    String noteType,
    bool isDotted,
    double x,
    double staffTopY,
    double sp,
    double z,
  ) {
    final restColor = context.palette.textSecondary;
    final paint = Paint()..color = restColor;

    if (noteType == 'whole') {
      // Silencio de redonda cuelga debajo de la 4ª línea (staffTopY + sp)
      canvas.drawRect(Rect.fromLTWH(x - 5 * z, staffTopY + sp, 10 * z, sp * 0.52), paint);
    } else if (noteType == 'half') {
      // Silencio de blanca descansa sobre la 3ª línea (staffTopY + 2*sp)
      canvas.drawRect(Rect.fromLTWH(x - 5 * z, staffTopY + 1.48 * sp, 10 * z, sp * 0.52), paint);
    } else if (noteType == 'quarter') {
      // Zig-zag clásico de silencio de negra
      final stroke = Paint()
        ..color = restColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.7 * z
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final y0 = staffTopY + 0.8 * sp;
      final path = Path()
        ..moveTo(x - 2 * z, y0)
        ..lineTo(x + 3 * z, y0 + 0.8 * sp)
        ..lineTo(x - 2.5 * z, y0 + 1.5 * sp)
        ..lineTo(x + 2.5 * z, y0 + 2.2 * sp)
        ..quadraticBezierTo(x - 3 * z, y0 + 2.6 * sp, x - 1 * z, y0 + 3.0 * sp);
      canvas.drawPath(path, stroke);
    } else {
      // Silencio de corchea o semicorchea
      final stroke = Paint()
        ..color = restColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.45 * z;
      final yMid = staffTopY + 1.6 * sp;
      canvas.drawCircle(Offset(x - 2 * z, yMid), 2.1 * z, paint);
      canvas.drawLine(Offset(x - 0.5 * z, yMid), Offset(x + 3 * z, yMid - 0.3 * sp), stroke);
      canvas.drawLine(Offset(x + 3 * z, yMid - 0.3 * sp), Offset(x - 1 * z, yMid + 1.5 * sp), stroke);
      if (noteType == '16th') {
        canvas.drawCircle(Offset(x - 3 * z, yMid + 0.7 * sp), 2.0 * z, paint);
      }
    }

    if (isDotted) {
      canvas.drawCircle(Offset(x + 7.5 * z, staffTopY + 1.5 * sp), 1.6 * z, paint);
    }
  }

  static double _yForDiatonicStep(int diatonicStep, double staffBottomY, double sp) {
    // E4 (índice 30) = línea 1 (staffBottomY); cada grado diatónico sube medio espacio (0.5 * sp)
    return staffBottomY - (diatonicStep - 30) * (sp * 0.5);
  }

  static TextPainter _buildTextPainter(
    String text, {
    required double fontSize,
    required FontWeight fontWeight,
    required Color color,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: fontWeight,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    return tp;
  }

  static void _drawText(
    Canvas canvas,
    String text,
    Offset pos, {
    required double fontSize,
    required FontWeight fontWeight,
    required Color color,
    bool center = false,
  }) {
    final tp = _buildTextPainter(
      text,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
    );
    final drawPos = center ? Offset(pos.dx - tp.width / 2, pos.dy) : pos;
    tp.paint(canvas, drawPos);
  }

  @override
  bool shouldRepaint(covariant _SheetMusicPainter oldDelegate) {
    return oldDelegate.doc != doc ||
        oldDelegate.geometry.zoom != geometry.zoom ||
        oldDelegate.geometry.pageWidth != geometry.pageWidth ||
        oldDelegate.showTablature != showTablature ||
        oldDelegate.tuningName != tuningName ||
        oldDelegate.isPlaying != isPlaying ||
        (oldDelegate.currentAudioTime - currentAudioTime).abs() > 0.015;
  }
}