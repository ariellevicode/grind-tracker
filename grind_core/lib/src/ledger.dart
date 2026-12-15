import 'day.dart';
import 'records.dart';
import 'settings.dart';

/// The state of one tracker day. Spec states plus the "not settled yet" ones.
enum DayState {
  /// Reached goal + any debt owed for the day.
  productive,

  /// Missed, then saved because the next work day reached goal + debt.
  saved,

  /// Ended short, the shortfall was covered by the balance.
  covered,

  /// Bought day off.
  bought,

  /// Missed for good. Breaks the streak.
  missed,

  /// Planned rest day (only when the rest-day feature is on).
  rest,

  /// Missed with debt; the next work day decides between saved and missed.
  /// Does not break the streak yet.
  debtPending,

  /// "Ask me at rollover" is on and the answer hasn't come yet. Does not
  /// break the streak.
  awaitingChoice,

  /// Today, not over yet.
  inProgress,
}

extension DayStateRules on DayState {
  /// Adds one to the streak.
  bool get countsForStreak =>
      this == DayState.productive ||
      this == DayState.saved ||
      this == DayState.covered ||
      this == DayState.bought;

  /// Ends the streak.
  bool get breaksStreak => this == DayState.missed;
}

/// Everything the ledger knows about one day (the `days/{yyyy-mm-dd}` cache).
class DayRecord {
  final Day day;
  final DateTime start;
  final DateTime end;
  final bool closed;
  final DayState state;

  /// Goal in force for the day from settings (the cost of a bought day).
  final int goalMinutes;

  /// Debt from an earlier missed day that this day had to pay (0 if none).
  final int debtOwedMinutes;

  /// What the day had to reach to be productive: goal + debt, or 0 when
  /// bought or rest.
  final int requiredMinutes;

  /// Timer minutes, idle-kept included. The only minutes that count.
  final int workedMinutes;

  /// Part of [workedMinutes] that is kept idle time (stats only).
  final int idleKeptMinutes;

  /// Manual minutes. Shown, never counted.
  final int manualMinutes;

  /// Debt this day left for the next work day (0 if none).
  final int debtCreatedMinutes;

  /// What the day added to the balance. null until the day is over.
  final int? netChangeMinutes;

  /// The balance at the moment the day ended (costs of days off bought by
  /// then already taken). null until the day is over.
  final int? balanceAfterMinutes;

  const DayRecord({
    required this.day,
    required this.start,
    required this.end,
    required this.closed,
    required this.state,
    required this.goalMinutes,
    required this.debtOwedMinutes,
    required this.requiredMinutes,
    required this.workedMinutes,
    required this.idleKeptMinutes,
    required this.manualMinutes,
    required this.debtCreatedMinutes,
    required this.netChangeMinutes,
    required this.balanceAfterMinutes,
  });

  /// Today only: the day's requirement is already met (or it is bought).
  bool get reached =>
      state == DayState.bought ||
      (requiredMinutes > 0 && workedMinutes >= requiredMinutes);

  int get remainingMinutes =>
      requiredMinutes - workedMinutes > 0 ? requiredMinutes - workedMinutes : 0;
}

/// The debt meter.
class DebtStatus {
  /// The missed day the debt comes from.
  final Day fromDay;

  /// Minutes owed on top of the goal.
  final int owedMinutes;

  /// The work day that must reach goal + debt.
  final Day dueDay;

  /// End of [dueDay] (the rollover).
  final DateTime deadline;

  /// How much of the debt is already paid on the due day. Minutes go to the
  /// goal first and to the debt after, because the day only counts once it
  /// reaches goal + debt in total.
  final int paidMinutes;

  const DebtStatus({
    required this.fromDay,
    required this.owedMinutes,
    required this.dueDay,
    required this.deadline,
    required this.paidMinutes,
  });

  int get leftMinutes => owedMinutes - paidMinutes;
}

enum BuyRefusal {
  beforeFirstDay,
  dayEnded,
  restDay,
  alreadyBought,
  notEnoughBalance,
}

class BuyCheck {
  final bool allowed;
  final BuyRefusal? refusal;

