import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/constants/enums.dart';

/// Un widget que renderiza un botón de acordeón diatónico con un auténtico
/// efecto 3D perlado / nácar, biselado de luz, sombra interior convexa,
/// brillo especular y glow dinámico, idéntico al renderizado CSS del simulador web.
class AccordionButton3D extends StatelessWidget {
  final double size;
  final bool isPressed;
  final BellowsMode bellowsMode;
  final ButtonType? buttonType; // null para agudos (treble), fundamental o chord para bajos
  final bool isSelectedForRhythm;
  final bool isChordPull;
  final bool isChordPush;
  final BassMatchType bassMatchPull;
  final BassMatchType bassMatchPush;
  final bool isDetectorSelected;
  final bool showGloss;
  final bool hasActiveChord;
  final Widget? child;
  final VoidCallback? onPointerDown;
  final VoidCallback? onPointerUp;

  const AccordionButton3D({
    super.key,
    this.size = 50.0,
    required this.isPressed,
    this.bellowsMode = BellowsMode.both,
    this.buttonType,
    this.isSelectedForRhythm = false,
    this.isChordPull = false,
    this.isChordPush = false,
    this.bassMatchPull = BassMatchType.none,
    this.bassMatchPush = BassMatchType.none,
    this.isDetectorSelected = false,
    this.showGloss = true,
    this.hasActiveChord = false,
    this.child,
    this.onPointerDown,
    this.onPointerUp,
  });

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => onPointerDown?.call(),
      onPointerUp: (_) => onPointerUp?.call(),
      onPointerCancel: (_) => onPointerUp?.call(),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        width: size,
        height: size,
        transform: isPressed
            ? (Matrix4.diagonal3Values(1.15, 1.15, 1.0)
              ..setTranslationRaw(0.0, 2.0, 0.0))
            : Matrix4.identity(),
        child: CustomPaint(
          size: Size(size, size),
          painter: _AccordionButton3DPainter(
            isPressed: isPressed,
            bellowsMode: bellowsMode,
            buttonType: buttonType,
            isSelectedForRhythm: isSelectedForRhythm,
            isChordPull: isChordPull,
            isChordPush: isChordPush,
            bassMatchPull: bassMatchPull,
            bassMatchPush: bassMatchPush,
            isDetectorSelected: isDetectorSelected,
            showGloss: showGloss,
            hasActiveChord: hasActiveChord,
          ),
          child: Center(child: child),
        ),
      ),
    );
  }
}

class _AccordionButton3DPainter extends CustomPainter {
  final bool isPressed;
  final BellowsMode bellowsMode;
  final ButtonType? buttonType;
  final bool isSelectedForRhythm;
  final bool isChordPull;
  final bool isChordPush;
  final BassMatchType bassMatchPull;
  final BassMatchType bassMatchPush;
  final bool isDetectorSelected;
  final bool showGloss;
  final bool hasActiveChord;

