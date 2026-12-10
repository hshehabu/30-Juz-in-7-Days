import 'quran_data.dart';

class DefaultPortionData {
  final int dayNumber;
  final String startSurah;
  final String endSurah;
  final String startSurahAr;
  final String endSurahAr;
  final int surahCount;
  final int startSurahIndex;
  final int endSurahIndex;

  /// Pages still unread once the day has been started (for the follow-up
  /// reminder); null when not started or finished.
  final int? pagesLeft;

  /// The day's page range; derived from the surahs when not given.
  final int? fromPage;
  final int? toPage;

  /// First unread page once the day has been started.
  final int? nextPage;

  const DefaultPortionData({
    this.pagesLeft,
    this.fromPage,
    this.toPage,
    this.nextPage,
    required this.dayNumber,
    required this.startSurah,
    required this.endSurah,
    required this.startSurahAr,
    required this.endSurahAr,
    required this.surahCount,
    required this.startSurahIndex,
    required this.endSurahIndex,
  });

  int get startPage => fromPage ?? QuranData.startPageOf(startSurahIndex);
  int get endPage => toPage ?? QuranData.endPageOf(endSurahIndex);

  String get rangeDisplay => '$startSurah → $endSurah';
  String get rangeDisplayAr => '$startSurahAr ← $endSurahAr';
}

class KhatmahConstants {
  KhatmahConstants._();

  static const String appName = 'ختمة';
  static const String appTagline =
      'Read the whole Qur\'an in the number of days you choose.';

  static const int totalDays = 7;

  /// The 7-part schedule: 3 → 5 → 7 → 9 → 11 → 13 → Al-Mufassal, with
  /// Al-Fatihah opening Day 1 so the khatmah covers the whole mushaf.
  static const List<DefaultPortionData> traditionalSchedule = [
    DefaultPortionData(
      dayNumber: 1,
      startSurah: 'Al-Fatihah',
      endSurah: 'An-Nisa',
      startSurahAr: 'الفاتحة',
      endSurahAr: 'النساء',
      surahCount: 4,
      startSurahIndex: 1,
      endSurahIndex: 4,
    ),
    DefaultPortionData(
      dayNumber: 2,
      startSurah: 'Al-Ma\'idah',
      endSurah: 'At-Tawbah',
      startSurahAr: 'المائدة',
      endSurahAr: 'التوبة',
      surahCount: 5,
      startSurahIndex: 5,
      endSurahIndex: 9,
    ),
    DefaultPortionData(
      dayNumber: 3,
      startSurah: 'Yunus',
      endSurah: 'An-Nahl',
      startSurahAr: 'يونس',
      endSurahAr: 'النحل',
      surahCount: 7,
      startSurahIndex: 10,
      endSurahIndex: 16,
    ),
    DefaultPortionData(
      dayNumber: 4,
      startSurah: 'Al-Isra',
      endSurah: 'Al-Furqan',
      startSurahAr: 'الإسراء',
      endSurahAr: 'الفرقان',
      surahCount: 9,
      startSurahIndex: 17,
      endSurahIndex: 25,
    ),
    DefaultPortionData(
      dayNumber: 5,
      startSurah: 'Ash-Shu\'ara',
      endSurah: 'Ya-Sin',
      startSurahAr: 'الشعراء',
      endSurahAr: 'يس',
      surahCount: 11,
      startSurahIndex: 26,
      endSurahIndex: 36,
    ),
    DefaultPortionData(
      dayNumber: 6,
      startSurah: 'As-Saffat',
      endSurah: 'Al-Hujurat',
      startSurahAr: 'الصافات',
      endSurahAr: 'الحجرات',
      surahCount: 13,
      startSurahIndex: 37,
      endSurahIndex: 49,
    ),
    DefaultPortionData(
      dayNumber: 7,
      startSurah: 'Qaf',
      endSurah: 'An-Nas',
      startSurahAr: 'ق',
      endSurahAr: 'الناس',
      surahCount: 65,
      startSurahIndex: 50,
      endSurahIndex: 114,
    ),
  ];

  static const String hadithSource = 'Sahih al-Bukhari 5054';
  static const String hadithSourceAr = 'صحيح البخاري (5054)';
  static const String hadithText =
      'Narrated ʿAbdullah bin ʿAmr: The Messenger of Allah ﷺ said: "Read the Qur\'an in a month." I said: "I find strength [to read more]," until he said: "Then read it in seven days, and do not exceed that."';
  static const String hadithTextAr =
      'عن عبد الله بن عمرو قال: قال رسول الله صلى الله عليه وسلم: «اقرأ القرآن في شهر، قلت: إني أجد قوة، حتى قال: فاقرأه في سبع، ولا تزد على ذلك».';
  static const String hadithQuote = '«اقرأ القرآن في سبع ولا تزد على ذلك»';
  static const String hadithQuoteEn =
      '«Read the Qur\'an in seven days, and do not exceed that»';

  static String getHadithQuote(bool isArabic) =>
      isArabic ? hadithQuote : hadithQuoteEn;

  static String getHadithText(bool isArabic) =>
      isArabic ? hadithTextAr : hadithText;

  static String getHadithSource(bool isArabic) =>
      isArabic ? hadithSourceAr : hadithSource;

  static String _normalize(String s) {
    return s.replaceAll('’', "'").replaceAll('`', "'").trim().toLowerCase();
  }

  static String _normalizeAr(String s) {
    return s
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .trim();
  }

  /// Returns the traditional block index (0..6) matching the given start surah (English or Arabic).
  /// Returns -1 if not found.
  static int getBlockIndexByStartSurah(String surahName) {
    final norm = _normalize(surahName);
    final normAr = _normalizeAr(surahName);
    for (int i = 0; i < traditionalSchedule.length; i++) {
      final block = traditionalSchedule[i];
      if (_normalize(block.startSurah) == norm ||
          _normalizeAr(block.startSurahAr) == normAr) {
        return i;
      }
    }
    // Plans saved before Al-Fatihah joined Day 1 start it at Al-Baqarah.
    if (norm == _normalize('Al-Baqarah') || normAr == _normalizeAr('البقرة')) {
      return 0;
    }
    return -1;
  }

  /// Returns the traditional block index (0..6) matching the given end surah (English or Arabic).
  /// Returns -1 if not found.
  static int getBlockIndexByEndSurah(String surahName) {
    final norm = _normalize(surahName);
    final normAr = _normalizeAr(surahName);
    for (int i = 0; i < traditionalSchedule.length; i++) {
      final block = traditionalSchedule[i];
      if (_normalize(block.endSurah) == norm ||
          _normalizeAr(block.endSurahAr) == normAr) {
        return i;
      }
    }
    return -1;
  }

  /// Returns the set of traditional block indices (0..6) covered by a portion range.
  static Set<int> getBlocksCovered(String startSurah, String endSurah) {
    final startIdx = getBlockIndexByStartSurah(startSurah);
    final endIdx = getBlockIndexByEndSurah(endSurah);
    if (startIdx != -1 && endIdx != -1 && startIdx <= endIdx) {
      return {for (int i = startIdx; i <= endIdx; i++) i};
    }
    return {};
  }

  /// Blocks credited when a portion is completed: the blocks its surah range
  /// covers, or its own day's block when the range is unrecognized.
  static Set<int> blocksForPortion(
    String startSurah,
    String endSurah,
    int dayNumber,
  ) {
    final covered = getBlocksCovered(startSurah, endSurah);
    if (covered.isNotEmpty) return covered;
    return {(dayNumber - 1).clamp(0, totalDays - 1)};
  }
}
