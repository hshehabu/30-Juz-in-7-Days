import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/khatmah_plan.dart';
import '../../../../core/localization/app_language.dart';
import '../../../../core/localization/locale_keys.g.dart';
import '../../../../core/widgets/app_confirmation_sheet.dart';
import '../../../../core/widgets/countdown_undo_toast.dart';
import '../../../mushaf/data/mushaf.dart';
import '../../../mushaf/presentation/mushaf_reader_page.dart';
import '../../../mushaf/presentation/portion_peek.dart';
import '../../../mushaf/presentation/read_in_mushaf_tile.dart';
import '../../../scan/presentation/scan_page.dart';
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
  static Future<void> markCompleted(BuildContext context, WidgetRef ref, int dayNumber) async {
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

  /// "Mark where I stopped": the mushaf opens where that likely is, and a
  /// tap on the ayah to continue from marks it, with undo. With [scan] the
  /// camera finds the page of a paper mushaf first; closing it ends there.
  static Future<void> markStop(
    BuildContext context,
    WidgetRef ref,
    DayPortion portion, {
    BuildContext? sheetContext,
    bool scan = false,
  }) async {
    int? page;
    if (scan) {
      page = await ScanPage.open(context, within: PageRange(portion.startPage, portion.endPage));
      if (page == null || !context.mounted) return;
    }
    DayPortion? before;
    await MushafReaderPage.open(
      context,
      dayNumber: portion.dayNumber,
      marking: true,
      page: page,
      onMarked: (day) => before ??= day,
      onFinish: () {
        before = null;
        if (sheetContext != null && sheetContext.mounted) Navigator.of(sheetContext).pop();
        if (context.mounted) markCompleted(context, ref, portion.dayNumber);
      },
    );
    final was = before;
    if (was == null || !context.mounted) return;
    final label = _continueFrom(context, ref, dayOf(ref, portion.dayNumber));
    if (label == null) return;
    CountdownUndoToast.show(
      context,
      message: label,
      undoLabel: LocaleKeys.confirmation.undo_action.tr(),
      onUndo: () => ref.read(challengeStateProvider.notifier).restoreDay(was),
    );
  }

  /// "Continue from An-Naml 5".
  static String? _continueFrom(BuildContext context, WidgetRef ref, DayPortion? portion) {
    final mushaf = ref.read(mushafProvider).value;
    if (portion == null || mushaf == null) return null;
    final place = readingPlaceName(mushaf, portion, isAr: AppLanguage.isArabic(context));
    return place == null ? null : LocaleKeys.home.bookmark_ayah.tr(args: [place]);
  }

  /// Whether a paper mushaf can be scanned: the phone can, and it is wanted.
  static bool canScan(WidgetRef ref) {
    if (!ScanPage.isSupported) return false;
    try {
      return ref.read(storageServiceProvider).isScanEnabled;
    } catch (_) {
      return false; // No storage (tests).
    }
  }

  /// A day of the khatmah as it is now.
  static DayPortion? dayOf(WidgetRef ref, int dayNumber) {
    for (final p in ref.read(challengeStateProvider).challenge?.portions ?? const <DayPortion>[]) {
      if (p.dayNumber == dayNumber) return p;
    }
    return null;
  }

  /// Opens a day in the mushaf, where reading continues or at [page].
  static Future<void> read(BuildContext context, WidgetRef ref, int dayNumber, {int? page}) => MushafReaderPage.open(
    context,
    dayNumber: dayNumber,
    page: page,
    onFinish: () => markCompleted(context, ref, dayNumber),
  );

  /// A quick look at where a sitting ([part]), or the whole day, starts and
  /// ends in the mushaf.
  static Future<void> peek(BuildContext context, WidgetRef ref, DayPortion portion, {int? part}) {
    final reading = part == null ? PeekReading.day(portion) : PeekReading.sitting(portion, part);
    return PortionPeek.show(
      context,
      reading: reading,
      onRead: () => read(context, ref, portion.dayNumber, page: reading.from),
    );
  }

  /// Asks for confirmation, then undoes a completed portion.
  static Future<void> confirmUndo(BuildContext context, WidgetRef ref, int dayNumber) async {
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
    final coveredByBookmark = !portion.readParts.contains(partIndex) && portion.readPartIndexes.contains(partIndex);

    if (coveredByBookmark) {
      // Unticking a part the bookmark covers moves the bookmark back to just
      // before that part.
      final back = part.startPage - 1;
      await notifier.setBookmark(dayNumber, back >= portion.startPage ? back : null);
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
    final displayDay = challenge.isActive ? day : (challenge.isUpcoming ? 0 : challenge.totalDays + 1);
    final canTrack = editable && challenge.canMarkCompleted(portion);
    final planOn = ref.read(challengeStateProvider).isReadingPlanOn;

    return DayDetailSheet.show(
      totalDays: challenge.totalDays,
      open: editable,
      context,
      portion: portion,
      portionDate: challenge.dateForDay(portion.dayNumber),
      currentDayNumber: displayDay,
      canMarkToday: editable && challenge.canMarkCompleted(portion),
      allowLateCheckIn: editable && challenge.canLateCheckIn(portion),
      allowUndo: editable && portion.isCompleted && (day <= challenge.totalDays || challenge.isOpen),
      rescheduledToDay: challenge.rescheduledToDay(portion),
      // When tracking, the progress + bookmark block shows even with the
      // reading plan turned off.
      showReadingPlan: planOn || canTrack,
      readingPlan: canTrack
          ? Consumer(
              builder: (sheetContext, sheetRef, _) {
                // Rebuild with live progress as parts are ticked or the
                // bookmark moves in the sheet.
                final planVisible = sheetRef.watch(challengeStateProvider).isReadingPlanOn;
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
                      onBookmark: () => markStop(context, ref, live, sheetContext: sheetContext),
                      onScan: canScan(ref)
                          ? () => markStop(context, ref, live, sheetContext: sheetContext, scan: true)
                          : null,
                    ),
                    if (planVisible) ...[
                      const SizedBox(height: 16),
                      ReadingPlan(
                        portion: live,
                        onToggle: (index) =>
                            toggleReadingPart(context, ref, portion.dayNumber, index, sheetContext: sheetContext),
                        onCustomize: () => ReadingPlanPicker.showForDay(sheetContext, ref, live),
                        onPeek: (index) => peek(context, ref, live, part: index),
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
