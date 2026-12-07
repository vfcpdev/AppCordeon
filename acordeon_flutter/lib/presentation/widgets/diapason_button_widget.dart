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
                if (bellowsMode == BellowsMode.push ||
                    bellowsMode == BellowsMode.pull) {
                  arrowBellows = bellowsMode;
                } else if (isChordPush && !isChordPull) {
                  arrowBellows = BellowsMode.push;
                } else if (isChordPull && !isChordPush) {
                  arrowBellows = BellowsMode.pull;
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
    final palette = context.palette;
    final bool isSolidDarkBody = isPressed || isDetectorSelected;
    final bool isChordWhiteBody = !isSolidDarkBody && bodyTinted;

    // Fuelle abriendo: solo muestra la nota de abrir (pull).
    if (bellowsMode == BellowsMode.pull) {
      final Color textColor;
      if (isSolidDarkBody) {
        textColor = palette.onSolidAccent;
      } else if (isChordWhiteBody) {
        textColor = palette.diapasonActivePullOnWhiteText;
      } else {
        textColor = palette.diapasonPullNoteText;
      }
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
                fontWeight: FontWeight.bold,
                color: textColor,
                height: 1.0,
              ),
            ),
          ),
        ),
      );
    }

    // Fuelle cerrando: solo muestra la nota de cerrar (push).
    if (bellowsMode == BellowsMode.push) {
      final Color textColor;
      if (isSolidDarkBody) {
        textColor = palette.onSolidAccent;
      } else if (isChordWhiteBody) {
        textColor = palette.diapasonActivePushOnWhiteText;
      } else {
        textColor = palette.diapasonPushNoteText;
      }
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
                fontWeight: FontWeight.bold,
                color: textColor,
                height: 1.0,
              ),
            ),
          ),
        ),
      );
    }

    // Fuelle en Ambos: muestra ambas notas (Abre arriba, Cierra abajo).
    final bool isBothWhiteBody = isChordWhiteBody && (isChordPull || isChordPush);
    final Color pullColor = isSolidDarkBody
        ? palette.onSolidAccent
        : (isBothWhiteBody
            ? palette.diapasonActivePullOnWhiteText
            : palette.diapasonPullNoteText);
    final Color pushColor = isSolidDarkBody
        ? palette.onSolidAccent
        : (isBothWhiteBody
            ? palette.diapasonActivePushOnWhiteText
            : palette.diapasonPushNoteText);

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
                    fontWeight: FontWeight.bold,
                    color: pullColor,
                    height: 1.0,
                  ),
                ),
              ),
            ),
          ),
          Container(
            width: size * 0.62,
            height: 1,
            color: isSolidDarkBody
                ? palette.onSolidAccent.withValues(alpha: 0.54)
                : palette.textMuted,
          ),
          Expanded(
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  pushName,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: pushColor,
                    height: 1.0,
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