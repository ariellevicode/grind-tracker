import 'package:grind_core/grind_core.dart';
import 'package:test/test.dart';

// 2026-12-07 is a Monday. Rollover 04:00, goal 6 h unless a test says so.
final mon = Day(2026, 12, 7);
final tue = mon.addDays(1);
final wed = mon.addDays(2);
final thu = mon.addDays(3);
final fri = mon.addDays(4);
final sat = mon.addDays(5);
final sun = mon.addDays(6);
final nextMon = mon.addDays(7);

DateTime at(Day d, int hour, [int minute = 0]) =>
    DateTime(d.year, d.month, d.day, hour, minute);

int h(num hours) => (hours * 60).round();

var _id = 0;
Session work(Day d, num hours, {int from = 9, bool manual = false}) {
  final start = at(d, from);
  return Session(
    id: 's${_id++}',
    start: start,
    end: start.add(Duration(minutes: h(hours))),
    manual: manual,
  );
}

Ledger ledger({
  Day? first,
  required DateTime now,
  List<Session> sessions = const [],
  List<Purchase> purchases = const [],
  SettingsHistory? settings,
  Map<Day, CoverChoice> choices = const {},
}) =>
    Ledger(
      firstDay: first ?? mon,
      now: now,
      settings: settings ?? SettingsHistory.single(),
      sessions: sessions,
      purchases: purchases,
      coverChoices: choices,
    );

DayState stateOf(Ledger l, Day d) => l.recordFor(d)!.state;

