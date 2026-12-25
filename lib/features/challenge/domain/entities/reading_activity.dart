import '../../../../core/utils/date_utils.dart';
import 'challenge.dart';

/// Pages read per calendar day, across every khatmah and Friday's Al-Kahf.
/// Pages count on the date they were marked, so a late check-in or a portion
/// read ahead lands on the day the reading actually happened, and a day read
/// only in part still counts for what was read.
class ReadingActivity {
  /// Date-only keys (local midnight) to pages finished that day.
  final Map<DateTime, int> pagesByDay;

  const ReadingActivity(this.pagesByDay);

  /// [others] are pages read outside a khatmah (Al-Kahf on Fridays).
  factory ReadingActivity.from(Iterable<Challenge> challenges, {Map<DateTime, int> others = const {}}) {
    final byDay = {...others};
    final today = AppDateUtils.dateOnly(DateTime.now());
    final seen = <String>{};
    for (final c in challenges) {
      // The active khatmah can also sit in history; count it once.
      if (!seen.add(c.id)) continue;
      for (final p in c.portions) {
        // Read ahead of its day, and never dated: today at the latest.
        final scheduled = c.dateForDay(p.dayNumber);
        p.pagesByDate(scheduled.isAfter(today) ? today : scheduled).forEach((day, pages) {
          byDay[day] = (byDay[day] ?? 0) + pages;
        });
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
