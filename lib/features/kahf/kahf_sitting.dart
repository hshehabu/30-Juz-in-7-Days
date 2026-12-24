import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/khatmah_plan.dart';
import '../../core/localization/locale_keys.g.dart';
import '../../core/services/haptics.dart';
import '../../core/utils/reading_format.dart';
import '../challenge/domain/entities/day_portion.dart';
import '../challenge/presentation/widgets/reading_plan.dart';
import '../mushaf/presentation/mushaf_reader_page.dart';
import '../mushaf/presentation/portion_peek.dart';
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

/// Friday's Al-Kahf among the day's sittings: ticked, looked at and read in
/// the mushaf like any of them.
class KahfSitting extends ConsumerWidget {
  const KahfSitting({super.key, this.horizontalPadding = 0});

  final double horizontalPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(kahfFridayProvider);
    final notifier = ref.read(kahfFridayProvider.notifier);
    final kahf = notifier.portion;
    final done = kahf.isCompleted || kahf.pagesLeft == 0;
    final started = !done && kahf.pagesReadHere > 0;
    return ReadingRow(
      key: const ValueKey('kahf_sitting'),
      label: LocaleKeys.kahf.surah.tr(),
      surah: started
          ? LocaleKeys.mushaf.pages_left.tr(args: [ReadingFormat.pages(kahf.pagesLeft)])
          : LocaleKeys.kahf.friday.tr(),
      pages: pageSpan(kahf.startPage, kahf.endPage),
      isDone: done,
      isNext: !done,
      horizontalPadding: horizontalPadding,
      onTap: () {
        if (!done) Haptics.tap().ignore();
        notifier.setRead(!done);
      },
      onPeek: () => PortionPeek.show(
        context,
        readings: [PeekReading.day(kahf, title: LocaleKeys.kahf.surah.tr())],
        onRead: (_) => MushafReaderPage.open(context, dayNumber: KahfFriday.dayNumber),
      ),
    );
  }
}
