import '../../../../core/constants/khatmah_plan.dart';
import 'challenge.dart';
import 'day_portion.dart';

/// One remaining day in an adjusted plan, before and after.
class AdjustedDay {
  final int dayNumber;
  final DayPortion before;
  final DayPortion after;

  const AdjustedDay({
    required this.dayNumber,
    required this.before,
    required this.after,
  });

  int get extraPages => after.pageCount - before.pageCount;
}

/// What "Adjust plan" would do, so the UI can show it plainly.
class AdjustProposal {
  /// The full new portion list to save.
  final List<DayPortion> portions;

  /// Past days whose reading is unread and gets moved forward.
  final List<int> missedDays;

  /// Unread pages being spread over the remaining days.
  final int pagesToSpread;

  /// Every remaining day with its old and new reading.
  final List<AdjustedDay> days;

  /// True when unfinished remaining days had ticked parts or a bookmark that
  /// the new split clears.
  final bool clearsProgress;

  /// Today is partly read and stays as it is: the pages go to later days.
  final bool keepsToday;

  /// Every unread page, which the remaining days share between them.
  final int unreadPages;

  /// True when the reader may set each day's amount by hand: the unread
  /// pages form one run (no later day already read in between) and more
  /// than one day is left to share them.
  final bool canCustomize;

  const AdjustProposal({
    required this.portions,
    required this.missedDays,
    required this.pagesToSpread,
    required this.days,
    required this.clearsProgress,
    this.keepsToday = false,
    this.unreadPages = 0,
    this.canCustomize = false,
  });

  /// Pages per remaining day, in day order.
  List<int> get sizes => [for (final d in days) d.after.pageCount];

  int get maxPagesPerDay =>
      days.fold(0, (m, d) => d.after.pageCount > m ? d.after.pageCount : m);
}

/// What is left to share out: the days still ahead that are not done (today
/// included), every unread page, and for missed days the pages already read
/// from their start (by bookmark or ticked sittings).
/// [today] is set when it stays as it is.
typedef _Open = ({
  DayPortion? today,
  List<DayPortion> openDays,
  List<int> unread,
  Map<int, PageRange> readPrefixes,
});

/// Spreads every unread page evenly over the days still ahead (today
/// included). Finished days stay as they are. A missed day that was partly
/// read keeps the pages read and is closed as done with just those, so only
/// what was really skipped moves forward.
class PlanAdjuster {
  PlanAdjuster._();

  /// Null when there is nothing to adjust (not active, or no unfinished day
  /// left to absorb the reading).
  ///
  /// Once some of today is read, today stays as it is and only the days after
  /// it share the pages, so nothing read is asked for again. [keepToday] off
  /// shares today's out too.
  static AdjustProposal? propose(Challenge challenge, {bool keepToday = true}) {
    final open = _openDays(challenge, keepToday: keepToday);
    if (open == null) return null;
    return _build(challenge, open, _split(open.unread, open.openDays.length));
  }

  /// The plan with each remaining day reading [sizes] pages, in day order,
  /// cut one after another from the first unread page. Null unless the
  /// sizes fit: one per remaining day, each at least a page, adding up to
  /// every unread page, and the proposal allows customizing.
  static AdjustProposal? withSizes(Challenge challenge, List<int> sizes) {
    final open = _openDays(challenge);
    if (open == null) return null;
    final (today: _, :openDays, :unread, readPrefixes: _) = open;
    if (sizes.length != openDays.length ||
        sizes.any((s) => s < 1) ||
        sizes.fold(0, (a, b) => a + b) != unread.length ||
        !_isOneRun(unread)) {
      return null;
    }
    final ranges = <PageRange>[];
    var cursor = 0;
    for (final size in sizes) {
      ranges.add(PageRange(unread[cursor], unread[cursor + size - 1]));
      cursor += size;
    }
    return _build(challenge, open, ranges);
  }

