import 'dart:math' as math;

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
  const PeekReading({required this.title, required this.from, required this.to, this.stopAyah, this.startAyah});

  final String title;
  final int from;
  final int to;

  /// The ayah stopped at on page [from], when reading goes on after it.
  final int? stopAyah;

  /// Where the reading starts, when that is not the first ayah of [from].
  final int? startAyah;

  /// What is left of pages [first]–[last] of [day]; all of it once read.
  factory PeekReading.of(DayPortion day, {required String title, required int first, required int last}) {
    final stop = day.validStop == null ? null : day.stopPage;
    final next = day.continueFromPage ?? first;
    final from = next >= first && next <= last ? next : first;
    return PeekReading(
      title: title,
      from: from,
      to: last,
      stopAyah: stop == from ? day.validStop : null,
      startAyah: from == day.startPage ? day.startAyah : null,
    );
  }

  factory PeekReading.day(DayPortion day, {String? title}) => PeekReading.of(
    day,
    title: title ?? LocaleKeys.common.day_number.tr(args: ['${day.dayNumber}']),
    first: day.startPage,
    last: day.endPage,
  );

  /// The sitting [index] of [day].
  factory PeekReading.sitting(DayPortion day, int index) => PeekReading.of(
    day,
    title: ReadingPlan.labelFor(index, day.parts.length),
    first: day.parts[index].startPage,
    last: day.parts[index].endPage,
  );

  /// The exact first and last ayah to read.
  (int, int) ayahs(Mushaf mushaf) {
    final next = stopAyah == null ? null : mushaf.ayahAfter(from, stopAyah!);
    final top = mushaf.ayahsOn(from).first;
    return (math.max(next ?? top, startAyah ?? top), mushaf.ayahsOn(to).last);
  }
}

/// A quick look at where a reading starts and ends: the two pages of the
/// mushaf whole, with what is not part of it paler. To know the place before
/// reading from a paper one.
class PortionPeek extends ConsumerStatefulWidget {
  const PortionPeek({super.key, required this.reading, this.onRead});

  final PeekReading reading;

  /// Opens the mushaf where the reading starts.
  final VoidCallback? onRead;

  static Future<void> show(BuildContext context, {required PeekReading reading, VoidCallback? onRead}) =>
      showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
        barrierColor: Colors.black.withValues(alpha: AppColors.isDark ? 0.55 : 0.28),
        transitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (_, _, _) => PortionPeek(reading: reading, onRead: onRead),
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
  /// The other page shows at the side, so it is plainly one swipe away.
  final _pages = PageController(viewportFraction: 0.88);
  int _index = 0;

  /// A page's height for a width of 1, with its lines comfortably apart.
  static const _tall = 1.72;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _show(int index) =>
      _pages.animateToPage(index, duration: const Duration(milliseconds: 360), curve: Curves.easeOutCubic);

  @override
  Widget build(BuildContext context) {
    final mushaf = ref.watch(mushafProvider).value;
    if (mushaf != null) MushafPageView.measure(mushaf);
    final reading = widget.reading;
    final span = mushaf == null ? null : reading.ayahs(mushaf);
    final numbers = {reading.from, reading.to}.toList();
    final size = MediaQuery.sizeOf(context);
    final wide = size.width > size.height;

    Widget page(int number) => DecoratedBox(
      key: ValueKey('peek_page_$number'),
      decoration: BoxDecoration(
        color: MushafColors.paper,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: MushafColors.edge),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
        child: mushaf == null
            ? const SizedBox.expand()
            : IgnorePointer(
                child: MushafPageView(
                  mushaf: mushaf,
                  pageNumber: number,
                  span: span,
                  // Where to start, when it is not simply the top of the page.
                  highlight: number == reading.from && span!.$1 != mushaf.ayahsOn(number).first ? span.$1 : null,
                  stop: number == reading.to ? span!.$2 : null,
                ),
              ),
      ),
    );

