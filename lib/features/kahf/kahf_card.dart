import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/khatmah_plan.dart';
import '../../core/localization/locale_keys.g.dart';
import '../../core/services/haptics.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/reading_format.dart';
import '../challenge/domain/entities/day_portion.dart';
import '../challenge/presentation/widgets/reading_plan.dart';
import '../mushaf/presentation/mushaf_reader_page.dart';
import '../mushaf/presentation/portion_peek.dart';
import '../mushaf/presentation/read_in_mushaf_tile.dart';
import 'kahf_friday.dart';

/// Whether Al-Kahf is wanted today, and where.
enum KahfToday {
  no,

  /// Inside the khatmah's portion for today.
  inPortion,

  /// As a reading of its own.
  own;

  static KahfToday of(WidgetRef ref, {DayPortion? today}) {
    final now = ref.watch(clockProvider)();
    if (!ref.watch(kahfFridayProvider.select((k) => k.isOn(now)))) return no;
    return today != null && today.pageRange.contains(KhatmahPlan.kahf) ? inPortion : own;
  }
}

/// Friday's Al-Kahf at the top of Today: open in the mushaf from its first
/// ayah (or where it was left), looked at, or ticked. Once read, only its
/// tick stays.
class KahfCard extends ConsumerWidget {
  const KahfCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(kahfFridayProvider);
    final notifier = ref.read(kahfFridayProvider.notifier);
    final kahf = notifier.portion;
    final done = kahf.isCompleted || kahf.pagesLeft == 0;
    final started = !done && kahf.pagesReadHere > 0;
    void read() => MushafReaderPage.open(context, dayNumber: KahfFriday.dayNumber);

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      decoration: BoxDecoration(
        color: AppColors.paper,
        borderRadius: BorderRadius.circular(AppColors.cardRadius),
        border: Border.all(color: AppColors.secondaryNeutral),
      ),
      // So that a touch shows on the row, over the card's color.
      child: Material(
        type: MaterialType.transparency,
        child: AnimatedSize(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Column(
            children: [
              ReadingRow(
                key: const ValueKey('kahf_sitting'),
                label: LocaleKeys.kahf.surah.tr(),
                surah: started
                    ? LocaleKeys.mushaf.pages_left.tr(args: [ReadingFormat.pages(kahf.pagesLeft)])
                    : LocaleKeys.kahf.friday.tr(),
                pages: pageSpan(kahf.startPage, kahf.endPage),
                isDone: done,
                isNext: !done,
                onTap: () {
                  if (!done) Haptics.tap().ignore();
                  notifier.setRead(!done);
                },
                onPeek: () => PortionPeek.show(
                  context,
                  reading: PeekReading.day(kahf, title: LocaleKeys.kahf.surah.tr()),
                  onRead: read,
                ),
              ),
              if (!done)
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 12),
                  child: ReadInMushafTile(key: const ValueKey('kahf_read'), portion: kahf, onTap: read),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
