import 'package:acordeon_flutter/presentation/controllers/accordion_controller.dart';
import 'package:acordeon_flutter/presentation/widgets/active_chord_banner_widget.dart';
import 'package:acordeon_flutter/presentation/widgets/chord_modifiers_panel.dart';
import 'package:acordeon_flutter/presentation/widgets/free_chord_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Extensión y Bajo (/) están en ventana no modal ligada al botón a la izquierda de Nota/Acorde', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                ActiveChordBannerWidget(
                  accordionNumber: 1,
                  showStructureSelector: false,
                ),
                FreeChordWidget(),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // FreeChordWidget ya no muestra Extensión ni Bajo (/) en línea
    expect(find.text('Extensión'), findsNothing);
    expect(find.text('Bajo (/)'), findsNothing);

    // El botón toggle está a la izquierda de Nota / Acorde
    final toggleBtn = find.byKey(const ValueKey('chord_modifiers_toggle_btn_1'));
    final notaText = find.text('Nota');
    expect(toggleBtn, findsOneWidget);
    expect(notaText, findsOneWidget);
    expect(
      tester.getTopLeft(toggleBtn).dx < tester.getTopLeft(notaText).dx,
      isTrue,
    );

    // Al pulsar el botón se abre la ventana no modal con todos los botones
    await tester.tap(toggleBtn);
    await tester.pumpAndSettle();

    expect(find.byType(ChordModifiersPanel), findsOneWidget);
    expect(find.text('Extensión'), findsOneWidget);
    expect(find.text('Bajo (/)'), findsOneWidget);
    for (final label in ['7', 'maj7', '6', 'add9', '8', '/3', '/5', '/7']) {
      expect(find.text(label), findsOneWidget);
    }

    // Probar selección de extensión '7' y bajo '/3'
    await tester.tap(find.text('7'));
    await tester.tap(find.text('/3'));
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChordModifiersPanel)),
    );
    final state = container.read(accordionSimulatorProvider);
    expect(state.freeChordFourth, 'dom7');
    expect(state.freeChordBass, '3');

    // Cerrar ventana no modal desde su botón de cierre
    await tester.tap(find.byKey(const ValueKey('chord_modifiers_close_btn')));
    await tester.pumpAndSettle();
    expect(find.byType(ChordModifiersPanel), findsNothing);
  });
}
