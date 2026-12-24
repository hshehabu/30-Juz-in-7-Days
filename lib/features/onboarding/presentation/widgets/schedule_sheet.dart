import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import '../../../../core/constants/khatmah_plan.dart';
import '../../../../core/constants/quran_data.dart';
import '../../../../core/localization/app_language.dart';
import '../../../../core/localization/locale_keys.g.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/date_utils.dart';
import '../../../../core/utils/reading_format.dart';
import '../../../../core/widgets/pull_down_sheet.dart';
import '../../../../core/widgets/soft_ui.dart';
import '../../../challenge/domain/entities/khatmah_series.dart';

/// Every day of a plan before it starts: its date, surahs and pages.
class ScheduleSheet extends StatelessWidget {
  final DateTime start;
  final DateTime end;

  /// How many khatmahs share the days from [start] to [end].
  final int count;

  /// The juz the first khatmah continues from (1: from the start).
  final int startJuz;

  /// Al-Kahf on a Friday, where the days allow.
  final bool kahfOnFriday;

  const ScheduleSheet({
    super.key,
    required this.start,
    required this.end,
    required this.count,
    this.startJuz = 1,
    this.kahfOnFriday = false,
  });

  static Future<void> show(
    BuildContext context, {
    required DateTime start,
    required DateTime end,
    required int count,
    int startJuz = 1,
    bool kahfOnFriday = false,
  }) => showPullDownSheet<void>(
    context,
    builder: (_) => ScheduleSheet(
      start: start,
      end: end,
      count: count,
      startJuz: startJuz,
      kahfOnFriday: kahfOnFriday,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final locale = context.locale.languageCode;
    final isAr = AppLanguage.isArabic(context);

    // Each khatmah starts the day after the one before it.
    final rows = <Widget>[];
    var date = start;
    for (var k = 1; k <= count; k++) {
      final days = KhatmahSeries.lengthFor(date, end, count - k + 1);
      final fromJuz = k == 1 ? startJuz : 1;
      final slots = KhatmahPlan.slots(
        days,
        fromJuz: fromJuz,
        kahfDay: kahfOnFriday
            ? KhatmahPlan.kahfDayFor(days: days, start: date, fromJuz: fromJuz)
            : null,
      );
      if (count > 1) rows.add(_heading(k, slots.length));
      for (final (i, slot) in slots.indexed) {
        rows.add(_day(i + 1, date, slot, locale, isAr));
        date = DateTime(date.year, date.month, date.day + 1);
      }
    }

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 8),
            child: SheetHeader(title: LocaleKeys.onboarding.schedule.tr()),
          ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              padding: EdgeInsets.fromLTRB(
                22,
                0,
                22,
                16 + MediaQuery.paddingOf(context).bottom,
              ),
              itemCount: rows.length,
              itemBuilder: (_, i) => rows[i],
            ),
          ),
        ],
      ),
    );
  }

  Widget _heading(int khatmah, int days) => Padding(
    padding: EdgeInsets.only(top: khatmah == 1 ? 8 : 22, bottom: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            LocaleKeys.onboarding.khatmah_number.tr(args: ['$khatmah']),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.dustyGreenDark,
            ),
          ),
        ),
        Text(ReadingFormat.days(days), style: _muted),
      ],
    ),
  );

  Widget _day(
    int number,
    DateTime date,
    PageRange pages,
    String locale,
    bool isAr,
  ) {
    final from = QuranData.surahAtTopOf(pages.start);
    final to = QuranData.surahAtPage(pages.end);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.softTint,
            ),
            child: Text(
              '$number',
              semanticsLabel: LocaleKeys.common.day_number.tr(
                args: ['$number'],
              ),
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.dustyGreenDark,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  from.number == to.number
                      ? from.name(isAr)
                      : '${from.name(isAr)} – ${to.name(isAr)}',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppColors.signalBlack,
                    height: 1.35,
                  ),
                ),
                Text(
                  LocaleKeys.common.page_range.tr(
                    args: ['${pages.start}', '${pages.end}'],
                  ),
                  style: _muted,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(AppDateUtils.formatShortDate(date, locale), style: _muted),
        ],
      ),
    );
  }

  static TextStyle get _muted => TextStyle(
    fontSize: 13,
    color: AppColors.textMuted,
    height: 1.4,
  );
}
