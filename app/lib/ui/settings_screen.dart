import 'package:flutter/services.dart';
import 'package:grind_core/grind_core.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../util/format.dart';
import 'common.dart';
import 'import_screen.dart';
import 'notification_settings.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final now = c.todaySettings;
    final next = c.pendingSettings;
    final s = next ?? now;
    Future<void> change(RuleSettings to) => c.changeRules(to);

    return ListView(
      padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 640 ? 10 : 16),
      children: [
        Panel(
          title: 'Day and goal',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Changes here start tomorrow. Today and past days keep their rules.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              if (next != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'From tomorrow: goal ${hm(next.dailyGoalMinutes)}, day starts ${next.rolloverHour.toString().padLeft(2, '0')}:00.',
                    key: const Key('pending-settings'),
                  ),
                ),
              const SizedBox(height: 8),
              _Row(
                label: 'Daily goal',
                value: hm(s.dailyGoalMinutes),
                child: _Stepper(
                  onMinus: s.dailyGoalMinutes > 30
                      ? () => change(
                          s.copyWith(dailyGoalMinutes: s.dailyGoalMinutes - 30),
                        )
                      : null,
                  onPlus: s.dailyGoalMinutes < 16 * 60
                      ? () => change(
                          s.copyWith(dailyGoalMinutes: s.dailyGoalMinutes + 30),
                        )
                      : null,
                ),
              ),
              _Row(
                label: 'Day starts at',
                value: '${s.rolloverHour.toString().padLeft(2, '0')}:00',
                child: _Stepper(
                  onMinus: s.rolloverHour > 0
                      ? () =>
                            change(s.copyWith(rolloverHour: s.rolloverHour - 1))
                      : null,
                  onPlus: s.rolloverHour < 12
                      ? () =>
                            change(s.copyWith(rolloverHour: s.rolloverHour + 1))
                      : null,
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Cover short days from the balance automatically',
                ),
                subtitle: const Text(
                  'Off: ask me at rollover whether to cover or take the debt.',
                ),
                value: s.autoCoverShortDays,
                onChanged: (v) => change(s.copyWith(autoCoverShortDays: v)),
              ),
              SwitchListTile(
                key: const Key('rest-toggle'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Rest days'),
                subtitle: const Text(
                  'Planned weekdays that neither add to nor break the streak.',
                ),
                value: s.restDaysEnabled,
                onChanged: (v) => change(s.copyWith(restDaysEnabled: v)),
              ),
              if (s.restDaysEnabled)
                Wrap(
                  spacing: 6,
                  children: [
                    for (var w = 1; w <= 7; w++)
                      FilterChip(
                        label: Text(weekdayNames[w - 1]),
                        selected: s.restWeekdays.contains(w),
                        onSelected: (on) => change(
                          s.copyWith(
                            restWeekdays: on
                                ? {...s.restWeekdays, w}
                                : ({...s.restWeekdays}..remove(w)),
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Panel(
          title: 'Timer',
          child: _Row(
            label: 'Pause after no input for',
            value: '${c.data.appSettings.idleTimeoutMinutes} min',
            child: _Stepper(
              onMinus: c.data.appSettings.idleTimeoutMinutes > 1
                  ? () => c.setIdleTimeout(
                      c.data.appSettings.idleTimeoutMinutes - 1,
                    )
                  : null,
              onPlus: c.data.appSettings.idleTimeoutMinutes < 60
                  ? () => c.setIdleTimeout(
                      c.data.appSettings.idleTimeoutMinutes + 1,
                    )
                  : null,
            ),
          ),
        ),
        const SizedBox(height: 12),
        NotificationSettingsPanel(controller: c),
        const SizedBox(height: 12),
        Panel(
          title: 'Tasks JSON',
          child: Wrap(
            spacing: 8,
            children: [
              FilledButton.icon(
                key: const Key('open-import'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ImportScreen(controller: c),
                  ),
                ),
                icon: const Icon(Icons.download),
                label: const Text('Import'),
              ),
              OutlinedButton.icon(
                key: const Key('export'),
                onPressed: () => _export(context, c),
                icon: const Icon(Icons.copy),
                label: const Text('Copy export'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Panel(
          title: c.account == null ? 'About this data' : 'Account',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                c.account == null
                    ? 'Saved on this device only. First day: ${c.data.firstDay}.'
                    : 'Signed in as ${c.account!.email}. Synced between your '
                          'devices, and kept on this one for offline use. '
                          'First day: ${c.data.firstDay}.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              if (c.account != null) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  key: const Key('sign-out'),
                  onPressed: () async {
                    if (await confirm(
                      context,
                      'Sign out?',
                      'Your data stays in your account. Sign in again to '
                          'carry on.',
                      yes: 'Sign out',
                    )) {
                      await c.account!.signOut();
                    }
                  },
                  child: const Text('Sign out'),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _export(BuildContext context, AppController c) async {
    await Clipboard.setData(ClipboardData(text: c.exportJson()));
    if (context.mounted) {
      toast(context, 'Copied all tasks and the last 14 days.');
    }
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String value;
  final Widget child;
  const _Row({required this.label, required this.value, required this.child});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text(value, style: numStyle(context, size: 15)),
        const SizedBox(width: 8),
        child,
      ],
    ),
  );
}

class _Stepper extends StatelessWidget {
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;
  const _Stepper({this.onMinus, this.onPlus});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        onPressed: onMinus,
        icon: const Icon(Icons.remove),
        iconSize: 18,
      ),
      IconButton(onPressed: onPlus, icon: const Icon(Icons.add), iconSize: 18),
    ],
  );
}
