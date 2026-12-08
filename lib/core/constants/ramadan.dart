import '../utils/date_utils.dart';

/// Expected Ramadan dates from the Umm al-Qura calendar. The moon sighting may
/// move them by a day, so they are only a starting point the reader can change.
class Ramadan {
  final DateTime start;

  /// 29 or 30.
  final int days;

  const Ramadan._(this.start, this.days);

  DateTime get last => DateTime(start.year, start.month, start.day + days - 1);

  static final List<Ramadan> _known = [
    Ramadan._(DateTime(2026, 2, 18), 30),
    Ramadan._(DateTime(2027, 2, 8), 29),
    Ramadan._(DateTime(2028, 1, 28), 29),
    Ramadan._(DateTime(2029, 1, 16), 29),
    Ramadan._(DateTime(2030, 1, 5), 30),
    Ramadan._(DateTime(2030, 12, 26), 29),
    Ramadan._(DateTime(2031, 12, 16), 29),
    Ramadan._(DateTime(2032, 12, 4), 30),
    Ramadan._(DateTime(2033, 11, 23), 30),
    Ramadan._(DateTime(2034, 11, 12), 30),
    Ramadan._(DateTime(2035, 11, 1), 30),
    Ramadan._(DateTime(2036, 10, 21), 29),
    Ramadan._(DateTime(2037, 10, 10), 30),
    Ramadan._(DateTime(2038, 9, 30), 29),
    Ramadan._(DateTime(2039, 9, 19), 30),
    Ramadan._(DateTime(2040, 9, 8), 29),
    Ramadan._(DateTime(2041, 8, 28), 30),
    Ramadan._(DateTime(2042, 8, 17), 30),
    Ramadan._(DateTime(2043, 8, 6), 30),
    Ramadan._(DateTime(2044, 7, 26), 29),
    Ramadan._(DateTime(2045, 7, 16), 29),
  ];

  /// The Ramadan [day] is in, or else the next one. Null past the known years.
  static Ramadan? around(DateTime day) {
    for (final r in _known) {
      if (AppDateUtils.calendarDaysBetween(r.start, day) < r.days) return r;
    }
    return null;
  }

  /// Whether [day] is in Ramadan. The day before counts too when [orEve]:
  /// the sighting may start the month a day early.
  static bool contains(DateTime day, {bool orEve = false}) {
    final r = around(day);
    return r != null &&
        AppDateUtils.calendarDaysBetween(r.start, day) >= (orEve ? -1 : 0);
  }
}