  /// Repairs a plan where a day still ahead was given pages a finished day
  /// already read (2.0.2 could do this when spreading after a partly read
  /// day). Re-spreads only the unread pages over the days ahead. Null when
  /// the plan is fine, or when past days are missed: the reader then decides
  /// through "Adjust plan", which now counts correctly.
  static List<DayPortion>? repairOverlaps(Challenge challenge) {
    if (!challenge.isActive || challenge.isBehindSchedule) return null;
    final done = _donePages(challenge);
    final today = challenge.currentDayNumber;
    final overlaps = challenge.portions.any(
      (p) =>
          p.dayNumber >= today &&
          !p.isCompleted &&
          [
            for (var page = p.startPage; page <= p.endPage; page++) page,
          ].any(done.contains),
    );
    if (!overlaps) return null;
    return propose(challenge, keepToday: false)?.portions;
  }

  static Set<int> _donePages(Challenge challenge) => {
    for (final p in challenge.portions)
      if (p.isCompleted)
        for (var page = p.startPage; page <= p.endPage; page++) page,
  };

  static bool _isOneRun(List<int> pages) =>
      pages.isNotEmpty && pages.last - pages.first + 1 == pages.length;

  /// Null when there is nothing to adjust.
  static _Open? _openDays(Challenge challenge, {bool keepToday = true}) {
    if (!challenge.isActive) return null;
    final today = challenge.currentDayNumber;
    final slots = challenge.slots;

    final openDays = [
      for (final p in challenge.portions)
        if (p.dayNumber >= today && !p.isCompleted) p,
    ]..sort((a, b) => a.dayNumber.compareTo(b.dayNumber));
    if (openDays.isEmpty) return null;
    final first = openDays.first;
    final started = first.pagesReadHere > 0 || first.validStop != null;
    // On the last day there is nowhere else for the pages to go.
    final kept =
        keepToday && first.dayNumber == today && started && openDays.length > 1
        ? openDays.removeAt(0)
        : null;

    // Pages a missed day already read from its first page on. Only the run
    // from the start counts: a portion is one range, so pages read past a
    // gap are read again.
    final readPrefixes = <int, PageRange>{};
    for (final p in challenge.portions) {
      if (p.dayNumber >= today || p.isCompleted) continue;
      if (p.readRanges.isEmpty) continue;
      final end = (p.continueFromPage ?? p.endPage + 1) - 1;
      if (end >= p.startPage) {
        readPrefixes[p.dayNumber] = PageRange(p.startPage, end);
      }
    }
    // Read = every page of a finished day, plus what missed days read. A
    // finished day need not cover a whole plan day (a partly read day closes
    // with just its pages), so count pages, not plan days.
    final alreadyRead = {
      ..._donePages(challenge),
      if (kept != null) ...Challenge.pagesOf([kept]),
      for (final r in readPrefixes.values)
        for (var page = r.start; page <= r.end; page++) page,
    };

    final unread = <int>[
      for (final slot in slots)
        for (var p = slot.start; p <= slot.end; p++)
          if (!alreadyRead.contains(p)) p,
    ];
    if (unread.isEmpty) return null;
    return (
      today: kept,
      openDays: openDays,
      unread: unread,
      readPrefixes: readPrefixes,
    );
  }

