import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:grind_core/grind_core.dart';
import 'package:grind_tracker/data/json_import.dart';
import 'package:grind_tracker/data/models.dart';
import 'package:grind_tracker/data/store.dart';

import 'helpers.dart';

final mon = Day(2026, 12, 14);
DateTime at(Day d, int h, [int m = 0]) =>
    DateTime(d.year, d.month, d.day, h, m);

void main() {
  test(
    'start, pause, resume and stop store sessions from timestamps',
    () async {
      final clock = FakeClock(at(mon, 9));
      final c = await makeController(clock);
      await c.start();
      clock.advance(const Duration(hours: 2));
      await c.pause();
      expect(c.data.sessions, hasLength(1));
      clock.advance(const Duration(minutes: 30)); // paused: not counted
      await c.start();
      clock.advance(const Duration(hours: 1));
      c.tick();
      expect(c.runElapsed, const Duration(hours: 3));
      expect(
        c.ledger.todayRecord!.workedMinutes,
        180,
        reason: 'live segment counts',
      );
      await c.stop();
      expect(c.timer, isNull);
      expect(c.data.sessions, hasLength(2));
      expect(c.data.sessions.every((s) => s.device == 'laptop'), isTrue);
      expect(c.ledger.todayRecord!.workedMinutes, 180);
    },
  );

  test(
    'a running timer survives a restart (data saved, minutes from timestamps)',
    () async {
      final clock = FakeClock(at(mon, 9));
      final store = MemoryStore();
      final c = await makeController(clock, store: store);
      await c.start();
      clock.advance(const Duration(hours: 1));
      final again = await makeController(clock, store: store);
      expect(again.running, isTrue);
      expect(again.runElapsed, const Duration(hours: 1));
    },
  );

  test('a session over the rollover is split between the days', () async {
    final clock = FakeClock(at(mon, 23));
    final c = await makeController(clock);
    await c.start();
    clock.advance(const Duration(hours: 7)); // to Tue 06:00
    await c.stop();
    expect(c.ledger.recordFor(mon)!.workedMinutes, 5 * 60);
    expect(c.ledger.todayRecord!.workedMinutes, 2 * 60);
  });

  group('idle', () {
    test(
      'auto-pauses at the last input; Keep adds the time and carries on',
      () async {
        final clock = FakeClock(at(mon, 9));
        final idle = FakeIdle();
        final c = await makeController(clock, idle: idle);
        await c.start();
        clock.advance(const Duration(minutes: 60));
        idle.value = const Duration(minutes: 10); // last input at 09:50
        c.checkIdle();
        expect(c.running, isFalse);
        expect(c.data.sessions.single.end, at(mon, 9, 50));
        expect(c.showIdlePrompt, isFalse, reason: 'shown once input is back');

        clock.advance(const Duration(minutes: 20)); // 10:20, still idle
        idle.value = const Duration(minutes: 30);
        c.checkIdle();
        expect(c.showIdlePrompt, isFalse);

        clock.advance(const Duration(minutes: 1)); // 10:21, input at 10:20
        idle.value = const Duration(minutes: 1);
        c.checkIdle();
        expect(c.showIdlePrompt, isTrue);
        expect(c.idlePrompt!.returnedAt, at(mon, 10, 20));

        await c.answerIdle(keep: true);
        expect(c.running, isTrue);
        final kept = c.data.sessions.last;
        expect(kept.idleKept, isTrue);
        expect(kept.start, at(mon, 9, 50));
        expect(kept.end, at(mon, 10, 20));
        c.tick();
        expect(c.ledger.todayRecord!.workedMinutes, 81);
        expect(c.ledger.todayRecord!.idleKeptMinutes, 30);
      },
    );

    test('Discard drops the idle time and leaves the timer paused', () async {
      final clock = FakeClock(at(mon, 9));
      final idle = FakeIdle();
      final c = await makeController(clock, idle: idle);
      await c.start();
      clock.advance(const Duration(minutes: 60));
      idle.value = const Duration(minutes: 15);
      c.checkIdle();
      clock.advance(const Duration(minutes: 5));
      idle.value = Duration.zero;
      c.checkIdle();
      await c.answerIdle(keep: false);
      expect(c.running, isFalse);
      expect(c.idlePrompt, isNull);
      expect(c.ledger.todayRecord!.workedMinutes, 45);
    });

    test('the timeout is a setting', () async {
      final clock = FakeClock(at(mon, 9));
      final idle = FakeIdle();
      final c = await makeController(clock, idle: idle);
      await c.setIdleTimeout(20);
      await c.start();
      clock.advance(const Duration(minutes: 30));
      idle.value = const Duration(minutes: 15);
      c.checkIdle();
      expect(c.running, isTrue);
    });
  });

  test('manual time is stored and shown but not counted', () async {
    final clock = FakeClock(at(mon, 18));
    final c = await makeController(clock);
    expect(await c.addManual(at(mon, 9), at(mon, 15)), isNull);
    expect(await c.addManual(at(mon, 17), at(mon, 19)), contains('future'));
    final r = c.ledger.todayRecord!;
    expect(r.manualMinutes, 360);
    expect(r.workedMinutes, 0);
    final id = c.data.sessions.single.id;
    await c.deleteManual(id);
    expect(c.data.sessions, isEmpty);
  });

  test('buying a day off and cancelling it', () async {
    final clock = FakeClock(at(mon, 8));
    final c = await makeController(clock);
    await c.start();
    clock.advance(const Duration(hours: 12));
    await c.stop();
    clock.now = at(mon.next, 10); // Tuesday, balance +6 h
    c.tick();
    expect(c.ledger.balanceMinutes, 360);
    expect(await c.buyDayOff(mon.addDays(2)), isNull);
    expect(c.ledger.balanceMinutes, 0);
    expect(
      await c.buyDayOff(mon.addDays(3)),
      contains('at least the daily goal'),
    );
    final p = c.upcomingPurchases.single;
    await c.cancelPurchase(p);
    expect(c.ledger.balanceMinutes, 360);
  });

  test('a goal change starts tomorrow', () async {
    final clock = FakeClock(at(mon, 10));
    final c = await makeController(clock);
    await c.changeRules(c.todaySettings.copyWith(dailyGoalMinutes: 480));
    expect(c.todaySettings.dailyGoalMinutes, 360);
    expect(c.pendingSettings!.dailyGoalMinutes, 480);
    clock.now = at(mon.next, 10);
    c.tick();
    expect(c.ledger.todayRecord!.goalMinutes, 480);
  });

  group('tasks', () {
    Future<void> seed(c) async {
      await c.applyJsonImport(
        c.planJsonImport(
          jsonEncode({
            'schema': 1,
            'milestones': [
              {'id': 'b', 'title': 'Second', 'order': 2},
              {'id': 'a', 'title': 'First', 'order': 1},
            ],
            'tasks': [
              {'id': 'b1', 'milestone': 'b', 'order': 1, 'title': 'B1'},
              {'id': 'a2', 'milestone': 'a', 'order': 2, 'title': 'A2'},
              {
                'id': 'a1',
                'milestone': 'a',
                'order': 1,
                'title': 'A1',
                'estimateHours': 3,
              },
              {'id': 'a3', 'milestone': 'a', 'order': 3, 'title': 'A3'},
            ],
          }),
        ),
      );
    }

    test('next up is the first to-do task in order', () async {
      final c = await makeController(FakeClock(at(mon, 9)));
      await seed(c);
      expect(c.orderedTasks.map((t) => t.id), ['a1', 'a2', 'a3', 'b1']);
      expect(c.nextUp!.id, 'a1');
      await c.setStatus('a1', TaskStatus.done);
      expect(c.taskById('a1')!.doneAt, at(mon, 9));
      expect(c.nextUp!.id, 'a2');
      await c.setStatus('a2', TaskStatus.doing);
      expect(c.nextUp!.id, 'a3');
    });

    test('reorder within a milestone', () async {
      final c = await makeController(FakeClock(at(mon, 9)));
      await seed(c);
      await c.reorderTask('a', 2, 0); // a3 to the top
      expect(c.tasksIn('a').map((t) => t.id), ['a3', 'a1', 'a2']);
    });

    test('time per task, switching tasks while the timer runs', () async {
      final clock = FakeClock(at(mon, 9));
      final c = await makeController(clock);
      await seed(c);
      await c.setTimerTask('a1');
      await c.start();
      clock.advance(const Duration(minutes: 90));
      await c.setTimerTask('a2');
      clock.advance(const Duration(minutes: 30));
      expect(c.minutesOnTask('a1'), 90);
      expect(c.minutesOnTask('a2'), 30);
      await c.stop();
      expect(c.ledger.todayRecord!.workedMinutes, 120);
    });

    test('export holds tasks with hours spent and a 14-day summary, and imports back', () async {
      final clock = FakeClock(at(mon, 9));
      final c = await makeController(clock);
      await seed(c);
      await c.setTimerTask('a1');
      await c.start();
      clock.advance(const Duration(hours: 2, minutes: 30));
      await c.stop();
      final out = jsonDecode(c.exportJson()) as Map<String, dynamic>;
      final a1 = (out['tasks'] as List).firstWhere((t) => t['id'] == 'a1');
      expect(a1['hoursSpent'], 2.5);
      expect(a1['estimateHours'], 3);
      final summary = out['summary'] as Map<String, dynamic>;
      expect(summary['days'], hasLength(1));
      expect(summary['days'][0]['minutes'], 150);
      expect(
        summary.keys,
        containsAll([
          'currentStreak',
          'debt',
          'netBalanceMinutes',
          'boughtDays',
          'coveredDays',
        ]),
      );

      final plan = planImport(c.exportJson(), c.data);
      expect(plan.errors, isEmpty);
      expect(
        plan.isEmpty,
        isTrue,
        reason: 'pasting an export back changes nothing',
      );
    });
  });

  test('everything round-trips through the saved JSON', () async {
    final clock = FakeClock(at(mon, 9));
    final store = MemoryStore();
    final c = await makeController(clock, store: store);
    await c.addMilestone('M');
    await c.saveTask(c.newTask(c.milestones.first.id)..title = 'שלום world');
    await c.start();
    clock.advance(const Duration(hours: 7));
    await c.stop();
    await c.changeRules(
      c.todaySettings.copyWith(restDaysEnabled: true, restWeekdays: {6}),
    );
    clock.now = at(mon.next, 10);
    c.tick();
    await c
        .buyDayOff(mon.addDays(3))
        .then((e) => expect(e, contains('at least')));
    final before = jsonEncode(c.data.toJson());
    final again = await makeController(clock, store: store);
    expect(jsonEncode(again.data.toJson()), before);
    expect(again.ledger.currentStreak, c.ledger.currentStreak);
  });
}
