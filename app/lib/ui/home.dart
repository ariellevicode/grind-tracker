import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';

import '../notify/local_notifications.dart';
import '../notify/notifier.dart';
import '../platform/home_widget.dart';
import '../platform/tray.dart';
import '../util/format.dart';
import 'common.dart';
import 'settings_screen.dart';
import 'tasks_screen.dart';
import 'today_screen.dart';

/// A plain, neutral dark theme for now; the real themes come in phase 5.
ThemeData appTheme() {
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
  return ThemeData(colorScheme: scheme, visualDensity: VisualDensity.compact);
}

/// Turns on the tray icon, the phone widget and notifications. main() sets
/// it; tests leave it off so they don't talk to the operating system.
bool platformHooks = false;

class GrindApp extends StatelessWidget {
  final AppController controller;
  const GrindApp({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return AppScope(
      controller: controller,
      child: MaterialApp(
        title: 'Grind Tracker',
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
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
  HomeWidgetBridge? _widget;
  TrayBridge? _tray;
  Notifier? _notifier;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final c = AppScope.of(context);
    if (platformHooks && _widget?.controller != c) {
      _stopPlatform();
      _widget = HomeWidgetBridge(c, onOpenTimer: _openTimer)..start();
      _tray = TrayBridge(c, onToggle: () => _toggle(c))..start();
      if (Platform.isAndroid || Platform.isWindows) {
        final local = LocalNotifications();
        local
            .init((action) => _onNotification(c, action))
            .then((launch) {
              if (launch != null) _onNotification(c, launch.actionId);
            })
            .catchError((_) {});
        _notifier = Notifier(c, local, timerNotifications: Platform.isAndroid)
          ..start();
      }
    }
  }

  void _stopPlatform() {
    _widget?.stop();
    _tray?.stop();
    _notifier?.stop();
  }

  @override
  void dispose() {
    _stopPlatform();
    super.dispose();
  }

  /// Tray click: start or pause the timer.
  Future<void> _toggle(AppController c) async {
    if (c.running) {
      await c.pause();
    } else {
      await c.start();
    }
  }

  void _onNotification(AppController c, String? action) {
    if (action == 'pause') {
      c.pause();
    } else if (action != 'keep') {
      _openTimer();
    }
  }

  /// The home-screen widget was tapped: show the timer.
  void _openTimer() {
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    setState(() => _tab = 0);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    if (c.showIdlePrompt && !_promptOpen) {
      _promptOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _askIdle(c));
    }
    final today = c.ledger.todayRecord!;
    final page = switch (_tab) {
      0 => const TodayScreen(),
      1 => const TasksScreen(),
      _ => const SettingsScreen(),
    };
    final body = Column(
      children: [
        if (c.syncError != null) _SyncBanner(text: c.syncError!),
        Expanded(child: page),
      ],
    );
    // Phones get a bottom bar; wider windows a side rail.
    if (MediaQuery.sizeOf(context).width < 640) {
      return Scaffold(
        body: SafeArea(child: body),
        bottomNavigationBar: NavigationBar(
          key: const Key('bottom-nav'),
          height: 64,
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.timer_outlined),
              label: 'Today',
            ),
            NavigationDestination(icon: Icon(Icons.checklist), label: 'Tasks'),
            NavigationDestination(icon: Icon(Icons.tune), label: 'Settings'),
          ],
        ),
      );
    }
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
          Expanded(child: body),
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

class _SyncBanner extends StatelessWidget {
  final String text;
  const _SyncBanner({required this.text});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(Icons.cloud_off, size: 18, color: scheme.onErrorContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: scheme.onErrorContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
