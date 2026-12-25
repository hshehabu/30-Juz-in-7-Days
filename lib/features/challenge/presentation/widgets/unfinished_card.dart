import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import '../../../../core/localization/locale_keys.g.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/reading_format.dart';
import '../../../mushaf/presentation/read_in_mushaf_tile.dart';
import '../../domain/entities/challenge.dart';
import '../../domain/entities/day_portion.dart';
import 'circular_progress_badge.dart';
import 'unread_day_rows.dart';

/// A khatmah whose days have passed with pages still to read: what is left,
/// the mushaf open where reading goes on, and its days to tick. Starting
/// another khatmah is there, but finishing this one comes first.
class UnfinishedCard extends StatelessWidget {
  final Challenge challenge;
  final ValueChanged<DayPortion> onRead;
  final ValueChanged<DayPortion> onTick;
  final ValueChanged<DayPortion> onPeek;
  final VoidCallback onStartNew;

  const UnfinishedCard({
    super.key,
    required this.challenge,
    required this.onRead,
    required this.onTick,
    required this.onPeek,
    required this.onStartNew,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final days = challenge.unfinishedPortions;
    final percent = challenge.percentRead;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
      decoration: BoxDecoration(
        color: AppColors.paper,
        borderRadius: BorderRadius.circular(AppColors.cardRadius),
        border: Border.all(color: AppColors.secondaryNeutral),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircularProgressBadge(
                completed: percent,
                total: 100,
                centerLabel: '$percent%',
                sublabel: '',
                size: 62,
                strokeWidth: 5.5,
                progressColor: AppColors.dustyGreenDark,
                trackColor: AppColors.secondaryNeutral,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      LocaleKeys.mushaf.pages_left.tr(
                        args: [ReadingFormat.pages(challenge.pagesRemaining)],
                      ),
                      key: const Key('home_pages_left'),
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.signalBlack,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      LocaleKeys.home.unfinished_desc.tr(),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (days.isNotEmpty) ...[
            ReadInMushafTile(
              portion: days.first,
              onTap: () => onRead(days.first),
            ),
            const SizedBox(height: 14),
            UnreadDayRows(days: days, onTick: onTick, onPeek: onPeek),
            const SizedBox(height: 14),
          ],
          OutlinedButton(
            key: const Key('home_start_new'),
            onPressed: onStartNew,
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
            child: Text(LocaleKeys.home.start_new.tr()),
          ),
        ],
      ),
    );
  }
}
