import 'package:grind_core/grind_core.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../data/models.dart';
import '../util/format.dart';
import 'common.dart';

class TodayScreen extends StatelessWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final l = c.ledger;
    final today = l.todayRecord!;
    final narrow = MediaQuery.sizeOf(context).width < 640;
    const gap = SizedBox(width: 12, height: 12);
    final timer = _TimerPanel(controller: c);
    final progress = _ProgressPanel(record: today, ledger: l);
    final streak = _StreakPanel(ledger: l);
    final balance = _BalancePanel(controller: c);
    final debt = l.debt == null ? null : _DebtPanel(debt: l.debt!, ledger: l);
    return ListView(
      padding: EdgeInsets.all(narrow ? 10 : 16),
      children: [
        if (l.awaitingChoice != null) ...[
          _CoverChoiceBanner(day: l.awaitingChoice!),
          gap,
        ],
        if (narrow) ...[
          // One column on a phone, the timer first.
          timer,
          gap,
          progress,
          gap,
          if (debt != null) ...[debt, gap],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: streak),
              gap,
              Expanded(child: balance),
            ],
          ),
        ] else ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: timer),
              gap,
              Expanded(flex: 2, child: progress),
            ],
          ),
          gap,
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: streak),
              gap,
              Expanded(child: balance),
              if (debt != null) ...[gap, Expanded(child: debt)],
            ],
          ),
        ],
        gap,
        _NextTaskPanel(task: c.nextUp, controller: c),
        gap,
        _SessionsPanel(controller: c, day: l.today),
      ],
    );
  }
}

class _TimerPanel extends StatelessWidget {
  final AppController controller;
  const _TimerPanel({required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final scheme = Theme.of(context).colorScheme;
    final task = c.taskById(c.selectedTaskId);
    return Panel(
      title: 'Timer',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            clock(c.runElapsed),
            key: const Key('timer-display'),
            style: numStyle(
              context,
              size: 56,
              weight: FontWeight.w500,
              color: c.running ? scheme.primary : scheme.onSurface,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            c.timer == null
                ? 'Stopped'
                : c.running
                ? 'Running${where(c)} since ${hhmm(c.timer!.segmentStart!)}'
                : c.idlePrompt != null
                ? 'Paused: no input for ${c.data.appSettings.idleTimeoutMinutes} min'
                : 'Paused${where(c)}',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!c.running)
                FilledButton.icon(
                  key: const Key('start'),
                  onPressed: c.idlePrompt != null
                      ? null
                      : () => startHere(context, c),
                  icon: const Icon(Icons.play_arrow),
                  label: Text(c.timer == null ? 'Start' : 'Resume'),
                )
              else
                FilledButton.tonalIcon(
                  key: const Key('pause'),
                  onPressed: c.pause,
                  icon: const Icon(Icons.pause),
                  label: const Text('Pause'),
                ),
              OutlinedButton.icon(
                key: const Key('stop'),
                onPressed: c.timer == null ? null : c.stop,
                icon: const Icon(Icons.stop),
                label: const Text('Stop'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _TaskPicker(controller: c, current: task),
        ],
      ),
    );
  }
}

/// " on the laptop", when the timer belongs to another device.
String where(AppController c) =>
    c.timerElsewhere ? ' on the ${c.timer!.device}' : '';

/// Starts the timer, asking first when it is running on another device.
Future<void> startHere(BuildContext context, AppController c) async {
  final other = await c.start();
  if (other == null || !context.mounted) return;
  final move = await confirm(
    context,
    'Move the timer here?',
    'The timer is running on the $other. Moving it ends that part now, '
        'and the timer carries on here.',
    yes: 'Move here',
  );
  if (move) await c.moveTimerHere();
}

class _TaskPicker extends StatelessWidget {
  final AppController controller;
  final TaskItem? current;
  const _TaskPicker({required this.controller, required this.current});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final open = c.orderedTasks
        .where((t) => t.status != TaskStatus.done)
        .toList();
    final value = open.any((t) => t.id == current?.id) ? current!.id : null;
    return DropdownButtonFormField<String?>(
      key: const Key('task-picker'),
      initialValue: value,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Working on',
        border: OutlineInputBorder(),
        isDense: true,
      ),
      items: [
        const DropdownMenuItem<String?>(value: null, child: Text('No task')),
        for (final t in open)
          DropdownMenuItem<String?>(
            value: t.id,
            child: AutoDirText(t.title, maxLines: 1),
          ),
      ],
      onChanged: c.setTimerTask,
    );
  }
}