  /// What buying would take from the balance.
  final int costMinutes;

  /// The balance it was checked against.
  final int balanceMinutes;

  const BuyCheck._(
      this.allowed, this.refusal, this.costMinutes, this.balanceMinutes);
}

/// The whole rule engine. Give it the raw data (sessions, purchases, settings
/// history, cover answers) and a "now"; it rebuilds every day from scratch,
/// so the cached `days/*` documents can always be thrown away and rebuilt.
class Ledger {
  /// First day of use. The balance starts at 0 here.
  final Day firstDay;
  final DateTime now;
  final SettingsHistory settings;
  final List<Session> sessions;
  final List<Purchase> purchases;
  final Map<Day, CoverChoice> coverChoices;
  final DayClock clock;

  late final Day today;

  /// One record per day from [firstDay] to today (empty before first day).
  late final List<DayRecord> days;
  late final int currentStreak;
  late final int bestStreak;

  /// The net balance right now, in minutes.
  late final int balanceMinutes;

  /// Debt still owed, if any.
  late final DebtStatus? debt;

  /// The day waiting for a cover-or-debt answer, if any.
  late final Day? awaitingChoice;

  Ledger({
    required this.firstDay,
    required this.now,
    required this.settings,
    this.sessions = const [],
    this.purchases = const [],
    this.coverChoices = const {},
  }) : clock = DayClock(settings) {
    today = clock.dayOf(now);
    _build();
  }

  DayRecord? get todayRecord =>
      days.isNotEmpty && days.last.day == today ? days.last : null;

  DayRecord? recordFor(Day day) {
    if (days.isEmpty || day < firstDay || day > today) return null;
    return days[day.daysSince(firstDay)];
  }

  // ---------------------------------------------------------------- purchases

  /// A cancellation only counts if it was made before the day started.
  bool _validlyCancelled(Purchase p) =>
      p.cancelledAt != null && p.cancelledAt!.isBefore(clock.startOf(p.day));

  /// Whether [p] was in force at moment [t].
  bool _purchaseActiveAt(Purchase p, DateTime t) {
    if (p.boughtAt.isAfter(t)) return false;
    if (p.boughtAt.isAfter(now)) return false;
    if (!p.boughtAt.isBefore(clock.endOf(p.day))) return false;
    if (settings.settingsFor(p.day).isRestDay(p.day)) return false;
    if (_validlyCancelled(p) && !p.cancelledAt!.isAfter(t)) return false;
    return true;
  }

  Purchase? _purchaseFor(Day day) {
    for (final p in purchases) {
      if (p.day == day && _purchaseActiveAt(p, now)) return p;
    }
    return null;
  }

  /// Can [day] be bought right now?
  BuyCheck checkBuy(Day day) {
    final cost = settings.settingsFor(day).dailyGoalMinutes;
    BuyCheck no(BuyRefusal r) => BuyCheck._(false, r, cost, balanceMinutes);
    if (day < firstDay) return no(BuyRefusal.beforeFirstDay);
    if (!now.isBefore(clock.endOf(day)) || day < today) {
      return no(BuyRefusal.dayEnded);
    }
    if (settings.settingsFor(day).isRestDay(day)) return no(BuyRefusal.restDay);
    if (_purchaseFor(day) != null) return no(BuyRefusal.alreadyBought);
    if (balanceMinutes < cost) return no(BuyRefusal.notEnoughBalance);
    return BuyCheck._(true, null, cost, balanceMinutes);
  }

  /// Makes the purchase record for [day], or throws if not allowed.
  Purchase buy(Day day) {
    final check = checkBuy(day);
    if (!check.allowed) {
      throw StateError('Cannot buy $day: ${check.refusal!.name}');
    }
    return Purchase(day: day, boughtAt: now, costMinutes: check.costMinutes);
  }

  /// A purchase can be cancelled until its day starts.
  bool canCancel(Purchase p) =>
      p.cancelledAt == null &&
      _purchaseActiveAt(p, now) &&
      now.isBefore(clock.startOf(p.day));

  // ------------------------------------------------------------------ minutes

