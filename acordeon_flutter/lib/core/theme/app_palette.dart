import 'package:flutter/material.dart';

/// Paleta semántica de la aplicación.
///
/// Los widgets no deben referenciar colores literales (`Colors.white`,
/// `Color(0xFFCBD5E1)`, ...) porque el tema claro y el oscuro necesitan
/// valores distintos para el mismo rol. Cada campo representa un **rol**
/// (superficie, borde, texto, tinte) y se resuelve con `context.palette`.
///
/// Se registra como [ThemeExtension] en `AppTheme.light` / `AppTheme.dark`.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  /// Fondo de tarjetas, paneles y diálogos.
  final Color surface;

  /// Fondo alterno para filas, cabeceras y controles dentro de una tarjeta.
  final Color surfaceMuted;

  /// Fondo de la página (por debajo de las tarjetas) y de zonas hundidas.
  final Color surfaceSunken;

  /// Borde principal de tarjetas y controles.
  final Color border;

  /// Borde tenue para separadores y divisores.
  final Color borderSubtle;

  /// Texto de máxima jerarquía (títulos, cifras).
  final Color textPrimary;

  /// Texto de cuerpo y etiquetas.
  final Color textSecondary;

  /// Texto secundario / deshabilitado.
  final Color textMuted;

  /// Texto auxiliar de mínima jerarquía.
  final Color textFaint;

  /// Color base de sombras y overlays.
  final Color shadow;

  /// Fondo suave de acentos (badges, avisos, estados).
  final Color tintBlue;
  final Color tintGreen;
  final Color tintAmber;
  final Color tintRed;
  final Color tintPurple;

  /// Borde que acompaña a cada tinte.
  final Color tintBlueBorder;
  final Color tintGreenBorder;
  final Color tintAmberBorder;
  final Color tintRedBorder;
  final Color tintPurpleBorder;

  /// Texto/ícono de alto contraste sobre fondos de tinte suave (`tint*`).
  final Color tintBlueText;
  final Color tintGreenText;
  final Color tintAmberText;
  final Color tintRedText;
  final Color tintPurpleText;

  /// Texto/ícono blanco garantizado sobre botones/badges de color sólido
  /// (`#0284C7`, `#16A34A`, `#DC2626`, `#7C3AED`, `#D97706`, `#0F172A`, etc.)
  /// en ambos temas (claro y oscuro).
  final Color onSolidAccent;
  final Color diapasonPullNoteText;
  final Color diapasonPushNoteText;
  final Color diapasonActivePullOnWhiteText;
  final Color diapasonActivePushOnWhiteText;

  const AppPalette({
    required this.surface,
    required this.surfaceMuted,
    required this.surfaceSunken,
    required this.border,
    required this.borderSubtle,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.textFaint,
    required this.shadow,
    required this.tintBlue,
    required this.tintGreen,
    required this.tintAmber,
    required this.tintRed,
    required this.tintPurple,
    required this.tintBlueBorder,
    required this.tintGreenBorder,
    required this.tintAmberBorder,
    required this.tintRedBorder,
    required this.tintPurpleBorder,
    this.tintBlueText = const Color(0xFF0369A1),
    this.tintGreenText = const Color(0xFF047857),
    this.tintAmberText = const Color(0xFFB45309),
    this.tintRedText = const Color(0xFFB91C1C),
    this.tintPurpleText = const Color(0xFF6D28D9),
    this.onSolidAccent = const Color(0xFFFFFFFF),
    this.diapasonPullNoteText = const Color(0xFF15803D),
    this.diapasonPushNoteText = const Color(0xFF991B1B),
    this.diapasonActivePullOnWhiteText = const Color(0xFF15803D),
    this.diapasonActivePushOnWhiteText = const Color(0xFF991B1B),
  });

  /// Paleta del tema claro: reproduce exactamente los colores previos con contraste AA/AAA.
  static const AppPalette light = AppPalette(
    surface: Color(0xFFFFFFFF),
    surfaceMuted: Color(0xFFF8FAFC),
    surfaceSunken: Color(0xFFF1F5F9),
    border: Color(0xFFCBD5E1),
    borderSubtle: Color(0xFFE2E8F0),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF334155),
    textMuted: Color(0xFF475569),
    textFaint: Color(0xFF64748B),
    shadow: Color(0xFF000000),
    tintBlue: Color(0xFFE0F2FE),
    tintGreen: Color(0xFFECFDF5),
    tintAmber: Color(0xFFFEF3C7),
    tintRed: Color(0xFFFEE2E2),
    tintPurple: Color(0xFFF3E8FF),
    tintBlueBorder: Color(0xFFBAE6FD),
    tintGreenBorder: Color(0xFFA7F3D0),
    tintAmberBorder: Color(0xFFFDE68A),
    tintRedBorder: Color(0xFFFCA5A5),
    tintPurpleBorder: Color(0xFFDDD6FE),
    tintBlueText: Color(0xFF0369A1),
    tintGreenText: Color(0xFF047857),
    tintAmberText: Color(0xFF92400E),
    tintRedText: Color(0xFFB91C1C),
    tintPurpleText: Color(0xFF6D28D9),
    onSolidAccent: Color(0xFFFFFFFF),
    diapasonPullNoteText: Color(0xFF15803D),
    diapasonPushNoteText: Color(0xFF991B1B),
    diapasonActivePullOnWhiteText: Color(0xFF15803D),
    diapasonActivePushOnWhiteText: Color(0xFF991B1B),
  );
  static const AppPalette dark = AppPalette(
    surface: Color(0xFF1E293B),
    surfaceMuted: Color(0xFF172334),
    surfaceSunken: Color(0xFF0F172A),
    border: Color(0xFF334155),
    borderSubtle: Color(0xFF293548),
    textPrimary: Color(0xFFF1F5F9),
    textSecondary: Color(0xFFCBD5E1),
    textMuted: Color(0xFF94A3B8),
    textFaint: Color(0xFF8B9BB2),
    shadow: Color(0xFF000000),
    tintBlue: Color(0xFF0B2A44),
    tintGreen: Color(0xFF0B2F26),
    tintAmber: Color(0xFF3A2A0B),
    tintRed: Color(0xFF3A1417),
    tintPurple: Color(0xFF2A1B3F),
    tintBlueBorder: Color(0xFF1E4B6E),
    tintGreenBorder: Color(0xFF17604E),
    tintAmberBorder: Color(0xFF6B4E12),
    tintRedBorder: Color(0xFF6E2A2A),
    tintPurpleBorder: Color(0xFF4C2E73),
    tintBlueText: Color(0xFF7DD3FC),
    tintGreenText: Color(0xFF6EE7B7),
    tintAmberText: Color(0xFFFCD34D),
    tintRedText: Color(0xFFFCA5A5),
    tintPurpleText: Color(0xFFD8B4FE),
    onSolidAccent: Color(0xFFFFFFFF),
    diapasonPullNoteText: Color(0xFF4ADE80),
    diapasonPushNoteText: Color(0xFFF87171),
    diapasonActivePullOnWhiteText: Color(0xFF15803D),
    diapasonActivePushOnWhiteText: Color(0xFF991B1B),
  );

  @override
  AppPalette copyWith({
    Color? surface,
    Color? surfaceMuted,
    Color? surfaceSunken,
    Color? border,
    Color? borderSubtle,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? textFaint,
    Color? shadow,
    Color? tintBlue,
    Color? tintGreen,
    Color? tintAmber,
    Color? tintRed,
    Color? tintPurple,
    Color? tintBlueBorder,
    Color? tintGreenBorder,
    Color? tintAmberBorder,
    Color? tintRedBorder,
    Color? tintPurpleBorder,
    Color? tintBlueText,
    Color? tintGreenText,
    Color? tintAmberText,
    Color? tintRedText,
    Color? tintPurpleText,
    Color? onSolidAccent,
    Color? diapasonPullNoteText,
    Color? diapasonPushNoteText,
    Color? diapasonActivePullOnWhiteText,
    Color? diapasonActivePushOnWhiteText,
  }) {
    return AppPalette(
      surface: surface ?? this.surface,
      surfaceMuted: surfaceMuted ?? this.surfaceMuted,
      surfaceSunken: surfaceSunken ?? this.surfaceSunken,
      border: border ?? this.border,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      textFaint: textFaint ?? this.textFaint,
      shadow: shadow ?? this.shadow,
      tintBlue: tintBlue ?? this.tintBlue,
      tintGreen: tintGreen ?? this.tintGreen,
      tintAmber: tintAmber ?? this.tintAmber,
      tintRed: tintRed ?? this.tintRed,
      tintPurple: tintPurple ?? this.tintPurple,
      tintBlueBorder: tintBlueBorder ?? this.tintBlueBorder,
      tintGreenBorder: tintGreenBorder ?? this.tintGreenBorder,
      tintAmberBorder: tintAmberBorder ?? this.tintAmberBorder,
      tintRedBorder: tintRedBorder ?? this.tintRedBorder,
      tintPurpleBorder: tintPurpleBorder ?? this.tintPurpleBorder,
      tintBlueText: tintBlueText ?? this.tintBlueText,
      tintGreenText: tintGreenText ?? this.tintGreenText,
      tintAmberText: tintAmberText ?? this.tintAmberText,
      tintRedText: tintRedText ?? this.tintRedText,
      tintPurpleText: tintPurpleText ?? this.tintPurpleText,
      onSolidAccent: onSolidAccent ?? this.onSolidAccent,
      diapasonPullNoteText: diapasonPullNoteText ?? this.diapasonPullNoteText,
      diapasonPushNoteText: diapasonPushNoteText ?? this.diapasonPushNoteText,
      diapasonActivePullOnWhiteText:
          diapasonActivePullOnWhiteText ?? this.diapasonActivePullOnWhiteText,
      diapasonActivePushOnWhiteText:
          diapasonActivePushOnWhiteText ?? this.diapasonActivePushOnWhiteText,
    );
  }

  @override
  AppPalette lerp(covariant ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t) ?? a;
    return AppPalette(
      surface: mix(surface, other.surface),
      surfaceMuted: mix(surfaceMuted, other.surfaceMuted),
      surfaceSunken: mix(surfaceSunken, other.surfaceSunken),
      border: mix(border, other.border),
      borderSubtle: mix(borderSubtle, other.borderSubtle),
      textPrimary: mix(textPrimary, other.textPrimary),
      textSecondary: mix(textSecondary, other.textSecondary),
      textMuted: mix(textMuted, other.textMuted),
      textFaint: mix(textFaint, other.textFaint),
      shadow: mix(shadow, other.shadow),
      tintBlue: mix(tintBlue, other.tintBlue),
      tintGreen: mix(tintGreen, other.tintGreen),
      tintAmber: mix(tintAmber, other.tintAmber),
      tintRed: mix(tintRed, other.tintRed),
      tintPurple: mix(tintPurple, other.tintPurple),
      tintBlueBorder: mix(tintBlueBorder, other.tintBlueBorder),
      tintGreenBorder: mix(tintGreenBorder, other.tintGreenBorder),
      tintAmberBorder: mix(tintAmberBorder, other.tintAmberBorder),
      tintRedBorder: mix(tintRedBorder, other.tintRedBorder),
      tintPurpleBorder: mix(tintPurpleBorder, other.tintPurpleBorder),
      tintBlueText: mix(tintBlueText, other.tintBlueText),
      tintGreenText: mix(tintGreenText, other.tintGreenText),
      tintAmberText: mix(tintAmberText, other.tintAmberText),
      tintRedText: mix(tintRedText, other.tintRedText),
      tintPurpleText: mix(tintPurpleText, other.tintPurpleText),
      onSolidAccent: mix(onSolidAccent, other.onSolidAccent),
      diapasonPullNoteText: mix(diapasonPullNoteText, other.diapasonPullNoteText),
      diapasonPushNoteText: mix(diapasonPushNoteText, other.diapasonPushNoteText),
      diapasonActivePullOnWhiteText: mix(
        diapasonActivePullOnWhiteText,
        other.diapasonActivePullOnWhiteText,
      ),
      diapasonActivePushOnWhiteText: mix(
        diapasonActivePushOnWhiteText,
        other.diapasonActivePushOnWhiteText,
      ),
    );
  }
}

/// Acceso directo a la paleta desde cualquier `BuildContext`.
extension AppPaletteContext on BuildContext {
  AppPalette get palette =>
      Theme.of(this).extension<AppPalette>() ?? AppPalette.light;
}
