import 'package:flutter/material.dart';

/// Holds the current theme mode for the whole app.
class ThemeController {
  ThemeController._();

  static final ValueNotifier<ThemeMode> mode =
  ValueNotifier<ThemeMode>(ThemeMode.dark);

  static void setDark(bool isDark) {
    mode.value = isDark ? ThemeMode.dark : ThemeMode.light;
  }

  static bool get isDark => mode.value == ThemeMode.dark;
}