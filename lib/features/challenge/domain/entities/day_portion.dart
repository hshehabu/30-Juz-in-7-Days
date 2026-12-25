import '../../../../core/constants/khatmah_constants.dart';
import '../../../../core/constants/khatmah_plan.dart';
import '../../../../core/constants/quran_data.dart';
import '../../../../core/utils/date_utils.dart';

class DayPortion {
  final int dayNumber;
  final String startSurah;
  final String endSurah;
  final String startSurahAr;
  final String endSurahAr;
  final int surahCount;
  final bool isCompleted;
  final DateTime? completedAt;
  final bool isAdjusted;

  /// Default split: one part after each of the five daily prayers.
  static const int defaultPartsCount = 5;

  /// Split choices offered to the user (0 = reading plan turned off).
  static const List<int> partsCountOptions = [5, 3, 2];

  /// Number of equal page-based parts this day is split into.
  final int partsCount;

  /// True when this day's split was chosen for this day only, so changes to
  /// the default (Settings) leave it alone.
  final bool partsCustom;

  /// Indexes (0..partsCount-1) of the day's parts already read. Enables
  /// "where did I stop" tracking for long daily portions.
  final List<int> readParts;

  /// Explicit page range (every portion created since flexible durations).
  /// Older data leaves these null and derives pages from the surah names.
  final int? fromPage;
  final int? toPage;

  /// Page reached inside this portion ("I stopped at page N"), if set.
  final int? bookmarkPage;

  /// The exact ayah the reader stopped at (surah * 1000 + ayah), and its
  /// page. The bookmark still counts whole pages: a page counts as read
  /// only once its last ayah is.
  final int? stopAyah;
  final int? stopPage;

  /// The ayah it starts at, when that is not the first of its first page:
  /// Friday's Al-Kahf starts partway down a page.
  final int? startAyah;

  /// Pages read on each date (at midnight), as they were marked. What this
  /// leaves out was read when the day was marked done (see [pagesByDate]).
  final Map<DateTime, int> readOn;

  const DayPortion({
    this.startAyah,
    this.readOn = const {},
    this.fromPage,
    this.toPage,
    this.bookmarkPage,
    this.stopAyah,
    this.stopPage,
    required this.dayNumber,
    required this.startSurah,
    required this.endSurah,
    required this.startSurahAr,
    required this.endSurahAr,
    required this.surahCount,
    this.isCompleted = false,
    this.completedAt,
    this.isAdjusted = false,
    this.readParts = const [],
    this.partsCount = defaultPartsCount,
    this.partsCustom = false,
  });

  /// A portion covering [range]. Names follow the surahs on its first and last
  /// pages.
  factory DayPortion.forRange({
    required int dayNumber,
    required PageRange range,
    int partsCount = defaultPartsCount,
    bool isAdjusted = false,
  }) {
    final first = QuranData.surahAtPage(range.start);
    final last = QuranData.surahAtPage(range.end);
    return DayPortion(
      dayNumber: dayNumber,
      startSurah: first.nameEn,
      endSurah: last.nameEn,
      startSurahAr: first.nameAr,
      endSurahAr: last.nameAr,
      surahCount: last.number - first.number + 1,
      fromPage: range.start,
      toPage: range.end,
      partsCount: partsCount,
      isAdjusted: isAdjusted,
    );
  }

  /// "Al-Baqarah → Aal-Imran", or just "Al-Baqarah" inside one surah.
  String get rangeDisplay => startSurah == endSurah ? startSurah : '$startSurah → $endSurah';
  String get rangeDisplayAr => startSurahAr == endSurahAr ? startSurahAr : '$startSurahAr ← $endSurahAr';

  /// First surah number (1..114) of this portion.
  int get startSurahNumber {
    if (fromPage != null) return QuranData.surahAtPage(fromPage!).number;
    final idx = KhatmahConstants.getBlockIndexByStartSurah(startSurah);
    if (idx != -1) return KhatmahConstants.traditionalSchedule[idx].startSurahIndex;
    return KhatmahConstants
        .traditionalSchedule[(dayNumber - 1).clamp(0, KhatmahConstants.totalDays - 1)]
        .startSurahIndex;
  }

  /// Last surah number (1..114) of this portion.
  int get endSurahNumber {
    if (toPage != null) return QuranData.surahAtPage(toPage!).number;
    final idx = KhatmahConstants.getBlockIndexByEndSurah(endSurah);
    if (idx != -1) return KhatmahConstants.traditionalSchedule[idx].endSurahIndex;
    return KhatmahConstants.traditionalSchedule[(dayNumber - 1).clamp(0, KhatmahConstants.totalDays - 1)].endSurahIndex;
  }

  /// All surah numbers in reading order.
  List<int> get surahNumbers {
    final start = startSurahNumber;
    final end = endSurahNumber;
    if (end < start) return const [];
    return [for (var s = start; s <= end; s++) s];
  }

  /// Number of pages in the 604-page Madani mushaf.
  int get pageCount => endPage - startPage + 1;

