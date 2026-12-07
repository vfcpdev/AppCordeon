import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Contenedor legacy de Acorde Libre (sus controles fueron reubicados a la
/// cabecera principal, a la ventana no modal de Extensión/Bajo y a la barra
/// inferior del Compás).
class FreeChordWidget extends ConsumerWidget {
  const FreeChordWidget({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return const SizedBox.shrink();
  }
}
