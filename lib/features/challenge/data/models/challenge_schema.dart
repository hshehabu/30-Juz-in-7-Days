import '../../../../core/constants/khatmah_constants.dart';
import 'day_portion_model.dart';

/// Versioning for the persisted challenge JSON.
///
/// Every saved challenge carries `schemaVersion`. Reading always goes through
/// [upgrade], which applies each step in order, so data written by any older
/// build (or restored from an old backup file) is brought up to date in one
/// place. When the format changes: bump [current], add a step, add a test.
class ChallengeSchema {
  ChallengeSchema._();

  static const int current = 4;
  static const String versionKey = 'schemaVersion';

  static Map<String, dynamic> upgrade(Map<String, dynamic> json) {
    final out = Map<String, dynamic>.from(json);
    var version = out[versionKey] is int ? out[versionKey] as int : 1;

    // v1 -> v2: per-day reading plan (readParts / partsCount / partsCustom)
    // replaces the short-lived surah checklist (readSurahs).
    if (version < 2) {
      out['portions'] = [
        for (final p in (out['portions'] as List<dynamic>? ?? const []))
          if (p is Map)
            (Map<String, dynamic>.from(p)
              ..remove('readSurahs')
              ..putIfAbsent('readParts', () => <int>[])
              ..putIfAbsent('partsCount', () => 5)
              ..putIfAbsent('partsCustom', () => false)),
      ];
      version = 2;
    }

    // v2 -> v3: flexible khatmah length. Existing khatmahs are 7-day ones,
    // and every portion records its explicit page range.
    if (version < 3) {
      out.putIfAbsent('totalDays', () => KhatmahConstants.totalDays);
      out['portions'] = [
        for (final p in (out['portions'] as List<dynamic>? ?? const []))
          if (p is Map) _withPages(Map<String, dynamic>.from(p)),
      ];
      version = 3;
    }

    // v3 -> v4: Day 1 of the 7-day plan once began at Al-Baqarah (page 2),
    // leaving Al-Fatihah out of the khatmah. The first portion now opens
    // at page 1.
    if (version < 4) {
      out['portions'] = _withFatihah([
        for (final p in (out['portions'] as List<dynamic>? ?? const []))
          if (p is Map) Map<String, dynamic>.from(p),
      ]);
      version = 4;
    }

    // Data from a newer app version is read best-effort (unknown fields are
    // ignored) and keeps its version number.
    out[versionKey] = version;
    return out;
  }

  static Map<String, dynamic> _withPages(Map<String, dynamic> p) {
    if (p['startPage'] is int && p['endPage'] is int) return p;
    try {
      final portion = DayPortionModel.fromJson(p);
      p['startPage'] = portion.startPage;
      p['endPage'] = portion.endPage;
    } catch (_) {}
    return p;
  }

  static List<Map<String, dynamic>> _withFatihah(
    List<Map<String, dynamic>> portions,
  ) {
    if (portions.isEmpty) return portions;
    final first = portions.reduce(
      (a, b) =>
          (a['startPage'] as int? ?? 999) <= (b['startPage'] as int? ?? 999)
          ? a
          : b,
    );
    if (first['startPage'] != 2) return portions;
    first['startPage'] = 1;
    first['startSurah'] = 'Al-Fatihah';
    first['startSurahAr'] = 'الفاتحة';
    final count = first['surahCount'];
    if (count is int) first['surahCount'] = count + 1;
    return portions;
  }
}
