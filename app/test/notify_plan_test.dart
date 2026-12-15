import 'package:flutter_test/flutter_test.dart';
import 'package:grind_core/grind_core.dart';
import 'package:grind_tracker/data/models.dart';
import 'package:grind_tracker/notify/plan.dart';

Ledger ledgerAt(
  DateTime now, {
  List<Session> sessions = const [],
  RuleSettings settings = const RuleSettings(),
}) => Ledger(
  firstDay: Day(2026, 12, 1),
  now: now,
  settings: SettingsHistory.single(settings),
  // Dec 1 is a full day, so no debt unless a test says so.
  sessions: [work(DateTime(2026, 12, 1, 9), 360), ...sessions],
);

Session work(DateTime start, int minutes) => Session(
  id: 's${start.millisecondsSinceEpoch}',
  start: start,
  end: start.add(Duration(minutes: minutes)),
);

List<PlannedNotification> today(List<PlannedNotification> all, DateTime now) =>
    all.where((n) => n.at.day == now.day).toList();

void main() {
  test('a fresh morning: start nudge, two progress checks, danger', () {
    final now = DateTime(2026, 12, 2, 9);
    final plan = planNotifications(
      ledger: ledgerAt(now),
      settings: AppSettings(),
      now: now,
      running: false,
    );
    final t = today(plan, now);
    expect(t.map((n) => n.kind), ['start', 'progress', 'progress', 'danger']);
    expect(t[0].at, DateTime(2026, 12, 2, 10));
    expect(t[1].body, '0m done, 6h left.');
    expect(t[3].body, 'Streak of 1 at risk. 6h left.');
    // Tomorrow is planned too, as a best guess.
    expect(plan.where((n) => n.at.day == 3).map((n) => n.kind), [
      'start',
      'progress',
      'progress',
      'danger',
    ]);
  });

  test('a running timer counts toward later checks', () {
    final now = DateTime(2026, 12, 2, 13);
    final plan = today(
      planNotifications(
        ledger: ledgerAt(now, sessions: [work(DateTime(2026, 12, 2, 9), 240)]),
        settings: AppSettings(),
        now: now,
        running: true,
      ),
      now,
    );
    // 4h done at 13:00; running, the goal is reached at 15:00.
    expect(plan, isEmpty);
  });

  test('stopped: the checks say what is left', () {
    final now = DateTime(2026, 12, 2, 13);
    final plan = today(
      planNotifications(
        ledger: ledgerAt(now, sessions: [work(DateTime(2026, 12, 2, 9), 190)]),
        settings: AppSettings(),
        now: now,
        running: false,
      ),
      now,
    );
    expect(plan.map((n) => n.body), [
      '3h 10m done, 2h 50m left.',
      '3h 10m done, 2h 50m left.',
      'Streak of 1 at risk. 2h 50m left.',
    ]);
  });

  test('nothing once the goal is reached', () {
    final now = DateTime(2026, 12, 2, 17);
    final plan = planNotifications(
      ledger: ledgerAt(now, sessions: [work(DateTime(2026, 12, 2, 9), 360)]),
      settings: AppSettings(),
      now: now,
      running: false,
    );
    expect(today(plan, now), isEmpty);
  });

  test('quiet hours and the off switch', () {
    final now = DateTime(2026, 12, 2, 9);
    final l = ledgerAt(now);
    final quiet = AppSettings(quietStart: 21 * 60, quietEnd: 8 * 60);
    expect(
      today(
        planNotifications(ledger: l, settings: quiet, now: now, running: false),
        now,
      ).map((n) => n.kind),
      ['start', 'progress', 'progress'],
    );
    expect(
      planNotifications(
        ledger: l,
        settings: AppSettings(notificationsOn: false),
        now: now,
        running: false,
      ),
      isEmpty,
    );
  });

  test('no notifications on a rest day', () {
    final now = DateTime(2026, 12, 2, 9); // Wednesday
    final plan = planNotifications(
      ledger: ledgerAt(
        now,
        settings: const RuleSettings(restDaysEnabled: true, restWeekdays: {3}),
      ),
      settings: AppSettings(),
      now: now,
      running: false,
    );
    expect(today(plan, now), isEmpty);
  });

  test('debt morning message', () {
    // Dec 2 nothing: debt of 6h owed on Dec 3.
    final now = DateTime(2026, 12, 3, 6);
    final plan = today(
      planNotifications(
        ledger: ledgerAt(now),
        settings: AppSettings(),
        now: now,
        running: false,
      ),
      now,
    );
    expect(plan.first.kind, 'debt');
    expect(plan.first.at, DateTime(2026, 12, 3, 8));
    expect(plan.first.body, 'You owe 6h today. Total needed: 12h.');
  });

  test('times before the rollover fall on the next date', () {
    expect(timeOnDay(Day(2026, 12, 2), 60, 4), DateTime(2026, 12, 3, 1));
    expect(timeOnDay(Day(2026, 12, 2), 22 * 60, 4), DateTime(2026, 12, 2, 22));
  });

  test('streak milestones', () {
    expect(streakMilestoneReached(6, 7), 7);
    expect(streakMilestoneReached(7, 8), isNull);
    expect(streakMilestoneReached(13, 14), 14);
  });
}
