import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'audio_hub_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/constants/audio_transport_constants.dart';
import '../../domain/models/audio_analysis_models.dart';
import '../../domain/models/diapason_state.dart';
import '../../domain/theory/hilera_scale_quantizer.dart';
import '../controllers/accordion_controller.dart';
import 'second_voice_panel.dart';

/// Barra de transporte disponible desde que se carga una pista.
///
/// Contiene:
/// 1. Título de la pista con animación de Marquesina continua.
/// 2. Botones de reproducción horizontales y reducidos (Atrás, Play/Pausa, Adelante, Stop, tiempo).
/// 3. Bloque contiguo de opciones: Tono, BPM y Cargar Acordes juntos.
/// 4. Desacople eficaz hacia ventana flotante y re-acople inmediato.
class TrackInfoCardWidget extends ConsumerWidget {
  static const bool _showIndAndSecondVoiceButtons = false;

  final bool isFloating;
  final int accordionNumber;

  const TrackInfoCardWidget({
    super.key,
    this.isFloating = false,
    this.accordionNumber = 1,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(accordionSimulatorProvider);
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    final AudioAnalysisReport? report = state.audioReport;

    // Oculto cuando desacoplada: la versión flotante es LA barra activa.
    if (state.isSongBarUndocked != isFloating) return const SizedBox.shrink();

    return Container(
      margin: isFloating ? EdgeInsets.zero : const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: context.palette.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isFloating ? const Color(0xFF38BDF8) : context.palette.border,
          width: isFloating ? 1.5 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: context.palette.shadow.withValues(
              alpha: isFloating ? 0.16 : 0.05,
            ),
            blurRadius: isFloating ? 14 : 6,
            offset: Offset(0, isFloating ? 6 : 2),
          ),
        ],
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: accordionNumber == 2
            ? _buildDiapason2Controls(context, state, notifier)
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // ─── Botón cuadrado de Micrófono (Windows) a la izquierda de A1 y A2 ─
                  // ─── Botón unificado de Audio y Micrófono (Nota musical) ────
                  Tooltip(
                    message: 'Centro de Audio, Micrófono y Análisis',
                    child: InkWell(
                      key: const ValueKey('track_audio_hub_btn'),
                      onTap: () =>
                          AudioHubDialog.show(context, initialAccordion: 1),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        width: AudioTransportConstants.loadAudioButtonSize,
                        height: AudioTransportConstants.loadAudioButtonSize,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: context.palette.tintBlue,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: const Color(0xFF0284C7),
                            width: 1.2,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            FaIcon(
                              FontAwesomeIcons.music,
                              size: 20,
                              color: context.palette.tintBlueText,
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Audio',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: context.palette.tintBlueText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  // ─── Botón Toggle único 1 / 2 para mostrar u ocultar Diapasón 2 ─
                  _AccordionToggleSquareBtn(
                    key: const ValueKey('track_toggle_a1_a2_btn'),
                    label: state.showDiapason2 ? '2' : '1',
                    isActive: state.showDiapason2,
                    activeBg: context.palette.tintBlue,
                    activeBorder: const Color(0xFF0284C7),
                    activeText: context.palette.tintBlueText,
                    onTap: notifier.toggleDiapason2,
                  ),
                  if (_showIndAndSecondVoiceButtons) ...[
                    const SizedBox(width: 6),

                    // ─── Botón Ind: acordes independientes entre Diapasón 1 y 2 ─────
                    Tooltip(
                      message: state.isIndependentA2Active
                          ? 'Ind activo: cada diapasón construye su acorde de forma independiente'
                          : 'Activar Ind: construir acordes independientes en cada diapasón',
                      child: InkWell(
                        key: const ValueKey('track_independent_a2_btn'),
                        onTap: notifier.toggleIndependentA2,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          width: AudioTransportConstants.loadAudioButtonSize,
                          height: AudioTransportConstants.loadAudioButtonSize,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: state.isIndependentA2Active
                                ? const Color(0xFF0D9488)
                                : context.palette.surfaceMuted,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: state.isIndependentA2Active
                                  ? const Color(0xFF0F766E)
                                  : context.palette.border,
                              width: 1.2,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              FaIcon(
                                FontAwesomeIcons.sliders,
                                size: 18,
                                color: state.isIndependentA2Active
                                    ? Colors.white
                                    : context.palette.textMuted,
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'Ind',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                  color: state.isIndependentA2Active
                                      ? Colors.white
                                      : context.palette.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),

                    // ─── Botón 2da: Segunda Voz automática + ventana no modal + info (i) ──
                    _SecondVoiceButtonGroup(
                      isActive: state.isSecondVoiceActive,
                      onToggle: notifier.toggleSecondVoice,
                    ),
                  ],
                  const SizedBox(width: 8),

                  // ─── Selector vertical de Hilera (Af / Med / Ad) ─────────────────
                  SizedBox(
                    height: AudioTransportConstants.loadAudioButtonSize,
                    width: 38,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (final h in AccordionHilera.values) ...[
                          if (h != AccordionHilera.afuera)
                            const SizedBox(height: 2),
                          Expanded(
                            child: Tooltip(
                              message:
                                  'Hilera ${h.label} · ${HileraScaleQuantizer.hileraScaleLabel(state.tuning1, h)}',
                              child: InkWell(
                                key: ValueKey('hilera_btn_${h.name}'),
                                borderRadius: BorderRadius.circular(5),
                                onTap: () => notifier.setTargetHilera(h),
                                child: Container(
                                  width: double.infinity,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: state.selectedHilera == h
                                        ? const Color(0xFF0284C7)
                                        : context.palette.surface,
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: state.selectedHilera == h
                                          ? const Color(0xFF0369A1)
                                          : context.palette.border,
                                      width: 0.9,
                                    ),
                                  ),
                                  child: Text(
                                    switch (h) {
                                      AccordionHilera.afuera => 'Af',
                                      AccordionHilera.medio => 'Med',
                                      AccordionHilera.adentro => 'Ad',
                                    },
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      color: state.selectedHilera == h
                                          ? Colors.white
                                          : context.palette.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),

                  // ─── Control de BPM del Compás (Slider con -/+ y valor grande) ───
                  Builder(
                    builder: (context) {
                      final currentBpm =
                          (report?.bpm ?? state.manualMetronomeBpm.round())
                              .clamp(40, 240);
                      return const SizedBox.shrink();
                      // Movido al área de Compás (a la derecha del botón Activa/Banda)
                      // ignore: dead_code
                      return Container(
                        height: AudioTransportConstants.loadAudioButtonSize,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: context.palette.surfaceMuted,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: context.palette.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'BPM COMPÁS',
                                  style: TextStyle(
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                    color: context.palette.textMuted,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                SizedBox(
                                  width: 104,
                                  height: 20,
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      trackHeight: 3.5,
                                      thumbShape: const RoundSliderThumbShape(
                                        enabledThumbRadius: 6,
                                      ),
                                      overlayShape:
                                          const RoundSliderOverlayShape(
                                            overlayRadius: 10,
                                          ),
                                    ),
                                    child: Slider(
                                      key: const ValueKey('compas_bpm_slider'),
                                      value: currentBpm.toDouble(),
                                      min: 40.0,
                                      max: 240.0,
                                      activeColor: const Color(0xFF0284C7),
                                      inactiveColor:
                                          context.palette.borderSubtle,
                                      onChanged: (v) =>
                                          notifier.updateAudioBpm(v.round()),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(width: 6),
                            Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 68,
                                  child: TextFormField(
                                    key: ValueKey(
                                      'compas_bpm_large_value_$currentBpm',
                                    ),
                                    initialValue: '$currentBpm',
                                    keyboardType: TextInputType.number,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w900,
                                      height: 1.0,
                                      color: context.palette.textPrimary,
                                      fontFamily: 'monospace',
                                    ),
                                    decoration: InputDecoration(
                                      isDense: true,
                                      contentPadding: EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 3,
                                      ),
                                      border: OutlineInputBorder(
                                        borderSide: BorderSide(
                                          color: context.palette.border,
                                        ),
                                      ),
                                    ),
                                    onFieldSubmitted: (value) {
                                      final parsed = int.tryParse(value.trim());
                                      if (parsed != null) {
                                        notifier.updateAudioBpm(
                                          parsed.clamp(40, 240),
                                        );
                                      }
                                    },
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Tooltip(
                                      message: 'Disminuir BPM (-1)',
                                      child: InkWell(
                                        key: const ValueKey(
                                          'compas_bpm_dec_btn',
                                        ),
                                        borderRadius: BorderRadius.circular(4),
                                        onTap: () => notifier.updateAudioBpm(
                                          (currentBpm - 1).clamp(40, 240),
                                        ),
                                        child: Container(
                                          width: 32,
                                          height: 19,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: context.palette.surface,
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                            border: Border.all(
                                              color: context.palette.border,
                                              width: 0.8,
                                            ),
                                          ),
                                          child: FaIcon(
                                            FontAwesomeIcons.minus,
                                            size: 9.5,
                                            color:
                                                context.palette.textSecondary,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Tooltip(
                                      message: 'Aumentar BPM (+1)',
                                      child: InkWell(
                                        key: const ValueKey(
                                          'compas_bpm_inc_btn',
                                        ),
                                        borderRadius: BorderRadius.circular(4),
                                        onTap: () => notifier.updateAudioBpm(
                                          (currentBpm + 1).clamp(40, 240),
                                        ),
                                        child: Container(
                                          width: 32,
                                          height: 19,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: context.palette.surface,
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                            border: Border.all(
                                              color: context.palette.border,
                                              width: 0.8,
                                            ),
                                          ),
                                          child: FaIcon(
                                            FontAwesomeIcons.plus,
                                            size: 9.5,
                                            color:
                                                context.palette.textSecondary,
                                          ),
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
                    },
                  ),
                  const SizedBox(width: 8),

                  // ─── Control unificado de Sincronización (4 enlaces) ─────────────
                  const _UnifiedSyncMenuButton(),
                ],
              ),
      ),
    );
  }

  Widget _buildDiapason2Controls(
    BuildContext context,
    AccordionSimulatorState state,
    AccordionSimulatorNotifier notifier,
  ) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Audio 2 (Cargar pista para Diapasón 2)
        Tooltip(
          message: state.loadedAudioFileName2 != null
              ? 'Audio 2: ${state.loadedAudioFileName2} (clic para cambiar)'
              : 'Cargar archivo de audio 2 (reproducción simultánea en Windows/Web)',
          child: InkWell(
            key: const ValueKey('track_audio2_btn'),
            onTap: () => AudioHubDialog.show(context, initialAccordion: 2),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: AudioTransportConstants.loadAudioButtonSize,
              height: AudioTransportConstants.loadAudioButtonSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: state.loadedAudioFileName2 != null
                    ? const Color(0xFF0D9488)
                    : context.palette.tintBlue,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: state.loadedAudioFileName2 != null
                      ? const Color(0xFF0F766E)
                      : const Color(0xFF0284C7),
                  width: 1.2,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FaIcon(
                    FontAwesomeIcons.music,
                    size: 18,
                    color: state.loadedAudioFileName2 != null
                        ? Colors.white
                        : context.palette.tintBlueText,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Audio 2',
                    style: TextStyle(
                      fontSize: 9.0,
                      fontWeight: FontWeight.w800,
                      color: state.loadedAudioFileName2 != null
                          ? Colors.white
                          : context.palette.tintBlueText,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),

        // 2da Voz (requiere Sincronizar Audios activo en SYNC)
        _SecondVoiceButtonGroup(
          isActive: state.isSecondVoiceActive,
          onToggle: () {
            if (!state.isSecondVoiceActive && !state.isDualAudioSynced) {
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Activa "Sincronizar Audios" en el menú SYNC antes de usar 2da Voz.',
                    ),
                    duration: Duration(seconds: 3),
                  ),
                );
              return;
            }
            notifier.toggleSecondVoice();
          },
        ),
        const SizedBox(width: 6),

        // Selector vertical de Hilera para Diapasón 2 (Af / Med / Ad)
        SizedBox(
          height: AudioTransportConstants.loadAudioButtonSize,
          width: 38,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final h in AccordionHilera.values) ...[
                if (h != AccordionHilera.afuera) const SizedBox(height: 2),
                Expanded(
                  child: Tooltip(
                    message:
                        'Hilera D2 ${h.label} · ${HileraScaleQuantizer.hileraScaleLabel(state.tuning2, h)}',
                    child: InkWell(
                      key: ValueKey('hilera2_btn_${h.name}'),
                      borderRadius: BorderRadius.circular(5),
                      onTap: () => notifier.setTargetHilera2(h),
                      child: Container(
                        width: double.infinity,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: state.selectedHilera2 == h
                              ? const Color(0xFF0284C7)
                              : context.palette.surface,
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                            color: state.selectedHilera2 == h
                                ? const Color(0xFF0369A1)
                                : context.palette.border,
                            width: 0.9,
                          ),
                        ),
                        child: Text(
                          switch (h) {
                            AccordionHilera.afuera => 'Af',
                            AccordionHilera.medio => 'Med',
                            AccordionHilera.adentro => 'Ad',
                          },
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: state.selectedHilera2 == h
                                ? Colors.white
                                : context.palette.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Botón y panel unificado de sincronización para los 3 enlaces principales:
/// 1) Canción ↔ Compás, 2) Compás ↔ Diapasón, 3) Bajos ↔ Compás / Canción.
class _UnifiedSyncMenuButton extends ConsumerWidget {
  const _UnifiedSyncMenuButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(accordionSimulatorProvider);
    final notifier = ref.read(accordionSimulatorProvider.notifier);

    final activeCount =
        (state.isAudioCoupled ? 1 : 0) +
        (state.syncDiapason ? 1 : 0) +
        (state.isBassBpmSyncedWithCompas ? 1 : 0) +
        (state.accordionSyncMode != AccordionSyncMode.independencia ? 1 : 0) +
        (state.isDualAudioSynced ? 1 : 0);

    final Color bg;
    final Color border;
    final Color fg;
    if (activeCount == 5) {
      bg = context.palette.tintGreen;
      border = const Color(0xFF16A34A);
      fg = context.palette.tintGreenText;
    } else if (activeCount > 0) {
      bg = context.palette.tintBlue;
      border = const Color(0xFF0284C7);
      fg = context.palette.tintBlueText;
    } else {
      bg = context.palette.surfaceMuted;
      border = context.palette.border;
      fg = context.palette.textMuted;
    }

    return MenuAnchor(
      alignmentOffset: const Offset(0, 4),
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(context.palette.surface),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(8),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(10)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: context.palette.border),
          ),
        ),
      ),
      menuChildren: [
        Consumer(
          builder: (context, ref, _) {
            final s = ref.watch(accordionSimulatorProvider);
            final n = ref.read(accordionSimulatorProvider.notifier);
            return ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: (MediaQuery.sizeOf(context).height * 0.6).clamp(
                  240.0,
                  480.0,
                ),
              ),
              child: SingleChildScrollView(
                primary: false,
                child: SizedBox(
                  width: 270,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          FaIcon(
                            FontAwesomeIcons.link,
                            size: 11,
                            color: context.palette.tintBlueText,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Sincronización',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                                color: context.palette.textPrimary,
                              ),
                            ),
                          ),
                          TextButton(
                            key: const ValueKey('sync_all_on_btn'),
                            onPressed: () => n.setAllSyncLinks(true),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              'Todo',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: context.palette.tintGreenText,
                              ),
                            ),
                          ),
                          const SizedBox(width: 2),
                          TextButton(
                            key: const ValueKey('sync_all_off_btn'),
                            onPressed: () => n.setAllSyncLinks(false),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              'Libre',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: context.palette.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Divider(height: 12, color: context.palette.borderSubtle),
                      _SyncLinkTile(
                        tileKey: const ValueKey('sync_link_song_compas'),
                        title: 'Canción ↔ Compás',
                        subtitle: 'El audio y el compás avanzan juntos',
                        value: s.isAudioCoupled,
                        onTap: n.toggleAudioCoupling,
                      ),
                      const SizedBox(height: 6),
                      _SyncLinkTile(
                        tileKey: const ValueKey('sync_link_compas_diapason'),
                        title: 'Compás ↔ Diapasón',
                        subtitle: 'El diapasón muestra los acordes del compás',
                        value: s.syncDiapason,
                        onTap: n.toggleSyncDiapason,
                      ),
                      const SizedBox(height: 6),
                      _SyncLinkTile(
                        tileKey: const ValueKey('sync_link_bass_compas_song'),
                        title: 'Bajos ↔ Compás / Canción',
                        subtitle:
                            'Los bajos siguen el tempo del compás y audio',
                        value: s.isBassBpmSyncedWithCompas,
                        onTap: n.toggleBassBpmSyncWithCompas,
                      ),
                      const SizedBox(height: 6),
                      _AccordionSyncModeSelector(
                        mode: s.accordionSyncMode,
                        onChanged: n.setAccordionSyncMode,
                      ),
                      const SizedBox(height: 6),
                      _SyncLinkTile(
                        tileKey: const ValueKey('sync_link_dual_audio'),
                        title: 'Sincronizar Audios',
                        subtitle:
                            'Al reproducir en un acordeón, reproduce también el otro',
                        value: s.isDualAudioSynced,
                        onTap: n.toggleDualAudioSync,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ],
      builder: (context, controller, child) {
        return Tooltip(
          message: 'Gestionar sincronización ($activeCount/5 activos)',
          child: InkWell(
            key: const ValueKey('unified_sync_menu_btn'),
            onTap: () {
              if (controller.isOpen) {
                controller.close();
              } else {
                controller.open();
              }
            },
            onDoubleTap: () => notifier.setAllSyncLinks(activeCount < 5),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 56,
              height: AudioTransportConstants.loadAudioButtonSize,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: border, width: 1.2),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FaIcon(
                    activeCount > 0
                        ? FontAwesomeIcons.link
                        : FontAwesomeIcons.linkSlash,
                    size: 15,
                    color: fg,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'SYNC',
                    style: TextStyle(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w900,
                      color: fg,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: context.palette.surface.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '$activeCount/5',
                      style: TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w900,
                        color: fg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SyncLinkTile extends StatelessWidget {
  final Key tileKey;
  final String title;
  final String subtitle;
  final bool value;
  final VoidCallback onTap;

  const _SyncLinkTile({
    required this.tileKey,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: tileKey,
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: value
              ? context.palette.tintBlue
              : context.palette.surfaceMuted,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: value
                ? const Color(0xFF7DD3FC)
                : context.palette.borderSubtle,
          ),
        ),
        child: Row(
          children: [
            FaIcon(
              value ? FontAwesomeIcons.link : FontAwesomeIcons.linkSlash,
              size: 12,
              color: value
                  ? const Color(0xFF0284C7)
                  : context.palette.textFaint,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: value
                          ? context.palette.textPrimary
                          : context.palette.textSecondary,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 9.5,
                      color: context.palette.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(
              height: 22,
              child: Switch(
                value: value,
                onChanged: (_) => onTap(),
                activeThumbColor: context.palette.surface,
                activeTrackColor: const Color(0xFF0284C7),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Selector de los tres modos de vínculo entre Diapasón 1 y Diapasón 2.
///
/// El modo activo se muestra como una opción de radio; al elegir otro modo se
/// aplica de inmediato en el controlador y se corta el audio sobrante del modo
/// anterior cuando corresponde.
class _AccordionSyncModeSelector extends StatelessWidget {
  final AccordionSyncMode mode;
  final ValueChanged<AccordionSyncMode> onChanged;

  const _AccordionSyncModeSelector({
    required this.mode,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final linked = mode != AccordionSyncMode.independencia;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: context.palette.surfaceMuted,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: linked
              ? const Color(0xFF7DD3FC)
              : context.palette.borderSubtle,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              FaIcon(
                linked ? FontAwesomeIcons.link : FontAwesomeIcons.linkSlash,
                size: 12,
                color: linked
                    ? const Color(0xFF0284C7)
                    : context.palette.textFaint,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Sincronizar Acordeones',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: linked
                        ? context.palette.textPrimary
                        : context.palette.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          _SyncModeOptionTile(
            tileKey: const ValueKey('sync_accordions_mode_traslacion'),
            title: 'Traslación',
            subtitle: 'Mismo acorde y tonalidad; D2 usa su propia digitación',
            selected: mode == AccordionSyncMode.traslacion,
            onTap: () => onChanged(AccordionSyncMode.traslacion),
          ),
          const SizedBox(height: 4),
          _SyncModeOptionTile(
            tileKey: const ValueKey('sync_accordions_mode_replica'),
            title: 'Réplica',
            subtitle: 'D2 repite la misma figura física de botones que D1',
            selected: mode == AccordionSyncMode.replica,
            onTap: () => onChanged(AccordionSyncMode.replica),
          ),
          const SizedBox(height: 4),
          _SyncModeOptionTile(
            tileKey: const ValueKey('sync_accordions_mode_independencia'),
            title: 'Independencia',
            subtitle: 'Cada diapasón construye su propio acorde',
            selected: mode == AccordionSyncMode.independencia,
            onTap: () => onChanged(AccordionSyncMode.independencia),
          ),
        ],
      ),
    );
  }
}

/// Opción de radio compacta para el selector de vínculo entre diapasones.
class _SyncModeOptionTile extends StatelessWidget {
  final Key tileKey;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _SyncModeOptionTile({
    required this.tileKey,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: tileKey,
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? context.palette.tintBlue : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: selected ? const Color(0xFF7DD3FC) : Colors.transparent,
          ),
        ),
        child: Row(
          children: [
            FaIcon(
              selected ? FontAwesomeIcons.circleDot : FontAwesomeIcons.circle,
              size: 11,
              color: selected
                  ? const Color(0xFF0284C7)
                  : context.palette.textFaint,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: selected
                          ? context.palette.textPrimary
                          : context.palette.textSecondary,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 9,
                      height: 1.1,
                      color: context.palette.textMuted,
                    ),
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

/// Widget de Marquesina suave para texto en desplazamiento continuo o rebote.
class _MarqueeText extends StatefulWidget {
  final String text;
  final TextStyle style;

  const _MarqueeText({required this.text, required this.style});

  @override
  State<_MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<_MarqueeText> {
  late final ScrollController _scrollController;
  Timer? _timer;
  bool _scrollingForward = true;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startAnimation());
  }

  void _startAnimation() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 50), (timer) {
      if (!mounted || !_scrollController.hasClients) return;
      final max = _scrollController.position.maxScrollExtent;
      if (max <= 0) return;

      final current = _scrollController.offset;
      if (_scrollingForward) {
        final next = current + 1.2;
        if (next >= max) {
          _scrollingForward = false;
          timer.cancel();
          Future.delayed(const Duration(milliseconds: 1400), () {
            if (mounted) _startAnimation();
          });
        } else {
          _scrollController.jumpTo(next);
        }
      } else {
        final next = current - 2.2;
        if (next <= 0) {
          _scrollingForward = true;
          timer.cancel();
          Future.delayed(const Duration(milliseconds: 1400), () {
            if (mounted) _startAnimation();
          });
        } else {
          _scrollController.jumpTo(next);
        }
      }
    });
  }

  @override
  void didUpdateWidget(covariant _MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
      _scrollingForward = true;
      _startAnimation();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      controller: _scrollController,
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      child: Text(widget.text, style: widget.style, maxLines: 1),
    );
  }
}

class _AccordionToggleSquareBtn extends StatelessWidget {
  final String label;
  final bool isActive;
  final Color activeBg;
  final Color activeBorder;
  final Color activeText;
  final VoidCallback onTap;

  const _AccordionToggleSquareBtn({
    super.key,
    required this.label,
    required this.isActive,
    required this.activeBg,
    required this.activeBorder,
    required this.activeText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Mostrar / ocultar Acordeón $label',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: AudioTransportConstants.loadAudioButtonSize,
          height: AudioTransportConstants.loadAudioButtonSize,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isActive ? activeBg : context.palette.surfaceMuted,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isActive ? activeBorder : context.palette.border,
              width: 1.2,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: Image.asset(
                  'assets/accordion_icon.jpg',
                  width: 24,
                  height: 24,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  color: isActive ? activeText : context.palette.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SecondVoiceButtonGroup extends StatefulWidget {
  final bool isActive;
  final VoidCallback onToggle;

  const _SecondVoiceButtonGroup({
    required this.isActive,
    required this.onToggle,
  });

  @override
  State<_SecondVoiceButtonGroup> createState() =>
      _SecondVoiceButtonGroupState();
}

class _SecondVoiceButtonGroupState extends State<_SecondVoiceButtonGroup> {
  static OverlayEntry? _overlayEntry;

  @override
  void didUpdateWidget(covariant _SecondVoiceButtonGroup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.isActive && oldWidget.isActive) {
      _closeOverlay();
    }
  }

  void _closeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  void _openOverlay() {
    if (_overlayEntry != null) return;
    double panelLeft = SecondVoicePanel.savedLeft;
    double panelTop = SecondVoicePanel.savedTop;
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setOverlayState) => Positioned(
          top: panelTop,
          left: panelLeft,
          child: SecondVoicePanel(
            onClose: () {
              entry.remove();
              if (_overlayEntry == entry) {
                _overlayEntry = null;
              }
              if (mounted) setState(() {});
            },
            onDragDelta: (delta) {
              setOverlayState(() {
                panelTop = (panelTop + delta.dy).clamp(0.0, 900.0);
                panelLeft = (panelLeft + delta.dx).clamp(0.0, 1400.0);
                SecondVoicePanel.savedTop = panelTop;
                SecondVoicePanel.savedLeft = panelLeft;
              });
            },
          ),
        ),
      ),
    );
    _overlayEntry = entry;
    Overlay.maybeOf(context)?.insert(entry);
  }

  void _toggleOverlay() {
    if (_overlayEntry != null) {
      _closeOverlay();
    } else {
      _openOverlay();
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final isPanelOpen = _overlayEntry != null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: widget.isActive
              ? '2da Voz activa: Diapasón 2 armoniza en tiempo real al Diapasón 1'
              : 'Activar 2da Voz: armonía automática en Diapasón 2 (terceras, sextas, octavas)',
          child: InkWell(
            key: const ValueKey('track_second_voice_btn'),
            onTap: () {
              final wasActive = widget.isActive;
              widget.onToggle();
              if (!wasActive) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) {
                    // Solo abre la ventana no modal si efectivamente se activó 2da Voz.
                    final container = ProviderScope.containerOf(context);
                    if (container
                        .read(accordionSimulatorProvider)
                        .isSecondVoiceActive) {
                      _openOverlay();
                      setState(() {});
                    }
                  }
                });
              } else {
                _closeOverlay();
                setState(() {});
              }
            },
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: AudioTransportConstants.loadAudioButtonSize,
              height: AudioTransportConstants.loadAudioButtonSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: widget.isActive
                    ? const Color(0xFFD97706)
                    : context.palette.surfaceMuted,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: widget.isActive
                      ? const Color(0xFFB45309)
                      : context.palette.border,
                  width: 1.2,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FaIcon(
                    FontAwesomeIcons.music,
                    size: 18,
                    color: widget.isActive
                        ? Colors.white
                        : context.palette.textMuted,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '2da',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      color: widget.isActive
                          ? Colors.white
                          : context.palette.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        SizedBox(
          height: AudioTransportConstants.loadAudioButtonSize,
          width: 24,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Tooltip(
                  message: 'Abrir/cerrar controles de Segunda Voz',
                  child: InkWell(
                    key: const ValueKey('track_second_voice_panel_btn'),
                    onTap: _toggleOverlay,
                    borderRadius: BorderRadius.circular(5),
                    child: Container(
                      width: double.infinity,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: isPanelOpen
                            ? const Color(0xFFD97706)
                            : context.palette.surfaceMuted,
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(
                          color: isPanelOpen
                              ? const Color(0xFFB45309)
                              : context.palette.border,
                          width: 0.9,
                        ),
                      ),
                      child: FaIcon(
                        FontAwesomeIcons.sliders,
                        size: 10,
                        color: isPanelOpen
                            ? Colors.white
                            : context.palette.textMuted,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Expanded(
                child: Tooltip(
                  message: 'Información: ¿cómo se calcula la Segunda Voz?',
                  child: InkWell(
                    key: const ValueKey('track_second_voice_info_btn'),
                    onTap: () => SecondVoicePanel.showInfoModal(context),
                    borderRadius: BorderRadius.circular(5),
                    child: Container(
                      width: double.infinity,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: context.palette.surfaceMuted,
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(
                          color: context.palette.border,
                          width: 0.9,
                        ),
                      ),
                      child: const FaIcon(
                        FontAwesomeIcons.circleInfo,
                        size: 10,
                        color: Color(0xFF0284C7),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
