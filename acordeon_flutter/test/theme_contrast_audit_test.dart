import 'dart:math' as math;
import 'package:acordeon_flutter/core/theme/app_palette.dart';
import 'package:acordeon_flutter/core/theme/app_theme.dart';
import 'package:acordeon_flutter/presentation/widgets/floating_timeline_compas_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

double _relativeLuminance(Color c) {
  double linearize(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * linearize(c.r) +
      0.7152 * linearize(c.g) +
      0.0722 * linearize(c.b);
}

double _contrastRatio(Color a, Color b) {
  final la = _relativeLuminance(a);
  final lb = _relativeLuminance(b);
  final lighter = math.max(la, lb);
  final darker = math.min(la, lb);
  return (lighter + 0.05) / (darker + 0.05);
}

void _assertPaletteContrast(AppPalette p, String label) {
  for (final bg in [p.surface, p.surfaceMuted, p.surfaceSunken]) {
    expect(
      _contrastRatio(p.textPrimary, bg),
      greaterThanOrEqualTo(7.0),
      reason: '$label textPrimary sobre $bg debe tener contraste AAA (>=7.0)',
    );
    expect(
      _contrastRatio(p.textSecondary, bg),
      greaterThanOrEqualTo(4.5),
      reason: '$label textSecondary sobre $bg debe tener contraste AA (>=4.5)',
    );
    expect(
      _contrastRatio(p.textMuted, bg),
      greaterThanOrEqualTo(4.5),
      reason: '$label textMuted sobre $bg debe tener contraste AA (>=4.5)',
    );
    expect(
      _contrastRatio(p.textFaint, bg),
      greaterThanOrEqualTo(3.5),
      reason: '$label textFaint sobre $bg debe ser legible (>=3.5)',
    );
  }

  expect(
    _contrastRatio(p.tintBlueText, p.tintBlue),
    greaterThanOrEqualTo(4.5),
    reason: '$label tintBlueText sobre tintBlue',
  );
  expect(
    _contrastRatio(p.tintGreenText, p.tintGreen),
    greaterThanOrEqualTo(4.5),
    reason: '$label tintGreenText sobre tintGreen',
  );
  expect(
    _contrastRatio(p.tintAmberText, p.tintAmber),
    greaterThanOrEqualTo(4.5),
    reason: '$label tintAmberText sobre tintAmber',
  );
  expect(
    _contrastRatio(p.tintRedText, p.tintRed),
    greaterThanOrEqualTo(4.5),
    reason: '$label tintRedText sobre tintRed',
  );
  expect(
    _contrastRatio(p.tintPurpleText, p.tintPurple),
    greaterThanOrEqualTo(4.5),
    reason: '$label tintPurpleText sobre tintPurple',
  );

  for (final accent in [
    const Color(0xFF0284C7),
    const Color(0xFF16A34A),
    const Color(0xFFDC2626),
    const Color(0xFF7C3AED),
    const Color(0xFF0F172A),
  ]) {
    expect(
      _contrastRatio(p.onSolidAccent, accent),
      greaterThanOrEqualTo(3.0),
      reason: '$label onSolidAccent sobre $accent',
    );
  }
}

void main() {
  group('Auditoría de Contraste - Temas Claro y Oscuro', () {
    test('AppPalette.light cumple contraste WCAG AA/AAA', () {
      _assertPaletteContrast(AppPalette.light, 'Light');
    });

    test('AppPalette.dark cumple contraste WCAG AA/AAA', () {
      _assertPaletteContrast(AppPalette.dark, 'Dark');
    });

    testWidgets(
      'FloatingTimelineCompasWidget renderiza sin errores en tema claro y oscuro',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                theme: AppTheme.light,
                darkTheme: AppTheme.dark,
                themeMode: mode,
                home: Scaffold(
                  body: Stack(
                    children: [
                      Consumer(
                        builder: (context, ref, _) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (!ref.read(floatingTimelineProvider).isVisible) {
                              ref
                                  .read(floatingTimelineProvider.notifier)
                                  .toggle();
                            }
                          });
                          return const SizedBox.shrink();
                        },
                      ),
                      const FloatingTimelineCompasWidget(),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('floating_timeline_compas_card')),
            findsOneWidget,
          );
        }
      },
    );
  });
}
