import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'app_palette.dart';

/// Construye los [ThemeData] claro y oscuro de la aplicación.
///
/// Ambos temas comparten el mismo esquema de color semántico (azul cian de
/// marca, verde para "abre", rojo para "cierra") y sólo cambian las
/// superficies, bordes y textos, expuestos a los widgets mediante
/// [AppPalette].
class AppTheme {
  const AppTheme._();

  static const Color seed = Color(0xFF0284C7);

  static ThemeData get light => _build(
    brightness: Brightness.light,
    palette: AppPalette.light,
    colorScheme: ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.light,
      primary: seed,
      surface: const Color(0xFFF1F5F9),
    ),
  );

  static ThemeData get dark => _build(
    brightness: Brightness.dark,
    palette: AppPalette.dark,
    colorScheme: ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.dark,
      primary: const Color(0xFF38BDF8),
      surface: AppPalette.dark.surfaceSunken,
    ),
  );

  static ThemeData _build({
    required Brightness brightness,
    required AppPalette palette,
    required ColorScheme colorScheme,
  }) {
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: palette.surfaceSunken,
    );

    return base.copyWith(
      colorScheme: colorScheme.copyWith(onSurface: palette.textPrimary),
      textTheme: GoogleFonts.interTextTheme(base.textTheme).apply(
        bodyColor: palette.textPrimary,
        displayColor: palette.textPrimary,
      ),
      extensions: <ThemeExtension<dynamic>>[palette],
      dialogTheme: DialogThemeData(backgroundColor: palette.surface),
      dividerColor: palette.borderSubtle,
      dividerTheme: DividerThemeData(color: palette.borderSubtle),
      canvasColor: palette.surface,
      cardColor: palette.surface,
      dropdownMenuTheme: DropdownMenuThemeData(
        textStyle: TextStyle(color: palette.textPrimary),
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(palette.surface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: palette.textPrimary,
        contentTextStyle: TextStyle(color: palette.surface),
        behavior: SnackBarBehavior.floating,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: palette.textPrimary,
          borderRadius: BorderRadius.circular(6),
        ),
        textStyle: TextStyle(color: palette.surface, fontSize: 11),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.surfaceMuted,
        hintStyle: TextStyle(color: palette.textFaint),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: BorderSide(color: palette.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: BorderSide(color: palette.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.4),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: palette.surface,
        textStyle: TextStyle(color: palette.textPrimary),
      ),
      listTileTheme: ListTileThemeData(
        textColor: palette.textPrimary,
        iconColor: palette.textMuted,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: colorScheme.primary,
        selectionColor: colorScheme.primary.withValues(alpha: 0.30),
        selectionHandleColor: colorScheme.primary,
      ),
    );
  }
}
