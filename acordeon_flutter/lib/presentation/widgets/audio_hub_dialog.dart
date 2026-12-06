import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/theme/app_palette.dart';
import '../controllers/accordion_controller.dart';
import 'audio_analysis_dialog.dart';
import 'mic_capture_dialog.dart';

class AudioHubDialog extends ConsumerStatefulWidget {
  const AudioHubDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const AudioHubDialog(),
    );
  }

  @override
  ConsumerState<AudioHubDialog> createState() => _AudioHubDialogState();
}

class _AudioHubDialogState extends ConsumerState<AudioHubDialog> {
  int _selectedTab = 0;
  bool _analyzeBpm = true;
  bool _analyzeKey = true;

  @override
  Widget build(BuildContext context) {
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
              // Barra de opciones: Subir Audio y Micrófono a la izquierda; BPM, Tono y Analizar a la derecha
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: palette.surfaceSunken,
                  border: Border(bottom: BorderSide(color: palette.borderSubtle)),
                ),
                child: Row(
                  children: [
                    _HubOptionSquareBtn(
                      icon: FontAwesomeIcons.cloudArrowUp,
                      title: 'Subir',
                      subtitle: 'Audio',
                      active: _selectedTab == 0,
                      activeBg: palette.tintBlue,
                      activeBorder: const Color(0xFF0284C7),
                      activeText: palette.tintBlueText,
                      onTap: () => setState(() => _selectedTab = 0),
                    ),
                    const SizedBox(width: 8),
                    _HubOptionSquareBtn(
                      icon: FontAwesomeIcons.microphone,
                      title: 'Mic',
                      subtitle: 'Captura',
                      active: _selectedTab == 1,
                      activeBg: palette.tintBlue,
                      activeBorder: const Color(0xFF0284C7),
                      activeText: palette.tintBlueText,
                      onTap: () => setState(() => _selectedTab = 1),
                    ),
                    const SizedBox(width: 8),
                    _HubOptionSquareBtn(
                      icon: FontAwesomeIcons.chartLine,
                      title: 'Análisis',
                      subtitle: 'Vista',
                      active: _selectedTab == 2,
                      activeBg: palette.tintBlue,
                      activeBorder: const Color(0xFF0284C7),
                      activeText: palette.tintBlueText,
                      onTap: () => setState(() => _selectedTab = 2),
                    ),
                    const Spacer(),
                    _HubOptionSquareBtn(
                      icon: FontAwesomeIcons.gaugeHigh,
                      title: 'BPM',
                      subtitle: _analyzeBpm ? 'Activo' : 'Inactivo',
                      active: _analyzeBpm,
                      activeBg: palette.tintBlue,
                      activeBorder: const Color(0xFF0284C7),
                      activeText: palette.tintBlueText,
                      onTap: () => setState(() => _analyzeBpm = !_analyzeBpm),
                    ),
                    const SizedBox(width: 8),
                    _HubOptionSquareBtn(
                      icon: FontAwesomeIcons.music,
                      title: 'Tono',
                      subtitle: _analyzeKey ? 'Activo' : 'Inactivo',
                      active: _analyzeKey,
                      activeBg: palette.tintGreen,
                      activeBorder: const Color(0xFF16A34A),
                      activeText: palette.tintGreenText,
                      onTap: () => setState(() => _analyzeKey = !_analyzeKey),
                    ),
                    const SizedBox(width: 8),
                    _HubOptionSquareBtn(
                      icon: FontAwesomeIcons.wandMagicSparkles,
                      title: 'Analizar',
                      subtitle: 'Ejecutar',
                      active: hasAudio,
                      activeBg: const Color(0xFF0284C7),
                      activeBorder: const Color(0xFF0284C7),
                      activeText: palette.onSolidAccent,
                      onTap: hasAudio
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

class _HubOptionSquareBtn extends StatelessWidget {
  final FaIconData icon;
  final String title;
  final String subtitle;
  final bool active;
  final Color activeBg;
  final Color activeBorder;
  final Color activeText;
  final VoidCallback? onTap;

  const _HubOptionSquareBtn({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.active,
    required this.activeBg,
    required this.activeBorder,
    required this.activeText,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 64,
        height: 62,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        decoration: BoxDecoration(
          color: active ? activeBg : palette.surfaceMuted,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? activeBorder : palette.border,
            width: 1.2,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FaIcon(
              icon,
              size: 14,
              color: active ? activeText : palette.textMuted,
            ),
            const SizedBox(height: 3),
            Text(
              title,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w900,
                color: active ? activeText : palette.textSecondary,
              ),
            ),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 8.5,
                fontWeight: FontWeight.w700,
                color: active ? activeText.withValues(alpha: 0.9) : palette.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
