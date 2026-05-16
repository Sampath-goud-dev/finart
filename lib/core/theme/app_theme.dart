import 'package:flutter/material.dart';

class AppTheme {
  static const Color seed = Colors.indigo;

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.light,
    );

    return _baseTheme(scheme);
  }

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.dark,
    );

    return _baseTheme(scheme);
  }

  static ThemeData _baseTheme(ColorScheme scheme) {
    // Material 3 provides "surfaceContainer*" tones that work great for cards in dark mode.
    final cardBg = scheme.brightness == Brightness.dark
        ? scheme.surfaceContainerHigh
        : scheme.surfaceContainerLow;

    final navBg = scheme.brightness == Brightness.dark
        ? scheme.surfaceContainer
        : scheme.surface;

    final selected = scheme.primary;
    final unselected = scheme.onSurface.withOpacity(0.65);

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,

      // Keep background consistent
      scaffoldBackgroundColor: scheme.surface,

      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
      ),

      // ✅ Cards visible in both light & dark
      cardTheme: CardThemeData(
        color: cardBg,
        surfaceTintColor: Colors.transparent, // prevents weird tinting in dark mode
        elevation: scheme.brightness == Brightness.dark ? 0 : 1,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),

      // ✅ Bottom nav highlight visible
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: navBg,
        selectedItemColor: selected,
        unselectedItemColor: unselected,
        selectedIconTheme: IconThemeData(color: selected),
        unselectedIconTheme: IconThemeData(color: unselected),
        showUnselectedLabels: true,
        type: BottomNavigationBarType.fixed,
      ),

      // ✅ Tab highlight visible (Dashboard tabs)
      tabBarTheme: TabBarThemeData(
        labelColor: selected,
        unselectedLabelColor: unselected,
        indicator: UnderlineTabIndicator(
          borderSide: BorderSide(width: 3, color: selected),
        ),
      ),

      // Optional: better divider color in dark mode
      dividerTheme: DividerThemeData(
        color: scheme.onSurface.withOpacity(0.12),
      ),
    );
  }
}