/// A calendar date used as the key of a tracker "day" (the day that starts at
/// the rollover hour of this date). Arithmetic is done in UTC so it is never
/// affected by daylight saving changes.
class Day implements Comparable<Day> {
  final int year;
  final int month;
  final int day;

  const Day._(this.year, this.month, this.day);

  /// Normalised constructor: `Day(2026, 12, 32)` becomes 2027-01-01.
  factory Day(int year, int month, int day) {
    final u = DateTime.utc(year, month, day);
    return Day._(u.year, u.month, u.day);
  }

  /// Parses `yyyy-mm-dd`.
  factory Day.parse(String iso) {
    final parts = iso.split('-');
    if (parts.length != 3) throw FormatException('Not a yyyy-mm-dd date', iso);
    return Day(int.parse(parts[0]), int.parse(parts[1]), int.parse(parts[2]));
  }

  DateTime get _utc => DateTime.utc(year, month, day);

  Day addDays(int n) {
    final u = _utc.add(Duration(days: n));
    return Day._(u.year, u.month, u.day);
  }

  Day get next => addDays(1);
  Day get previous => addDays(-1);

  /// 1 = Monday ... 7 = Sunday (same as [DateTime.weekday]).
  int get weekday => _utc.weekday;

  /// Whole days from [other] to this day (positive when this is later).
  int daysSince(Day other) => _utc.difference(other._utc).inDays;

  bool isBefore(Day other) => compareTo(other) < 0;
  bool isAfter(Day other) => compareTo(other) > 0;
  bool operator <(Day other) => compareTo(other) < 0;
  bool operator <=(Day other) => compareTo(other) <= 0;
  bool operator >(Day other) => compareTo(other) > 0;
  bool operator >=(Day other) => compareTo(other) >= 0;

  @override
  int compareTo(Day other) {
    if (year != other.year) return year.compareTo(other.year);
    if (month != other.month) return month.compareTo(other.month);
    return day.compareTo(other.day);
  }

  @override
  bool operator ==(Object other) =>
      other is Day &&
      other.year == year &&
      other.month == month &&
      other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);

  /// `yyyy-mm-dd`, the id used for `days/{id}` and `purchases/{id}`.
  @override
  String toString() =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
}
