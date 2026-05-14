import 'package:flutter/material.dart';
import '../../core/theme/theme_controller.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ValueListenableBuilder(
              valueListenable: ThemeController.mode,
              builder: (_, mode, __) {
                final isDark = mode == ThemeMode.dark;

                return SwitchListTile(
                  title: const Text('Dark mode'),
                  value: isDark,
                  onChanged: (v) => ThemeController.setDark(v),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}