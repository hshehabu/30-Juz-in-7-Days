import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/quran_data.dart';
import '../../../../core/localization/app_language.dart';
import '../../../../core/localization/locale_keys.g.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/app_confirmation_sheet.dart';
import '../../../../core/widgets/countdown_undo_toast.dart';
import '../../domain/entities/challenge.dart';
import '../../domain/entities/day_portion.dart';
import '../notifiers/challenge_providers.dart';
import 'day_detail_sheet.dart';
import 'portion_card.dart';
import 'reading_plan.dart';
import 'reading_plan_picker.dart';

/// Shared portion interactions (complete, undo, details, reading plan) so the
/// Today and Journey screens behave identically.
class PortionActions {
  PortionActions._();

  /// Marks a portion complete immediately, with a countdown undo toast as the
  /// safety net (no extra confirmation step).
  static Future<void> markCompleted(
    BuildContext context,
    WidgetRef ref,
    int dayNumber,
  ) async {
    final notifier = ref.read(challengeStateProvider.notifier);
    await notifier.markDayCompleted(dayNumber);
    if (!context.mounted) return;
    CountdownUndoToast.show(
      context,
      message:
          '${LocaleKeys.common.alhamdulillah.tr()} • ${LocaleKeys.common.day_number.tr(args: [dayNumber.toString()])} ${LocaleKeys.common.completed.tr()}',
      undoLabel: LocaleKeys.confirmation.undo_action.tr(),
      onUndo: () => notifier.undoDayCompletion(dayNumber),
    );
  }

