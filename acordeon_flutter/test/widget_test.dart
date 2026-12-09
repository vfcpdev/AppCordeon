import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:acordeon_flutter/core/constants/layout_constants.dart';
import 'package:acordeon_flutter/main.dart';

import 'package:acordeon_flutter/presentation/widgets/measure_grid_widget.dart';

void main() {
  testWidgets('AcordeonApp renders home screen with diapasón and controls', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(const ProviderScope(child: AcordeonApp()));
    await tester.pumpAndSettle();

    // Verify app title exists
    expect(find.text('AppCordeon'), findsOneWidget);
    // Verify the measure grid sections exist
    expect(find.textContaining('Compás'), findsWidgets);
    // Verify bass headers exist
    expect(find.text('Exterior'), findsWidgets);
    expect(find.text('Interior'), findsWidgets);

    // Both measure grids use the width increased by 5%.
    final grids = find.byType(MeasureGridWidget);
    expect(grids, findsNWidgets(2));
    expect(tester.getSize(grids.first).width, CompasCardMetrics.gridWidth);
    expect(tester.getSize(grids.last).width, CompasCardMetrics.gridWidth);

    // El botón "Play Free Chord" (con su toggle N/A) vive en el diapasón.
    final playBtn1 = find.byKey(const ValueKey('free_chord_play_btn_1'));
    final playBtn2 = find.byKey(const ValueKey('free_chord_play_btn_2'));
    expect(playBtn1, findsWidgets);
    expect(playBtn2, findsWidgets);
  });
}
