import 'package:flutter/material.dart';
import '../home/home_tab.dart';
import '../dashboard/dashboard_tab.dart';
import '../more/more_tab.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;
  final ValueNotifier<int> tabIndex = ValueNotifier<int>(0);

  @override
  void dispose() {
    tabIndex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          HomeTab(tabIndex: tabIndex),
          DashboardTab(tabIndex: tabIndex),
          const MoreTab(),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _index,
        onTap: (i) {
          if (i == _index) return; // prevent re-trigger on same tab
          setState(() => _index = i);
          tabIndex.value = i; // notify tabs
        },
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Home'),
          BottomNavigationBarItem(icon: Icon(Icons.pie_chart), label: 'Dashboard'),
          BottomNavigationBarItem(icon: Icon(Icons.more_horiz), label: 'More'),
        ],
      ),
    );
  }
}