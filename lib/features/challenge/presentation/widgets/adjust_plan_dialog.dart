import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import '../../../../core/localization/app_language.dart';
import '../../../../core/localization/locale_keys.g.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/date_utils.dart';
import '../../../../core/utils/reading_format.dart';
import '../../domain/entities/challenge.dart';
import '../../domain/entities/day_portion.dart';
import '../../domain/entities/plan_adjuster.dart';

/// "Catch up": how far behind you are, the new daily amount next to the usual
/// one, the finish date, and exactly what to read today. The day-by-day list
/// is there for whoever wants it, folded away by default.
class AdjustPlanDialog extends StatefulWidget {
  final Challenge challenge;
  final Function(List<DayPortion> updatedPortions) onConfirm;

  const AdjustPlanDialog({
    super.key,
    required this.challenge,
    required this.onConfirm,
  });

  static Future<void> show(
    BuildContext context, {
    required Challenge challenge,
    required Function(List<DayPortion> updatedPortions) onConfirm,
  }) {
    return showDialog(
      context: context,
      builder: (_) =>
          AdjustPlanDialog(challenge: challenge, onConfirm: onConfirm),
    );
  }

  /// "1–2, 4, 6–13": consecutive day numbers folded into ranges.
  static String dayRanges(List<int> days, {required bool isAr}) {
    if (days.isEmpty) return '';
    final sorted = [...days]..sort();
    final parts = <String>[];
    var start = sorted.first;
    var prev = start;
    for (final d in sorted.skip(1)) {
      if (d == prev + 1) {
        prev = d;
        continue;
      }
      parts.add(start == prev ? '$start' : '$start–$prev');
      start = prev = d;
    }
    parts.add(start == prev ? '$start' : '$start–$prev');
    return parts.join(isAr ? '، ' : ', ');
  }

  @override
  State<AdjustPlanDialog> createState() => _AdjustPlanDialogState();
}

class _AdjustPlanDialogState extends State<AdjustPlanDialog> {
  bool _showDays = false;

