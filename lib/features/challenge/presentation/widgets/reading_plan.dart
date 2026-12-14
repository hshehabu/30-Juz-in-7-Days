import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import '../../../../core/constants/quran_data.dart';
import '../../../../core/localization/app_language.dart';
import '../../../../core/localization/locale_keys.g.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/soft_ui.dart';
import '../../domain/entities/day_portion.dart';

/// The day's portion split into five roughly equal parts (one per prayer).
///
/// This single list is both the suggested plan and the progress tracker:
/// tapping a part ticks it off, so the reader always knows where to continue.
/// When [onToggle] is null, or the day is finished, the plan is read-only.
class ReadingPlan extends StatelessWidget {
  final DayPortion portion;
  final ValueChanged<int>? onToggle;

  /// Opens the reading plan picker for this day; hidden when null.
  final VoidCallback? onCustomize;

  /// Draws the parts inside their own bordered box. Turn off when the plan
  /// already sits inside a card, so it uses the card's full width.
  final bool boxed;

  const ReadingPlan({
    super.key,
    required this.portion,
    this.onToggle,
    this.onCustomize,
    this.boxed = true,
  });

  /// Prayer names for the five-part plan, numbered sittings otherwise.
  static String labelFor(int index, int count) {
    if (count == 5) return _prayerLabels[index];
    return LocaleKeys.reading.sitting_label.tr(args: [(index + 1).toString()]);
  }

  static List<String> get _prayerLabels => [
    LocaleKeys.day_detail.sitting_fajr.tr(),
    LocaleKeys.day_detail.sitting_dhuhr.tr(),
    LocaleKeys.day_detail.sitting_asr.tr(),
    LocaleKeys.day_detail.sitting_maghrib.tr(),
    LocaleKeys.day_detail.sitting_isha.tr(),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isAr = AppLanguage.isArabic(context);
    final parts = portion.parts;
    if (parts.isEmpty) return const SizedBox.shrink();

    final finished = portion.isCompleted;
    final interactive = onToggle != null && !finished;
    final read = portion.readPartIndexes;
    // The tick that finishes a day isn't stored, so one short is all of them.
    final allTicked =
        finished && read.isNotEmpty && read.length >= parts.length - 1;
    final doneCount = finished ? parts.length : portion.readPartCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Semantics(
              header: true,
              child: Text(
                LocaleKeys.reading.plan_title.tr(),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: AppColors.textMuted,
                  letterSpacing: 0.8,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const Spacer(),
            if (interactive || doneCount > 0)
              Text(
                LocaleKeys.reading.parts_done.tr(
                  args: [doneCount.toString(), parts.length.toString()],
                ),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: AppColors.dustyGreenDark,
                  fontWeight: FontWeight.w700,
                ),
              ),
            if (onCustomize != null && !finished)
              IconButton(
                key: const ValueKey('reading_plan_customize'),
                tooltip: LocaleKeys.reading.customize.tr(),
                onPressed: onCustomize,
                icon: const Icon(Icons.tune_rounded, size: 18),
                color: AppColors.textMuted,
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
        if (interactive && doneCount == 0) ...[
          const SizedBox(height: 4),
          Text(
            LocaleKeys.reading.plan_hint.tr(),
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppColors.textMuted,
            ),
          ),
        ],
        SizedBox(height: boxed ? 8 : 4),
        Container(
          decoration: boxed
              ? BoxDecoration(
                  color: AppColors.paper,
                  borderRadius: BorderRadius.circular(AppColors.listRadius),
                  border: Border.all(color: AppColors.secondaryNeutral),
                )
              : null,
          clipBehavior: boxed ? Clip.antiAlias : Clip.none,
          child: Column(
            children: [
              for (final part in parts) ...[
                if (part.index > 0 || !boxed)
                  const Divider(height: 1, color: AppColors.secondaryNeutral),
                _PartRow(
                  key: ValueKey('reading_part_${part.index}'),
                  label: labelFor(part.index, parts.length),
                  pages: pageSpan(part.startPage, part.endPage),
                  surah: _surahSpan(part, isAr),
                  isDone: finished || read.contains(part.index),
                  isTicked: allTicked || read.contains(part.index),
                  onTap: interactive ? () => onToggle!(part.index) : null,
                  horizontalPadding: boxed ? 14 : 0,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _PartRow extends StatelessWidget {
  final String label;
  final String pages;
  final String surah;
  final bool isDone;

  /// Ticked by the reader, not only part of a day marked as completed.
  final bool isTicked;
  final VoidCallback? onTap;
  final double horizontalPadding;

  const _PartRow({
    super.key,
    required this.label,
    required this.pages,
    required this.surah,
    required this.isDone,
    required this.isTicked,
    required this.onTap,
    this.horizontalPadding = 12,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final interactive = onTap != null;

    Widget leading;
    if (isDone) {
      leading = RoundMark(icon: Icons.check_rounded, filled: isTicked, size: 26);
    } else if (interactive) {
      leading = Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.mistGray, width: 1.5),
        ),
      );
    } else {
      leading = const Icon(
        Icons.schedule_rounded,
        size: 18,
        color: AppColors.textMuted,
      );
    }

    return Semantics(
      button: interactive,
      checked: interactive ? isDone : null,
      label: '$label, $pages, $surah',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: horizontalPadding,
              vertical: 8,
            ),
            child: Row(
              children: [
                SizedBox(width: 28, child: Center(child: leading)),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: isDone
                              ? AppColors.textMuted
                              : AppColors.signalBlack,
                        ),
                      ),
                      Text(
                        surah,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  pages,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: isDone ? AppColors.textMuted : AppColors.bodyGray,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "p. 12–15", or "p. 12" for a single page.
String pageSpan(int first, int last) => first == last
    ? LocaleKeys.reading.page_short.tr(args: ['$first'])
    : LocaleKeys.reading.pages_short.tr(args: ['$first', '$last']);

/// "Al-Fatihah → Al-Baqarah" when a sitting crosses into another surah,
/// otherwise the one surah's name.
String _surahSpan(ReadingSitting part, bool isAr) {
  final first = part.startSurah;
  final last = QuranData.surahAtPage(part.endPage);
  if (last.number == first.number) return first.name(isAr);
  return isAr
      ? '${first.name(true)} ← ${last.name(true)}'
      : '${first.name(false)} → ${last.name(false)}';
}