void main() {
  group('normal streak', () {
    final threeDays = [work(mon, 6), work(tue, 6), work(wed, 6)];

    test('three productive days give a streak of 3', () {
      final l = ledger(now: at(thu, 10), sessions: threeDays);
      expect([mon, tue, wed].map((d) => stateOf(l, d)),
          everyElement(DayState.productive));
      expect(l.currentStreak, 3);
      expect(l.bestStreak, 3);
      expect(l.balanceMinutes, 0);
    });

    test('today does not break the streak before it is over', () {
      final l =
          ledger(now: at(thu, 23), sessions: [...threeDays, work(thu, 2)]);
      expect(stateOf(l, thu), DayState.inProgress);
      expect(l.todayRecord!.remainingMinutes, h(4));
      expect(l.currentStreak, 3);
    });

    test('today counts once its goal is reached, even past midnight', () {
      final l = ledger(now: at(fri, 3), sessions: [...threeDays, work(thu, 6)]);
      expect(l.today, thu);
      expect(l.currentStreak, 4);
    });
  });

  group('debt', () {
    test('a missed day is saved when the next day reaches goal + debt', () {
      final base = [work(mon, 6), work(tue, 0)];

      // Wednesday morning: Tuesday owes 6 h, Wednesday needs 12 h.
      var l = ledger(now: at(wed, 10), sessions: base);
      expect(stateOf(l, tue), DayState.debtPending);
      expect(l.recordFor(tue)!.debtCreatedMinutes, h(6));
      expect(l.balanceMinutes, -h(6));
      expect(l.debt!.owedMinutes, h(6));
      expect(l.debt!.dueDay, wed);
      expect(l.debt!.deadline, at(thu, 4));
      expect(l.todayRecord!.requiredMinutes, h(12));
      expect(l.currentStreak, 1, reason: 'pending debt does not break it');

      // 8 h in: goal done, 2 h of the debt paid.
      l = ledger(now: at(wed, 17), sessions: [...base, work(wed, 8)]);
      expect(l.debt!.paidMinutes, h(2));
      expect(l.debt!.leftMinutes, h(4));

      // After Wednesday's 12 h: Tuesday saved and counted.
      l = ledger(now: at(thu, 5), sessions: [...base, work(wed, 12)]);
      expect(stateOf(l, tue), DayState.saved);
      expect(stateOf(l, wed), DayState.productive);
      expect(l.debt, isNull);
      expect(l.currentStreak, 3);
      expect(l.balanceMinutes, 0, reason: 'extra hours raise the balance');
    });

    test('a missed day not saved resets the streak and clears the debt', () {
      final l = ledger(
          now: at(thu, 10),
          sessions: [work(mon, 6), work(tue, 0), work(wed, 8)]);
      expect(stateOf(l, tue), DayState.missed);
      // Wednesday met its own 6 h but not 6 h + 6 h debt (ASSUMPTIONS.md #2).
      expect(stateOf(l, wed), DayState.missed);
      expect(l.recordFor(wed)!.debtCreatedMinutes, 0);
      expect(l.debt, isNull);
      expect(l.currentStreak, 0);
      expect(l.bestStreak, 1);
      expect(l.balanceMinutes, -h(4), reason: 'reset does not touch balance');

      final later = ledger(
          now: at(fri, 10),
          sessions: [work(mon, 6), work(tue, 0), work(wed, 8), work(thu, 6)]);
      expect(later.currentStreak, 1);
    });

    test('two missed days in a row: the first is lost, debt never stacks', () {
      final base = [work(mon, 6), work(tue, 0), work(wed, 0)];
      var l = ledger(now: at(thu, 10), sessions: base);
      expect(stateOf(l, tue), DayState.missed);
      expect(stateOf(l, wed), DayState.debtPending);
      expect(l.debt!.fromDay, wed);
      expect(l.debt!.owedMinutes, h(6), reason: 'one day of debt only');
      expect(l.todayRecord!.requiredMinutes, h(12));
      expect(l.currentStreak, 0);
      expect(l.balanceMinutes, -h(12));

      l = ledger(now: at(fri, 10), sessions: [...base, work(thu, 12)]);
      expect(stateOf(l, wed), DayState.saved);
      expect(stateOf(l, thu), DayState.productive);
      expect(l.currentStreak, 2);
      expect(l.balanceMinutes, -h(6), reason: "the 12 h day adds +6 h");
    });

    test('a short day that owed debt leaves only its own new debt', () {
      final l = ledger(
          now: at(thu, 10),
          sessions: [work(mon, 6), work(tue, 0), work(wed, 3)]);
      expect(stateOf(l, tue), DayState.missed);
      expect(stateOf(l, wed), DayState.debtPending);
      expect(l.debt!.owedMinutes, h(3));
      expect(l.balanceMinutes, -h(9));
    });
  });

  group('rest days', () {
    // Mon-Fri 6 h, Saturday nothing, Sunday 6 h.
    final week = [
      for (final d in [mon, tue, wed, thu, fri, sun]) work(d, 6),
    ];
    final saturdayRest = SettingsHistory.single(
        const RuleSettings(restDaysEnabled: true, restWeekdays: {6}));

    test('feature on: a rest day in the middle neither adds nor breaks', () {
      final l =
          ledger(now: at(nextMon, 10), sessions: week, settings: saturdayRest);
      expect(stateOf(l, sat), DayState.rest);
      expect(l.recordFor(sat)!.netChangeMinutes, 0);
      expect(l.currentStreak, 6);
      expect(l.balanceMinutes, 0);
    });

    test('feature off: the same Saturday is a normal missed day', () {
      final l = ledger(now: at(nextMon, 10), sessions: week);
      expect(stateOf(l, sat), isNot(DayState.rest));
      expect(stateOf(l, sat), DayState.missed);
      expect(l.recordFor(sat)!.debtCreatedMinutes, h(6));
      expect(l.currentStreak, 0);
      expect(l.bestStreak, 5);
      expect(l.balanceMinutes, -h(6));
    });

    test('work on a rest day is shown but does not change the balance', () {
      final l = ledger(
          now: at(nextMon, 10),
          sessions: [...week, work(sat, 3)],
          settings: saturdayRest);
      expect(l.recordFor(sat)!.workedMinutes, h(3));
      expect(l.balanceMinutes, 0);
    });

    test('debt skips a rest day and is due on the next work day', () {
      final base = [
        for (final d in [mon, tue, wed, thu]) work(d, 6),
        work(fri, 0),
      ];
      var l = ledger(now: at(sat, 10), sessions: base, settings: saturdayRest);
      expect(l.debt!.dueDay, sun);
      expect(l.debt!.deadline, at(nextMon, 4));
      expect(l.currentStreak, 4);

      l = ledger(
          now: at(nextMon, 10),
          sessions: [...base, work(sun, 12)],
          settings: saturdayRest);
      expect(stateOf(l, fri), DayState.saved);
      expect(l.currentStreak, 6);
    });

    test('turning rest days on only affects future days', () {
      // Changed on Saturday itself: Saturday stays a work day.
      final changedSat = SettingsHistory.single().change(
          today: sat,
          to: const RuleSettings(restDaysEnabled: true, restWeekdays: {6, 7}));
      final l =
          ledger(now: at(nextMon, 10), sessions: week, settings: changedSat);
      expect(stateOf(l, sat), isNot(DayState.rest));
      expect(stateOf(l, sun), DayState.rest);
    });
  });

  group('rollover', () {
    test('working past midnight counts for the evening\'s day', () {
      final l = ledger(now: at(wed, 10), sessions: [
        Session(id: 'late', start: at(mon, 22), end: at(tue, 2)),
      ]);
      expect(l.clock.dayOf(at(tue, 3, 30)), mon);
      expect(l.recordFor(mon)!.workedMinutes, h(4));
      expect(l.recordFor(tue)!.workedMinutes, 0);
    });

    test('a session crossing the rollover is split between the two days', () {
      final l = ledger(now: at(wed, 10), sessions: [
        Session(id: 'x', start: at(mon, 23), end: at(tue, 6)),
      ]);
      expect(l.recordFor(mon)!.workedMinutes, h(5));
      expect(l.recordFor(tue)!.workedMinutes, h(2));
    });

    test('a running timer counts up to now', () {
      final l = ledger(
          now: at(mon, 12, 30),
          sessions: [Session(id: 'run', start: at(mon, 9))]);
      expect(l.todayRecord!.workedMinutes, h(3.5));
    });

    test('overlapping sessions are never counted twice', () {
      final l = ledger(now: at(tue, 10), sessions: [
        Session(id: 'a', start: at(mon, 9), end: at(mon, 13), device: 'laptop'),
        Session(id: 'b', start: at(mon, 12), end: at(mon, 15), device: 'phone'),
      ]);
      expect(l.recordFor(mon)!.workedMinutes, h(6));
    });

    test('kept idle time counts and is marked', () {
      final l = ledger(now: at(tue, 10), sessions: [
        work(mon, 5),
        Session(
            id: 'idle', start: at(mon, 14), end: at(mon, 15), idleKept: true),
      ]);
      expect(l.recordFor(mon)!.workedMinutes, h(6));
      expect(l.recordFor(mon)!.idleKeptMinutes, h(1));
      expect(stateOf(l, mon), DayState.productive);
    });

    test('a rollover hour change starts with the next day', () {
      final settings = SettingsHistory.single()
          .change(today: mon, to: const RuleSettings(rolloverHour: 6));
      final clock = DayClock(settings);
      expect(clock.startOf(mon), at(mon, 4));
      expect(clock.endOf(mon), at(tue, 6));
      expect(clock.dayOf(at(tue, 5)), mon);
    });
  });

  group('manual minutes', () {
    test('manual minutes are shown but never counted', () {
      final l = ledger(
          now: at(tue, 10),
          sessions: [work(mon, 3), work(mon, 3, from: 14, manual: true)]);
      final r = l.recordFor(mon)!;
      expect(r.manualMinutes, h(3));
      expect(r.workedMinutes, h(3));
      expect(r.state, DayState.debtPending);
      expect(l.balanceMinutes, -h(3));
      expect(l.currentStreak, 0);
    });

    test('a full manual day still creates debt', () {
      final l =
          ledger(now: at(tue, 10), sessions: [work(mon, 6, manual: true)]);
      expect(stateOf(l, mon), DayState.debtPending);
      expect(l.debt!.owedMinutes, h(6));
    });
  });

  group('net balance', () {
    test('a 12 h day then a 5 h day: +6 h then -1 h', () {
      var l = ledger(now: at(tue, 10), sessions: [work(mon, 12)]);
      expect(l.recordFor(mon)!.netChangeMinutes, h(6));
      expect(l.balanceMinutes, h(6));

      l = ledger(now: at(wed, 10), sessions: [work(mon, 12), work(tue, 5)]);
      expect(l.recordFor(tue)!.netChangeMinutes, -h(1));
      expect(l.recordFor(tue)!.balanceAfterMinutes, h(5));
      expect(l.balanceMinutes, h(5));
    });

    test('exactly the goal adds nothing, and the balance starts at 0', () {
      final l = ledger(now: at(tue, 10), sessions: [work(mon, 6)]);
      expect(l.balanceMinutes, 0);
    });

    test('before the first day there is nothing', () {
      final l = ledger(now: at(mon.previous, 10), sessions: []);
      expect(l.days, isEmpty);
      expect(l.balanceMinutes, 0);
    });

    test('a goal change applies from the next day only', () {
      final settings = SettingsHistory.single()
          .change(today: tue, to: RuleSettings(dailyGoalMinutes: h(8)));
      final l = ledger(
          now: at(thu, 10),
          settings: settings,
          sessions: [work(mon, 6), work(tue, 6), work(wed, 8)]);
      expect(l.recordFor(tue)!.goalMinutes, h(6));
      expect(l.recordFor(wed)!.goalMinutes, h(8));
      expect(l.currentStreak, 3);
      expect(l.balanceMinutes, 0);
    });
  });

  group('buying a day off', () {
    test('allowed with enough balance, refused without it', () {
      final l = ledger(now: at(tue, 10), sessions: [work(mon, 12)]);
      final check = l.checkBuy(wed);
      expect(check.allowed, isTrue);
      expect(check.costMinutes, h(6));
      final p = l.buy(wed);

      final after =
          ledger(now: at(tue, 10), sessions: [work(mon, 12)], purchases: [p]);
      expect(after.balanceMinutes, 0, reason: 'cost taken when bought');
      final refused = after.checkBuy(thu);
      expect(refused.allowed, isFalse);
      expect(refused.refusal, BuyRefusal.notEnoughBalance);
      expect(after.checkBuy(wed).refusal, BuyRefusal.alreadyBought);
    });

    test('refused when the balance is below the goal', () {
      final l = ledger(now: at(tue, 10), sessions: [work(mon, 9)]);
      expect(l.balanceMinutes, h(3));
      expect(l.checkBuy(wed).refusal, BuyRefusal.notEnoughBalance);
      expect(() => l.buy(wed), throwsStateError);
    });

    test('refused for a day that has ended or a rest day', () {
      final rest = SettingsHistory.single(
          const RuleSettings(restDaysEnabled: true, restWeekdays: {6}));
      final l =
          ledger(now: at(wed, 10), sessions: [work(mon, 18)], settings: rest);
      expect(l.checkBuy(tue).refusal, BuyRefusal.dayEnded);
      expect(l.checkBuy(sat).refusal, BuyRefusal.restDay);
    });

    test('a bought day keeps the streak going', () {
      final p = Purchase(day: wed, boughtAt: at(tue, 10), costMinutes: h(6));
      final l = ledger(
          now: at(thu, 10),
          sessions: [work(mon, 12), work(tue, 6)],
          purchases: [p]);
      expect(stateOf(l, wed), DayState.bought);
      expect(l.recordFor(wed)!.netChangeMinutes, -h(6));
      expect(l.currentStreak, 3);
      expect(l.balanceMinutes, 0);
    });

    test('work on a bought day is added back to the balance', () {
      final p = Purchase(day: wed, boughtAt: at(tue, 10), costMinutes: h(6));
      final sessions = [work(mon, 12), work(tue, 6), work(wed, 2)];

      var l = ledger(now: at(wed, 15), sessions: sessions, purchases: [p]);
      expect(l.balanceMinutes, h(2), reason: 'live, during the bought day');
      expect(l.currentStreak, 3);

      l = ledger(now: at(thu, 10), sessions: sessions, purchases: [p]);
      expect(stateOf(l, wed), DayState.bought);
      expect(l.recordFor(wed)!.netChangeMinutes, h(2) - h(6));
      expect(l.recordFor(wed)!.balanceAfterMinutes, h(2));
      expect(l.balanceMinutes, h(2));
    });

    test('today can be bought while it is not over', () {
      final sessions = [work(mon, 12), work(tue, 1)];
      final l = ledger(now: at(tue, 10), sessions: sessions);
      final p = l.buy(tue);
      final after =
          ledger(now: at(tue, 10), sessions: sessions, purchases: [p]);
      expect(after.todayRecord!.state, DayState.bought);
      expect(after.balanceMinutes, h(1));
      expect(after.currentStreak, 2);
    });

    test('a purchase can be cancelled until the day starts, then it is final',
        () {
      final p = Purchase(day: wed, boughtAt: at(tue, 10), costMinutes: h(6));
      final sessions = [work(mon, 12)];
      expect(
          ledger(now: at(tue, 20), sessions: sessions, purchases: [p])
              .canCancel(p),
          isTrue);
      expect(
          ledger(now: at(wed, 5), sessions: sessions, purchases: [p])
              .canCancel(p),
          isFalse);

      final cancelled = p.cancel(at(tue, 20));
      final l =
          ledger(now: at(tue, 21), sessions: sessions, purchases: [cancelled]);
      expect(l.balanceMinutes, h(6), reason: 'cost given back');

      final tooLate = p.cancel(at(wed, 5));
      final l2 =
          ledger(now: at(wed, 10), sessions: sessions, purchases: [tooLate]);
      expect(l2.todayRecord!.state, DayState.bought);
    });

    test('debt waits over a bought day; its cost counts before covering', () {
      // Monday +6 h, Wednesday bought on Monday evening (balance back to 0),
      // Tuesday nothing: the balance can't cover it, so it becomes debt.
      final p = Purchase(day: wed, boughtAt: at(mon, 20), costMinutes: h(6));
      final base = [work(mon, 12), work(tue, 0)];
      var l = ledger(now: at(wed, 10), sessions: base, purchases: [p]);
      expect(stateOf(l, tue), DayState.debtPending);
      expect(l.debt!.dueDay, thu);

      l = ledger(
          now: at(fri, 10), sessions: [...base, work(thu, 12)], purchases: [p]);
      expect(stateOf(l, tue), DayState.saved);
      expect(l.currentStreak, 4);
    });
  });

  group('covering a short day', () {
    test('a short day is covered by the balance', () {
      // +4 h, then 5 h worked: balance +3 h, day covered.
      final l =
          ledger(now: at(wed, 10), sessions: [work(mon, 10), work(tue, 5)]);
      expect(stateOf(l, tue), DayState.covered);
      expect(l.balanceMinutes, h(3));
      expect(l.debt, isNull);
      expect(l.currentStreak, 2);
    });

    test('a short day with too little balance goes to debt', () {
      // +1 h, then 4 h worked: balance -1 h, debt = 6 h - 4 h = 2 h.
      final l =
          ledger(now: at(wed, 10), sessions: [work(mon, 7), work(tue, 4)]);
      expect(stateOf(l, tue), DayState.debtPending);
      expect(l.debt!.owedMinutes, h(2));
      expect(l.balanceMinutes, -h(1));
      expect(l.todayRecord!.requiredMinutes, h(8));
    });

    group('"ask me at rollover"', () {
      final ask =
          SettingsHistory.single(const RuleSettings(autoCoverShortDays: false));
      final sessions = [work(mon, 10), work(tue, 5)];

      test('waits for the answer without breaking the streak', () {
        final l = ledger(now: at(wed, 10), sessions: sessions, settings: ask);
        expect(stateOf(l, tue), DayState.awaitingChoice);
        expect(l.awaitingChoice, tue);
        expect(l.currentStreak, 1);
        expect(l.balanceMinutes, h(3));
      });

      test('answer "cover"', () {
        final l = ledger(
            now: at(wed, 10),
            sessions: sessions,
            settings: ask,
            choices: {tue: CoverChoice.cover});
        expect(stateOf(l, tue), DayState.covered);
        expect(l.currentStreak, 2);
      });

      test('answer "debt"', () {
        final l = ledger(
            now: at(wed, 10),
            sessions: sessions,
            settings: ask,
            choices: {tue: CoverChoice.debt});
        expect(stateOf(l, tue), DayState.debtPending);
        expect(l.debt!.owedMinutes, h(1));
        expect(l.balanceMinutes, h(3), reason: 'balance holds real numbers');
      });

      test('no answer by the next rollover means covered', () {
        final l = ledger(
            now: at(thu, 10),
            sessions: [...sessions, work(wed, 6)],
            settings: ask);
        expect(stateOf(l, tue), DayState.covered);
        expect(l.awaitingChoice, isNull);
      });
    });
  });
}
