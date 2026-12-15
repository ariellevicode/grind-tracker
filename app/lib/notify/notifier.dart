import 'dart:async';

import '../app_controller.dart';
import 'plan.dart';

/// Ids outside the planned range (plan ids are 0 to 199).
const timerNotificationId = 500;
const stillWorkingBaseId = 510;
const stillWorkingCount = 4;

/// Hours of non-stop timer on the phone before "Still working?".
const stillWorkingEvery = Duration(hours: 3);

/// What the notifier needs from the system. [LocalNotifications] is the real
/// one; tests use a fake.
abstract class NotificationSink {
  Future<void> schedule(PlannedNotification n);
  Future<void> cancel(int id);
  Future<void> showNow(PlannedNotification n);

  /// The ongoing "timer running" notification, with a counting clock
  /// from [since].
  Future<void> showTimer({required DateTime since, required String body});
}

/// Keeps the scheduled notifications in step with the data: every change
/// makes a new plan, and only what changed is cancelled or scheduled.
class Notifier {
  final AppController controller;
  final NotificationSink sink;

  /// The ongoing timer notification and "Still working?" are for the phone,
  /// which has no idle check. The laptop has its tray icon.
  final bool timerNotifications;

  Map<int, String> _scheduled = {};
  bool _timerShown = false;
  Map<int, DateTime> _stillWorking = {};
  int? _lastStreak;
  Timer? _debounce;
  bool _busy = false;
  bool _again = false;

  Notifier(this.controller, this.sink, {required this.timerNotifications});

  void start() {
    _lastStreak = controller.ledger.currentStreak;
    controller.addListener(_changed);
    unawaited(() async {
      // Clear what an earlier run of the app scheduled, then plan afresh.
      for (final id in [...allPlanIds, ..._stillWorkingIds]) {
        await sink.cancel(id);
      }
      await sync();
    }());
  }

  static final _stillWorkingIds = [
    for (var i = 0; i < stillWorkingCount; i++) stillWorkingBaseId + i,
  ];

  void stop() {
    controller.removeListener(_changed);
    _debounce?.cancel();
  }

  void _changed() {
    _celebrate();
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), () => unawaited(sync()));
  }

  /// A streak milestone is celebrated on the device that reached it: the
  /// one running the timer, or this one when no timer runs.
  void _celebrate() {
    final now = controller.ledger.currentStreak;
    final before = _lastStreak ?? now;
    _lastStreak = now;
    if (!controller.data.appSettings.notificationsOn) return;
    final m = streakMilestoneReached(before, now);
    if (m == null) return;
    final t = controller.data.timer;
    if (t != null && t.device != controller.device) return;
    unawaited(sink.showNow(streakNotification(m, controller.clock())));
  }

  /// Brings the system in line with the current plan.
  Future<void> sync() async {
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      do {
        _again = false;
        await _syncOnce();
      } while (_again);
    } finally {
      _busy = false;
    }
  }

  Future<void> _syncOnce() async {
    final now = controller.clock();
    final plan = planNotifications(
      ledger: controller.ledger,
      settings: controller.data.appSettings,
      now: now,
      running: controller.running,
    );
    final next = {
      for (final n in plan) n.id: '${n.at.toIso8601String()}|${n.body}',
    };
    for (final id in _scheduled.keys) {
      if (!next.containsKey(id)) await sink.cancel(id);
    }
    for (final n in plan) {
      if (_scheduled[n.id] != next[n.id]) await sink.schedule(n);
    }
    _scheduled = next;

    if (!timerNotifications) return;
    final t = controller.data.timer;
    final mine = t != null && t.running && t.device == controller.device;
    if (mine) {
      final task = controller.taskById(t.taskId)?.title;
      await sink.showTimer(
        since: now.subtract(controller.runElapsed),
        body: task ?? 'No task picked',
      );
      _timerShown = true;
      final segmentStart = t.segmentStart!;
      final want = <int, DateTime>{};
      for (var i = 0; i < stillWorkingCount; i++) {
        final at = segmentStart.add(stillWorkingEvery * (i + 1));
        if (!at.isAfter(now)) continue;
        final id = stillWorkingBaseId + i;
        want[id] = at;
        if (_stillWorking[id] != at) {
          final hours = stillWorkingEvery.inHours * (i + 1);
          await sink.schedule(
            PlannedNotification(
              id,
              at,
              'still',
              'Still working?',
              'The timer has run for ${hours}h without a break. Tap to '
                  'pause it if you stopped.',
            ),
          );
        }
      }
      for (final id in _stillWorking.keys) {
        if (!want.containsKey(id)) await sink.cancel(id);
      }
      _stillWorking = want;
    } else {
      if (_timerShown) await sink.cancel(timerNotificationId);
      _timerShown = false;
      for (final id in _stillWorking.keys) {
        await sink.cancel(id);
      }
      _stillWorking = {};
    }
  }
}
