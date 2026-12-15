import 'package:flutter_test/flutter_test.dart';
import 'package:grind_core/grind_core.dart';
import 'package:grind_tracker/app_controller.dart';
import 'package:grind_tracker/data/store.dart';
import 'package:grind_tracker/notify/notifier.dart';
import 'package:grind_tracker/notify/plan.dart';

import 'helpers.dart';

class FakeSink implements NotificationSink {
  final scheduled = <int, PlannedNotification>{};
  final shown = <PlannedNotification>[];
  DateTime? timerSince;
  String? timerBody;

  @override
  Future<void> schedule(PlannedNotification n) async => scheduled[n.id] = n;
  @override
  Future<void> cancel(int id) async {
    scheduled.remove(id);
    if (id == timerNotificationId) timerSince = null;
  }

  @override
  Future<void> showNow(PlannedNotification n) async => shown.add(n);
  @override
  Future<void> showTimer({
    required DateTime since,
    required String body,
  }) async {
    timerSince = since;
    timerBody = body;
  }
}

final day = Day(2026, 12, 14);
DateTime at(int h, [int m = 0]) => DateTime(day.year, day.month, day.day, h, m);

Future<(AppController, FakeSink, Notifier, FakeClock)> setUpPhone() async {
  final clock = FakeClock(at(9));
  final c = AppController(
    store: MemoryStore(),
    clock: clock.call,
    idle: FakeIdle(),
    device: 'phone',
  );
  await c.init();
  final sink = FakeSink();
  final n = Notifier(c, sink, timerNotifications: true);
  return (c, sink, n, clock);
}

List<String> kindsToday(FakeSink s) => [
  for (final n
      in s.scheduled.values.toList()..sort((a, b) => a.at.compareTo(b.at)))
    if (n.at.day == day.day && n.kind != 'still') n.kind,
];

void main() {
  test('schedules the day, then drops what the timer makes untrue', () async {
    final (c, sink, n, clock) = await setUpPhone();
    await n.sync();
    expect(kindsToday(sink), ['start', 'progress', 'progress', 'danger']);

    await c.start();
    await n.sync();
    // Running from 09:00: the goal is reached at 15:00, before every check.
    expect(kindsToday(sink), isEmpty);
    expect(sink.timerSince, at(9));
    expect(sink.timerBody, 'No task picked');
    expect(sink.scheduled[stillWorkingBaseId]!.at, at(12));
    expect(sink.scheduled[stillWorkingBaseId]!.title, 'Still working?');

    clock.advance(const Duration(hours: 1));
    await c.pause();
    await n.sync();
    expect(sink.timerSince, isNull);
    expect(sink.scheduled.containsKey(stillWorkingBaseId), isFalse);
    expect(
      sink.scheduled.values
          .firstWhere((x) => x.kind == 'progress' && x.at.day == day.day)
          .body,
      '1h done, 5h left.',
    );
    n.stop();
    c.dispose();
  });

  test('the laptop gets no timer notification', () async {
    final clock = FakeClock(at(9));
    final c = await makeController(clock);
    final sink = FakeSink();
    final n = Notifier(c, sink, timerNotifications: false);
    await c.start();
    await n.sync();
    expect(sink.timerSince, isNull);
    expect(sink.scheduled.keys.where((k) => k >= stillWorkingBaseId), isEmpty);
    n.stop();
    c.dispose();
  });

  test('turning notifications off clears them', () async {
    final (c, sink, n, _) = await setUpPhone();
    await n.sync();
    expect(sink.scheduled, isNotEmpty);
    await c.updateAppSettings((s) => s.notificationsOn = false);
    await n.sync();
    expect(sink.scheduled, isEmpty);
    n.stop();
    c.dispose();
  });
}
