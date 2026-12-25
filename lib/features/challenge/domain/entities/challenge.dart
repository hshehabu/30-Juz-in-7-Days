import 'package:flutter/material.dart';
import '../../../../core/constants/khatmah_constants.dart';
import '../../../../core/constants/khatmah_plan.dart';
import '../../../../core/constants/quran_data.dart';
import '../../../../core/utils/date_utils.dart';
import 'day_portion.dart';

class Challenge {
  final String id;
  final DateTime startDate;
  final DateTime endDate;
  final List<DayPortion> portions;
  final int reminderHour;
  final int reminderMinute;
  final bool isCompleted;
  final DateTime createdAt;

  /// Length of this khatmah in days (7 by default).
  final int totalDays;

  /// The juz this khatmah begins at: 1, or later when the reader continues a
  /// khatmah already partway through. The plan covers this juz to the end.
  final int startJuz;

  /// The day arranged to hold all of Al-Kahf on a Friday, if one was.
  final int? kahfDay;

  const Challenge({
    required this.id,
    required this.startDate,
    required this.endDate,
    required this.portions,
    required this.reminderHour,
    required this.reminderMinute,
    this.isCompleted = false,
    required this.createdAt,
    this.totalDays = KhatmahConstants.totalDays,
    this.startJuz = 1,
    this.kahfDay,
  });

  TimeOfDay get reminderTime =>
      TimeOfDay(hour: reminderHour, minute: reminderMinute);

  /// The plan's daily page ranges. Progress is measured by how many of these
  /// are fully read, so an adjusted portion that absorbs a missed day counts
  /// for both days.
  List<PageRange> get slots => KhatmahPlan.slots(totalDays, fromJuz: startJuz, kahfDay: kahfDay);

  /// Juz in this khatmah's plan: 30, or fewer when it continues from later on.
  int get juzInPlan => KhatmahPlan.totalJuz - startJuz + 1;

  /// Day index (1..totalDays) based on today's date relative to startDate.
  /// 0 or less before the start; above totalDays once the period has passed.
  int get currentDayNumber => AppDateUtils.calculateCurrentDayNumber(startDate);

  /// Clamped day number for display (1..totalDays).
  int get displayDayNumber => currentDayNumber.clamp(1, totalDays);

  /// Today is within the period and the khatmah is not finished.
  bool get isActive {
    final day = currentDayNumber;
    return day >= 1 && day <= totalDays && !isAllPortionsCompleted;
  }

  /// The period has passed without finishing.
  bool get isExpired => currentDayNumber > totalDays && !isAllPortionsCompleted;

  /// Begun and not all read: its pages can still be read and marked, also
  /// after its last day.
  bool get isOpen => currentDayNumber >= 1 && !isAllPortionsCompleted;

  /// Scheduled to begin on a future date.
  bool get isUpcoming => currentDayNumber < 1 && !isAllPortionsCompleted;

  /// Calendar days until Day 1 (0 once begun).
  int get daysUntilStart {
    final day = currentDayNumber;
    return day < 1 ? 1 - day : 0;
  }

  /// Calendar date on which [dayNumber] is scheduled.
  DateTime dateForDay(int dayNumber) {
    final start = AppDateUtils.dateOnly(startDate);
    return DateTime(start.year, start.month, start.day + dayNumber - 1);
  }

  /// If [portion]'s pages were all given to later days, returns the day they
  /// are read on now. Such a portion stays a "missed" historical record.
  ///
  /// Counted in pages, not plan days: after a spread a day's pages no longer
  /// line up with the plan's original days.
  int? rescheduledToDay(DayPortion portion) {
    final pages = pagesOf([portion]);
    final later = [
      for (final other in portions)
        if (other.dayNumber > portion.dayNumber &&
            other.startPage <= portion.endPage &&
            other.endPage >= portion.startPage)
          other,
    ]..sort((a, b) => a.dayNumber.compareTo(b.dayNumber));
    if (later.isEmpty || !pagesOf(later).containsAll(pages)) return null;
    // Moved more than once: the days before today that were missed too have
    // passed the pages on.
    final today = currentDayNumber;
    for (final other in later) {
      if (other.isCompleted || other.dayNumber >= today) return other.dayNumber;
    }
    return later.last.dayNumber;
  }