  Map<Day, int> _splitSeconds(List<(DateTime, DateTime)> intervals) {
    final out = <Day, int>{};
    for (final (s, e) in intervals) {
      var d = clock.dayOf(s);
      var cursor = s;
      while (cursor.isBefore(e)) {
        final dayEnd = clock.endOf(d);
        final segEnd = e.isBefore(dayEnd) ? e : dayEnd;
        out[d] = (out[d] ?? 0) + segEnd.difference(cursor).inSeconds;
        cursor = segEnd;
        d = d.next;
      }
    }
    return out;
  }

  /// Clips sessions to [firstDay start, now] and merges overlaps, so time
  /// from two overlapping sessions is never counted twice.
  List<(DateTime, DateTime)> _intervals(Iterable<Session> list,
      {bool merge = true}) {
    final lower = clock.startOf(firstDay);
    final raw = <(DateTime, DateTime)>[];
    for (final s in list) {
      var a = s.start;
      var b = s.end ?? now;
      if (b.isAfter(now)) b = now;
      if (a.isBefore(lower)) a = lower;
      if (b.isAfter(a)) raw.add((a, b));
    }
    raw.sort((x, y) => x.$1.compareTo(y.$1));
    if (!merge) return raw;
    final merged = <(DateTime, DateTime)>[];
    for (final iv in raw) {
      if (merged.isNotEmpty && !iv.$1.isAfter(merged.last.$2)) {
        final last = merged.removeLast();
        merged.add((last.$1, iv.$2.isAfter(last.$2) ? iv.$2 : last.$2));
      } else {
        merged.add(iv);
      }
    }
    return merged;
  }

  // -------------------------------------------------------------------- build

  void _build() {
    if (today < firstDay) {
      days = const [];
      currentStreak = 0;
      bestStreak = 0;
      balanceMinutes = 0;
      debt = null;
      awaitingChoice = null;
      return;
    }

    final timed = _splitSeconds(_intervals(sessions.where((s) => !s.manual)));
    final idle = _splitSeconds(
        _intervals(sessions.where((s) => !s.manual && s.idleKept)));
    final manual = _splitSeconds(
        _intervals(sessions.where((s) => s.manual), merge: false));
    int mins(Map<Day, int> m, Day d) => (m[d] ?? 0) ~/ 60;

    final b = <_Builder>[];
    var closedSum = 0; // sum of net changes of closed days
    _PendingDebt? pending;
    Day? waiting;

    for (var d = firstDay; d <= today; d = d.next) {
      final s = settings.settingsFor(d);
      final closed = d < today;
      final x = _Builder(
        day: d,
        start: clock.startOf(d),
        end: clock.endOf(d),
        closed: closed,
        goal: s.dailyGoalMinutes,
        worked: mins(timed, d),
        idleKept: mins(idle, d),
        manual: mins(manual, d),
      );
      b.add(x);
      final purchase = _purchaseFor(d);

      if (s.isRestDay(d)) {
        // Rest: no balance change, debt waits for the next work day.
        x.state = DayState.rest;
        if (closed) x.net = 0;
      } else if (purchase != null) {
        // Bought: goal 0, net = worked - cost. Debt waits for the next work
        // day (ASSUMPTIONS.md #4).
        x.state = DayState.bought;
        if (closed) x.net = x.worked - purchase.costMinutes;
      } else {
        x.debtOwed = pending?.minutes ?? 0;
        x.required = x.goal + x.debtOwed;
        if (!closed) {
          x.state = DayState.inProgress;
        } else {
          // Settle the debt from the earlier missed day.
          if (pending != null) {
            b[pending.index].state =
                x.worked >= x.required ? DayState.saved : DayState.missed;
            pending = null;
          }
          x.net = x.worked - x.goal;
          final balanceAfter = closedSum + x.net! - _openCostsAt(x.end, d);
          if (x.worked >= x.required) {
            x.state = DayState.productive;
          } else if (x.worked >= x.goal) {
            // Met its own goal but not goal + debt: not productive, the
            // streak resets, no new debt (ASSUMPTIONS.md #2).
            x.state = DayState.missed;
          } else if (balanceAfter >= 0 && x.debtOwed == 0) {
            final choice =
                s.autoCoverShortDays ? CoverChoice.cover : coverChoices[d];
            if (choice == CoverChoice.debt) {
              x.debtCreated = x.goal - x.worked;
              x.state = DayState.debtPending;
              pending = _PendingDebt(b.length - 1, x.debtCreated);
            } else if (choice == null && d.next == today) {
              // Still waiting for the answer (ASSUMPTIONS.md #3).
              x.state = DayState.awaitingChoice;
              waiting = d;
            } else {
              x.state = DayState.covered;
            }
          } else {
            // Balance can't cover it: debt for the next work day.
            x.debtCreated = x.goal - x.worked;
            x.state = DayState.debtPending;
            pending = _PendingDebt(b.length - 1, x.debtCreated);
          }
        }
      }
      if (closed) {
        closedSum += x.net!;
        x.balanceAfter = closedSum - _openCostsAt(x.end, d);
      }
    }

    days = List.unmodifiable(b.map((x) => x.build()));

    // Streak: productive / saved / covered / bought add one, missed ends it,
    // everything else (rest, pending, today not reached yet) is neutral.
    var run = 0, best = 0;
    for (final r in days) {
      if (r.state == DayState.inProgress) {
        if (r.reached) run++;
      } else if (r.state.countsForStreak) {
        run++;
      } else if (r.state.breaksStreak) {
        run = 0;
      }
      if (run > best) best = run;
    }
    currentStreak = run;
    bestStreak = best;

    // Balance now: closed days, minus days off already paid for but not over,
    // plus work already done today if today is bought.
    final t = todayRecord!;
    balanceMinutes = closedSum -
        _openCostsAt(now, today.previous) +
        (t.state == DayState.bought ? t.workedMinutes : 0);

    awaitingChoice = waiting;

    if (pending == null) {
      debt = null;
    } else {
      final from = b[pending.index].day;
      final due = _nextWorkDay(from);
      final dueRecord = recordFor(due);
      final paid = dueRecord == null
          ? 0
          : (dueRecord.workedMinutes - dueRecord.goalMinutes)
              .clamp(0, pending.minutes);
      debt = DebtStatus(
        fromDay: from,
        owedMinutes: pending.minutes,
        dueDay: due,
        deadline: clock.endOf(due),
        paidMinutes: paid,
      );
    }
  }