  int get startPage => fromPage ?? QuranData.startPageOf(startSurahNumber);
  int get endPage => toPage ?? QuranData.endPageOf(endSurahNumber);

  PageRange get pageRange => PageRange(startPage, endPage);

  int get estimatedMinutes => QuranData.estimatedMinutes(pageCount);

  /// The day split into [partsCount] roughly equal page ranges.
  List<ReadingSitting> get parts => QuranData.splitPages(
    startPage,
    endPage,
    count: partsCount < 1 ? defaultPartsCount : partsCount,
    firstSurah: QuranData.surah(startSurahNumber),
  );

  /// Re-splits the day into [count] parts, keeping progress: a new part is
  /// ticked when every one of its pages was already covered by ticked parts.
  DayPortion withPartsCount(int count) {
    if (count < 1 || count == partsCount) return this;
    final oldParts = parts;
    final covered = <int>{};
    for (final i in _validReadParts) {
      for (var page = oldParts[i].startPage; page <= oldParts[i].endPage; page++) {
        covered.add(page);
      }
    }
    final resized = copyWith(partsCount: count, readParts: const []);
    final carried = [
      for (final part in resized.parts)
        if (covered.isNotEmpty && [for (var p = part.startPage; p <= part.endPage; p++) p].every(covered.contains))
          part.index,
    ];
    return resized.copyWith(readParts: carried);
  }

  Set<int> get _validReadParts {
    final count = parts.length;
    return readParts.where((i) => i >= 0 && i < count).toSet();
  }

  /// Parts counted as read: ticked ones, plus any part lying entirely within
  /// the pages up to the bookmark.
  Set<int> get readPartIndexes {
    final b = validBookmark;
    return {
      ..._validReadParts,
      if (b != null)
        for (final part in parts)
          if (part.endPage <= b) part.index,
    };
  }

  /// Number of parts counted as read.
  int get readPartCount => readPartIndexes.length;

  /// The ayah stopped at, while it still matches the bookmark: on the page
  /// just after the last whole page read, or the last ayah of that page.
  int? get validStop {
    final ayah = stopAyah;
    final page = stopPage;
    if (ayah == null || page == null || isCompleted) return null;
    if (page < startPage || page > endPage) return null;
    final whole = validBookmark ?? startPage - 1;
    return whole == page - 1 || whole == page ? ayah : null;
  }

  /// Bookmark when it lies inside this portion.
  int? get validBookmark {
    final b = bookmarkPage;
    if (b == null || b < startPage || b > endPage) return null;
    return b;
  }

  /// Page ranges read inside this portion: all of it once completed, else
  /// the ticked reading-plan parts and everything up to the bookmark.
  List<PageRange> get readRanges {
    if (isCompleted) return [pageRange];
    final all = parts;
    return [
      for (final i in _validReadParts) PageRange(all[i].startPage, all[i].endPage),
      if (validBookmark != null) PageRange(startPage, validBookmark!),
    ];
  }

  Set<int> get _readPages => {
    for (final r in readRanges)
      for (var p = r.start; p <= r.end; p++) p,
  };

  /// Pages of this portion already read.
  int get pagesReadHere => isCompleted ? pageCount : _readPages.length;

  /// Pages of this portion still to read.
  int get pagesLeft => (pageCount - pagesReadHere).clamp(0, pageCount);

  /// Page-weighted reading progress (0.0..1.0) within the portion.
  double get readingProgress {
    if (isCompleted) return 1.0;
    if (pageCount <= 0) return 0.0;
    return (pagesReadHere / pageCount).clamp(0.0, 1.0);
  }

  /// When its pages were read: as they were marked, and the rest on the day
  /// it was marked done or, for an unfinished day, on [scheduled].
  Map<DateTime, int> pagesByDate(DateTime scheduled) {
    final read = pagesReadHere;
    if (read == 0) return const {};
    final out = {...readOn};
    final rest = read - out.values.fold<int>(0, (sum, n) => sum + n);
    if (rest > 0) {
      final at = isCompleted ? completedAt : scheduled;
      if (at == null) return out;
      final day = AppDateUtils.dateOnly(at);
      out[day] = (out[day] ?? 0) + rest;
    }
    return _withoutLatest(out, -rest);
  }

  /// This day with what changed since [before] counted as read (or taken
  /// back) on [now]. Marking a whole day done needs no note: [completedAt]
  /// says when.
  DayPortion readingLogged(DayPortion before, DateTime now) {
    if (isCompleted) return this;
    final read = pagesReadHere;
    final change = read - before.pagesReadHere;
    if (change == 0 || before.isCompleted) return this;
    if (read == 0) return copyWith(readOn: const {});
    final day = AppDateUtils.dateOnly(now);
    return copyWith(
      readOn: change > 0
          ? {...readOn, day: (readOn[day] ?? 0) + change}
          : _withoutLatest(readOn, -change),
    );
  }