  @override
  Widget build(BuildContext context) {
    final challenge = widget.challenge;
    final theme = Theme.of(context);
    final isAr = AppLanguage.isArabic(context);
    final locale = context.locale.languageCode;
    final proposal = PlanAdjuster.propose(challenge);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppColors.standardRadius),
      side: const BorderSide(color: AppColors.mistGray),
    );

    if (proposal == null) {
      return AlertDialog(
        shape: shape,
        title: Text(
          LocaleKeys.adjust_plan.concluded_title.tr(),
          style: AppTypography.appBarTitle(AppColors.signalBlack, isAr),
        ),
        content: Text(
          LocaleKeys.adjust_plan.concluded_desc.tr(),
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: AppColors.bodyGray, height: 1.45),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(LocaleKeys.adjust_plan.close.tr()),
          ),
        ],
      );
    }

    final today = challenge.currentDayNumber;
    final days = proposal.days;
    final sizes = days.map((d) => d.after.pageCount).toList();
    final minPages = sizes.reduce((a, b) => a < b ? a : b);
    final maxPages = sizes.reduce((a, b) => a > b ? a : b);
    final usual = (challenge.totalPages / challenge.totalDays).round();
    final amount = minPages == maxPages
        ? ReadingFormat.pages(maxPages)
        : LocaleKeys.adjust_plan.pages_range
            .tr(args: [minPages.toString(), maxPages.toString()]);
    final first = days.first.after;
    final finish = AppDateUtils.formatDate(
        challenge.dateForDay(challenge.totalDays), locale);

    final muted =
        theme.textTheme.bodyMedium?.copyWith(color: AppColors.textMuted);

    return AlertDialog(
      shape: shape,
      titlePadding: const EdgeInsets.fromLTRB(22, 22, 22, 4),
      contentPadding: const EdgeInsets.fromLTRB(22, 4, 22, 4),
      actionsPadding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
      title: Text(
        LocaleKeys.adjust_plan.title.tr(),
        style: AppTypography.appBarTitle(AppColors.signalBlack, isAr),
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Where you stand, in one line.
              if (proposal.missedDays.isNotEmpty) ...[
                Text(
                  LocaleKeys.adjust_plan.behind.tr(args: [
                    ReadingFormat.pages(proposal.pagesToSpread),
                    (proposal.missedDays.length > 1
                            ? LocaleKeys.adjust_plan.days_list
                            : LocaleKeys.adjust_plan.day_list)
                        .tr(args: [
                      AdjustPlanDialog.dayRanges(proposal.missedDays,
                          isAr: isAr),
                    ]),
                  ]),
                  key: const Key('adjust_missed'),
                  style: muted,
                ),
                const SizedBox(height: 12),
              ],

              // The answer, big, next to the usual amount.
              Text(
                LocaleKeys.adjust_plan.headline.tr(args: [amount]),
                key: const Key('adjust_headline'),
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: AppColors.dustyGreenDark,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                LocaleKeys.adjust_plan.usual_and_finish.tr(args: [
                  ReadingFormat.pages(usual),
                  finish,
                ]),
                key: const Key('adjust_subline'),
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: AppColors.bodyGray, height: 1.4),
              ),
              const SizedBox(height: 14),

              // What to read today.
              Container(
                key: const Key('adjust_today'),
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.controlSurface,
                  borderRadius:
                      BorderRadius.circular(AppColors.standardRadius),
                  border: Border.all(color: AppColors.mistGray),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      LocaleKeys.adjust_plan.today_reading.tr(),
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: AppColors.textMuted,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isAr ? first.rangeDisplayAr : first.rangeDisplay,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: AppColors.signalBlack,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      LocaleKeys.adjust_plan.page_span.tr(args: [
                        first.startPage.toString(),
                        first.endPage.toString(),
                        ReadingFormat.pages(first.pageCount),
                      ]),
                      style: muted,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                LocaleKeys.adjust_plan.how_it_works.tr(),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: AppColors.textMuted, height: 1.45),
              ),

              if (proposal.clearsProgress) ...[
                const SizedBox(height: 6),
                Text(
                  LocaleKeys.adjust_plan.resets.tr(),
                  key: const Key('adjust_clears_progress'),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: AppColors.textMuted),
                ),
              ],

              // Every day, for whoever wants to check.
              const SizedBox(height: 4),
              TextButton.icon(
                key: const Key('adjust_toggle_days'),
                onPressed: () => setState(() => _showDays = !_showDays),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  foregroundColor: AppColors.dustyGreenDark,
                ),
                icon: Icon(
                  _showDays
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: 20,
                ),
                label: Text(
                  _showDays
                      ? LocaleKeys.adjust_plan.hide_days.tr()
                      : LocaleKeys.adjust_plan.show_days
                          .tr(args: [ReadingFormat.days(days.length)]),
                ),
              ),
              if (_showDays)
                for (final d in days)
                  _DayRow(
                    day: d,
                    date: challenge.dateForDay(d.dayNumber),
                    isToday: d.dayNumber == today,
                    isAr: isAr,
                    locale: locale,
                  ),
            ],
          ),
        ),
      ),
      actions: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius:
                        BorderRadius.circular(AppColors.standardRadius),
                  ),
                ),
                child: Text(LocaleKeys.adjust_plan.cancel.tr()),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton(
                key: const Key('adjust_apply'),
                onPressed: () {
                  widget.onConfirm(proposal.portions);
                  Navigator.of(context).pop();
                },
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius:
                        BorderRadius.circular(AppColors.standardRadius),
                  ),
                ),
                child: Text(LocaleKeys.adjust_plan.apply_plan.tr()),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _DayRow extends StatelessWidget {
  final AdjustedDay day;
  final DateTime date;
  final bool isToday;
  final bool isAr;
  final String locale;

  const _DayRow({
    required this.day,
    required this.date,
    required this.isToday,
    required this.isAr,
    required this.locale,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final after = day.after;
    final main = theme.textTheme.bodyMedium?.copyWith(
      color: AppColors.signalBlack,
      fontWeight: isToday ? FontWeight.w700 : FontWeight.w600,
    );
    final small = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.textMuted,
    );
    return Container(
      key: Key('adjust_day_${day.dayNumber}'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.secondaryNeutral)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(children: [
                    TextSpan(
                      text: LocaleKeys.common.day_number
                          .tr(args: [day.dayNumber.toString()]),
                      style: main,
                    ),
                    TextSpan(
                      text: isToday
                          ? ' · ${LocaleKeys.adjust_plan.today_tag.tr()}'
                          : ' · ${AppDateUtils.formatShortDate(date, locale)}',
                      style: small?.copyWith(
                        color: isToday ? AppColors.dustyGreenDark : null,
                      ),
                    ),
                  ]),
                ),
                Text(
                  isAr ? after.rangeDisplayAr : after.rangeDisplay,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: small,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(ReadingFormat.pages(after.pageCount), style: main),
              Text(
                LocaleKeys.adjust_plan.pages_short.tr(args: [
                  after.startPage.toString(),
                  after.endPage.toString(),
                ]),
                style: small,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
