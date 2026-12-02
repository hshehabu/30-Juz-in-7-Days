import '../../../../core/utils/date_utils.dart';
import 'challenge.dart';

/// Pages finished per calendar day, across every khatmah. A day's reading
/// counts on the date it was marked done, so a late check-in or a portion
/// read ahead lands on the day the reading actually happened.
class ReadingActivity {
  /// Date-only keys (local midnight) to pages finished that day.
  final Map<DateTime, int> pagesByDay;

  const ReadingActivity(this.pagesByDay);

  factory ReadingActivity.from(Iterable<Challenge> challenges) {
    final byDay = <DateTime, int>{};
    final seen = <String>{};
    for (final c in challenges) {
      // The active khatmah can also sit in history; count it once.
      if (!seen.add(c.id)) continue;
      for (final p in c.portions) {
        final at = p.completedAt;
        if (!p.isCompleted || at == null) continue;
        final day = AppDateUtils.dateOnly(at);
        byDay[day] = (byDay[day] ?? 0) + p.pageCount;
      }
    }
    return ReadingActivity(byDay);
  }

  /// The earliest day with reading, if any.
  DateTime? get firstDay {
    DateTime? first;
    for (final d in pagesByDay.keys) {
      if (first == null || d.isBefore(first)) first = d;
    }
    return first;
  }

  int pagesOn(DateTime day) => pagesByDay[AppDateUtils.dateOnly(day)] ?? 0;

  /// Pages finished in [year]/[month].
  int pagesInMonth(int year, int month) {
    var sum = 0;
    pagesByDay.forEach((d, pages) {
      if (d.year == year && d.month == month) sum += pages;
    });
    return sum;
  }

  /// Total pages and days with reading from [from] to [to], both included.
  ({int pages, int days}) between(DateTime from, DateTime to) {
    final a = AppDateUtils.dateOnly(from);
    final b = AppDateUtils.dateOnly(to);
    var pages = 0;
    var days = 0;
    pagesByDay.forEach((d, p) {
      if (!d.isBefore(a) && !d.isAfter(b) && p > 0) {
        pages += p;
        days++;
      }
    });
    return (pages: pages, days: days);
  }
}
