import 'day.dart';

/// A stored work session (`sessions/{id}`). Minutes always come from the two
/// timestamps; nothing is typed in.
class Session {
  final String id;
  final DateTime start;

  /// null while the timer is still running; the ledger then uses "now".
  final DateTime? end;
  final String device;
  final String? taskId;

  /// Entered by hand for a forgotten timer. Shown, but never counted for the
  /// streak or the balance.
  final bool manual;

  /// Idle time the user chose to keep after the "Were you working?" prompt.
  /// It counts like timer time and is only marked for stats.
  final bool idleKept;

  const Session({
    required this.id,
    required this.start,
    this.end,
    this.device = 'unknown',
    this.taskId,
    this.manual = false,
    this.idleKept = false,
  });
}

/// A bought day off (`purchases/{date}`).
class Purchase {
  final Day day;
  final DateTime boughtAt;

  /// What was taken from the balance (the goal in force for [day]).
  final int costMinutes;

  /// When it was cancelled, if it was. A cancellation only counts if it
  /// happened before the day started.
  final DateTime? cancelledAt;

  const Purchase({
    required this.day,
    required this.boughtAt,
    required this.costMinutes,
    this.cancelledAt,
  });

  Purchase cancel(DateTime at) => Purchase(
      day: day, boughtAt: boughtAt, costMinutes: costMinutes, cancelledAt: at);
}

/// The user's answer when "cover automatically" is off and a short day could
/// have been covered by the balance.
enum CoverChoice { cover, debt }
