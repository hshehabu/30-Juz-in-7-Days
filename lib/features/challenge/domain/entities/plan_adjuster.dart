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

  const AdjustProposal({
    required this.portions,
    required this.missedDays,
    required this.pagesToSpread,
    required this.days,
    required this.clearsProgress,
  });

  int get maxPagesPerDay =>
      days.fold(0, (m, d) => d.after.pageCount > m ? d.after.pageCount : m);
}

/// Spreads every unread page evenly over the days still ahead (today
/// included), keeping past days and finished days exactly as they are.
class PlanAdjuster {
  PlanAdjuster._();

  /// Null when there is nothing to adjust (not active, or no unfinished day
  /// left to absorb the reading).
  static AdjustProposal? propose(Challenge challenge) {
    if (!challenge.isActive) return null;
    final today = challenge.currentDayNumber;
    final slots = challenge.slots;
    final covered = challenge.completedBlockIndices;

    final openDays = [
      for (final p in challenge.portions)
        if (p.dayNumber >= today && !p.isCompleted) p,
    ]..sort((a, b) => a.dayNumber.compareTo(b.dayNumber));
    if (openDays.isEmpty) return null;

    // Unread pages = every page of a plan day not yet fully read.
    final unread = <int>[
      for (var i = 0; i < slots.length; i++)
        if (!covered.contains(i))
          for (var p = slots[i].start; p <= slots[i].end; p++) p,
    ];
    if (unread.isEmpty) return null;

    final ranges = _split(unread, openDays.length);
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

    final missed = [
      for (final p in challenge.portions)
        if (p.dayNumber < today &&
            !p.isCompleted &&
            !challenge.slotsOf(p).every(covered.contains))
          p.dayNumber,
    ]..sort();

    var missedPages = 0;
    for (final day in missed) {
      final slot = _defaultSlot(slots, day);
      if (slot != null) missedPages += slot.pageCount;
    }

    return AdjustProposal(
      portions: [
        for (final p in challenge.portions) newByDay[p.dayNumber] ?? p,
      ],
      missedDays: missed,
      pagesToSpread: missedPages,
      days: [
        for (final old in openDays)
          AdjustedDay(
            dayNumber: old.dayNumber,
            before: old,
            after: newByDay[old.dayNumber]!,
          ),
      ],
      clearsProgress: openDays.any((p) =>
          (p.readParts.isNotEmpty || p.validBookmark != null) &&
          newByDay[p.dayNumber]!.pageRange != p.pageRange),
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
