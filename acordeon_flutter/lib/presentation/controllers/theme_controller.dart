import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/storage/ui_preferences_store.dart';

/// Modo de tema de la aplicación, persistido en las preferencias de UI.
class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    return _parse(loadThemeMode()) ?? ThemeMode.light;
  }

  static ThemeMode? _parse(String? value) {
    switch (value) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      case 'system':
        return ThemeMode.system;
      default:
        return null;
    }
  }

  static String _serialize(ThemeMode mode) => switch (mode) {
    ThemeMode.light => 'light',
    ThemeMode.dark => 'dark',
    ThemeMode.system => 'system',
  };

  void setMode(ThemeMode mode) {
    if (state == mode) return;
    state = mode;
    saveThemeMode(_serialize(mode));
  }

  /// Alterna entre claro y oscuro. Si está en `system`, resuelve el opuesto
  /// al brillo efectivo para que el botón siempre produzca un cambio visible.
  void toggle(Brightness currentBrightness) {
    final next = currentBrightness == Brightness.dark
        ? ThemeMode.light
        : ThemeMode.dark;
    setMode(next);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(() {
  return ThemeModeNotifier();
});
