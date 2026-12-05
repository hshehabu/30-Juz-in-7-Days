import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import '../../../../core/localization/app_language.dart';
import '../../../../core/localization/locale_keys.g.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/date_utils.dart';
import '../../../../core/utils/reading_format.dart';
import '../../../../core/widgets/soft_ui.dart';
import '../../domain/entities/day_portion.dart';
import '../../../../core/widgets/pull_down_sheet.dart';
import 'reading_plan.dart';

class DayDetailSheet extends StatelessWidget {
  final DayPortion portion;
  final DateTime portionDate;

  /// Current challenge day (0 before the start, >7 after the window).
  final int currentDayNumber;

  /// Marks the portion complete, or undoes completion if already complete.
  final VoidCallback onToggleCompletion;

  /// Whether today's portion may be marked complete from this sheet.
  final bool canMarkToday;

  /// Whether a missed past portion may be checked in late.
  final bool allowLateCheckIn;

  /// Whether a completed portion may be undone.
  final bool allowUndo;

  /// Day the portion's reading was moved into by a plan adjustment.
  final int? rescheduledToDay;

  /// Interactive reading plan (parts can be ticked). When null, a read-only
  /// plan is shown instead.
  final Widget? readingPlan;

  /// Whether the reading plan section is shown at all (off in settings).
  final bool showReadingPlan;

  /// Length of the khatmah, for the "Day N of M" title.
  final int totalDays;

  const DayDetailSheet({
    super.key,
    required this.portion,
    required this.portionDate,
    required this.currentDayNumber,
    required this.onToggleCompletion,
    this.canMarkToday = true,
    this.allowLateCheckIn = false,
    this.allowUndo = true,
    this.rescheduledToDay,
    this.readingPlan,
    this.showReadingPlan = true,
    this.totalDays = 7,
  });

  static Future<void> show(
    BuildContext context, {
    required DayPortion portion,
    required DateTime portionDate,
    required int currentDayNumber,
    required VoidCallback onToggleCompletion,
    bool canMarkToday = true,
    bool allowLateCheckIn = false,
    bool allowUndo = true,
    int? rescheduledToDay,
    Widget? readingPlan,
    bool showReadingPlan = true,
    int totalDays = 7,
  }) {
    return showPullDownSheet(
      context,
      builder: (_) => DayDetailSheet(
        portion: portion,
        portionDate: portionDate,
        currentDayNumber: currentDayNumber,
        onToggleCompletion: onToggleCompletion,
        canMarkToday: canMarkToday,
        allowLateCheckIn: allowLateCheckIn,
        allowUndo: allowUndo,
        rescheduledToDay: rescheduledToDay,
        readingPlan: readingPlan,
        showReadingPlan: showReadingPlan,
        totalDays: totalDays,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isAr = AppLanguage.isArabic(context);
    final locale = context.locale.languageCode;

    final isCompleted = portion.isCompleted;
    final isToday = portion.dayNumber == currentDayNumber;
    final isMissed = portion.dayNumber < currentDayNumber && !isCompleted;

    final primaryRange = isAr ? portion.rangeDisplayAr : portion.rangeDisplay;
    final secondaryRange = isAr ? portion.rangeDisplay : portion.rangeDisplayAr;

    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 12, 22, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SheetHandle(),
            const SizedBox(height: 18),

            // Which day, and its state in one pill or word.
            Row(
              children: [
                Expanded(
                  child: Text(
                    LocaleKeys.common.day_x_of_n.tr(args: [
                      portion.dayNumber.toString(),
                      totalDays.toString(),
                    ]),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (isCompleted)
                  SoftPill(LocaleKeys.common.completed_check.tr(), strong: false)
                else if (isToday)
                  SoftPill(LocaleKeys.common.today.tr())
                else
                  Text(
                    isMissed
                        ? LocaleKeys.common.missed.tr()
                        : AppDateUtils.formatShortDate(portionDate, locale),
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textMuted,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),

            Text(
              primaryRange,
              style: isAr
                  ? AppTypography.arabicSurahTitle(AppColors.signalBlack, 24)
                  : const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: AppColors.signalBlack,
                      height: 1.2,
                    ),
            ),
            if (secondaryRange.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                secondaryRange,
                style: const TextStyle(
                  fontSize: 14.5,
                  color: AppColors.textMuted,
                ),
              ),
            ],
            const SizedBox(height: 18),

            // Pages, time and date at a glance.
            SoftCard(
              gradient: true,
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _stat(
                    LocaleKeys.common.page_range.tr(args: [
                      portion.startPage.toString(),
                      portion.endPage.toString(),
                    ]),
                    ReadingFormat.pages(portion.pageCount),
                  ),
                  _stat(
                    ReadingFormat.duration(portion.estimatedMinutes),
                    LocaleKeys.day_detail.reading_time.tr(),
                  ),
                  _stat(
                    AppDateUtils.formatShortDate(portionDate, locale),
                    LocaleKeys.day_detail.scheduled_date.tr(),
                  ),
                ],
              ),
            ),
            if (portion.isCompleted && portion.completedAt != null) ...[
              const SizedBox(height: 12),
              _buildInfoRow(
                context,
                label: LocaleKeys.day_detail.completed_on.tr(),
                value: AppDateUtils.formatDate(portion.completedAt!, locale),
              ),
            ],
            if (portion.isAdjusted) ...[
              const SizedBox(height: 12),
              _buildInfoRow(
                context,
                label: LocaleKeys.day_detail.schedule_status.tr(),
                value: LocaleKeys.day_detail.adjusted_status.tr(),
              ),
            ],
            if (rescheduledToDay != null && !isCompleted) ...[
              const SizedBox(height: 12),
              _buildInfoRow(
                context,
                label: LocaleKeys.day_detail.schedule_status.tr(),
                value: LocaleKeys.day_detail.rescheduled_to
                    .tr(args: [rescheduledToDay.toString()]),
              ),
            ],

            // One reading plan: the day split into five parts, which doubles as
            // the tracker when the portion can be marked.
            if (!isCompleted && showReadingPlan) ...[
              const SizedBox(height: 22),
              readingPlan ?? ReadingPlan(portion: portion),
              const SizedBox(height: 6),
              Text(
                LocaleKeys.day_detail.page_note.tr(),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.textMuted,
                  fontSize: 11,
                ),
              ),
            ],

            // Action button (today, late check-in, or undo if completed)
            if (isToday && !isCompleted && canMarkToday) ...[
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    onToggleCompletion();
                  },
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: Text(LocaleKeys.home.mark_as_completed.tr()),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
            ] else if (isMissed && allowLateCheckIn) ...[
              const SizedBox(height: 16),
              Text(
                LocaleKeys.day_detail.late_check_in_hint.tr(),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    onToggleCompletion();
                  },
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: Text(LocaleKeys.day_detail.late_check_in.tr()),
                ),
              ),
            ] else if (isCompleted && allowUndo) ...[
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    onToggleCompletion();
                  },
                  icon: const Icon(Icons.undo_rounded, size: 16),
                  label: Text(LocaleKeys.home.undo.tr()),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// A value over its small label, a third of the row.
  Widget _stat(String value, String label) => Expanded(
        child: Column(
          children: [
            Text(
              value,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.signalBlack,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
            ),
          ],
        ),
      );

  Widget _buildInfoRow(
    BuildContext context, {
    required String label,
    required String value,
  }) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: AppColors.textMuted,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: AppColors.bodyGray,
            ),
          ),
        ),
      ],
    );
  }
}