  /// Every page of [days].
  static Set<int> pagesOf(Iterable<DayPortion> days) => {
        for (final p in days)
          for (var page = p.startPage; page <= p.endPage; page++) page,
      };

  /// A past, unread portion can still be checked in late.
  bool canLateCheckIn(DayPortion portion) {
    return isOpen &&
        portion.dayNumber < currentDayNumber &&
        !portion.isCompleted &&
        rescheduledToDay(portion) == null;
  }

  /// Whether [portion] may be marked completed right now.
  bool canMarkCompleted(DayPortion portion) {
    if (portion.isCompleted || !isOpen) return false;
    return portion.dayNumber == currentDayNumber || canLateCheckIn(portion);
  }

  /// Page ranges read so far: completed portions in full, plus pages of
  /// unfinished portions up to their bookmark or ticked reading-plan parts.
  List<PageRange> get readRanges => [
        for (final p in portions) ...p.readRanges,
      ];

  /// Every mushaf page read so far, whatever day it was scheduled on.
  Set<int> get readPages => {
        for (final r in readRanges)
          for (var page = r.start; page <= r.end; page++) page,
      };

  /// Pages (out of the plan's total) read so far.
  int get pagesRead => readPages.length;

  /// Juz read from cover to cover. Counts actual reading (bookmarks and
  /// ticked sittings included), not days ticked off.
  int get juzRead {
    final pages = readPages;
    var count = 0;
    for (var j = 1; j <= KhatmahPlan.totalJuz; j++) {
      var whole = true;
      for (var p = KhatmahPlan.juzStartPage(j);
          p <= KhatmahPlan.juzEndPage(j);
          p++) {
        if (!pages.contains(p)) {
          whole = false;
          break;
        }
      }
      if (whole) count++;
    }
    return count;
  }

  /// Total pages in this khatmah's plan.
  int get totalPages => slots.fold(0, (sum, s) => sum + s.pageCount);

  int get pagesRemaining => (totalPages - pagesRead).clamp(0, totalPages);

  /// How much of the plan is read, in whole percent: 100 only once all is.
  int get percentRead => isAllPortionsCompleted
      ? 100
      : totalPages == 0
      ? 0
      : (pagesRead * 100 ~/ totalPages).clamp(0, 99);

  /// Slot indexes fully covered by completed portions.
  Set<int> get completedBlockIndices => KhatmahPlan.coveredSlots(
        slots,
        [
          for (final p in portions)
            if (p.isCompleted) p.pageRange,
        ],
      );

  /// Number of plan days read (0..totalDays), counting every day's worth of
  /// reading covered — an adjusted portion can count for several days.
  ///
  /// The larger of: plan days fully covered, and pages read expressed in
  /// days. The second matters after an even page split, where a completed
  /// day may not line up with any single original day.
  int get completedPortionsCount {
    final covered = completedBlockIndices.length;
    if (covered >= totalDays) return totalDays;
    final total = totalPages;
    final byPages = total == 0 ? 0 : (completedPages * totalDays) ~/ total;
    return (covered > byPages ? covered : byPages).clamp(0, totalDays - 1);
  }

  /// Pages covered by completed portions.
  int get completedPages {
    final pages = <int>{};
    for (final p in portions) {
      if (!p.isCompleted) continue;
      for (var page = p.startPage; page <= p.endPage; page++) {
        pages.add(page);
      }
    }
    return pages.length;
  }

  double get completionPercentage {
    if (isAllPortionsCompleted) return 1.0;
    final total = totalPages;
    return total == 0 ? 0.0 : (completedPages / total).clamp(0.0, 0.99);
  }

