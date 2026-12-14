import 'khatmah_constants.dart';
import 'quran_data.dart';

/// An inclusive range of mushaf pages.
class PageRange {
  final int start;
  final int end;

  const PageRange(this.start, this.end);

  int get pageCount => end - start + 1;

  bool contains(PageRange other) => start <= other.start && other.end <= end;

  @override
  bool operator ==(Object other) =>
      other is PageRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'PageRange($start-$end)';
}

/// How a khatmah of any length is divided into daily portions.
///
/// - 7 days keeps the traditional seven-part division (3 → 5 → 7 → 9 → 11 →
///   13 → Al-Mufassal), which follows surah boundaries.
/// - Durations that divide 30 (3, 5, 6, 10, 15, 30) follow juz boundaries.
/// - Any other duration splits the mushaf into near-equal page ranges.
class KhatmahPlan {
  KhatmahPlan._();

  static const int defaultDays = KhatmahConstants.totalDays;

  /// Shortest allowed khatmah. Reading the Qur'an in less than three days is
  /// discouraged (Sunan Abi Dawud 1390).
  static const int minDays = 3;
  static const int maxDays = 60;

  /// Durations offered as one-tap choices when starting.
  static const List<int> presets = [3, 7, 10, 15, 30];

  static const int totalJuz = 30;

  static final Map<(int, int), List<PageRange>> _cache = {};

  static int clampDays(int days) => days.clamp(minDays, maxDays);

  /// Pages from the start of [juz] to the end of the mushaf.
  static int pagesFrom(int juz) =>
      QuranData.totalPages - juzStartPage(juz.clamp(1, totalJuz)) + 1;

  /// Longest khatmah that continues from [juz]: at least a page a day.
  static int maxDaysFrom(int juz) =>
      pagesFrom(juz) < maxDays ? pagesFrom(juz) : maxDays;

  /// The daily page ranges ("slots") of a [days]-day khatmah, in order.
  ///
  /// [fromJuz] above 1 continues a khatmah begun before the app: the plan
  /// covers only that juz to the end of the mushaf.
  static List<PageRange> slots(int days, {int fromJuz = 1}) {
    final juz = fromJuz.clamp(1, totalJuz);
    var n = days < 1 ? defaultDays : days;
    if (n > pagesFrom(juz)) n = pagesFrom(juz);
    return _cache.putIfAbsent(
      (n, juz),
      () => List.unmodifiable(_build(n, juz)),
    );
  }

  static List<PageRange> _build(int days, int fromJuz) {
    if (days == KhatmahConstants.totalDays && fromJuz == 1) {
      return [
        for (final d in KhatmahConstants.traditionalSchedule)
          PageRange(
            QuranData.startPageOf(d.startSurahIndex),
            QuranData.endPageOf(d.endSurahIndex),
          ),
      ];
    }
    final juzLeft = totalJuz - fromJuz + 1;
    if (juzLeft % days == 0) {
      final per = juzLeft ~/ days;
      return [
        for (var i = 0; i < days; i++)
          PageRange(
            juzStartPage(fromJuz + i * per),
            juzEndPage(fromJuz + (i + 1) * per - 1),
          ),
      ];
    }
    final ranges = <PageRange>[];
    var cursor = juzStartPage(fromJuz);
    for (var i = 0; i < days; i++) {
      final remainingDays = days - i;
      final remainingPages = QuranData.totalPages - cursor + 1;
      final size = (remainingPages / remainingDays).round().clamp(1, remainingPages);
      final end = i == days - 1 ? QuranData.totalPages : cursor + size - 1;
      ranges.add(PageRange(cursor, end));
      cursor = end + 1;
    }
    return ranges;
  }

  /// First page of [juz] (1..30) in the 604-page Madani mushaf.
  static int juzStartPage(int juz) => juz <= 1 ? 1 : 22 + (juz - 2) * 20;

  /// Last page of [juz] (1..30).
  static int juzEndPage(int juz) => juz >= totalJuz
      ? QuranData.totalPages
      : juzStartPage(juz + 1) - 1;

  /// Indexes of [slots] lying fully inside [range].
  static Set<int> slotsWithin(List<PageRange> slots, PageRange range) => {
        for (var i = 0; i < slots.length; i++)
          if (range.contains(slots[i])) i,
      };

  /// Whether every slot of a [days]-day khatmah is covered by [read] ranges.
  static bool isComplete(
    int days,
    Iterable<PageRange> read, {
    int fromJuz = 1,
  }) {
    final plan = slots(days, fromJuz: fromJuz);
    return coveredSlots(plan, read).length >= plan.length;
  }

  /// Indexes of [slots] whose every page is inside the union of [read].
  static Set<int> coveredSlots(List<PageRange> slots, Iterable<PageRange> read) {
    final pages = List<bool>.filled(QuranData.totalPages + 2, false);
    for (final r in read) {
      for (var p = r.start.clamp(1, QuranData.totalPages);
          p <= r.end.clamp(1, QuranData.totalPages);
          p++) {
        pages[p] = true;
      }
    }
    final covered = <int>{};
    for (var i = 0; i < slots.length; i++) {
      var all = true;
      for (var p = slots[i].start; p <= slots[i].end; p++) {
        if (!pages[p]) {
          all = false;
          break;
        }
      }
      if (all) covered.add(i);
    }
    return covered;
  }
}
