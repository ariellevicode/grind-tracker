import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../util/format.dart';
import 'common.dart';
import 'settings_screen.dart';
import 'tasks_screen.dart';
import 'today_screen.dart';

class GrindApp extends StatelessWidget {
  final AppController controller;
  const GrindApp({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    // A plain, neutral dark theme for now; the real themes come in phase 5.
    final scheme =
        ColorScheme.fromSeed(
          seedColor: const Color(0xFFFFB000),
          brightness: Brightness.dark,
          dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
        ).copyWith(
          primary: const Color(0xFFFFB000),
          onPrimary: Colors.black,
          tertiary: const Color(0xFF6FCF7F),
        );
    return AppScope(
      controller: controller,
      child: MaterialApp(
        title: 'Grind Tracker',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: scheme,
          visualDensity: VisualDensity.compact,
        ),
        home: const HomeShell(),
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  bool _promptOpen = false;

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    if (c.showIdlePrompt && !_promptOpen) {
      _promptOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _askIdle(c));
    }
    final today = c.ledger.todayRecord!;
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: _tab,
            onDestinationSelected: (i) => setState(() => _tab = i),
            labelType: NavigationRailLabelType.all,
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                children: [
                  Text(
                    hm(today.workedMinutes),
                    style: numStyle(context, size: 13),
                  ),
                  Text(
                    'streak ${c.ledger.currentStreak}',
                    style: numStyle(context, size: 11),
                  ),
                ],
              ),
            ),
            destinations: const [
              NavigationRailDestination(
                icon: Icon(Icons.timer_outlined),
                label: Text('Today'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.checklist),
                label: Text('Tasks'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.tune),
                label: Text('Settings'),
              ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: switch (_tab) {
              0 => const TodayScreen(),
              1 => const TasksScreen(),
              _ => const SettingsScreen(),
            },
          ),
        ],
      ),
    );
  }

  Future<void> _askIdle(AppController c) async {
    final p = c.idlePrompt!;
    final away = p.returnedAt!.difference(p.idleStart);
    final keep = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (d) => AlertDialog(
        title: const Text('Were you working?'),
        content: Text(
          'No keyboard or mouse input from ${hhmm(p.idleStart)} to ${hhmm(p.returnedAt!)} '
          '(${hm(away.inMinutes)}). The timer paused at ${hhmm(p.idleStart)}.\n\n'
          'Keep: the time is added (marked as idle in stats) and the timer carries on.\n'
          'Discard: the time is dropped and the timer stays paused.',
        ),
        actions: [
          TextButton(
            key: const Key('idle-discard'),
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Discard'),
          ),
          FilledButton(
            key: const Key('idle-keep'),
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Keep'),
          ),
        ],
      ),
    );
    await c.answerIdle(keep: keep ?? false);
    _promptOpen = false;
  }
}
