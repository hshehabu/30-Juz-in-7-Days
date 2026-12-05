import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import '../../../../core/localization/locale_keys.g.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/date_utils.dart';
import '../../domain/entities/challenge.dart';
import '../../domain/entities/reading_activity.dart';

/// Aggregated, non-gamified stats across every recorded khatmah.
class LifetimeStats {
  final int khatmahsCompleted;

  /// Pages read across every khatmah, bookmarks included.
  final int pagesRead;

  /// Share (0..1) of completed portions read on their scheduled day or
  /// earlier; null when nothing has been completed yet.
  final double? onTimeRate;

  /// Average calendar days from start to final completion for finished
  /// khatmahs; null when none are finished.
  final double? averageDaysToFinish;

  const LifetimeStats({
    required this.khatmahsCompleted,
    this.pagesRead = 0,
    this.onTimeRate,
    this.averageDaysToFinish,
  });

  factory LifetimeStats.from(Iterable<Challenge> challenges) {
    var finished = 0;
    var completedPortions = 0;
    var onTime = 0;
    final finishDurations = <int>[];
    var pagesRead = 0;
    final seen = <String>{};

    for (final c in challenges) {
      if (!seen.add(c.id)) continue;
      pagesRead += c.pagesRead;
      DateTime? lastCompletion;
      for (final p in c.portions) {
        final at = p.completedAt;
        if (!p.isCompleted || at == null) continue;
        completedPortions++;
        final scheduled = AppDateUtils.dateOnly(c.dateForDay(p.dayNumber));
        if (!AppDateUtils.dateOnly(at).isAfter(scheduled)) onTime++;
        if (lastCompletion == null || at.isAfter(lastCompletion)) {
          lastCompletion = at;
        }
      }
      if (c.isAllPortionsCompleted) {
        finished++;
        if (lastCompletion != null) {
          final days =
              AppDateUtils.calendarDaysBetween(c.startDate, lastCompletion) + 1;
          finishDurations.add(days.clamp(1, 365));
        }
      }
    }

    return LifetimeStats(
      khatmahsCompleted: finished,
      pagesRead: pagesRead,
      onTimeRate: completedPortions == 0 ? null : onTime / completedPortions,
      averageDaysToFinish: finishDurations.isEmpty
          ? null
          : finishDurations.reduce((a, b) => a + b) / finishDurations.length,
    );
  }
}

/// The report at the top of the full Journey: what was read, in three
/// numbers, and the last six months as small bars.
class LifetimeStatsCard extends StatelessWidget {
  final List<Challenge> challenges;

  /// Today, injectable for tests.
  final DateTime? today;

  const LifetimeStatsCard({super.key, required this.challenges, this.today});

  @override
  Widget build(BuildContext context) {
    final stats = LifetimeStats.from(challenges);
    final locale = context.locale.languageCode;
    final onTime = stats.onTimeRate == null
        ? '—'
        : '${(stats.onTimeRate! * 100).round()}%';
    final activity = ReadingActivity.from(challenges);
    final now = today ?? DateTime.now();
    final months = [
      for (var i = 5; i >= 0; i--) DateTime(now.year, now.month - i),
    ];
    final values = [for (final m in months) activity.pagesInMonth(m.year, m.month)];
    final max = values.fold(0, (a, b) => b > a ? b : a);

    return Container(
      key: const Key('lifetime_report'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(8, 18, 8, 14),
      decoration: BoxDecoration(
        gradient: AppColors.softGradient,
        borderRadius: BorderRadius.circular(AppColors.cardRadius),
      ),
      child: Column(
        children: [
          Row(
            children: [
              _stat(NumberFormat.decimalPattern(locale).format(stats.pagesRead),
                  LocaleKeys.progress.stat_pages.tr()),
              _divider(),
              _stat('${stats.khatmahsCompleted}',
                  LocaleKeys.progress.stat_khatmahs.tr()),
              _divider(),
              _stat(onTime, LocaleKeys.progress.stat_on_time.tr()),
            ],
          ),
          const SizedBox(height: 18),
          // Pages finished per month.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < months.length; i++)
                  Expanded(
                    child: Semantics(
                      label: '${DateFormat('MMMM', locale).format(months[i])}: '
                          '${values[i]}',
                      excludeSemantics: true,
                      child: Column(
                        children: [
                          if (values[i] > 0)
                            Text(
                              '${values[i]}',
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textMuted,
                              ),
                            ),
                          const SizedBox(height: 3),
                          Container(
                            width: 18,
                            height: max == 0 || values[i] == 0
                                ? 4
                                : 6 + 42 * values[i] / max,
                            decoration: BoxDecoration(
                              color: values[i] == 0
                                  ? AppColors.mistGray.withValues(alpha: 0.6)
                                  : i == months.length - 1
                                      ? AppColors.dustyGreenDark
                                      : AppColors.dustyGreen
                                          .withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(5),
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            DateFormat('MMM', locale).format(months[i]),
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 10.5,
                              color: i == months.length - 1
                                  ? AppColors.dustyGreenDark
                                  : AppColors.textMuted,
                              fontWeight: i == months.length - 1
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _divider() => Container(
      width: 1, height: 28, color: AppColors.mistGray.withValues(alpha: 0.6));

  Widget _stat(String value, String label) {
    return Expanded(
      child: Semantics(
        label: '$label: $value',
        excludeSemantics: true,
        child: Column(
          children: [
            Text(
              value,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: AppColors.dustyGreenDark,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}
