import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:grind_core/grind_core.dart';
import 'package:grind_tracker/ui/home.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

final mon = Day(2026, 12, 14);
DateTime at(Day d, int h, [int m = 0]) =>
    DateTime(d.year, d.month, d.day, h, m);

Future<void> pumpApp(WidgetTester tester, c) async {
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(GrindApp(controller: c));
  await tester.pumpAndSettle();
}

String textOf(WidgetTester tester, String key) =>
    (tester.widget(find.byKey(Key(key))) as Text).data!;

void main() {
  testWidgets('Today: start the timer, see it count, pause', (tester) async {
    final clock = FakeClock(at(mon, 9));
    final c = await makeController(clock);
    await pumpApp(tester, c);
    expect(textOf(tester, 'timer-display'), '00:00:00');
    expect(textOf(tester, 'streak'), '0');
    expect(find.byKey(const Key('buy')), findsOneWidget);
    expect(
      tester.widget<OutlinedButton>(find.byKey(const Key('buy'))).onPressed,
      isNull,
      reason: 'balance 0 is below the goal',
    );

    await tester.tap(find.byKey(const Key('start')));
    await tester.pumpAndSettle();
    clock.advance(const Duration(hours: 1, minutes: 2, seconds: 3));
    c.tick();
    await tester.pumpAndSettle();
    expect(textOf(tester, 'timer-display'), '01:02:03');
    expect(textOf(tester, 'today-worked'), '1h 02m');

    await tester.tap(find.byKey(const Key('pause')));
    await tester.pumpAndSettle();
    expect(find.text('Resume'), findsOneWidget);
    expect(c.data.sessions, hasLength(1));
  });

  testWidgets('Idle prompt appears when input comes back', (tester) async {
    final clock = FakeClock(at(mon, 9));
    final idle = FakeIdle();
    final c = await makeController(clock, idle: idle);
    await pumpApp(tester, c);
    await c.start();
    clock.advance(const Duration(minutes: 40));
    idle.value = const Duration(minutes: 10);
    c.tick();
    await tester.pumpAndSettle();
    expect(find.text('Were you working?'), findsNothing);
    clock.advance(const Duration(minutes: 5));
    idle.value = Duration.zero;
    c.tick();
    await tester.pumpAndSettle();
    expect(find.text('Were you working?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('idle-discard')));
    await tester.pumpAndSettle();
    expect(c.running, isFalse);
    expect(c.ledger.todayRecord!.workedMinutes, 30);
  });

  testWidgets(
    'Tasks: add a milestone and a Hebrew task; the title field turns right to left',
    (tester) async {
      final c = await makeController(FakeClock(at(mon, 9)));
      await pumpApp(tester, c);
      await tester.tap(find.text('Tasks'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('add-milestone')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'INS');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('INS'), findsOneWidget);

      await tester.tap(find.byKey(const Key('add-task')));
      await tester.pumpAndSettle();
      final titleField = find.descendant(
        of: find.byKey(const Key('task-title')),
        matching: find.byType(EditableText),
      );
      await tester.enterText(
        find.byKey(const Key('task-title')),
        'לכייל את החיישן',
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<EditableText>(titleField).textDirection,
        TextDirection.rtl,
      );
      await tester.enterText(
        find.byKey(const Key('task-title')),
        'Calibrate the sensor',
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<EditableText>(titleField).textDirection,
        TextDirection.ltr,
      );
      await tester.enterText(
        find.byKey(const Key('task-title')),
        'לכייל את החיישן',
      );
      await tester.tap(find.byKey(const Key('task-save')));
      await tester.pumpAndSettle();
      expect(c.data.tasks.single.title, 'לכייל את החיישן');
      expect(c.nextUp!.title, 'לכייל את החיישן');
    },
  );

  testWidgets('Import: preview shows the changes, confirm applies them', (
    tester,
  ) async {
    final c = await makeController(FakeClock(at(mon, 9)));
    await pumpApp(tester, c);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-import')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('import-text')),
      '{"schema": 1, "tasks": [{"id": "x", "titel": "typo"}]}',
    );
    await tester.tap(find.byKey(const Key('preview')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nothing was imported'), findsOneWidget);
    expect(find.textContaining('unknown field "titel"'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('import-text')),
      jsonEncode({
        'schema': 1,
        'milestones': [
          {'id': 'ins', 'title': 'INS', 'order': 1},
        ],
        'tasks': [
          {
            'id': 'ins-01',
            'milestone': 'ins',
            'title': 'Read the IMU',
            'estimateHours': 2,
          },
        ],
      }),
    );
    await tester.tap(find.byKey(const Key('preview')));
    await tester.pumpAndSettle();
    expect(textOf(tester, 'plan-summary'), '2 added, 0 updated, 0 deleted');
    expect(c.data.tasks, isEmpty, reason: 'nothing changes before confirming');
    await tester.tap(find.byKey(const Key('confirm-import')));
    await tester.pumpAndSettle();
    expect(c.data.tasks.single.id, 'ins-01');
  });

  testWidgets(
    'Settings: turning rest days on shows weekdays; changes start tomorrow',
    (tester) async {
      final c = await makeController(FakeClock(at(mon, 9)));
      await pumpApp(tester, c);
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(
        find.text('Sat'),
        findsNothing,
        reason: 'rest days hidden while off',
      );
      await tester.tap(find.byKey(const Key('rest-toggle')));
      await tester.pumpAndSettle();
      expect(find.text('Sat'), findsOneWidget);
      expect(find.byKey(const Key('pending-settings')), findsOneWidget);
      expect(c.todaySettings.restDaysEnabled, isFalse);
    },
  );
}
