import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/theme/app_palette.dart';
import '../../core/constants/enums.dart';
import '../../domain/theory/music_theory.dart';
import 'accordion_button_3d.dart';

class DiapasonButtonWidget extends StatelessWidget {
  final int btnIndex;
  final int pushMidi;
  final int pullMidi;
  final bool isPressed;
  final bool isDetectorSelected;
  final bool isChordPull;
  final bool isChordPush;
  final bool showGloss;
  final bool hasActiveChord;
  final bool showBellowsArrow;
  final BellowsMode bellowsMode;
  final NotationMode notation;
  final int tuningOffset;
  final VoidCallback onPointerDown;
  final VoidCallback onPointerUp;
  final double size;

  const DiapasonButtonWidget({
    super.key,
    required this.btnIndex,
    required this.pushMidi,
    required this.pullMidi,
    required this.isPressed,
    this.isDetectorSelected = false,
    this.isChordPull = false,
    this.isChordPush = false,
    this.showGloss = true,
    this.hasActiveChord = false,
    this.showBellowsArrow = false,
    required this.bellowsMode,
    required this.notation,
    required this.tuningOffset,
    required this.onPointerDown,
    required this.onPointerUp,
    this.size = 50.0,
  });

  @override
  Widget build(BuildContext context) {
    final pushName = MusicTheory.midiToName(
      pushMidi,
      notation: notation,
      ignoreOctave: false,
      tuningOffset: tuningOffset,
    );
    final pullName = MusicTheory.midiToName(
      pullMidi,
      notation: notation,
      ignoreOctave: false,
      tuningOffset: tuningOffset,
    );

    // El cuerpo se tiñe solo cuando el botón está presionado, seleccionado
    // en el detector o pertenece al acorde en la dirección Abrir/Cerrar.
    // En "Ambos" el cuerpo queda en blanco y solo se colorean las notas.
    final bool chordBodyTint = !isPressed &&
        !isDetectorSelected &&
        ((bellowsMode == BellowsMode.pull && isChordPull) ||
            (bellowsMode == BellowsMode.push && isChordPush) ||
            (bellowsMode == BellowsMode.both && (isChordPull || isChordPush)));
    final bool bodyTinted = isPressed || isDetectorSelected || chordBodyTint;

    return Listener(
      onPointerDown: (_) => onPointerDown(),
      onPointerUp: (_) => onPointerUp(),
      onPointerCancel: (_) => onPointerUp(),
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          // Número ordinal fuera del botón a la izquierda con sombra
          Positioned(
            left: -12,
            child: Text(
              '$btnIndex',
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w900,
                color: context.palette.onSolidAccent.withValues(alpha: 0.92),
                shadows: [
                  Shadow(color: context.palette.shadow, offset: Offset(0, 1), blurRadius: 3),
                  Shadow(color: context.palette.shadow, blurRadius: 2),
                ],
              ),
            ),
          ),

          // Botón con Auténtico Efecto 3D Nácar/Perlado idéntico a CSS .btn-accordion
          AccordionButton3D(
            size: size,
            isPressed: isPressed,
            bellowsMode: bellowsMode,
            isDetectorSelected: isDetectorSelected,
            isChordPull: isChordPull,
            isChordPush: isChordPush,
            showGloss: showGloss,
            hasActiveChord: hasActiveChord,
            child: _buildNoteContent(context, pushName, pullName, bodyTinted),
          ),

          // Miniflecha sólida de dirección de fuelle (centrada a la derecha del círculo)
          if (showBellowsArrow) ...[
            Builder(
              builder: (context) {
                final BellowsMode arrowBellows;
                if (isPressed &&
                    (bellowsMode == BellowsMode.push ||
                        bellowsMode == BellowsMode.pull)) {
                  arrowBellows = bellowsMode;
                } else if (isChordPush && !isChordPull) {
                  arrowBellows = BellowsMode.push;
                } else if (isChordPull && !isChordPush) {
                  arrowBellows = BellowsMode.pull;
                } else if (bellowsMode == BellowsMode.push ||
                    bellowsMode == BellowsMode.pull) {
                  arrowBellows = bellowsMode;
                } else {
                  arrowBellows = BellowsMode.pull;
                }
                final isPush = arrowBellows == BellowsMode.push;
                return Positioned(
                  right: -5,
                  top: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    child: Center(
                      child: Container(
                        width: 18,
                        height: 18,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isPush
                                ? context.palette.tintRedText
                                : context.palette.tintGreenText,
                            width: 1.5,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Colors.black26,
                              blurRadius: 3.0,
                              offset: Offset(0, 1),
                            ),
                          ],
                        ),
                        child: FaIcon(
                          isPush
                              ? FontAwesomeIcons.arrowRight
                              : FontAwesomeIcons.arrowLeft,
                          size: 10.0,
                          color: isPush
                              ? context.palette.tintRedText
                              : context.palette.tintGreenText,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNoteContent(BuildContext context, String pushName, String pullName, bool bodyTinted) {
    final useWhite = bodyTinted;
    const whiteOutlineShadows = [
      Shadow(color: Colors.white, offset: Offset(-0.8, -0.8), blurRadius: 0.8),
      Shadow(color: Colors.white, offset: Offset(0.8, -0.8), blurRadius: 0.8),
      Shadow(color: Colors.white, offset: Offset(-0.8, 0.8), blurRadius: 0.8),
      Shadow(color: Colors.white, offset: Offset(0.8, 0.8), blurRadius: 0.8),
    ];
    final labelShadows = useWhite
        ? whiteOutlineShadows
        : const [
            Shadow(color: Colors.white70, offset: Offset(0, 0.5), blurRadius: 1),
          ];

    // Fuelle abriendo: solo muestra la nota de abrir (pull).
    if (bellowsMode == BellowsMode.pull) {
      return SizedBox(
        width: size,
        height: size,
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              pullName,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w900,
                color: useWhite ? Colors.black : const Color(0xFF15803D),
                height: 1.0,
                shadows: labelShadows,
              ),
            ),
          ),
        ),
      );
    }

    // Fuelle cerrando: solo muestra la nota de cerrar (push).
    if (bellowsMode == BellowsMode.push) {
      return SizedBox(
        width: size,
        height: size,
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              pushName,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w900,
                color: useWhite ? Colors.black : const Color(0xFF991B1B),
                height: 1.0,
                shadows: labelShadows,
              ),
            ),
          ),
        ),
      );
    }

    // Fuelle en Ambos: muestra ambas notas (Abre a la izquierda en azul, Cierra a la derecha en rojo).
    final pullUseWhite = isPressed || isDetectorSelected || isChordPull;
    final pushUseWhite = isPressed || isDetectorSelected || isChordPush;

    final pullShadows = pullUseWhite
        ? whiteOutlineShadows
        : const [
            Shadow(color: Colors.white70, offset: Offset(0, 0.5), blurRadius: 1),
          ];

    final pushShadows = pushUseWhite
        ? whiteOutlineShadows
        : const [
            Shadow(color: Colors.white70, offset: Offset(0, 0.5), blurRadius: 1),
          ];

    return SizedBox(
      width: size,
      height: size,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Expanded(
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  pullName,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    color: pullUseWhite
                        ? Colors.black
                        : const Color(0xFF15803D),
                    height: 1.0,
                    shadows: pullShadows,
                  ),
                ),
              ),
            ),
          ),
          Container(
            width: size * 0.62,
            height: 1,
            color: (pullUseWhite || pushUseWhite) ? Colors.white54 : context.palette.textMuted,
          ),
          Expanded(
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  pushName,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    color: pushUseWhite
                        ? Colors.black
                        : const Color(0xFF991B1B),
                    height: 1.0,
                    shadows: pushShadows,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}