import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import '../../../../core/constants/quran_data.dart';
import '../../../../core/localization/app_language.dart';
import '../../../../core/localization/locale_keys.g.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/reading_format.dart';
import '../../../../core/widgets/soft_ui.dart';
import '../../domain/entities/day_portion.dart';
import 'reading_plan.dart';

/// The days left unread, above today: a few pages are read (or ticked) right
/// here, more of them can be spread over the days left.
class BehindScheduleBanner extends StatelessWidget {
  /// The unread days, oldest first.
  final List<DayPortion> missed;

  /// How many pages today has, to tell a little from a lot.
  final int todayPages;

  /// Marks a day as read.
  final ValueChanged<DayPortion> onTick;

  /// Shows where a day's unread pages start and end.
  final ValueChanged<DayPortion> onPeek;

  /// Opens the mushaf on the first unread page.
  final VoidCallback onRead;
  final VoidCallback onAdjustPlan;

  /// Folds the card away.
  final VoidCallback onFold;

  const BehindScheduleBanner({
    super.key,
    required this.missed,
    required this.todayPages,
    required this.onTick,
    required this.onPeek,
    required this.onRead,
    required this.onAdjustPlan,
    required this.onFold,
  });

  static const int _shown = 3;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isAr = AppLanguage.isArabic(context);
    final pages = missed.fold(0, (sum, p) => sum + p.pagesLeft);
    final rest = missed.length - _shown;
    // Few enough to add to today: reading them is the way to go.
    final few = pages * 2 <= todayPages;

    Widget button(String label, VoidCallback onTap, {required bool main}) {
      final child = FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(label, maxLines: 1),
      );
      const size = Size(0, 44);
      const padding = EdgeInsets.symmetric(horizontal: 10);
      return Expanded(
        child: main
            ? ElevatedButton(
                onPressed: onTap,
                style: ElevatedButton.styleFrom(
                  minimumSize: size,
                  padding: padding,
                ),
                child: child,
              )
            : OutlinedButton(
                onPressed: onTap,
                style: OutlinedButton.styleFrom(
                  backgroundColor: AppColors.paper,
                  minimumSize: size,
                  padding: padding,
                ),
                child: child,
              ),
      );
    }

    return SoftCard(
      padding: const EdgeInsetsDirectional.fromSTEB(18, 8, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.schedule_rounded, color: AppColors.ink, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  LocaleKeys.home.behind_schedule_count.tr(
                    args: [
                      ReadingFormat.days(missed.length),
                      ReadingFormat.pages(pages),
                    ],
                  ),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColors.signalBlack,
                  ),
                ),
              ),
              Transform.translate(
                offset: Offset(isAr ? -10 : 10, 0),
                child: IconButton(
                  key: const ValueKey('behind_fold'),
                  tooltip: LocaleKeys.common.close.tr(),
                  onPressed: onFold,
                  icon: const Icon(Icons.close_rounded, size: 19),
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
          for (final day in missed.take(_shown)) ...[
            Divider(height: 1, color: AppColors.secondaryNeutral),
            _row(day, isAr),
          ],
          if (rest > 0) ...[
            Divider(height: 1, color: AppColors.secondaryNeutral),
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 42, top: 10),
              child: Text(
                '+ ${ReadingFormat.days(rest)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.textMuted,
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              button(LocaleKeys.home.catch_up_read.tr(), onRead, main: few),
              const SizedBox(width: 10),
              button(
                LocaleKeys.home.catch_up_spread.tr(),
                onAdjustPlan,
                main: !few,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(DayPortion day, bool isAr) {
    final from = day.continueFromPage ?? day.startPage;
    return ReadingRow(
      key: ValueKey('missed_day_${day.dayNumber}'),
      label: LocaleKeys.common.day_number.tr(args: ['${day.dayNumber}']),
      surah: surahSpan(
        QuranData.surahAtTopOf(from),
        QuranData.surahAtPage(day.endPage),
        isAr,
      ),
      pages: pageSpan(from, day.endPage),
      isDone: false,
      isNext: day == missed.first,
      chipColor: AppColors.paper,
      onTap: () => onTick(day),
      onPeek: () => onPeek(day),
    );
  }
}
