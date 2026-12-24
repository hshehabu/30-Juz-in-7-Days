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

  /// Shows where a part starts and ends; its pages are plain text when null.
  final ValueChanged<int>? onPeek;

  /// A reading that comes before the parts (Al-Kahf on a Friday).
  final Widget? first;

  const ReadingPlan({
    super.key,
    required this.portion,
    this.onToggle,
    this.onCustomize,
    this.boxed = true,
    this.onPeek,
    this.first,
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
    int? next;
    for (final part in parts.reversed) {
      if (!finished && !read.contains(part.index)) next = part.index;
    }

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
              if (first case final first?) ...[
                if (!boxed)
                  Divider(height: 1, color: AppColors.secondaryNeutral),
                first,
              ],
              for (final part in parts) ...[
                if (part.index > 0 || first != null || !boxed)
                  Divider(height: 1, color: AppColors.secondaryNeutral),
                ReadingRow(
                  key: ValueKey('reading_part_${part.index}'),
                  label: labelFor(part.index, parts.length),
                  pages: pageSpan(part.startPage, part.endPage),
                  surah: _surahSpan(part, isAr),
                  isDone: finished || read.contains(part.index),
                  isTicked: allTicked || read.contains(part.index),
                  onTap: interactive ? () => onToggle!(part.index) : null,
                  onPeek: onPeek == null ? null : () => onPeek!(part.index),
                  isNext: part.index == next,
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

/// Something to read and tick: a sitting, an unread day, or Al-Kahf on a
/// Friday. Its pages are a small button that shows where it starts and ends.
class ReadingRow extends StatelessWidget {
  final String label;
  final String pages;
  final String surah;
  final bool isDone;

  /// Ticked by the reader, not only part of a day marked as completed.
  final bool isTicked;
  final VoidCallback? onTap;
  final VoidCallback? onPeek;

  /// The one to read next: its pages stand out.
  final bool isNext;
  final double horizontalPadding;

  /// On a tinted card, what its pages' button is filled with to show.
  final Color? chipColor;

  const ReadingRow({
    super.key,
    required this.label,
    required this.pages,
    required this.surah,
    required this.isDone,
    this.isTicked = true,
    required this.onTap,
    this.onPeek,
    this.isNext = false,
    this.horizontalPadding = 0,
    this.chipColor,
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
      leading = Icon(
        Icons.schedule_rounded,
        size: 18,
        color: AppColors.textMuted,
      );
    }

    return Row(
      children: [
        Expanded(
          child: Semantics(
            button: interactive,
            checked: interactive ? isDone : null,
            label: '$label, $pages, $surah',
            excludeSemantics: true,
            child: InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 54),
                child: Padding(
                  padding: EdgeInsetsDirectional.fromSTEB(
                    horizontalPadding,
                    8,
                    8,
                    8,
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
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (onPeek != null)
          PeekChip(pages, onTap: onPeek!, strong: isNext, color: chipColor)
        else
          Text(
            pages,
            style: theme.textTheme.bodySmall?.copyWith(
              color: isDone ? AppColors.textMuted : AppColors.bodyGray,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        SizedBox(width: horizontalPadding),
      ],
    );
  }
}

/// "p. 382–391" as a small soft button: shows where the reading starts and
/// ends in the mushaf.
class PeekChip extends StatelessWidget {
  const PeekChip(
    this.pages, {
    super.key,
    required this.onTap,
    this.strong = false,
    this.color,
  });

  final String pages;
  final VoidCallback onTap;
  final bool strong;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ink = strong ? AppColors.dustyGreenDark : AppColors.bodyGray;
    return Semantics(
      button: true,
      label: '$pages, ${LocaleKeys.a11y.peek.tr()}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        // Taller to the finger than it looks.
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Container(
            padding: const EdgeInsetsDirectional.fromSTEB(11, 6, 9, 6),
            decoration: BoxDecoration(
              color:
                  color ??
                  (strong ? AppColors.secondaryNeutral : AppColors.softMark),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  pages,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.3,
                    color: ink,
                    fontWeight: strong ? FontWeight.w700 : FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 5),
                Icon(Icons.visibility_outlined, size: 15, color: ink),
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
String _surahSpan(ReadingSitting part, bool isAr) =>
    surahSpan(part.startSurah, QuranData.surahAtPage(part.endPage), isAr);

String surahSpan(SurahInfo first, SurahInfo last, bool isAr) {
  if (last.number == first.number) return first.name(isAr);
  return isAr
      ? '${first.name(true)} ← ${last.name(true)}'
      : '${first.name(false)} → ${last.name(false)}';
}