  /// "I stopped at page…": pick the last page read inside the day. Choosing
  /// the day's last page completes it (with undo).
  static Future<void> pickBookmark(
    BuildContext context,
    WidgetRef ref,
    DayPortion portion, {
    BuildContext? sheetContext,
  }) async {
    final first = portion.startPage;
    final last = portion.endPage;
    var page = (portion.validBookmark ??
            (portion.continueFromPage ?? first + 1) - 1)
        .clamp(first, last);

    final result = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: AppColors.paper,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(8)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setLocal) {
          final theme = Theme.of(sheetContext);
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    LocaleKeys.home.bookmark_title.tr(),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppColors.signalBlack,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    LocaleKeys.home.bookmark_desc
                        .tr(args: [first.toString(), last.toString()]),
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: AppColors.textMuted),
                  ),
                  const SizedBox(height: 18),
                  Center(
                    child: Text(
                      LocaleKeys.home.bookmark_page.tr(args: [page.toString()]),
                      key: const ValueKey('bookmark_page_label'),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.dustyGreenDark,
                      ),
                    ),
                  ),
                  Center(
                    child: Text(
                      QuranData.surahAtPage(page)
                          .name(AppLanguage.isArabic(sheetContext)),
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: AppColors.textMuted),
                    ),
                  ),
                  Row(
                    children: [
                      IconButton(
                        onPressed: page > first
                            ? () => setLocal(() => page--)
                            : null,
                        icon: const Icon(Icons.remove_rounded),
                      ),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(sheetContext).copyWith(
                            activeTrackColor: AppColors.ink,
                            inactiveTrackColor: AppColors.secondaryNeutral,
                            thumbColor: AppColors.ink,
                            overlayColor:
                                AppColors.ink.withValues(alpha: 0.12),
                            trackHeight: 4,
                            showValueIndicator: ShowValueIndicator.never,
                            tickMarkShape: SliderTickMarkShape.noTickMark,
                          ),
                          child: Slider(
                          key: const ValueKey('bookmark_slider'),
                          value: page.toDouble(),
                          min: first.toDouble(),
                          max: last.toDouble(),
                          divisions: last > first ? last - first : null,
                          onChanged: last > first
                              ? (v) => setLocal(() => page = v.round())
                              : null,
                        ),
                        ),
                      ),
                      IconButton(
                        onPressed: page < last
                            ? () => setLocal(() => page++)
                            : null,
                        icon: const Icon(Icons.add_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (portion.validBookmark != null)
                        TextButton(
                          key: const ValueKey('bookmark_clear'),
                          onPressed: () => Navigator.of(sheetContext).pop(-1),
                          child: Text(LocaleKeys.home.bookmark_clear.tr()),
                        ),
                      const Spacer(),
                      ElevatedButton(
                        key: const ValueKey('bookmark_save'),
                        onPressed: () => Navigator.of(sheetContext).pop(page),
                        child: Text(LocaleKeys.common.save.tr()),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (result == null || !context.mounted) return;
    if (result == -1) {
      await ref
          .read(challengeStateProvider.notifier)
          .setBookmark(portion.dayNumber, null);
    } else if (result >= last) {
      if (sheetContext != null && sheetContext.mounted) {
        Navigator.of(sheetContext).pop();
      }
      if (context.mounted) await markCompleted(context, ref, portion.dayNumber);
    } else {
      await ref
          .read(challengeStateProvider.notifier)
          .setBookmark(portion.dayNumber, result);
    }
  }

  /// Asks for confirmation, then undoes a completed portion.
  static Future<void> confirmUndo(
    BuildContext context,
    WidgetRef ref,
    int dayNumber,
  ) async {
    final confirmed = await AppConfirmationSheet.show(
      context,
      title: LocaleKeys.confirmation.undo_title.tr(),
      message: LocaleKeys.confirmation.undo_desc.tr(),
      confirmLabel: LocaleKeys.confirmation.undo_confirm.tr(),
      cancelLabel: LocaleKeys.common.cancel.tr(),
      isDestructive: true,
      icon: Icons.undo_rounded,
    );
    if (confirmed && context.mounted) {
      await ref.read(challengeStateProvider.notifier).undoDayCompletion(dayNumber);
    }
  }

  /// Ticks / unticks one part of a day's reading plan. Ticking the last part
  /// completes the day (with undo), so finishing needs no extra step.
  /// [sheetContext] is closed first when the toggle happens inside a sheet.
  static Future<void> toggleReadingPart(
    BuildContext context,
    WidgetRef ref,
    int dayNumber,
    int partIndex, {
    BuildContext? sheetContext,
  }) async {
    final challenge = ref.read(challengeStateProvider).challenge;
    if (challenge == null) return;
    DayPortion? portion;
    for (final p in challenge.portions) {
      if (p.dayNumber == dayNumber) portion = p;
    }
    if (portion == null || portion.isCompleted) return;

    final notifier = ref.read(challengeStateProvider.notifier);
    final part = portion.parts[partIndex];
    final coveredByBookmark = !portion.readParts.contains(partIndex) &&
        portion.readPartIndexes.contains(partIndex);

    if (coveredByBookmark) {
      // Unticking a part the bookmark covers moves the bookmark back to just
      // before that part.
      final back = part.startPage - 1;
      await notifier.setBookmark(
          dayNumber, back >= portion.startPage ? back : null);
      return;
    }

    final next = portion.readParts.toSet();
    if (!next.remove(partIndex)) next.add(partIndex);

    final updated = portion.copyWith(readParts: next.toList());
    final allRead = updated.readPartIndexes.length >= portion.parts.length;
    if (allRead && challenge.canMarkCompleted(portion)) {
      // Finishing tick: complete the day in one step (no in-between "all
      // read" state). The last tick isn't stored, so undo returns to the
      // parts read before it.
      if (sheetContext != null && sheetContext.mounted) {
        Navigator.of(sheetContext).pop();
      }
      if (context.mounted) await markCompleted(context, ref, dayNumber);
      return;
    }
    await notifier.setReadParts(dayNumber, next.toList()..sort());
  }

  /// Opens the day detail sheet. Editing is only offered for the active
  /// challenge; archived cycles are read-only.
  static Future<void> showDetail(
    BuildContext context,
    WidgetRef ref, {
    required Challenge challenge,
    required DayPortion portion,
  }) {
    final active = ref.read(challengeStateProvider).challenge;
    final editable = active != null && active.id == challenge.id;
    final day = challenge.currentDayNumber;
    final displayDay = challenge.isActive
        ? day
        : (challenge.isUpcoming ? 0 : 99);
    final canTrack = editable && challenge.canMarkCompleted(portion);
    final planOn = ref.read(challengeStateProvider).isReadingPlanOn;

    return DayDetailSheet.show(
      totalDays: challenge.totalDays,
      context,
      portion: portion,
      portionDate: challenge.dateForDay(portion.dayNumber),
      currentDayNumber: displayDay,
      canMarkToday: editable && challenge.canMarkCompleted(portion),
      allowLateCheckIn: editable && challenge.canLateCheckIn(portion),
      allowUndo: editable && portion.isCompleted && day <= challenge.totalDays,
      rescheduledToDay: challenge.rescheduledToDay(portion),
      // When tracking, the progress + bookmark block shows even with the
      // reading plan turned off.
      showReadingPlan: planOn || canTrack,
      readingPlan: canTrack
          ? Consumer(
              builder: (sheetContext, sheetRef, _) {
                // Rebuild with live progress as parts are ticked or the
                // bookmark moves in the sheet.
                final planVisible =
                    sheetRef.watch(challengeStateProvider).isReadingPlanOn;
                var live = portion;
                final current = sheetRef.watch(challengeStateProvider).challenge;
                for (final p in current?.portions ?? const <DayPortion>[]) {
                  if (p.dayNumber == portion.dayNumber) live = p;
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PortionProgress(
                      portion: live,
                      onBookmark: () => pickBookmark(context, ref, live,
                          sheetContext: sheetContext),
                    ),
                    if (planVisible) ...[
                      const SizedBox(height: 16),
                      ReadingPlan(
                        portion: live,
                        onToggle: (index) => toggleReadingPart(
                          context,
                          ref,
                          portion.dayNumber,
                          index,
                          sheetContext: sheetContext,
                        ),
                        onCustomize: () => ReadingPlanPicker.showForDay(
                            sheetContext, ref, live),
                      ),
                    ],
                  ],
                );
              },
            )
          : null,
      onToggleCompletion: () {
        if (portion.isCompleted) {
          confirmUndo(context, ref, portion.dayNumber);
        } else {
          markCompleted(context, ref, portion.dayNumber);
        }
      },
    );
  }
}
