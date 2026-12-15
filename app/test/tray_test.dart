import 'package:flutter_test/flutter_test.dart';
import 'package:grind_core/grind_core.dart';
import 'package:grind_tracker/platform/home_widget.dart';
import 'package:grind_tracker/platform/tray.dart';

void main() {
  test('tray icon follows the status', () {
    expect(trayIconFor(statusOnTrack, false), 'ontrack');
    expect(trayIconFor(statusOnTrack, true), 'running');
    expect(trayIconFor(statusAtRisk, true), 'atrisk');
    expect(trayIconFor(statusDone, false), 'done');
    expect(trayIconFor(statusRest, false), 'rest');
    expect(trayIconFor(statusDayOff, false), 'rest');
  });

  test('hover text: time today, goal, status and streak', () {
    final now = DateTime(2026, 12, 1, 15);
    final l = Ledger(
      firstDay: Day(2026, 12, 1),
      now: now,
      settings: SettingsHistory.single(const RuleSettings()),
      sessions: [
        Session(
          id: 'a',
          start: DateTime(2026, 12, 1, 9),
          end: DateTime(2026, 12, 1, 12, 10),
        ),
      ],
    );
    final text = trayTooltip(
      today: l.todayRecord!,
      streak: 12,
      running: true,
      status: statusOnTrack,
    );
    expect(
      text,
      'Grind Tracker: 3h 10m of 6h today, on track. Streak 12 days. '
      'Timer running.',
    );
    expect(text.length, lessThan(128), reason: 'Windows cuts the tip at 128');
  });
}
