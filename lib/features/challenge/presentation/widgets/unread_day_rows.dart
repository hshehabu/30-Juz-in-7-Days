import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/quran_data.dart';
import '../../../../core/localization/app_language.dart';
import '../../../../core/localization/locale_keys.g.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/reading_format.dart';
import '../../../mushaf/data/mushaf.dart';
import '../../../mushaf/presentation/read_in_mushaf_tile.dart';
import '../../domain/entities/day_portion.dart';
import 'reading_plan.dart';

/// Days with pages still to read, oldest first: each can be ticked, or looked
/// at in the mushaf. The first few, then how many more.
class UnreadDayRows extends ConsumerWidget {
  final List<DayPortion> days;
  final ValueChanged<DayPortion> onTick;
  final ValueChanged<DayPortion> onPeek;

  /// On a tinted card, what the pages' button is filled with to show.
  final Color? chipColor;

  const UnreadDayRows({
    super.key,
    required this.days,
    required this.onTick,
    required this.onPeek,
    this.chipColor,
  });

  static const int _shown = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mushaf = ref.watch(mushafProvider).value;
    final rest = days.length - _shown;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final day in days.take(_shown)) ...[
          Divider(height: 1, color: AppColors.secondaryNeutral),
          _row(day, mushaf, AppLanguage.isArabic(context)),
        ],
        if (rest > 0) ...[
          Divider(height: 1, color: AppColors.secondaryNeutral),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 42, top: 10),
            child: Text(
              '+ ${ReadingFormat.days(rest)}',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
            ),
          ),
        ],
      ],
    );
  }

  Widget _row(DayPortion day, Mushaf? mushaf, bool isAr) {
    final (page: from, :ayah) = readingPlace(mushaf, day);
    return ReadingRow(
      key: ValueKey('missed_day_${day.dayNumber}'),
      label: LocaleKeys.common.day_number.tr(args: ['${day.dayNumber}']),
      surah: surahSpan(
        ayah == null
            ? QuranData.surahAtTopOf(from)
            : QuranData.surah(AyahKey(ayah).surah),
        QuranData.surahAtPage(day.endPage),
        isAr,
      ),
      pages: pageSpan(from, day.endPage),
      isDone: false,
      isNext: day == days.first,
      chipColor: chipColor,
      onTap: () => onTick(day),
      onPeek: () => onPeek(day),
    );
  }
}

/// How a day that has passed stands, in a few true words: what is left of it
/// once some was read, otherwise that it is not read ([left] for good, in a
/// khatmah set aside for another).
String passedDayWord(DayPortion day, {bool left = false}) =>
    day.pagesReadHere > 0
    ? LocaleKeys.mushaf.pages_left.tr(args: [ReadingFormat.pages(day.pagesLeft)])
    : left
    ? LocaleKeys.progress.unread.tr()
    : LocaleKeys.progress.unread_yet.tr();