  /// Costs of purchases in force at [t] for days after [closedThrough]
  /// (their cost is already taken from the balance, their day isn't over).
  int _openCostsAt(DateTime t, Day closedThrough) {
    var sum = 0;
    final seen = <Day>{};
    for (final p in purchases) {
      if (p.day > closedThrough &&
          !seen.contains(p.day) &&
          _purchaseActiveAt(p, t)) {
        seen.add(p.day);
        sum += p.costMinutes;
      }
    }
    return sum;
  }

  Day _nextWorkDay(Day after) {
    var d = after.next;
    for (var i = 0; i < 366; i++, d = d.next) {
      if (!settings.settingsFor(d).isRestDay(d) && _purchaseFor(d) == null) {
        return d;
      }
    }
    return after.next;
  }
}

class _PendingDebt {
  final int index;
  final int minutes;
  _PendingDebt(this.index, this.minutes);
}

class _Builder {
  final Day day;
  final DateTime start, end;
  final bool closed;
  final int goal, worked, idleKept, manual;
  DayState state = DayState.inProgress;
  int debtOwed = 0, required = 0, debtCreated = 0;
  int? net, balanceAfter;

  _Builder({
    required this.day,
    required this.start,
    required this.end,
    required this.closed,
    required this.goal,
    required this.worked,
    required this.idleKept,
    required this.manual,
  });

  DayRecord build() => DayRecord(
        day: day,
        start: start,
        end: end,
        closed: closed,
        state: state,
        goalMinutes: goal,
        debtOwedMinutes: debtOwed,
        requiredMinutes: required,
        workedMinutes: worked,
        idleKeptMinutes: idleKept,
        manualMinutes: manual,
        debtCreatedMinutes: debtCreated,
        netChangeMinutes: net,
        balanceAfterMinutes: balanceAfter,
      );
}
