import 'day.dart';

/// The settings that affect the rules in spec section 2.
///
/// Other settings (idle timeout, notification times, themes...) do not change
/// any numbers and live in the app layer.
class RuleSettings {
  /// Daily goal in minutes (default 6 h).
  final int dailyGoalMinutes;

  /// Hour (0-23, local time) at which a day ends and the next one starts.
  final int rolloverHour;

  /// Optional rest-day feature. Off by default.
  final bool restDaysEnabled;

  /// Weekdays (1 = Monday ... 7 = Sunday) that are planned rest days.
  /// Ignored while [restDaysEnabled] is false.
  final Set<int> restWeekdays;

  /// true: a short day is covered from the balance automatically.
  /// false: "ask me at rollover, cover or take the debt".
  final bool autoCoverShortDays;

  const RuleSettings({
    this.dailyGoalMinutes = 360,
    this.rolloverHour = 4,
    this.restDaysEnabled = false,
    this.restWeekdays = const {},
    this.autoCoverShortDays = true,
  })  : assert(dailyGoalMinutes > 0),
        assert(rolloverHour >= 0 && rolloverHour <= 23);

  bool isRestDay(Day day) =>
      restDaysEnabled && restWeekdays.contains(day.weekday);

  RuleSettings copyWith({
    int? dailyGoalMinutes,
    int? rolloverHour,
    bool? restDaysEnabled,
    Set<int>? restWeekdays,
    bool? autoCoverShortDays,
  }) =>
      RuleSettings(
        dailyGoalMinutes: dailyGoalMinutes ?? this.dailyGoalMinutes,
        rolloverHour: rolloverHour ?? this.rolloverHour,
        restDaysEnabled: restDaysEnabled ?? this.restDaysEnabled,
        restWeekdays: restWeekdays ?? this.restWeekdays,
        autoCoverShortDays: autoCoverShortDays ?? this.autoCoverShortDays,
      );
}

/// A version of the settings that applies from [effectiveFrom] on.
class SettingsVersion {
  final Day effectiveFrom;
  final RuleSettings settings;
  const SettingsVersion(this.effectiveFrom, this.settings);
}

/// Settings over time. The spec says a change to the goal (and to rest days)
/// only applies from the next day on, never to past days, so every change is
/// stored as a new version instead of overwriting the old value.
class SettingsHistory {
  final List<SettingsVersion> versions;

  SettingsHistory(List<SettingsVersion> versions)
      : versions = List.unmodifiable([...versions]
          ..sort((a, b) => a.effectiveFrom.compareTo(b.effectiveFrom))) {
    if (this.versions.isEmpty) {
      throw ArgumentError('SettingsHistory needs at least one version');
    }
  }

  /// One set of settings for every day.
  factory SettingsHistory.single(
          [RuleSettings settings = const RuleSettings()]) =>
      SettingsHistory([SettingsVersion(Day(1970, 1, 1), settings)]);

  /// The settings in force on [day]. Days before the first version use the
  /// first version.
  RuleSettings settingsFor(Day day) {
    var result = versions.first.settings;
    for (final v in versions) {
      if (v.effectiveFrom <= day) {
        result = v.settings;
      } else {
        break;
      }
    }
    return result;
  }

  /// Records a change made on [today]. It takes effect from tomorrow; any
  /// change already scheduled for a later day is replaced.
  SettingsHistory change({required Day today, required RuleSettings to}) {
    final from = today.next;
    return SettingsHistory([
      ...versions.where((v) => v.effectiveFrom < from),
      SettingsVersion(from, to),
    ]);
  }
}

/// Turns days into time windows and moments into days, using the rollover
/// hour in force for each day. Day D runs from D at its rollover hour to D+1
/// at D+1's rollover hour, so the windows never overlap or leave gaps even
/// when the rollover hour changes.
class DayClock {
  final SettingsHistory settings;
  const DayClock(this.settings);

  DateTime startOf(Day day) => DateTime(
      day.year, day.month, day.day, settings.settingsFor(day).rolloverHour);

  DateTime endOf(Day day) => startOf(day.next);

  /// The tracker day a local moment belongs to (03:30 on the 16th belongs to
  /// the 15th with a 04:00 rollover).
  Day dayOf(DateTime moment) {
    final t = moment.toLocal();
    var d = Day(t.year, t.month, t.day);
    while (t.isBefore(startOf(d))) {
      d = d.previous;
    }
    while (!t.isBefore(endOf(d))) {
      d = d.next;
    }
    return d;
  }
}
