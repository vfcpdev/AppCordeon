import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/theme/app_palette.dart';
import '../controllers/accordion_controller.dart';

/// Ventana flotante no-modal para configurar el Compás (2/4, 3/4, 4/4),
/// reproducir/pausar y sincronizar automáticamente con BPM irregular (Rust + IA).
class CompasConfigPanel extends ConsumerStatefulWidget {
  static double savedTop = 84;
  static double savedLeft = 40;

  final VoidCallback onClose;
  final ValueChanged<Offset>? onDragDelta;

  const CompasConfigPanel({
    super.key,
    required this.onClose,
    this.onDragDelta,
  });

  @override
  ConsumerState<CompasConfigPanel> createState() => _CompasConfigPanelState();
}

class _CompasConfigPanelState extends ConsumerState<CompasConfigPanel> {
  bool _isSyncing = false;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(accordionSimulatorProvider);
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final currentBeats =
        state.measures.isNotEmpty ? state.measures.first.beats.length : 4;
    final hasAudio = state.loadedAudioFileName != null;

    return Material(
      elevation: 10,
      color: context.palette.surface,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 310,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: context.palette.border, width: 1.2),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanUpdate: (d) => widget.onDragDelta?.call(d.delta),
              child: MouseRegion(
                cursor: SystemMouseCursors.move,
                child: Row(
                  children: [
                    FaIcon(
                      FontAwesomeIcons.stopwatch,
                      size: 13,
                      color: context.palette.tintGreenText,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Configuración de Compás',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: context.palette.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Cerrar',
                      visualDensity: VisualDensity.compact,
                      onPressed: widget.onClose,
                      icon: FaIcon(
                        FontAwesomeIcons.xmark,
                        size: 13,
                        color: context.palette.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),

            // Métrica: 2/4, 3/4, 4/4
            Text(
              'Métrica del compás',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: context.palette.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment<int>(value: 2, label: Text('2/4')),
                ButtonSegment<int>(value: 3, label: Text('3/4')),
                ButtonSegment<int>(value: 4, label: Text('4/4')),
              ],
              selected: {currentBeats.clamp(2, 4)},
              onSelectionChanged: (sel) {
                if (sel.isNotEmpty) {
                  notifier.setCompasBeatsPerBar(sel.first);
                }
              },
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                textStyle: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 10),

            // Play / Pause + Sincronización automática (Rust + IA)
            Row(
              children: [
                FilledButton.icon(
                  onPressed: notifier.toggleCompasMetronomePlayPause,
                  style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: FaIcon(
                    (state.isPlayingAudio || state.isMetronomeActive)
                        ? FontAwesomeIcons.pause
                        : FontAwesomeIcons.play,
                    size: 11,
                  ),
                  label: Text(
                    (state.isPlayingAudio || state.isMetronomeActive)
                        ? 'Pausar'
                        : 'Play',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: (!hasAudio || _isSyncing)
                        ? null
                        : () async {
                            setState(() => _isSyncing = true);
                            await notifier.analyzeLoadedAudio(
                              analyzeBpm: true,
                              analyzeChords: true,
                            );
                            if (mounted) {
                              setState(() => _isSyncing = false);
                            }
                          },
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: _isSyncing
                        ? const SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : FaIcon(
                            FontAwesomeIcons.wandMagicSparkles,
                            size: 11,
                            color: context.palette.tintGreenText,
                          ),
                    label: Text(
                      _isSyncing ? 'Sincronizando…' : 'Sync Rust + IA',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
