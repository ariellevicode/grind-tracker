import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../data/models.dart';
import '../platform/tray.dart';
import 'common.dart';

String clockText(int minuteOfDay) =>
    '${(minuteOfDay ~/ 60).toString().padLeft(2, '0')}:'
    '${(minuteOfDay % 60).toString().padLeft(2, '0')}';

/// Notification times and quiet hours (spec section 5), synced between
/// devices, plus the laptop-only "Start with Windows" switch.
class NotificationSettingsPanel extends StatelessWidget {
  final AppController controller;
  const NotificationSettingsPanel({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final s = c.data.appSettings;
    Future<void> set(void Function(AppSettings s) change) =>
        c.updateAppSettings(change);

    Future<int?> pick(int current) async {
      final t = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        ),
      );
      return t == null ? null : t.hour * 60 + t.minute;
    }

    Widget timeRow(
      String label,
      int value,
      void Function(int v) apply, {
      Key? key,
    }) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(child: Text(label)),
            TextButton(
              key: key,
              onPressed: s.notificationsOn
                  ? () async {
                      final v = await pick(value);
                      if (v != null) await set((s) => apply(v));
                    }
                  : null,
              child: Text(clockText(value), style: numStyle(context, size: 15)),
            ),
          ],
        ),
      );
    }

    final checks = [...s.progressChecksAt]..sort();
    return Panel(
      title: 'Notifications',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            key: const Key('notifications-on'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Notifications on this account'),
            subtitle: const Text(
              'Each device reminds you from the synced data. None on rest '
              'days or days off, and none once the goal is reached.',
            ),
            value: s.notificationsOn,
            onChanged: (v) => set((s) => s.notificationsOn = v),
          ),
          timeRow(
            'Start nudge, if the timer hasn\'t started',
            s.startNudgeAt,
            (v) => s.startNudgeAt = v,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                const Expanded(child: Text('Progress checks')),
                Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final t in checks)
                      InputChip(
                        label: Text(clockText(t)),
                        onPressed: s.notificationsOn
                            ? () async {
                                final v = await pick(t);
                                if (v != null) {
                                  await set((s) {
                                    s.progressChecksAt.remove(t);
                                    if (!s.progressChecksAt.contains(v)) {
                                      s.progressChecksAt.add(v);
                                    }
                                  });
                                }
                              }
                            : null,
                        onDeleted: s.notificationsOn
                            ? () => set((s) => s.progressChecksAt.remove(t))
                            : null,
                      ),
                    if (checks.length < 6)
                      IconButton(
                        tooltip: 'Add a progress check',
                        onPressed: s.notificationsOn
                            ? () async {
                                final v = await pick(18 * 60);
                                if (v != null &&
                                    !s.progressChecksAt.contains(v)) {
                                  await set((s) => s.progressChecksAt.add(v));
                                }
                              }
                            : null,
                        icon: const Icon(Icons.add),
                        iconSize: 18,
                      ),
                  ],
                ),
              ],
            ),
          ),
          timeRow('Streak at risk warning', s.dangerAt, (v) => s.dangerAt = v),
          timeRow(
            'Debt reminder, on a day you owe time',
            s.debtMorningAt,
            (v) => s.debtMorningAt = v,
          ),
          timeRow('Quiet from', s.quietStart, (v) => s.quietStart = v),
          timeRow('Quiet until', s.quietEnd, (v) => s.quietEnd = v),
          if (TrayBridge.supported) const _StartWithWindows(),
        ],
      ),
    );
  }
}

class _StartWithWindows extends StatefulWidget {
  const _StartWithWindows();

  @override
  State<_StartWithWindows> createState() => _StartWithWindowsState();
}

class _StartWithWindowsState extends State<_StartWithWindows> {
  bool? _on;

  @override
  void initState() {
    super.initState();
    TrayBridge.autoStart().then((v) {
      if (mounted) setState(() => _on = v);
    });
  }

  @override
  Widget build(BuildContext context) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: const Text('Start with Windows'),
    subtitle: const Text('Opens in the tray when you sign in to this laptop.'),
    value: _on ?? false,
    onChanged: _on == null
        ? null
        : (v) async {
            final ok = await TrayBridge.setAutoStart(v);
            if (mounted) setState(() => _on = ok ? v : _on);
          },
  );
}