  _AccordionButton3DPainter({
    required this.isPressed,
    required this.bellowsMode,
    required this.buttonType,
    required this.isSelectedForRhythm,
    required this.isChordPull,
    required this.isChordPush,
    this.bassMatchPull = BassMatchType.none,
    this.bassMatchPush = BassMatchType.none,
    required this.isDetectorSelected,
    required this.showGloss,
    required this.hasActiveChord,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    // 1. Sombra exterior (sin halos de glow: el estado se muestra con color)
    if (isPressed) {
      // Sombra de contacto inferior comprimida
      final pressShadow = Paint()
        ..color = Colors.black.withValues(alpha: 0.50)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
      canvas.drawCircle(center + const Offset(0, 2), radius, pressShadow);
    } else {
      // Sombra 3D de profundidad y relieve hacia abajo a la derecha:
      // box-shadow: 2px 5px 8px rgba(0, 0, 0, 0.6)
      final dropShadowPaint = Paint()
        ..color = Colors.black.withValues(alpha: 0.60)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5.0);
      canvas.drawCircle(center + const Offset(2.0, 4.5), radius - 0.5, dropShadowPaint);
    }

    // 2. Base del Botón (Cuerpo del Domo 3D)
    final buttonPath = Path()..addOval(Rect.fromCircle(center: center, radius: radius));

    canvas.save();
    canvas.clipPath(buttonPath);

    // Gradiente del cuerpo
    final Paint bodyPaint = Paint();
    final bool isTreble = buttonType == null;
    // En Abrir o Cerrar: tiñe el cuerpo con el color de la dirección activa.
    // En "Ambos": tiñe split (azul/rojo) si el botón pertenece al acorde en
    // alguna de las dos direcciones, igual que los botones de bajo.
    final bool chordTintSingle = isTreble &&
        !isPressed &&
        !isDetectorSelected &&
        !isSelectedForRhythm &&
        ((bellowsMode == BellowsMode.pull && isChordPull) ||
            (bellowsMode == BellowsMode.push && isChordPush));
    final bool chordTintBoth = isTreble &&
        !isPressed &&
        !isDetectorSelected &&
        !isSelectedForRhythm &&
        bellowsMode == BellowsMode.both &&
        (isChordPull || isChordPush);
    final bool chordTint = chordTintSingle || chordTintBoth;

    if (isPressed) {
      if (bellowsMode == BellowsMode.push) {
        // Presionado Cerrando: Rojo fuego vivo con gradiente 3D
        bodyPaint.shader = RadialGradient(
          center: const Alignment(-0.35, -0.35),
          radius: 0.85,
          colors: const [
            Color(0xFFFCA5A5), // Brillo central
            Color(0xFFEF4444), // Rojo vivo
            Color(0xFFB91C1C), // Sombra rim
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      } else if (bellowsMode == BellowsMode.pull) {
        // Presionado Abriendo: Verde esmeralda vivo con gradiente 3D
        bodyPaint.shader = RadialGradient(
          center: const Alignment(-0.35, -0.35),
          radius: 0.85,
          colors: const [
            Color(0xFFDCFCE7), // Brillo central
            Color(0xFF22C55E), // Verde vivo
            Color(0xFF15803D), // Sombra rim
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      } else {
        // Estado presionado Ambos: Dorado brillante con profundidad
        bodyPaint.shader = RadialGradient(
          center: const Alignment(-0.2, -0.3),
          radius: 0.85,
          colors: const [
            Color(0xFFFEF08A),
            Color(0xFFEAB308),
            Color(0xFFCA8A04),
          ],
          stops: const [0.0, 0.65, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      }
    } else if (isDetectorSelected) {
      // Detector armónico: cuerpo violeta (antes glow)
      bodyPaint.shader = RadialGradient(
        center: const Alignment(-0.44, -0.44),
        radius: 0.88,
        colors: const [
          Color(0xFFDDD6FE),
          Color(0xFF8B5CF6),
          Color(0xFF6D28D9),
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    } else if (isSelectedForRhythm) {
      // Bajos en patrón rítmico: cuerpo azul (antes glow)
      bodyPaint.shader = RadialGradient(
        center: const Alignment(-0.44, -0.44),
        radius: 0.88,
        colors: const [
          Color(0xFFBAE6FD),
          Color(0xFF0284C7),
          Color(0xFF075985),
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    } else if (buttonType != null && bellowsMode == BellowsMode.pull && (isChordPull || bassMatchPull.isMatch)) {
      // Bajo en Abre (pull): fondo blanco con difuminado radial hacia borde grueso verde/esmeralda
      final isExact = bassMatchPull == BassMatchType.exact || (bassMatchPull == BassMatchType.none && isChordPull);
      final borderColor = isExact ? const Color(0xFF16A34A) : const Color(0xFF059669);
      final midGlowColor = isExact ? const Color(0xFFBBF7D0) : const Color(0xFFA7F3D0);
      bodyPaint.shader = RadialGradient(
        center: Alignment.center,
        radius: 0.95,
        colors: [
          Colors.white,
          Colors.white,
          midGlowColor,
          borderColor.withValues(alpha: 0.85),
        ],
        stops: const [0.0, 0.50, 0.80, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    } else if (buttonType != null && bellowsMode == BellowsMode.push && (isChordPush || bassMatchPush.isMatch)) {
      // Bajo en Cierra (push): fondo blanco con difuminado radial hacia borde grueso rojo/ámbar
      final isExact = bassMatchPush == BassMatchType.exact || (bassMatchPush == BassMatchType.none && isChordPush);
      final borderColor = isExact ? const Color(0xFFDC2626) : const Color(0xFFD97706);
      final midGlowColor = isExact ? const Color(0xFFFECACA) : const Color(0xFFFDE68A);
      bodyPaint.shader = RadialGradient(
        center: Alignment.center,
        radius: 0.95,
        colors: [
          Colors.white,
          Colors.white,
          midGlowColor,
          borderColor.withValues(alpha: 0.85),
        ],
        stops: const [0.0, 0.50, 0.80, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    } else if (!chordTint) {
      if (hasActiveChord) {
        // Hay un acorde activo y este botón no participa: negro atenuado.
        bodyPaint.shader = RadialGradient(
          center: const Alignment(-0.35, -0.35),
          radius: 0.88,
          colors: const [
            Color(0xFF1E293B),
            Color(0xFF0F172A),
            Color(0xFF020617),
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      } else {
        // Sin acorde definido ni botón presionado: nácar natural.
        bodyPaint.shader = RadialGradient(
          center: const Alignment(-0.44, -0.44),
          radius: 0.88,
          colors: const [
            Color(0xFFFFFFFF),
            Color(0xFFE5DFD4),
            Color(0xFFD3CBBD),
            Color(0xFF9E9587),
          ],
          stops: const [0.0, 0.35, 0.70, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      }
    }

    // Modo "Ambos": mitad izquierda Abre (azul) · mitad derecha Cierra (rojo).
    // Aplica tanto a los bajos como a los agudos cuando el botón pertenece al
    // acorde activo en modo Both (chordTintBoth ya lo garantiza vía chordTint).
    final bool bothSplit = !isPressed &&
        !isDetectorSelected &&
        !isSelectedForRhythm &&
        ((!isTreble && !chordTint && bellowsMode == BellowsMode.both && (isChordPull || isChordPush)) ||
            chordTintBoth);

    if (isPressed || isDetectorSelected || chordTint || bothSplit) {
      final Color glowColor;
      if (bellowsMode == BellowsMode.pull || (bothSplit && isChordPull && !isChordPush)) {
        glowColor = const Color(0xFF22C55E);
      } else if (bellowsMode == BellowsMode.push || (bothSplit && isChordPush && !isChordPull)) {
        glowColor = const Color(0xFFEF4444);
      } else if (bothSplit && isChordPull && isChordPush) {
        glowColor = const Color(0xFF38BDF8);
      } else {
        glowColor = const Color(0xFF38BDF8);
      }
      final glowPaint = Paint()
        ..color = glowColor.withValues(alpha: 0.72)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7.5);
      canvas.drawCircle(center, radius + 2.0, glowPaint);
    }

    if (chordTint || bothSplit) {
      // Notas del acorde / bajo: verde = Abre (pull) · rojo = Cierra (push)
      final pullPaint = Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.35),
          radius: 0.85,
          colors: const [
            Color(0xFFDCFCE7),
            Color(0xFF22C55E),
            Color(0xFF15803D),
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      final pushPaint = Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.35),
          radius: 0.85,
          colors: const [
            Color(0xFFFCA5A5),
            Color(0xFFEF4444),
            Color(0xFFB91C1C),
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius));

      if (bothSplit) {
        // En agudos y bajos: fondo blanco con difuminado radial y arco grueso verde arriba (abre) / rojo abajo (cierra).
        final paintPullHalf = isChordPull;
        final paintPushHalf = isChordPush;

        final whiteBasePaint = Paint()
          ..shader = RadialGradient(
            center: Alignment.center,
            radius: 0.95,
            colors: const [
              Colors.white,
              Colors.white,
              Color(0xFFF1F5F9),
            ],
            stops: const [0.0, 0.65, 1.0],
          ).createShader(Rect.fromCircle(center: center, radius: radius));
        canvas.drawCircle(center, radius, whiteBasePaint);

        final arcRect = Rect.fromCircle(center: center, radius: radius - 2.0);
        if (paintPullHalf) {
          final isClosePull = buttonType != null && bassMatchPull == BassMatchType.close;
          final pullRingPaint = Paint()
            ..color = isClosePull ? const Color(0xFF059669) : const Color(0xFF16A34A)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4.0
            ..strokeCap = StrokeCap.round;
          canvas.drawArc(arcRect, math.pi, math.pi, false, pullRingPaint);
        }
        if (paintPushHalf) {
          final isClosePush = buttonType != null && bassMatchPush == BassMatchType.close;
          final pushRingPaint = Paint()
            ..color = isClosePush ? const Color(0xFFD97706) : const Color(0xFFDC2626)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4.0
            ..strokeCap = StrokeCap.round;
          canvas.drawArc(arcRect, 0, math.pi, false, pushRingPaint);
        }
      } else {
        // Solo Abrir / Solo Cerrar: fondo blanco con difuminado radial hacia borde grueso.
        final isPull = bellowsMode == BellowsMode.pull;
        final borderColor =
            isPull ? const Color(0xFF16A34A) : const Color(0xFFDC2626);
        final midGlowColor =
            isPull ? const Color(0xFFBBF7D0) : const Color(0xFFFECACA);

        final glowFillPaint = Paint()
          ..shader = RadialGradient(
            center: Alignment.center,
            radius: 0.95,
            colors: [
              Colors.white,
              Colors.white,
              midGlowColor,
              borderColor.withValues(alpha: 0.85),
            ],
            stops: const [0.0, 0.50, 0.80, 1.0],
          ).createShader(Rect.fromCircle(center: center, radius: radius));
        canvas.drawCircle(center, radius, glowFillPaint);

        final thickRingPaint = Paint()
          ..color = borderColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.0;
        canvas.drawCircle(center, radius - 2.0, thickRingPaint);
      }
    } else {
      canvas.drawCircle(center, radius, bodyPaint);
    }

    // 3. Biselado Interior y Sombras Inset
    if (!isPressed) {
      // Inset Shadow inferior derecha: inset -1px -2px 4px rgba(0, 0, 0, 0.25)
      // Genera la sensación de curvatura descendente hacia la caja del acordeón
      final innerShadowPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.transparent,
            Colors.transparent,
            Colors.black.withValues(alpha: 0.30),
          ],
          stops: const [0.0, 0.70, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, innerShadowPaint);

      if (showGloss) {
        // Inset Highlight superior izquierda: inset 1px 1px 2px rgba(255, 255, 255, 0.85)
        // Genera el resalte de filo blanco pulido
        final innerHighlightPaint = Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.65, -0.65),
            radius: 0.50,
            colors: [
              Colors.white.withValues(alpha: 0.85),
              Colors.white.withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromCircle(center: center, radius: radius));
        canvas.drawCircle(center, radius, innerHighlightPaint);

        // 4. Glint / Brillo Especular de Laca en forma ovalada superior
        final specularCenter = Offset(size.width * 0.36, size.height * 0.28);
        canvas.save();
        canvas.translate(specularCenter.dx, specularCenter.dy);
        canvas.rotate(-math.pi / 8);
        final glintRect = Rect.fromCenter(
          center: Offset.zero,
          width: size.width * 0.34,
          height: size.height * 0.16,
        );
        final glintPaint = Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: 0.60),
              Colors.white.withValues(alpha: 0.05),
            ],
          ).createShader(glintRect);
        canvas.drawOval(glintRect, glintPaint);
        canvas.restore();
      }
    } else {
      // Inset Shadow al estar presionado (hunde el botón en el orificio)
      final pressDepressionPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.45),
            Colors.transparent,
          ],
          stops: const [0.0, 0.35],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, pressDepressionPaint);
    }

    canvas.restore();

    // 5. Borde Físico / Bisel Perimetral
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isPressed ? 1.5 : 1.0;

    if (isPressed) {
      if (bellowsMode == BellowsMode.push) {
        borderPaint.color = const Color(0xFFFCA5A5);
        borderPaint.strokeWidth = 2.0;
      } else if (bellowsMode == BellowsMode.pull) {
        borderPaint.color = const Color(0xFF86EFAC);
        borderPaint.strokeWidth = 2.0;
      } else {
        borderPaint.color = const Color(0xFFFDE047);
        borderPaint.strokeWidth = 1.8;
      }
    } else if (chordTint) {
      // Borde claro sobre el color del acorde
      borderPaint.color = Colors.white.withValues(alpha: 0.85);
      borderPaint.strokeWidth = 1.4;
    } else if (isDetectorSelected) {
      borderPaint.color = const Color(0xFFC4B5FD);
      borderPaint.strokeWidth = 1.4;
    } else if (isSelectedForRhythm) {
      borderPaint.color = const Color(0xFF7DD3FC);
      borderPaint.strokeWidth = 1.4;
    } else if (buttonType != null && (bellowsMode == BellowsMode.pull || bellowsMode == BellowsMode.push || bellowsMode == BellowsMode.both) && (bassMatchPull.isMatch || bassMatchPush.isMatch || isChordPull || isChordPush)) {
      // Bajo armónico: Borde dorado para coincidencia exacta, borde resaltado para cercanía
      final isExact = (bellowsMode == BellowsMode.pull && (bassMatchPull == BassMatchType.exact || (bassMatchPull == BassMatchType.none && isChordPull))) ||
          (bellowsMode == BellowsMode.push && (bassMatchPush == BassMatchType.exact || (bassMatchPush == BassMatchType.none && isChordPush))) ||
          (bellowsMode == BellowsMode.both && (bassMatchPull == BassMatchType.exact || bassMatchPush == BassMatchType.exact));
      if (isExact) {
        borderPaint.color = const Color(0xFFFBBF24); // Oro nítido
        borderPaint.strokeWidth = 2.2;
      } else {
        borderPaint.color = bellowsMode == BellowsMode.push ? const Color(0xFFFDBA74) : const Color(0xFF6EE7B7);
        borderPaint.strokeWidth = 1.8;
      }
    } else if (buttonType != null && bellowsMode == BellowsMode.pull) {
      // Bajo en Abre: borde verde.
      borderPaint.color = const Color(0xFF86EFAC);
      borderPaint.strokeWidth = 1.6;
    } else if (buttonType != null && bellowsMode == BellowsMode.push) {
      // Bajo en Cierra: borde rojo.
      borderPaint.color = const Color(0xFFFCA5A5);
      borderPaint.strokeWidth = 1.6;
    } else if (bothSplit) {
      // Modo Ambos: borde claro sobre las dos mitades.
      borderPaint.color = Colors.white.withValues(alpha: 0.85);
      borderPaint.strokeWidth = 1.4;
    } else if (hasActiveChord &&
        !chordTint &&
        !isPressed &&
        !isDetectorSelected &&
        !isSelectedForRhythm) {
      // Botón no seleccionado en negro: borde gris visible.
      borderPaint.color = const Color(0xFF94A3B8);
      borderPaint.strokeWidth = 1.3;
    } else if (buttonType == ButtonType.fundamental) {
      // Bajos fundamentales: Borde sutil ámbar
      borderPaint.color = const Color(0xFFF59E0B).withValues(alpha: 0.70);
      borderPaint.strokeWidth = 1.4;
    } else if (buttonType == ButtonType.chord) {
      // Acordes de bajos: Borde sutil esmeralda
      borderPaint.color = const Color(0xFF10B981).withValues(alpha: 0.70);
      borderPaint.strokeWidth = 1.4;
    } else {
      // Borde estándar del botón de acordeón: rgba(0, 0, 0, 0.28)
      borderPaint.color = const Color(0x47000000);
    }

    canvas.drawCircle(center, radius - (borderPaint.strokeWidth / 2), borderPaint);

    // 6. Dot indicador de botón seleccionado para ritmo en bajos
    if (isSelectedForRhythm) {
      final dotCenter = Offset(size.width - 6, size.height - 6);
      final dotPaint = Paint()..color = const Color(0xFF0284C7);
      final dotBorder = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white;

      canvas.drawCircle(dotCenter, 4.2, dotPaint);
      canvas.drawCircle(dotCenter, 4.2, dotBorder);
    }
  }

  @override
  bool shouldRepaint(covariant _AccordionButton3DPainter oldDelegate) {
    return oldDelegate.isPressed != isPressed ||
        oldDelegate.bellowsMode != bellowsMode ||
        oldDelegate.buttonType != buttonType ||
        oldDelegate.isSelectedForRhythm != isSelectedForRhythm ||
        oldDelegate.isChordPull != isChordPull ||
        oldDelegate.isChordPush != isChordPush ||
        oldDelegate.isDetectorSelected != isDetectorSelected ||
        oldDelegate.showGloss != showGloss;
  }
}
