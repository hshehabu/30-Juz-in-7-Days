import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import '../../../../core/constants/quran_data.dart';
import '../../../../core/localization/app_language.dart';
import '../../../../core/localization/locale_keys.g.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/reading_format.dart';
import '../../../../core/widgets/soft_ui.dart';
import '../../../mushaf/presentation/read_in_mushaf_tile.dart';
import '../../domain/entities/challenge.dart';
import '../../domain/entities/day_portion.dart';
import 'portion_route.dart';
import 'reading_plan.dart';

class PortionCard extends StatelessWidget {
  final DayPortion portion;
  final int currentDayNumber;
  final VoidCallback onMarkCompleted;
  final VoidCallback onUndoCompleted;

  /// Ticks a part (0..4) of the day's reading plan. The plan is shown inline
  /// only when this is provided.
  final ValueChanged<int>? onTogglePart;

  /// Opens the reading plan picker from the plan header.
  final VoidCallback? onCustomizePlan;

  /// Overrides the eyebrow label (e.g. "FIRST PORTION" before the start).
  final String? eyebrow;

  /// Whether the complete / undo button is shown.
  final bool showCompletionAction;

  /// Opens the mushaf to mark the ayah reading stopped at; hidden when null.
  final VoidCallback? onBookmark;

  /// Opens the day in the mushaf; the tile is hidden when null.
  final VoidCallback? onRead;

  /// Shows where a sitting (its index) or the whole day (null) starts and
  /// ends in the mushaf.
  final ValueChanged<int?>? onPeek;

  /// A reading before the day's own (Al-Kahf on a Friday), as a row.
  final Widget? first;

  /// A quiet word on the day's portion.
  final String? note;

  const PortionCard({
    super.key,
    required this.portion,
    required this.currentDayNumber,
    required this.onMarkCompleted,
    required this.onUndoCompleted,
    this.onTogglePart,
    this.onCustomizePlan,
    this.eyebrow,
    this.showCompletionAction = true,
    this.onBookmark,
    this.onRead,
    this.onPeek,
    this.first,
    this.note,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isCompleted = portion.isCompleted;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.paper,
        borderRadius: BorderRadius.circular(AppColors.cardRadius),
        border: Border.all(
          color: isCompleted ? AppColors.dustyGreen : AppColors.secondaryNeutral,
        ),
      ),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // What this is, in one quiet line.
          Row(
            children: [
              SoftPill(
                LocaleKeys.common.day_number
                    .tr(args: [portion.dayNumber.toString()]),
                strong: !isCompleted,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  eyebrow ?? LocaleKeys.home.today_portion.tr(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.textMuted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // From where to where
          PortionRoute(portion: portion),
          const SizedBox(height: 10),

          // Size of the day's reading: pages and realistic time
          Row(
            children: [
              Expanded(
                child: Text(
                  [
                    if (Challenge.juzLabelFor(portion) case final juz?)
                      LocaleKeys.common.juz_label.tr(args: [juz]),
                    ReadingFormat.pagesAndTime(
                        portion.pageCount, portion.estimatedMinutes),
                  ].join(' • '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.secondaryText,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              // With sittings, each has its own.
              if (onPeek != null && onTogglePart == null)
                PeekChip(
                  pageSpan(portion.startPage, portion.endPage),
                  key: const ValueKey('peek_day'),
                  strong: true,
                  onTap: () => onPeek!(null),
                ),
            ],
          ),
          if (note != null) ...[
            const SizedBox(height: 8),
            SoftPill(note!, strong: false),
          ],

          const SizedBox(height: 18),

          // Read here, for whoever has no paper mushaf at hand.
          if (onRead != null) ...[
            ReadInMushafTile(portion: portion, onTap: onRead!),
            const SizedBox(height: 14),
          ],

          // Pages to go today and "I stopped at…"
          if (showCompletionAction && !isCompleted) ...[
            PortionProgress(portion: portion, onBookmark: onBookmark),
            const SizedBox(height: 16),
          ],

          // Reading plan: five parts that double as the progress tracker. A
          // finished day keeps it, to look at.
          if (onTogglePart == null && first != null) ...[
            Divider(height: 1, color: AppColors.secondaryNeutral),
            first!,
            const SizedBox(height: 12),
          ],
          if (onTogglePart != null) ...[
            ReadingPlan(
              portion: portion,
              onToggle: onTogglePart,
              onCustomize: onCustomizePlan,
              boxed: false,
              onPeek: onPeek,
              first: first,
            ),
            const SizedBox(height: 16),
          ],

          // Action button changes content and color in place without layout shift
          if (showCompletionAction)
          SizedBox(
            width: double.infinity,
            height: 50,
            child: isCompleted
                ? OutlinedButton.icon(
                    onPressed: onUndoCompleted,
                    icon: Icon(
                      Icons.check_circle_rounded,
                      color: AppColors.dustyGreen,
                      size: 20,
                    ),
                    label: Text(
                      LocaleKeys.home.completed_status.tr(),
                      style: TextStyle(
                        color: AppColors.dustyGreen,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),

                  )
                : ElevatedButton.icon(
                    key: const ValueKey('mark_completed_button'),
                    onPressed: onMarkCompleted,
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: Text(LocaleKeys.home.mark_as_completed.tr()),
                  ),
          ),
        ],
      ),
    );
  }
}

/// "36 pages left today · ~54m" with a thin bar once reading has started,
/// plus a clearly tappable "Mark where I stopped" button. Shared by the
/// Today card and the day sheet.
class PortionProgress extends StatelessWidget {
  final DayPortion portion;
  final VoidCallback? onBookmark;

  const PortionProgress({super.key, required this.portion, this.onBookmark});

  /// "Stopped at Ghafir 45", "Stopped at page 473", or the button's ask.
  String _stopLabel(BuildContext context, int? bookmark) {
    final stop = portion.validStop;
    if (stop != null) {
      final surah = QuranData.surah(stop ~/ 1000).name(AppLanguage.isArabic(context));
      return LocaleKeys.home.bookmark_ayah.tr(args: ['$surah ${stop % 1000}']);
    }
    return bookmark == null
        ? LocaleKeys.home.bookmark_button.tr()
        : LocaleKeys.home.bookmark_saved.tr(args: [bookmark.toString()]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final started = portion.pagesReadHere > 0;
    final bookmark = portion.validBookmark;
    if (!started && onBookmark == null) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (started) ...[
          Text(
            portion.pagesLeft == 0
                ? LocaleKeys.home.all_read.tr()
                : LocaleKeys.home.pages_left_today.tr(args: [
                    ReadingFormat.pages(portion.pagesLeft),
                    ReadingFormat.duration(
                        QuranData.estimatedMinutes(portion.pagesLeft)),
                  ]),
            key: const ValueKey('pages_left_today'),
            style: theme.textTheme.titleSmall?.copyWith(
              color: AppColors.dustyGreenDark,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: portion.readingProgress,
              minHeight: 6,
              backgroundColor: AppColors.secondaryNeutral,
              valueColor: AlwaysStoppedAnimation(AppColors.ink),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (onBookmark != null)
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              key: const ValueKey('bookmark_button'),
              onPressed: onBookmark,
              style: OutlinedButton.styleFrom(
                backgroundColor: AppColors.controlSurface,
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              child: Row(
                children: [
                  Icon(
                    bookmark == null
                        ? Icons.bookmark_add_outlined
                        : Icons.bookmark_rounded,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _stopLabel(context, bookmark),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  Icon(
                    bookmark == null
                        ? Icons.chevron_right_rounded
                        : Icons.edit_rounded,
                    size: 18,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