class _ProgressPanel extends StatelessWidget {
  final DayRecord record;
  final Ledger ledger;
  const _ProgressPanel({required this.record, required this.ledger});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final r = record;
    final isOff = r.state == DayState.bought || r.state == DayState.rest;
    final target = r.requiredMinutes;
    final value = isOff || target == 0
        ? 1.0
        : (r.workedMinutes / target).clamp(0.0, 1.0);
    return Panel(
      title: 'Today',
      child: Row(
        children: [
          SizedBox(
            width: 110,
            height: 110,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CircularProgressIndicator(
                  value: value,
                  strokeWidth: 9,
                  backgroundColor: scheme.outlineVariant,
                  color: r.reached ? scheme.tertiary : scheme.primary,
                ),
                Center(
                  child: Text(
                    isOff ? '-' : '${(value * 100).round()}%',
                    style: numStyle(context, size: 20),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hm(r.workedMinutes),
                  key: const Key('today-worked'),
                  style: numStyle(context, size: 26),
                ),
                if (r.state == DayState.bought)
                  const Text('Day off. Any work goes back into the balance.')
                else if (r.state == DayState.rest)
                  const Text('Rest day.')
                else ...[
                  Text(
                    'of ${hm(target)}${r.debtOwedMinutes > 0 ? ' (goal ${hm(r.goalMinutes)} + debt ${hm(r.debtOwedMinutes)})' : ''}',
                  ),
                  Text(
                    r.reached
                        ? 'Done for today.'
                        : '${hm(r.remainingMinutes)} left',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ],
                if (r.manualMinutes > 0)
                  Text(
                    '+ ${hm(r.manualMinutes)} manual, not counted',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                Text(
                  'Day ends ${hhmm(r.end)}',
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StreakPanel extends StatelessWidget {
  final Ledger ledger;
  const _StreakPanel({required this.ledger});

  @override
  Widget build(BuildContext context) => Panel(
    title: 'Streak',
    // Wraps "best" onto its own line when the panel is narrow.
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.end,
      spacing: 8,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              '${ledger.currentStreak}',
              key: const Key('streak'),
              style: numStyle(
                context,
                size: 40,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            const SizedBox(width: 8),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(ledger.currentStreak == 1 ? 'day' : 'days'),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text('best ${ledger.bestStreak}', style: numStyle(context)),
        ),
      ],
    ),
  );
}

class _BalancePanel extends StatelessWidget {
  final AppController controller;
  const _BalancePanel({required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final l = c.ledger;
    final scheme = Theme.of(context).colorScheme;
    final canBuyAny = l.balanceMinutes >= c.todaySettings.dailyGoalMinutes;
    final upcoming = c.upcomingPurchases;
    return Panel(
      title: 'Net balance',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hmSigned(l.balanceMinutes),
            key: const Key('balance'),
            style: numStyle(
              context,
              size: 30,
              color: l.balanceMinutes < 0 ? scheme.error : scheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            key: const Key('buy'),
            onPressed: canBuyAny ? () => _buy(context, c) : null,
            child: const Text('Buy a day off'),
          ),
          for (final p in upcoming)
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Day off ${dayLabel(p.day)}',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
                if (l.canCancel(p))
                  TextButton(
                    onPressed: () => c.cancelPurchase(p),
                    child: const Text('Cancel'),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _buy(BuildContext context, AppController c) async {
    final today = c.ledger.today;
    final picked = await showDatePicker(
      context: context,
      helpText: 'Which day off?',
      initialDate: DateTime(today.year, today.month, today.day),
      firstDate: DateTime(today.year, today.month, today.day),
      lastDate: DateTime(
        today.year,
        today.month,
        today.day,
      ).add(const Duration(days: 365)),
    );
    if (picked == null || !context.mounted) return;
    final day = Day(picked.year, picked.month, picked.day);
    final check = c.ledger.checkBuy(day);
    if (!check.allowed) {
      toast(context, buyRefusalText(check.refusal!));
      return;
    }
    final ok = await confirm(
      context,
      'Buy ${dayLabel(day)} off?',
      'This takes ${hm(check.costMinutes)} from your balance now '
          '(${hmSigned(check.balanceMinutes)} to ${hmSigned(check.balanceMinutes - check.costMinutes)}). '
          'The streak keeps going. You can cancel until the day starts.',
      yes: 'Buy',
    );
    if (!ok) return;
    final err = await c.buyDayOff(day);
    if (err != null && context.mounted) toast(context, err);
  }
}

class _DebtPanel extends StatelessWidget {
  final DebtStatus debt;
  final Ledger ledger;
  const _DebtPanel({required this.debt, required this.ledger});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Panel(
      title: 'Debt',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${hm(debt.owedMinutes)} owed',
            key: const Key('debt'),
            style: numStyle(context, size: 22, color: scheme.error),
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: debt.owedMinutes == 0
                ? 0
                : debt.paidMinutes / debt.owedMinutes,
            color: scheme.primary,
            backgroundColor: scheme.outlineVariant,
          ),
          const SizedBox(height: 6),
          Text(
            '${hm(debt.paidMinutes)} paid. Due ${dayLabel(debt.dueDay) == dayLabel(ledger.today) ? 'by ${hhmm(debt.deadline)}' : '${dayLabel(debt.dueDay)}, ${hhmm(debt.deadline)} next day'}.',
          ),
          Text(
            'From ${dayLabel(debt.fromDay)}. Work past the goal pays it.',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _CoverChoiceBanner extends StatelessWidget {
  final Day day;
  const _CoverChoiceBanner({required this.day});

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final r = c.ledger.recordFor(day)!;
    return Panel(
      title: 'Yesterday ended short',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${dayLabel(day)} ended ${hm(r.goalMinutes - r.workedMinutes)} short. '
            'Cover it from the balance, or take it as debt for today? '
            'If you don\'t pick by the end of today, it is covered.',
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(
                onPressed: () => c.chooseCover(day, CoverChoice.cover),
                child: const Text('Cover from balance'),
              ),
              OutlinedButton(
                onPressed: () => c.chooseCover(day, CoverChoice.debt),
                child: const Text('Take the debt'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NextTaskPanel extends StatelessWidget {
  final TaskItem? task;
  final AppController controller;
  const _NextTaskPanel({required this.task, required this.controller});

  @override
  Widget build(BuildContext context) {
    final t = task;
    final scheme = Theme.of(context).colorScheme;
    return Panel(
      title: 'Next up',
      child: t == null
          ? const Text('No tasks to do. Add some or import a batch.')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AutoDirText(
                  t.title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (t.doneWhen.isNotEmpty)
                  AutoDirText(
                    'Done when: ${t.doneWhen}',
                    directionFrom: t.doneWhen,
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                Text(
                  '${hours(controller.minutesOnTask(t.id) / 60)}${t.estimateHours != null ? ' / ${hours(t.estimateHours!)}' : ''} h'
                  '${t.plannedDate != null ? '   planned ${dayLabel(t.plannedDate!)}' : ''}',
                  style: numStyle(context, size: 13),
                ),
              ],
            ),
    );
  }
}

class _SessionsPanel extends StatelessWidget {
  final AppController controller;
  final Day day;
  const _SessionsPanel({required this.controller, required this.day});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final scheme = Theme.of(context).colorScheme;
    final list = c.sessionsOn(day);
    final narrow = MediaQuery.sizeOf(context).width < 640;
    return Panel(
      title: "Today's sessions",
      trailing: TextButton.icon(
        key: const Key('add-manual'),
        onPressed: () => _addManual(context, c),
        icon: const Icon(Icons.add, size: 16),
        label: const Text('Add forgotten time'),
      ),
      child: list.isEmpty
          ? const Text('Nothing yet.')
          : Column(
              children: [
                for (final s in list)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        SizedBox(
                          width: narrow ? 104 : 120,
                          child: Text(
                            '${hhmm(s.start)} - ${s.end == null ? 'now' : hhmm(s.end!)}',
                            style: numStyle(context, size: 13),
                          ),
                        ),
                        SizedBox(
                          width: narrow ? 58 : 70,
                          child: Text(
                            hm(
                              (s.end ?? c.clock())
                                  .difference(s.start)
                                  .inMinutes,
                            ),
                            style: numStyle(
                              context,
                              size: 13,
                              color: s.manual ? scheme.onSurfaceVariant : null,
                            ),
                          ),
                        ),
                        Expanded(
                          child: AutoDirText(
                            c.taskById(s.taskId)?.title ?? '',
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 13,
                              fontStyle: s.manual ? FontStyle.italic : null,
                            ),
                          ),
                        ),
                        if (s.manual)
                          _tag(
                            context,
                            narrow ? 'manual' : 'manual, not counted',
                          ),
                        if (s.idleKept) _tag(context, 'idle kept'),
                        if (s.manual)
                          IconButton(
                            tooltip: 'Delete this manual entry',
                            iconSize: 16,
                            onPressed: () => c.deleteManual(s.id),
                            icon: const Icon(Icons.close),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _tag(BuildContext context, String text) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outline),
        borderRadius: BorderRadius.circular(2),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
      ),
    );
  }

  Future<void> _addManual(BuildContext context, AppController c) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _ManualDialog(controller: c),
    );
  }
}

class _ManualDialog extends StatefulWidget {
  final AppController controller;
  const _ManualDialog({required this.controller});

  @override
  State<_ManualDialog> createState() => _ManualDialogState();
}

class _ManualDialogState extends State<_ManualDialog> {
  late DateTime _date;
  TimeOfDay _from = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay _to = const TimeOfDay(hour: 10, minute: 0);
  String? _taskId;
  String? _error;

  @override
  void initState() {
    super.initState();
    final now = widget.controller.clock();
    _date = DateTime(now.year, now.month, now.day);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    String t(TimeOfDay x) =>
        '${x.hour.toString().padLeft(2, '0')}:${x.minute.toString().padLeft(2, '0')}';
    return AlertDialog(
      title: const Text('Add forgotten time'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Marked as manual. It shows in your day but does not count for the streak or the balance.',
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: context,
                      initialDate: _date,
                      firstDate: DateTime(2020),
                      lastDate: c.clock(),
                    );
                    if (d != null) setState(() => _date = d);
                  },
                  child: Text(
                    '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}',
                  ),
                ),
                OutlinedButton(
                  onPressed: () async {
                    final x = await showTimePicker(
                      context: context,
                      initialTime: _from,
                    );
                    if (x != null) setState(() => _from = x);
                  },
                  child: Text('from ${t(_from)}'),
                ),
                OutlinedButton(
                  onPressed: () async {
                    final x = await showTimePicker(
                      context: context,
                      initialTime: _to,
                    );
                    if (x != null) setState(() => _to = x);
                  },
                  child: Text('to ${t(_to)}'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              initialValue: _taskId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Task',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('No task'),
                ),
                for (final x in c.orderedTasks)
                  DropdownMenuItem<String?>(
                    value: x.id,
                    child: AutoDirText(x.title, maxLines: 1),
                  ),
              ],
              onChanged: (v) => setState(() => _taskId = v),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () async {
            final start = DateTime(
              _date.year,
              _date.month,
              _date.day,
              _from.hour,
              _from.minute,
            );
            var end = DateTime(
              _date.year,
              _date.month,
              _date.day,
              _to.hour,
              _to.minute,
            );
            if (!end.isAfter(start)) {
              end = end.add(const Duration(days: 1)); // past midnight
            }
            final err = await c.addManual(start, end, taskId: _taskId);
            if (!context.mounted) return;
            if (err != null) {
              setState(() => _error = err);
            } else {
              Navigator.pop(context);
            }
          },
          child: const Text('Add'),
        ),
      ],
    );
  }
}
