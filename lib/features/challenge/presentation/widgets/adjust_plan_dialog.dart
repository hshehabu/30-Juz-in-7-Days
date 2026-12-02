import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import '../../../../core/localization/app_language.dart';
import '../../../../core/localization/locale_keys.g.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/reading_format.dart';
import '../../domain/entities/challenge.dart';
import '../../domain/entities/day_portion.dart';
import '../../domain/entities/plan_adjuster.dart';

/// "Catch up": one clear answer (how many pages a day finishes on time) and
/// a short list of the days ahead.
class AdjustPlanDialog extends StatelessWidget {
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isAr = AppLanguage.isArabic(context);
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
    final perDay =
        (days.fold<int>(0, (s, d) => s + d.after.pageCount) / days.length)
            .round();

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
              // What happened, in one line.
              if (proposal.missedDays.isNotEmpty) ...[
                Text(
                  (proposal.missedDays.length > 1
                          ? LocaleKeys.adjust_plan.missed_many
                          : LocaleKeys.adjust_plan.missed_one)
                      .tr(args: [
                    proposal.missedDays.join(isAr ? '، ' : ', '),
                    ReadingFormat.pages(proposal.pagesToSpread),
                  ]),
                  key: const Key('adjust_missed'),
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: AppColors.textMuted),
                ),
                const SizedBox(height: 10),
              ],

              // The answer, big.
              Text(
                LocaleKeys.adjust_plan.headline
                    .tr(args: [ReadingFormat.pages(perDay)]),
                key: const Key('adjust_headline'),
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: AppColors.dustyGreenDark,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                LocaleKeys.adjust_plan.subline
                    .tr(args: [ReadingFormat.days(days.length)]),
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: AppColors.bodyGray),
              ),
              const SizedBox(height: 14),

              // The days ahead: day and pages, nothing else.
              for (final d in days)
                _DayRow(day: d, isToday: d.dayNumber == today, isAr: isAr),

              if (proposal.clearsProgress) ...[
                const SizedBox(height: 6),
                Text(
                  LocaleKeys.adjust_plan.resets.tr(),
                  key: const Key('adjust_clears_progress'),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: AppColors.textMuted),
                ),
              ],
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
                  onConfirm(proposal.portions);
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
  final bool isToday;
  final bool isAr;

  const _DayRow({required this.day, required this.isToday, required this.isAr});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final after = day.after;
    final extra = day.extraPages;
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
                    if (isToday)
                      TextSpan(
                        text: ' · ${LocaleKeys.adjust_plan.today_tag.tr()}',
                        style: small?.copyWith(color: AppColors.dustyGreenDark),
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
              if (extra > 0)
                Text(
                  '+$extra',
                  style: small?.copyWith(color: AppColors.dustyGreenDark),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