  int get completionPercentInt => (completionPercentage * 100).round();

  bool get isAllPortionsCompleted =>
      completedBlockIndices.length >= totalDays;

  /// Days left after today.
  int get daysRemaining {
    final day = currentDayNumber;
    if (day < 1) return totalDays;
    if (day > totalDays) return 0;
    return totalDays - day;
  }

  /// Portion for today (if today is within the period).
  DayPortion? get todayPortion {
    final day = currentDayNumber;
    if (day < 1 || day > totalDays) return null;
    for (final p in portions) {
      if (p.dayNumber == day) return p;
    }
    return portions.isNotEmpty ? portions.first : null;
  }

  /// Days not ticked that hold pages no ticked day has and no later day will
  /// still bring, in order: ticking them is what finishes the khatmah. A day
  /// whose pages moved to a later one is that one's to finish.
  List<DayPortion> get _owedDays {
    final held = pagesOf(portions.where((p) => p.isCompleted));
    final owed = <DayPortion>[];
    for (final p in [...portions]..sort((a, b) => b.dayNumber.compareTo(a.dayNumber))) {
      if (p.isCompleted) continue;
      final pages = pagesOf([p]);
      if (!held.containsAll(pages)) owed.add(p);
      held.addAll(pages);
    }
    return owed.reversed.toList();
  }

  /// Active, and some past day's reading is neither done nor rescheduled.
  bool get isBehindSchedule => isActive && missedPortions.isNotEmpty;

  /// Past portions neither completed nor rescheduled, oldest first.
  List<DayPortion> get missedPortions {
    final day = currentDayNumber;
    if (day <= 1) return const [];
    return [
      for (final p in _owedDays)
        if (p.dayNumber < day) p,
    ];
  }

  /// Days with pages still to read once the last day has passed, in order.
  List<DayPortion> get unfinishedPortions => _owedDays;

  int get missedPortionsCount => missedPortions.length;

  /// Unread pages of the [missedPortions].
  int get missedPagesCount =>
      missedPortions.fold(0, (sum, p) => sum + p.pagesLeft);

  /// Pages still to read today: today's portion minus what is already read.
  int get pagesLeftToday {
    final today = todayPortion;
    if (today == null || today.isCompleted) return 0;
    return today.pagesLeft;
  }

  /// Short label for a day's reading, e.g. "Juz 4–6" when the portion follows
  /// juz boundaries, otherwise null.
  static String? juzLabelFor(DayPortion p) {
    int? startJuz;
    int? endJuz;
    for (var j = 1; j <= KhatmahPlan.totalJuz; j++) {
      if (KhatmahPlan.juzStartPage(j) == p.startPage) startJuz = j;
      if (KhatmahPlan.juzEndPage(j) == p.endPage) endJuz = j;
    }
    if (startJuz == null || endJuz == null || endJuz < startJuz) return null;
    return startJuz == endJuz ? '$startJuz' : '$startJuz–$endJuz';
  }

  /// Total mushaf pages, for reference.
  static int get mushafPages => QuranData.totalPages;

  Challenge copyWith({
    String? id,
    DateTime? startDate,
    DateTime? endDate,
    List<DayPortion>? portions,
    int? reminderHour,
    int? reminderMinute,
    bool? isCompleted,
    DateTime? createdAt,
    int? totalDays,
    int? startJuz,
  }) {
    return Challenge(
      id: id ?? this.id,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      portions: portions ?? this.portions,
      reminderHour: reminderHour ?? this.reminderHour,
      reminderMinute: reminderMinute ?? this.reminderMinute,
      isCompleted: isCompleted ?? this.isCompleted,
      createdAt: createdAt ?? this.createdAt,
      totalDays: totalDays ?? this.totalDays,
      startJuz: startJuz ?? this.startJuz,
      kahfDay: kahfDay,
    );
  }
}
