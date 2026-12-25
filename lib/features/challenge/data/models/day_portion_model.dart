import '../../../../core/utils/date_utils.dart';
import '../../domain/entities/day_portion.dart';

/// Pages by date, with dates as "2026-12-25".
Map<String, int> pagesByDateToJson(Map<DateTime, int> pages) => {
  for (final MapEntry(:key, :value) in pages.entries) AppDateUtils.key(key): value,
};

Map<DateTime, int> pagesByDateFromJson(Object? json) => {
  if (json is Map)
    for (final MapEntry(:key, :value) in json.entries)
      if ((DateTime.tryParse('$key'), value) case (final DateTime day, final int pages) when pages > 0) day: pages,
};

class DayPortionModel extends DayPortion {
  const DayPortionModel({
    required super.dayNumber,
    required super.startSurah,
    required super.endSurah,
    required super.startSurahAr,
    required super.endSurahAr,
    required super.surahCount,
    super.isCompleted = false,
    super.completedAt,
    super.isAdjusted = false,
    super.readParts = const [],
    super.partsCount = DayPortion.defaultPartsCount,
    super.partsCustom = false,
    super.fromPage,
    super.toPage,
    super.bookmarkPage,
    super.stopAyah,
    super.stopPage,
    super.startAyah,
    super.readOn = const {},
  });

  factory DayPortionModel.fromJson(Map<String, dynamic> json) {
    return DayPortionModel(
      dayNumber: json['dayNumber'] as int,
      startSurah: json['startSurah'] as String,
      endSurah: json['endSurah'] as String,
      startSurahAr: json['startSurahAr'] as String? ?? '',
      endSurahAr: json['endSurahAr'] as String? ?? '',
      surahCount: json['surahCount'] as int,
      isCompleted: json['isCompleted'] as bool? ?? false,
      completedAt: json['completedAt'] != null ? DateTime.tryParse(json['completedAt'] as String) : null,
      isAdjusted: json['isAdjusted'] as bool? ?? false,
      readParts: (json['readParts'] as List<dynamic>?)?.whereType<int>().toList() ?? const [],
      partsCount: json['partsCount'] as int? ?? DayPortion.defaultPartsCount,
      partsCustom: json['partsCustom'] as bool? ?? false,
      fromPage: json['startPage'] as int?,
      toPage: json['endPage'] as int?,
      bookmarkPage: json['bookmarkPage'] as int?,
      stopAyah: json['stopAyah'] as int?,
      stopPage: json['stopPage'] as int?,
      startAyah: json['startAyah'] as int?,
      readOn: pagesByDateFromJson(json['readOn']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'dayNumber': dayNumber,
      'startSurah': startSurah,
      'endSurah': endSurah,
      'startSurahAr': startSurahAr,
      'endSurahAr': endSurahAr,
      'surahCount': surahCount,
      'isCompleted': isCompleted,
      'completedAt': completedAt?.toIso8601String(),
      'isAdjusted': isAdjusted,
      'readParts': readParts,
      'partsCount': partsCount,
      'partsCustom': partsCustom,
      'startPage': startPage,
      'endPage': endPage,
      if (bookmarkPage != null) 'bookmarkPage': bookmarkPage,
      if (stopAyah != null) 'stopAyah': stopAyah,
      if (stopPage != null) 'stopPage': stopPage,
      if (startAyah != null) 'startAyah': startAyah,
      if (readOn.isNotEmpty) 'readOn': pagesByDateToJson(readOn),
    };
  }

  factory DayPortionModel.fromEntity(DayPortion entity) {
    return DayPortionModel(
      dayNumber: entity.dayNumber,
      startSurah: entity.startSurah,
      endSurah: entity.endSurah,
      startSurahAr: entity.startSurahAr,
      endSurahAr: entity.endSurahAr,
      surahCount: entity.surahCount,
      isCompleted: entity.isCompleted,
      completedAt: entity.completedAt,
      isAdjusted: entity.isAdjusted,
      readParts: entity.readParts,
      partsCount: entity.partsCount,
      partsCustom: entity.partsCustom,
      fromPage: entity.fromPage,
      toPage: entity.toPage,
      bookmarkPage: entity.bookmarkPage,
      stopAyah: entity.stopAyah,
      stopPage: entity.stopPage,
      startAyah: entity.startAyah,
      readOn: entity.readOn,
    );
  }
}
