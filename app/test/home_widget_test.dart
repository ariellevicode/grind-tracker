import 'package:flutter_test/flutter_test.dart';
import 'package:grind_core/grind_core.dart';
import 'package:grind_tracker/platform/home_widget.dart';

/// Rollover at 04:00, 6 h goal. Day of Dec 1 runs Dec 1 04:00 to Dec 2 04:00.
Ledger ledgerAt(
  DateTime now, {
  List<Session> sessions = const [],
  List<Purchase> purchases = const [],
  RuleSettings settings = const RuleSettings(),
  Day? firstDay,
}) => Ledger(
  firstDay: firstDay ?? Day(2026, 12, 1),
  now: now,
  settings: SettingsHistory.single(settings),
  sessions: sessions,
  purchases: purchases,
);

Session work(DateTime start, int minutes) => Session(
  id: 's${start.millisecondsSinceEpoch}',
  start: start,
  end: start.add(Duration(minutes: minutes)),
);

void main() {
  test('on track in the morning with time to spare', () {
    final now = DateTime(2026, 12, 1, 10);
    final l = ledgerAt(now, sessions: [work(DateTime(2026, 12, 1, 8), 90)]);
    expect(statusFor(l.todayRecord!, now), statusOnTrack);
  });

  test('at risk after 22:00 or when the work left no longer fits', () {
    final late = DateTime(2026, 12, 1, 22, 5);
    expect(statusFor(ledgerAt(late).todayRecord!, late), statusAtRisk);
    // Midnight rollover: at 19:00, 6 h left but only 5 h until the day ends.
    final tight = DateTime(2026, 12, 1, 19);
    final l = ledgerAt(tight, settings: const RuleSettings(rolloverHour: 0));
    expect(statusFor(l.todayRecord!, tight), statusAtRisk);
    final early = DateTime(2026, 12, 1, 17);
    final l2 = ledgerAt(early, settings: const RuleSettings(rolloverHour: 0));
    expect(statusFor(l2.todayRecord!, early), statusOnTrack);
  });

  test('done once the goal is reached, even late', () {
    final now = DateTime(2026, 12, 1, 23);
    final l = ledgerAt(now, sessions: [work(DateTime(2026, 12, 1, 9), 360)]);
    expect(statusFor(l.todayRecord!, now), statusDone);
  });

  test('rest day and day off', () {
    final now = DateTime(2026, 12, 1, 12); // a Tuesday
    final rest = ledgerAt(
      now,
      settings: const RuleSettings(restDaysEnabled: true, restWeekdays: {2}),
    );
    expect(statusFor(rest.todayRecord!, now), statusRest);
    final bought = ledgerAt(
      now,
      purchases: [
        Purchase(
          day: Day(2026, 12, 1),
          boughtAt: DateTime(2026, 11, 30),
          costMinutes: 360,
        ),
      ],
    );
    expect(statusFor(bought.todayRecord!, now), statusDayOff);
  });

  test('widget data: ring, streak, balance, 7 squares, next day', () {
    final now = DateTime(2026, 12, 4, 15);
    final l = ledgerAt(
      now,
      sessions: [
        work(DateTime(2026, 12, 1, 9), 400), // productive, +40
        work(DateTime(2026, 12, 2, 9), 360), // productive, 0
        // Dec 3: nothing, the balance covers part, not all: debt.
        work(DateTime(2026, 12, 4, 9), 120), // today so far
      ],
    );
    final d = widgetData(
      ledger: l,
      now: now,
      running: false,
      nextTaskTitle: 'Write the tests',
    );
    expect(d['workedMinutes'], 120);
    expect(d['requiredMinutes'], l.todayRecord!.requiredMinutes);
    expect(d['streak'], l.currentStreak);
    expect(d['balanceMinutes'], l.balanceMinutes);
    expect(d['last7'], [
      'none',
      'none',
      'none',
      'productive',
      'productive',
      squareFor(l.recordFor(Day(2026, 12, 3))),
      'today',
    ]);
    expect(d['nextTask'], 'Write the tests');
    expect(d['baseStatus'], isNull);
    expect(d['dayEnd'], DateTime(2026, 12, 5, 4).millisecondsSinceEpoch);
    expect(d['dangerAt'], DateTime(2026, 12, 4, 22).millisecondsSinceEpoch);
    expect(d['nextGoalMinutes'], 360);
    expect(d['nextDayEnd'], DateTime(2026, 12, 6, 4).millisecondsSinceEpoch);
    expect(d['streakCountsToday'], true);
  });

  test('a day off has no goal on the widget', () {
    final now = DateTime(2026, 12, 2, 12);
    final l = ledgerAt(
      now,
      purchases: [
        Purchase(
          day: Day(2026, 12, 3),
          boughtAt: DateTime(2026, 12, 1),
          costMinutes: 360,
        ),
      ],
      sessions: [work(DateTime(2026, 12, 1, 9), 800)],
    );
    final d = widgetData(
      ledger: l,
      now: now,
      running: true,
      nextTaskTitle: null,
    );
    expect(d['nextBaseStatus'], statusDayOff);
    expect(d['running'], true);
  });
}
