import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/theme/app_palette.dart';
import '../controllers/accordion_controller.dart';
import 'audio_analysis_dialog.dart';
import 'mic_capture_dialog.dart';

class AudioHubDialog extends ConsumerWidget {
  const AudioHubDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const AudioHubDialog(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final state = ref.watch(accordionSimulatorProvider);
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final hasAudio = state.loadedAudioFileName != null;

    return Dialog(
      backgroundColor: palette.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 520),
        child: DefaultTabController(
          length: 3,
          child: Column(
            children: [
              // Barra principal con título y botón Analizar
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
                decoration: BoxDecoration(
                  color: palette.surfaceMuted,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(14),
                  ),
                  border: Border(bottom: BorderSide(color: palette.borderSubtle)),
                ),
                child: Row(
                  children: [
                    FaIcon(
                      FontAwesomeIcons.music,
                      size: 15,
                      color: palette.tintBlueText,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Centro de Audio',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900,
                          color: palette.textPrimary,
                        ),
                      ),
                    ),
                    ElevatedButton.icon(
                      key: const ValueKey('audio_hub_analyze_btn'),
                      onPressed: hasAudio
                          ? () {
                              Navigator.of(context).pop();
                              showDialog<void>(
                                context: context,
                                builder: (_) => AudioAnalysisDialog(
                                  fileName: state.loadedAudioFileName ?? '',
                                ),
                              );
                            }
                          : null,
                      icon: const FaIcon(
                        FontAwesomeIcons.wandMagicSparkles,
                        size: 12,
                      ),
                      label: const Text(
                        'Analizar',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0284C7),
                        foregroundColor: palette.onSolidAccent,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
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
              TabBar(
                labelColor: palette.tintBlueText,
                unselectedLabelColor: palette.textSecondary,
                indicatorColor: const Color(0xFF0284C7),
                labelStyle: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
                tabs: const [
                  Tab(text: 'Subir Audio'),
                  Tab(text: 'Micrófono'),
                  Tab(text: 'Análisis'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    // Tab 1: Subir Audio
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FaIcon(
                              FontAwesomeIcons.cloudArrowUp,
                              size: 32,
                              color: palette.tintBlueText,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              hasAudio
                                  ? 'Archivo cargado: ${state.loadedAudioFileName}'
                                  : 'Selecciona un archivo MP3 o WAV local',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: palette.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 14),
                            ElevatedButton.icon(
                              onPressed: () => notifier.pickAndLoadAudio(),
                              icon: const FaIcon(
                                FontAwesomeIcons.folderOpen,
                                size: 12,
                              ),
                              label: const Text('Seleccionar Audio'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    // Tab 2: Micrófono
                    Center(
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Navigator.of(context).pop();
                          MicCaptureDialog.show(context);
                        },
                        icon: const FaIcon(
                          FontAwesomeIcons.microphone,
                          size: 14,
                        ),
                        label: const Text('Abrir Captura de Micrófono'),
                      ),
                    ),
                    // Tab 3: Análisis
                    Center(
                      child: ElevatedButton.icon(
                        onPressed: hasAudio
                            ? () {
                                Navigator.of(context).pop();
                                showDialog<void>(
                                  context: context,
                                  builder: (_) => AudioAnalysisDialog(
                                  fileName: state.loadedAudioFileName ?? '',
                                ),
                                );
                              }
                            : null,
                        icon: const FaIcon(
                          FontAwesomeIcons.chartLine,
                          size: 14,
                        ),
                        label: const Text('Ver Análisis de Acordes'),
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