    Widget end(int index) => _End(
      key: ValueKey('peek_end_$index'),
      word: index == 0 ? LocaleKeys.common.from.tr() : LocaleKeys.common.to.tr(),
      ayah: index == 0 ? span?.$1 : span?.$2,
      page: index == 0 ? reading.from : reading.to,
      // Side by side, both pages are in view.
      selected: numbers.length > 1 && !wide && _index == index,
      onTap: numbers.length > 1 && !wide ? () => _show(index) : null,
    );

    final title = _Title(reading, onClose: () => Navigator.of(context).pop());
    final onRead = widget.onRead;
    final read = onRead == null
        ? null
        : TextButton.icon(
            key: const ValueKey('peek_read'),
            style: TextButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              backgroundColor: AppColors.softMark,
              foregroundColor: AppColors.dustyGreenDark,
              shape: const StadiumBorder(),
            ),
            onPressed: () {
              Navigator.of(context).pop();
              onRead();
            },
            icon: const Icon(Icons.menu_book_rounded, size: 18),
            label: Text(LocaleKeys.mushaf.read.tr()),
          );

    final Widget content;
    if (wide) {
      // Like an open mushaf, the first page on the right.
      content = Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 5,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [title, const SizedBox(height: 6), end(0), end(1), const SizedBox(height: 10), ?read],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 9,
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final number in numbers)
                      Flexible(
                        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: page(number)),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    } else {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(padding: const EdgeInsetsDirectional.fromSTEB(20, 10, 8, 0), child: title),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
            child: Row(
              // Each over its own page: in the mushaf the later one is on the
              // left, also when the app is in English.
              textDirection: TextDirection.rtl,
              children: [
                Expanded(child: end(0)),
                const SizedBox(width: 6),
                Expanded(child: end(1)),
              ],
            ),
          ),
          Flexible(
            child: LayoutBuilder(
              builder: (context, box) => SizedBox(
                height: math.min(box.maxHeight, box.maxWidth * _pages.viewportFraction * _tall),
                // Right to left, as the mushaf is.
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: PageView(
                    controller: _pages,
                    onPageChanged: (i) => setState(() => _index = i),
                    children: [
                      for (final number in numbers)
                        Padding(padding: const EdgeInsets.symmetric(horizontal: 5), child: page(number)),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (read != null) Padding(padding: const EdgeInsets.fromLTRB(18, 12, 18, 16), child: read)
          else const SizedBox(height: 16),
        ],
      );
    }

    return SafeArea(
      minimum: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: wide ? 860 : 480),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Material(
              color: MushafColors.paper,
              borderRadius: BorderRadius.circular(26),
              clipBehavior: Clip.antiAlias,
              // Room for the pages even at the phone's largest font.
              child: MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: content),
            ),
          ),
        ),
      ),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.reading, {required this.onClose});

  final PeekReading reading;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pages = reading.to - reading.from + 1;
    return Row(
      children: [
        Expanded(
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
                ReadingFormat.pagesAndTime(pages, QuranData.estimatedMinutes(pages)),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
              ),
            ],
          ),
        ),
        IconButton(
          key: const ValueKey('peek_close'),
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          onPressed: onClose,
          icon: Icon(Icons.close_rounded, size: 21, color: AppColors.textMuted),
        ),
      ],
    );
  }
}

/// One end of the reading: its ayah and page. A tap brings its page.
class _End extends StatelessWidget {
  const _End({
    super.key,
    required this.word,
    required this.ayah,
    required this.page,
    required this.selected,
    required this.onTap,
  });

  final String word;
  final int? ayah;
  final int page;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ayah = this.ayah;
    return Semantics(
      button: onTap != null,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? AppColors.softMark : AppColors.softMark.withValues(alpha: 0),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$word · ${LocaleKeys.common.page_number.tr(args: ['$page'])}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
              ),
              Text(
                ayah == null
                    ? ''
                    : '${QuranData.surah(AyahKey(ayah).surah).name(AppLanguage.isArabic(context))} ${AyahKey(ayah).ayah}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.dustyGreenDark,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
