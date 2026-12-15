import 'package:grind_core/grind_core.dart';

import '../data/models.dart';

/// One notification to schedule (spec section 5).
class PlannedNotification {
  /// Stable per kind and day, so a new plan replaces the old one.
  final int id;
  final DateTime at;
  final String title;
  final String body;
  final String kind;

  const PlannedNotification(this.id, this.at, this.kind, this.title, this.body);

  @override
  String toString() => '$kind ${at.toIso8601String()} "$title" "$body"';
}

/// "2h", "45m" or "3h 10m", as in the spec's examples.
String dur(int minutes) {
  final h = minutes ~/ 60, m = minutes % 60;
  if (h == 0) return '${m}m';
  return m == 0 ? '${h}h' : '${h}h ${m}m';
}

/// Every id [planNotifications] can use, for clearing an old plan.
final allPlanIds = [
  for (final day in [0, 100])
    for (final slot in [1, 2, 3, for (var i = 10; i < 20; i++) i]) day + slot,
];

/// Streak counts that get a celebration.
const streakMilestones = [7, 14, 30, 50, 100];

/// The local time [minuteOfDay] belongs to on tracker [day]: times before
/// the rollover hour fall after midnight, on the next calendar date.
DateTime timeOnDay(Day day, int minuteOfDay, int rolloverHour) {
  final t = DateTime(
    day.year,
    day.month,
    day.day,
    minuteOfDay ~/ 60,
    minuteOfDay % 60,
  );
  return minuteOfDay < rolloverHour * 60 ? t.add(const Duration(days: 1)) : t;
}

/// true when [t] falls inside the quiet hours (they may wrap past midnight).
bool isQuiet(DateTime t, AppSettings s) {
  if (s.quietStart == s.quietEnd) return false;
  final m = t.hour * 60 + t.minute;
  return s.quietStart < s.quietEnd
      ? m >= s.quietStart && m < s.quietEnd
      : m >= s.quietStart || m < s.quietEnd;
}

/// The notifications to schedule from [now] for today and tomorrow.
///
/// Texts are written for the moment they fire: while the timer runs, they
/// assume it keeps running. Every change in the data makes a new plan, so a
/// goal reached on the other device cancels what is no longer true.
/// Tomorrow's are a best guess (no work yet, no new debt) and are replaced
/// once the app runs that day.
List<PlannedNotification> planNotifications({
  required Ledger ledger,
  required AppSettings settings,
  required DateTime now,
  required bool running,
}) {
  if (!settings.notificationsOn) return const [];
  final out = <PlannedNotification>[];
  final today = ledger.todayRecord;
  if (today == null) return out;

  void plan(
    Day day, {
    required int worked,
    required int required,
    required int debtOwed,
    required int streak,
    required bool startedYet,
    required DateTime? runningSince,
    required int dayIndex,
  }) {
    final rs = ledger.settings.settingsFor(day);
    if (rs.isRestDay(day)) return;
    if (ledger.purchases.any((p) => p.day == day && p.cancelledAt == null)) {
      return;
    }
    int workedAt(DateTime t) {
      if (runningSince == null) return worked;
      final from = runningSince.isAfter(now) ? runningSince : now;
      return worked + (t.isAfter(from) ? t.difference(from).inMinutes : 0);
    }

    void add(int slot, String kind, int minute, String title, String body) {
      final at = timeOnDay(day, minute, rs.rolloverHour);
      if (!at.isAfter(now) || isQuiet(at, settings)) return;
      out.add(
        PlannedNotification(dayIndex * 100 + slot, at, kind, title, body),
      );
    }

    if (debtOwed > 0) {
      add(
        1,
        'debt',
        settings.debtMorningAt,
        'Debt day',
        'You owe ${dur(debtOwed)} today. Total needed: ${dur(required)}.',
      );
    }
    if (!startedYet && runningSince == null) {
      add(
        2,
        'start',
        settings.startNudgeAt,
        'Time to start',
        'The timer hasn\'t started today. ${dur(required)} to go.',
      );
    }
    final checks = [...settings.progressChecksAt]..sort();
    for (var i = 0; i < checks.length && i < 10; i++) {
      final at = timeOnDay(day, checks[i], rs.rolloverHour);
      final w = workedAt(at);
      if (w >= required) continue;
      add(
        10 + i,
        'progress',
        checks[i],
        'Progress',
        '${dur(w)} done, ${dur(required - w)} left.',
      );
    }
    final dangerTime = timeOnDay(day, settings.dangerAt, rs.rolloverHour);
    final wd = workedAt(dangerTime);
    if (wd < required) {
      add(
        3,
        'danger',
        settings.dangerAt,
        'Streak at risk',
        streak > 0
            ? 'Streak of $streak at risk. ${dur(required - wd)} left.'
            : 'Today\'s goal is at risk. ${dur(required - wd)} left.',
      );
    }
  }

  final inProgress = today.state == DayState.inProgress;
  if (inProgress && !today.reached) {
    plan(
      ledger.today,
      worked: today.workedMinutes,
      required: today.requiredMinutes,
      debtOwed: today.debtOwedMinutes,
      streak: ledger.currentStreak,
      startedYet: today.workedMinutes > 0,
      runningSince: running ? now : null,
      dayIndex: 0,
    );
  }

  // Tomorrow, assuming today ends as the plan above expects.
  final tomorrow = ledger.today.next;
  final goal = ledger.settings.settingsFor(tomorrow).dailyGoalMinutes;
  plan(
    tomorrow,
    worked: 0,
    required: goal,
    debtOwed: 0,
    // Today's count: if today ends short, debt or the balance may keep it.
    streak: ledger.currentStreak,
    startedYet: false,
    runningSince: null,
    dayIndex: 1,
  );
  out.sort((a, b) => a.at.compareTo(b.at));
  return out;
}

/// The streak milestone just reached, if [after] crossed one that [before]
/// hadn't.
int? streakMilestoneReached(int before, int after) {
  for (final m in streakMilestones) {
    if (before < m && after >= m) return m;
  }
  return null;
}

/// The notification for a streak milestone.
PlannedNotification streakNotification(int count, DateTime now) =>
    PlannedNotification(
      900 + count,
      now,
      'streak',
      '$count-day streak',
      'That\'s $count days in a row. Keep it going tomorrow.',
    );
