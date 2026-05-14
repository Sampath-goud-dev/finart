import 'package:flutter/material.dart';
import 'features/shell/app_shell.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_controller.dart';

void main() async{
  WidgetsFlutterBinding.ensureInitialized();

  runApp(const FinArtSmsApp());
}

class FinArtSmsApp extends StatelessWidget {
  const FinArtSmsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeController.mode,
      builder: (context, mode, _) {
        return MaterialApp(
          title: 'FinArt SMS Tracker',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: mode, // ✅ controlled from Settings
          home: const AppShell(),
        );
      },
    );
  }
}