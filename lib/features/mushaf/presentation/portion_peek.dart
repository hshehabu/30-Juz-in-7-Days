import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/quran_data.dart';
import '../../../core/localization/app_language.dart';
import '../../../core/localization/locale_keys.g.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/reading_format.dart';
import '../../challenge/domain/entities/day_portion.dart';
import '../../challenge/presentation/widgets/reading_plan.dart';
import '../data/mushaf.dart';
import 'mushaf_page_view.dart';

/// A reading to look at: from the top of a page, or an ayah on it, to the end
/// of another.
@immutable
class PeekReading {
  const PeekReading({required this.title, required this.from, required this.to, this.fromAyah});

  final String title;
  final int from;
  final int to;

  /// The ayah it starts at, when that is not the first of page [from].
  final int? fromAyah;

  /// What is left of pages [first]–[last] of [day]; all of it once read.
  factory PeekReading.of(DayPortion day, {required String title, required int first, required int last}) {
    final stop = day.validStop == null ? null : day.stopPage;
    final next = day.continueFromPage ?? first;
    final from = next >= first && next <= last ? next : first;
    return PeekReading(title: title, from: from, to: last, fromAyah: stop == from ? day.validStop : null);
  }

  static PeekReading day(DayPortion day, {String? title}) => PeekReading.of(
    day,
    title: title ?? LocaleKeys.common.day_number.tr(args: ['${day.dayNumber}']),
    first: day.startPage,
    last: day.endPage,
  );

  static List<PeekReading> sittings(DayPortion day) => [
    for (final part in day.parts)
      PeekReading.of(
        day,
        title: ReadingPlan.labelFor(part.index, day.parts.length),
        first: part.startPage,
        last: part.endPage,
      ),
  ];
}

/// A quick look at where a reading starts and ends, in the lines of the
/// mushaf itself: to know the place before reading from a paper one. A swipe
/// goes to the next sitting.
class PortionPeek extends ConsumerStatefulWidget {
  const PortionPeek({super.key, required this.readings, this.index = 0, this.onRead});

  final List<PeekReading> readings;
  final int index;

  /// Opens the mushaf at the start of a reading.
  final ValueChanged<PeekReading>? onRead;

  static Future<void> show(
    BuildContext context, {
    required List<PeekReading> readings,
    int index = 0,
    ValueChanged<PeekReading>? onRead,
  }) => showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: AppColors.isDark ? 0.55 : 0.28),
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (_, _, _) => PortionPeek(readings: readings, index: index, onRead: onRead),
    transitionBuilder: (_, animation, _, child) {
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeIn);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(scale: Tween(begin: 0.95, end: 1.0).animate(curved), child: child),
      );
    },
  );

  @override
  ConsumerState<PortionPeek> createState() => _PortionPeekState();
}

class _PortionPeekState extends ConsumerState<PortionPeek> {
  late final _pages = PageController(initialPage: widget.index);
  late int _index = widget.index;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mushaf = ref.watch(mushafProvider).value;
    if (mushaf != null) MushafPageView.measure(mushaf);
    final readings = widget.readings;
    final onRead = widget.onRead;
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Material(
              color: MushafColors.paper,
              borderRadius: BorderRadius.circular(26),
              clipBehavior: Clip.antiAlias,
              // Room for the lines even at the phone's largest font.
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Stack(
                        children: [
                          // As tall as a reading is; the swipe is on top.
                          Visibility(
                            visible: false,
                            maintainState: true,
                            maintainAnimation: true,
                            maintainSize: true,
                            child: _Reading(readings[_index], mushaf: mushaf),
                          ),
                          Positioned.fill(
                            child: PageView.builder(
                              controller: _pages,
                              itemCount: readings.length,
                              onPageChanged: (i) => setState(() => _index = i),
                              itemBuilder: (_, i) => _Reading(readings[i], mushaf: mushaf),
                            ),
                          ),
                          PositionedDirectional(
                            top: 8,
                            end: 8,
                            child: IconButton(
                              key: const ValueKey('peek_close'),
                              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                              onPressed: () => Navigator.of(context).pop(),
                              icon: Icon(Icons.close_rounded, size: 21, color: AppColors.textMuted),
                            ),
                          ),
                        ],
                      ),
                      if (readings.length > 1) _Dots(count: readings.length, index: _index),
                      if (onRead != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
                          child: TextButton.icon(
                            key: const ValueKey('peek_read'),
                            style: TextButton.styleFrom(
                              minimumSize: const Size.fromHeight(46),
                              backgroundColor: AppColors.softMark,
                              foregroundColor: AppColors.dustyGreenDark,
                              shape: const StadiumBorder(),
                            ),
                            onPressed: () {
                              Navigator.of(context).pop();
                              onRead(readings[_index]);
                            },
                            icon: const Icon(Icons.menu_book_rounded, size: 18),
                            label: Text(LocaleKeys.mushaf.read.tr()),
                          ),
                        )
                      else
                        const SizedBox(height: 18),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Reading extends StatelessWidget {
  const _Reading(this.reading, {required this.mushaf});

  final PeekReading reading;
  final Mushaf? mushaf;

  static const _lines = 3;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isAr = AppLanguage.isArabic(context);
    final mushaf = this.mushaf;
    var from = reading.from;
    var line = 0;
    int? first, last;
    if (mushaf != null) {
      // The ayah after the one stopped at.
      final next = reading.fromAyah == null ? null : mushaf.ayahAfter(from, reading.fromAyah!);
      first = next ?? mushaf.ayahsOn(from).first;
      last = mushaf.ayahsOn(reading.to).last;
      if (next != null) {
        line = mushaf.page(from).lines.indexWhere((l) => l.words.any((w) => w.ayah == next));
      }
    }

    String place(int? ayah, int page) => [
      if (ayah != null) '${QuranData.surah(ayah ~/ 1000).name(isAr)} ${ayah % 1000}',
      LocaleKeys.common.page_number.tr(args: ['$page']),
    ].join(' · ');

    Widget edge(String word, String place, {required bool start, required Widget lines}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(word, style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textMuted)),
        Text(
          place,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700, color: AppColors.dustyGreenDark),
        ),
        const SizedBox(height: 4),
        // The reading goes on past the lines shown.
        ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (box) => LinearGradient(
            begin: start ? Alignment.topCenter : Alignment.bottomCenter,
            end: start ? Alignment.bottomCenter : Alignment.topCenter,
            colors: const [Colors.black, Colors.black, Colors.transparent],
            stops: const [0, 0.55, 1],
          ).createShader(box),
          child: lines,
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  reading.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                Text(
                  ReadingFormat.pagesAndTime(
                    reading.to - reading.from + 1,
                    QuranData.estimatedMinutes(reading.to - reading.from + 1),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          edge(
            LocaleKeys.common.from.tr(),
            place(first, from),
            start: true,
            lines: mushaf == null
                ? const SizedBox(height: 120)
                : MushafLines(mushaf: mushaf, pageNumber: from, from: line, count: _lines),
          ),
          const SizedBox(height: 10),
          edge(
            LocaleKeys.common.to.tr(),
            place(last, reading.to),
            start: false,
            lines: mushaf == null
                ? const SizedBox(height: 120)
                : MushafLines(mushaf: mushaf, pageNumber: reading.to, count: _lines, stop: last),
          ),
        ],
      ),
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.index});

  final int count;
  final int index;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            width: i == index ? 16 : 6,
            height: 6,
            decoration: BoxDecoration(
              color: i == index ? AppColors.dustyGreen : AppColors.mistGray,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
      ],
    ),
  );
}
