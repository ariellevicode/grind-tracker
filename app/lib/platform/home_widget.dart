import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:grind_core/grind_core.dart';

import '../app_controller.dart';
import '../notify/plan.dart';

/// Default time (minutes after midnight) after which an unfinished day shows
/// "at risk": the danger notification time from the settings, 22:00.
const defaultDangerAt = 22 * 60;

/// The words the phone widget shows (spec section 6).
const statusOnTrack = 'on track';
const statusAtRisk = 'at risk';
const statusDone = 'done';
const statusRest = 'rest day';
const statusDayOff = 'day off';

/// The status word for today at [now].
String statusFor(
  DayRecord today,
  DateTime now, {
  int dangerAt = defaultDangerAt,
  int rolloverHour = 4,
}) {
  if (today.state == DayState.rest) return statusRest;
  if (today.state == DayState.bought) return statusDayOff;
  if (today.reached) return statusDone;
  final danger = timeOnDay(today.day, dangerAt, rolloverHour);
  final timeLeft = today.end.difference(now).inMinutes;
  if (!now.isBefore(danger) || today.remainingMinutes > timeLeft) {
    return statusAtRisk;
  }
  return statusOnTrack;
}

/// One square of the 7-day strip.
String squareFor(DayRecord? r) {
  if (r == null) return 'none';
  return switch (r.state) {
    DayState.productive => 'productive',
    DayState.saved || DayState.covered => 'saved',
    DayState.missed => 'missed',
    DayState.rest || DayState.bought => 'rest',
    DayState.inProgress => r.reached ? 'productive' : 'today',
    DayState.debtPending || DayState.awaitingChoice => 'pending',
  };
}

/// Everything the widget shows, as plain values. The widget redraws from
/// this on its own (every 30 minutes and on each push), so while the timer
/// runs it adds the time since [now] itself, and after the day ends it
/// switches to the next day's goal.
Map<String, Object?> widgetData({
  required Ledger ledger,
  required DateTime now,
  required bool running,
  required String? nextTaskTitle,
  int dangerAt = defaultDangerAt,
}) {
  final today = ledger.todayRecord!;
  final tomorrow = ledger.today.next;
  final tomorrowSettings = ledger.settings.settingsFor(tomorrow);
  final tomorrowBought = ledger.purchases.any(
    (p) => p.day == tomorrow && p.cancelledAt == null,
  );
  final base = switch (today.state) {
    DayState.rest => statusRest,
    DayState.bought => statusDayOff,
    _ => null,
  };
  return {
    'v': 1,
    'snapshotAt': now.millisecondsSinceEpoch,
    'workedMinutes': today.workedMinutes,
    'requiredMinutes': base == null ? today.requiredMinutes : 0,
    'running': running,
    'baseStatus': base,
    'dayEnd': today.end.millisecondsSinceEpoch,
    'dangerAt': timeOnDay(
      today.day,
      dangerAt,
      ledger.settings.settingsFor(today.day).rolloverHour,
    ).millisecondsSinceEpoch,
    'streak': ledger.currentStreak,
    'streakCountsToday': today.state == DayState.inProgress && !today.reached,
    'balanceMinutes': ledger.balanceMinutes,
    'last7': [
      for (var i = 6; i >= 0; i--)
        squareFor(ledger.recordFor(ledger.today.addDays(-i))),
    ],
    'nextTask': nextTaskTitle,
    'nextGoalMinutes': tomorrowSettings.dailyGoalMinutes,
    'nextBaseStatus': tomorrowSettings.isRestDay(tomorrow)
        ? statusRest
        : tomorrowBought
        ? statusDayOff
        : null,
    'nextDangerAt': timeOnDay(
      tomorrow,
      dangerAt,
      tomorrowSettings.rolloverHour,
    ).millisecondsSinceEpoch,
    'nextDayEnd': DayClock(ledger.settings)
        .endOf(tomorrow)
        .millisecondsSinceEpoch,
  };
}

/// Sends the widget data to the Android home-screen widget, and tells the
/// app when the widget was tapped.
class HomeWidgetBridge {
  static const _channel = MethodChannel('grind_tracker/widget');

  final AppController controller;
  final void Function() onOpenTimer;
  String? _lastKey;

  HomeWidgetBridge(this.controller, {required this.onOpenTimer});

  static bool get supported => Platform.isAndroid;

  void start() {
    if (!supported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'openTimer') onOpenTimer();
      return null;
    });
    controller.addListener(_push);
    _push();
    _channel
        .invokeMethod<bool>('launchedFromWidget')
        .then((v) {
          if (v == true) onOpenTimer();
        })
        .catchError((_) => null);
  }

  void stop() {
    if (!supported) return;
    controller.removeListener(_push);
    _channel.setMethodCallHandler(null);
  }

  void _push() {
    final now = controller.clock();
    final data = widgetData(
      ledger: controller.ledger,
      now: now,
      running: controller.running,
      nextTaskTitle: controller.nextUp?.title,
      dangerAt: controller.data.appSettings.dangerAt,
    );
    // While the timer runs the widget counts on its own, so a new push is
    // only needed when something other than the minutes changes.
    final key = jsonEncode({
      ...data,
      'snapshotAt': null,
      if (controller.running) 'workedMinutes': null,
    });
    if (key == _lastKey) return;
    _lastKey = key;
    unawaited(
      _channel
          .invokeMethod<void>('update', jsonEncode(data))
          .catchError((_) => null),
    );
  }
}