  static AdjustProposal _build(
    Challenge challenge,
    _Open open,
    List<PageRange> ranges,
  ) {
    final (today: kept, :openDays, :unread, :readPrefixes) = open;
    final now = DateTime.now();
    final slots = challenge.slots;
    final newByDay = <int, DayPortion>{};
    for (var i = 0; i < openDays.length; i++) {
      final old = openDays[i];
      final range = ranges[i];
      final sameAsBefore = range == old.pageRange;
      newByDay[old.dayNumber] = sameAsBefore
          ? old
          : DayPortion.forRange(
              dayNumber: old.dayNumber,
              range: range,
              partsCount: old.partsCount,
              isAdjusted: range != _defaultSlot(slots, old.dayNumber),
            ).copyWith(partsCustom: old.partsCustom);
    }

    final missed = challenge.missedPortions;
    // Pages actually moving forward from missed days.
    final missedPages = Challenge.pagesOf(missed)
        .intersection(unread.toSet())
        .difference(Challenge.pagesOf(openDays))
        .length;

    // A partly read missed day closes with the pages it read.
    readPrefixes.forEach((day, range) {
      final old = challenge.portions.firstWhere((p) => p.dayNumber == day);
      newByDay[day] =
          DayPortion.forRange(
            dayNumber: day,
            range: range,
            partsCount: old.partsCount,
          ).copyWith(
            partsCustom: old.partsCustom,
            isCompleted: true,
            completedAt: now,
            // Read on its own days, not today.
            readOn: old.pagesByDate(challenge.dateForDay(day)),
          );
    });

    return AdjustProposal(
      portions: [
        for (final p in challenge.portions) newByDay[p.dayNumber] ?? p,
      ],
      missedDays: [for (final p in missed) p.dayNumber],
      pagesToSpread: missedPages,
      days: [
        for (final old in openDays)
          AdjustedDay(
            dayNumber: old.dayNumber,
            before: old,
            after: newByDay[old.dayNumber]!,
          ),
      ],
      clearsProgress: openDays.any(
        (p) =>
            (p.readParts.isNotEmpty || p.validBookmark != null) &&
            newByDay[p.dayNumber]!.pageRange != p.pageRange,
      ),
      keepsToday: kept != null,
      unreadPages: unread.length,
      canCustomize: openDays.length > 1 && _isOneRun(unread),
    );
  }

  static PageRange? _defaultSlot(List<PageRange> slots, int dayNumber) {
    final i = dayNumber - 1;
    return i >= 0 && i < slots.length ? slots[i] : null;
  }

  /// Splits sorted [pages] into [days] contiguous ranges of near-equal size.
  /// Separate runs (gaps where a later day was already read) get days in
  /// proportion to their size, so no range swallows pages already read.
  static List<PageRange> _split(List<int> pages, int days) {
    final runs = <List<int>>[];
    for (final p in pages) {
      if (runs.isEmpty || p != runs.last.last + 1) {
        runs.add([p]);
      } else {
        runs.last.add(p);
      }
    }

    // More runs than days: merge the closest neighbours until they fit.
    while (runs.length > days) {
      var best = 0;
      var bestGap = 1 << 30;
      for (var i = 0; i < runs.length - 1; i++) {
        final gap = runs[i + 1].first - runs[i].last;
        if (gap < bestGap) {
          bestGap = gap;
          best = i;
        }
      }
      final merged = [
        for (var p = runs[best].first; p <= runs[best + 1].last; p++) p,
      ];
      runs
        ..removeAt(best + 1)
        ..[best] = merged;
    }

    // Days per run: one each, the rest by largest share of pages.
    final total = runs.fold<int>(0, (s, r) => s + r.length);
    final alloc = List<int>.filled(runs.length, 1);
    var spare = days - runs.length;
    while (spare > 0) {
      var pick = 0;
      var bestLoad = -1.0;
      for (var i = 0; i < runs.length; i++) {
        final load = runs[i].length / alloc[i];
        if (load > bestLoad) {
          bestLoad = load;
          pick = i;
        }
      }
      alloc[pick]++;
      spare--;
    }
    assert(total > 0);

    final out = <PageRange>[];
    for (var r = 0; r < runs.length; r++) {
      final run = runs[r];
      var cursor = 0;
      for (var d = 0; d < alloc[r]; d++) {
        final remaining = run.length - cursor;
        final left = alloc[r] - d;
        final size = (remaining / left).round().clamp(1, remaining);
        final endIdx = d == alloc[r] - 1 ? run.length - 1 : cursor + size - 1;
        out.add(PageRange(run[cursor], run[endIdx]));
        cursor = endIdx + 1;
        if (cursor >= run.length && d < alloc[r] - 1) {
          // Fewer pages than days in this run: repeat the last page range is
          // not meaningful, so give the remaining days the final page.
          for (var k = d + 1; k < alloc[r]; k++) {
            out.add(PageRange(run.last, run.last));
          }
          break;
        }
      }
    }
    return out;
  }
}
