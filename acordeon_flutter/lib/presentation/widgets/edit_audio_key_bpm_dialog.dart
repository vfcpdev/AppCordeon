import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../domain/models/audio_analysis_models.dart';
import '../controllers/accordion_controller.dart';

class EditAudioKeyBpmDialog extends ConsumerStatefulWidget {
  final AudioAnalysisReport report;

  const EditAudioKeyBpmDialog({
    super.key,
    required this.report,
  });

  @override
  ConsumerState<EditAudioKeyBpmDialog> createState() => _EditAudioKeyBpmDialogState();
}

class _EditAudioKeyBpmDialogState extends ConsumerState<EditAudioKeyBpmDialog> {
  static const List<String> noteNames = [
    'Do / C',
    'Do♯ / C#',
    'Re / D',
    'Mi♭ / Eb',
    'Mi / E',
    'Fa / F',
    'Fa♯ / F#',
    'Sol / G',
    'Sol♯ / G#',
    'La / A',
    'Si♭ / Bb',
    'Si / B',
  ];

  late int _selectedRootMod;
  late String _selectedMode;
  late TextEditingController _bpmController;

  @override
  void initState() {
    super.initState();
    _selectedRootMod = widget.report.mainKey.rootMod % 12;
    _selectedMode = widget.report.mainKey.mode.toLowerCase() == 'minor' ? 'minor' : 'major';
    _bpmController = TextEditingController(text: widget.report.bpm.toString());
  }

  @override
  void dispose() {
    _bpmController.dispose();
    super.dispose();
  }

  void _saveChanges() {
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final parsedBpm =
        (int.tryParse(_bpmController.text.trim()) ?? widget.report.bpm)
            .clamp(30, 300);

    notifier.updateAudioKeyAndBpm(
      rootMod: _selectedRootMod,
      mode: _selectedMode,
      bpm: parsedBpm,
    );

    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();

    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Tono y BPM corregidos: ${_selectedMode == "major" ? "Mayor" : "Menor"} a $parsedBpm BPM',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 460,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: context.palette.surface,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Cabecera
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: context.palette.tintBlue,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const FaIcon(
                    FontAwesomeIcons.sliders,
                    size: 16,
                    color: Color(0xFF0284C7),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Corregir Tono Principal y BPM',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      color: context.palette.textPrimary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // Selector de Tónica (Nota) y Tempo (BPM) en la misma línea
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'NOTA PRINCIPAL (TÓNICA):',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          color: context.palette.textMuted,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        height: 46,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: context.palette.surfaceMuted,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: context.palette.border),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<int>(
                            value: _selectedRootMod,
                            isExpanded: true,
                            dropdownColor: context.palette.surface,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: context.palette.textPrimary,
                            ),
                            items: List.generate(12, (index) {
                              return DropdownMenuItem<int>(
                                value: index,
                                child: Text(
                                  noteNames[index],
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: context.palette.textPrimary,
                                  ),
                                ),
                              );
                            }),
                            onChanged: (val) {
                              if (val != null) {
                                setState(() => _selectedRootMod = val);
                              }
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'TEMPO (BPM):',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          color: context.palette.textMuted,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _bpmController,
                              keyboardType: TextInputType.number,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: context.palette.textPrimary,
                              ),
                              decoration: InputDecoration(
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(
                                    color: context.palette.border,
                                  ),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(
                                    color: context.palette.border,
                                  ),
                                ),
                                hintText: 'Ej. 128',
                                suffixText: 'BPM',
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            tooltip: 'Disminuir BPM (-5)',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            icon: Icon(
                              Icons.remove_circle_outline,
                              color: context.palette.textMuted,
                            ),
                            onPressed: () {
                              final current =
                                  int.tryParse(_bpmController.text) ??
                                  widget.report.bpm;
                              final next = (current - 5).clamp(30, 300);
                              _bpmController.text = next.toString();
                            },
                          ),
                          IconButton(
                            tooltip: 'Aumentar BPM (+5)',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            icon: Icon(
                              Icons.add_circle_outline,
                              color: context.palette.textMuted,
                            ),
                            onPressed: () {
                              final current =
                                  int.tryParse(_bpmController.text) ??
                                  widget.report.bpm;
                              final next = (current + 5).clamp(30, 300);
                              _bpmController.text = next.toString();
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Botones de acción
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(
                      'Cancelar',
                      style: TextStyle(fontWeight: FontWeight.w700, color: context.palette.textMuted),
                    ),
                  ),
                  ElevatedButton.icon(
                    icon: const Icon(Icons.check, size: 16),
                    label: const Text(
                      'Guardar',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    ),
                    onPressed: _saveChanges,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}