  /// [log] with [pages] taken off, from the latest date back.
  static Map<DateTime, int> _withoutLatest(Map<DateTime, int> log, int pages) {
    if (pages <= 0) return log;
    final out = {...log};
    for (final day in log.keys.toList()..sort((a, b) => b.compareTo(a))) {
      if (pages <= 0) break;
      final n = out[day]!;
      n > pages ? out[day] = n - pages : out.remove(day);
      pages -= n;
    }
    return out;
  }

  /// What a reminder about this day says: its pages, and once started, what
  /// is left of it.
  DefaultPortionData get reminderData => DefaultPortionData(
    dayNumber: dayNumber,
    startSurah: startSurah,
    endSurah: endSurah,
    startSurahAr: startSurahAr,
    endSurahAr: endSurahAr,
    surahCount: surahCount,
    startSurahIndex: startSurahNumber,
    endSurahIndex: endSurahNumber,
    pagesLeft: !isCompleted && pagesReadHere > 0 ? pagesLeft : null,
    fromPage: startPage,
    toPage: endPage,
    nextPage: continueFromPage,
  );

  /// First unread page, i.e. where to continue. Null when nothing has been
  /// started yet or everything is read.
  int? get continueFromPage {
    if (isCompleted) return null;
    final read = _readPages;
    if (read.isEmpty) return null;
    for (var p = startPage; p <= endPage; p++) {
      if (!read.contains(p)) return p;
    }
    return null;
  }

  /// This day marked not completed again (undo). If every part still shows
  /// as read, the last step is rolled back (its tick removed, the bookmark
  /// moved before it) so the day never looks finished while it is not.
  DayPortion reopened() {
    var next = copyWith(isCompleted: false, clearCompletedAt: true);
    final all = next.parts;
    if (all.isEmpty || next.readPartIndexes.length < all.length) return next;
    final last = all.last;
    final ticks = next.readParts.where((i) => i != last.index).toList();
    final b = next.validBookmark;
    if (b != null && b >= last.startPage) {
      final back = last.startPage - 1;
      next = back >= startPage
          ? next.copyWith(readParts: ticks, bookmarkPage: back)
          : next.copyWith(readParts: ticks, clearBookmark: true);
    } else {
      next = next.copyWith(readParts: ticks);
    }
    return next;
  }

  DayPortion copyWith({
    int? dayNumber,
    String? startSurah,
    String? endSurah,
    String? startSurahAr,
    String? endSurahAr,
    int? surahCount,
    bool? isCompleted,
    DateTime? completedAt,
    bool clearCompletedAt = false,
    bool? isAdjusted,
    List<int>? readParts,
    int? partsCount,
    bool? partsCustom,
    int? fromPage,
    int? toPage,
    int? bookmarkPage,
    bool clearBookmark = false,
    int? stopAyah,
    int? stopPage,
    bool clearStop = false,
    int? startAyah,
    Map<DateTime, int>? readOn,
  }) {
    final nextIsCompleted = isCompleted ?? this.isCompleted;
    final DateTime? nextCompletedAt;
    if (clearCompletedAt || (!nextIsCompleted && completedAt == null)) {
      nextCompletedAt = null;
    } else {
      nextCompletedAt = completedAt ?? this.completedAt;
    }

    return DayPortion(
      dayNumber: dayNumber ?? this.dayNumber,
      startSurah: startSurah ?? this.startSurah,
      endSurah: endSurah ?? this.endSurah,
      startSurahAr: startSurahAr ?? this.startSurahAr,
      endSurahAr: endSurahAr ?? this.endSurahAr,
      surahCount: surahCount ?? this.surahCount,
      isCompleted: nextIsCompleted,
      completedAt: nextCompletedAt,
      isAdjusted: isAdjusted ?? this.isAdjusted,
      readParts: readParts ?? this.readParts,
      partsCount: partsCount ?? this.partsCount,
      partsCustom: partsCustom ?? this.partsCustom,
      fromPage: fromPage ?? this.fromPage,
      toPage: toPage ?? this.toPage,
      bookmarkPage: clearBookmark ? null : (bookmarkPage ?? this.bookmarkPage),
      stopAyah: clearStop ? null : (stopAyah ?? this.stopAyah),
      stopPage: clearStop ? null : (stopPage ?? this.stopPage),
      startAyah: startAyah ?? this.startAyah,
      readOn: readOn ?? this.readOn,
    );
  }
}

/// [portion] stopped at [ayah] on [page]. Pages before it are read; [page]
/// too when [ayah] is its last. Ticked sittings after the stop are cleared.
DayPortion stoppedAt(DayPortion portion, {required int ayah, required int page, required bool lastOnPage}) {
  final whole = lastOnPage ? page : page - 1;
  final parts = portion.parts;
  final ticks = [
    for (final i in portion.readParts)
      if (i >= 0 && i < parts.length && parts[i].endPage <= whole) i,
  ];
  final base = whole >= portion.startPage
      ? portion.copyWith(bookmarkPage: whole.clamp(portion.startPage, portion.endPage))
      : portion.copyWith(clearBookmark: true);
  return base.copyWith(readParts: ticks, stopAyah: ayah, stopPage: page);
}
