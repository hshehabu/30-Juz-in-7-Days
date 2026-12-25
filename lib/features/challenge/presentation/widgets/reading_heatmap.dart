import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/localization/locale_keys.g.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/date_utils.dart';
import '../../../../core/utils/reading_format.dart';
import '../../domain/entities/reading_activity.dart';

enum HeatmapPeriod { week, month, quarter, year, all }

/// How much was read, as a calendar heatmap: a week, a month, a quarter, a
/// year, or everything by month. Arrows or a swipe move between periods; a
/// tap on a cell shows that day's pages.
class ReadingHeatmap extends StatefulWidget {
  final ReadingActivity activity;

  /// Today, injectable for tests.
  final DateTime? today;

  const ReadingHeatmap({super.key, required this.activity, this.today});

  @override
  State<ReadingHeatmap> createState() => _ReadingHeatmapState();
}

class _ReadingHeatmapState extends State<ReadingHeatmap> {
  HeatmapPeriod _period = HeatmapPeriod.month;
  late DateTime _anchor;
  DateTime? _selected;

  DateTime get _today => AppDateUtils.dateOnly(widget.today ?? DateTime.now());

  @override
  void initState() {
    super.initState();
    _anchor = _today;
  }


  int get _firstWeekday =>
      MaterialLocalizations.of(context).firstDayOfWeekIndex; // 0 = Sunday

  DateTime _weekStart(DateTime d) {
    final back = (d.weekday % 7 - _firstWeekday) % 7;
    return DateTime(d.year, d.month, d.day - back);
  }

  /// First and last day of the period holding [anchor].
  (DateTime, DateTime) _bounds(HeatmapPeriod period, DateTime anchor) {
    switch (period) {
      case HeatmapPeriod.week:
        final s = _weekStart(anchor);
        return (s, DateTime(s.year, s.month, s.day + 6));
      case HeatmapPeriod.month:
        return (
          DateTime(anchor.year, anchor.month, 1),
          DateTime(anchor.year, anchor.month + 1, 0),
        );
      case HeatmapPeriod.quarter:
        final m = (anchor.month - 1) ~/ 3 * 3 + 1;
        return (DateTime(anchor.year, m, 1), DateTime(anchor.year, m + 3, 0));
      case HeatmapPeriod.year:
        return (DateTime(anchor.year, 1, 1), DateTime(anchor.year, 12, 31));
      case HeatmapPeriod.all:
        final first = widget.activity.firstDay ?? _today;
        return (DateTime(first.year, 1, 1), DateTime(_today.year, 12, 31));
    }
  }

  DateTime _shifted(int dir) {
    final a = _anchor;
    return switch (_period) {
      HeatmapPeriod.week => DateTime(a.year, a.month, a.day + 7 * dir),
      HeatmapPeriod.month => DateTime(a.year, a.month + dir, 1),
      HeatmapPeriod.quarter => DateTime(a.year, a.month + 3 * dir, 1),
      HeatmapPeriod.year => DateTime(a.year + dir, 1, 1),
      HeatmapPeriod.all => a,
    };
  }

  bool get _canNext =>
      _period != HeatmapPeriod.all &&
      !_bounds(_period, _shifted(1)).$1.isAfter(_today);

  bool get _canPrev {
    if (_period == HeatmapPeriod.all) return false;
    final first = widget.activity.firstDay;
    if (first == null) return false;
    return !_bounds(_period, _shifted(-1)).$2.isBefore(first);
  }

  void _move(int dir) {
    if (dir > 0 ? !_canNext : !_canPrev) return;
    HapticFeedback.selectionClick();
    setState(() {
      _anchor = _shifted(dir);
      _selected = null;
    });
  }

  void _setPeriod(HeatmapPeriod p) {
    if (p == _period) return;
    HapticFeedback.selectionClick();
    setState(() {
      _period = p;
      // Keep looking at the same time: the selected day, or today.
      _anchor = _selected ?? _anchor;
      _selected = null;
    });
  }

  void _select(DateTime day) {
    HapticFeedback.selectionClick();
    setState(() => _selected = _selected == day ? null : day);
  }

  String get _locale => context.locale.languageCode;

  String _title(DateTime start, DateTime end) {
    switch (_period) {
      case HeatmapPeriod.week:
        return '${AppDateUtils.formatShortDate(start, _locale)} – '
            '${AppDateUtils.formatShortDate(end, _locale)}';
      case HeatmapPeriod.month:
        return DateFormat('MMM y', _locale).format(start);
      case HeatmapPeriod.quarter:
        return LocaleKeys.activity.quarter_label.tr(args: [
          ((start.month - 1) ~/ 3 + 1).toString(),
          start.year.toString(),
        ]);
      case HeatmapPeriod.year:
        return start.year.toString();
      case HeatmapPeriod.all:
        return start.year == end.year
            ? start.year.toString()
            : '${start.year} – ${end.year}';
    }
  }

  /// The selected cell, or the period, in one short line.
  String _footer(DateTime start, DateTime end) {
    final sel = _selected;
    if (sel != null) {
      if (_period == HeatmapPeriod.all) {
        final pages = widget.activity.pagesInMonth(sel.year, sel.month);
        return '${AppDateUtils.formatMonthYear(sel, _locale)} · '
            '${pages == 0 ? LocaleKeys.activity.no_reading.tr() : ReadingFormat.pages(pages)}';
      }
      final pages = widget.activity.pagesOn(sel);
      return '${AppDateUtils.formatWeekday(sel, _locale)} '
          '${AppDateUtils.formatShortDate(sel, _locale)} · '
          '${pages == 0 ? LocaleKeys.activity.no_reading.tr() : ReadingFormat.pages(pages)}';
    }
    final sum = widget.activity.between(start, end);
    if (sum.pages == 0) return LocaleKeys.activity.empty.tr();
    return LocaleKeys.activity.summary
        .tr(args: [ReadingFormat.pages(sum.pages), ReadingFormat.days(sum.days)]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (start, end) = _bounds(_period, _anchor);
    final rtl = Directionality.of(context) == TextDirection.rtl;

    final grid = switch (_period) {
      HeatmapPeriod.week => _weekGrid(start),
      HeatmapPeriod.month => _monthGrid(start, end),
      HeatmapPeriod.quarter => _quarterGrid(start, end),
      HeatmapPeriod.year => _yearGrid(start.year),
      HeatmapPeriod.all => _allGrid(start.year, end.year),
    };

    return Container(
      key: const Key('reading_heatmap'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 12),
      decoration: BoxDecoration(
        color: AppColors.controlSurface,
        borderRadius: BorderRadius.circular(AppColors.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // One strip: the periods, with the current one flanked by the
          // periods before and after it.
          _periodStrip(start, end),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragEnd: (d) {
              final v = d.primaryVelocity ?? 0;
              if (v.abs() < 200) return;
              // A swipe toward the start goes forward in time.
              final forward = rtl ? v > 0 : v < 0;
              _move(forward ? 1 : -1);
            },
            child: AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                // The outgoing grid keeps its own height and is clipped to
                // the incoming one while it fades.
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.topCenter,
                  clipBehavior: Clip.hardEdge,
                  children: [
                    for (final p in previous)
                      Positioned(top: 0, left: 0, right: 0, child: p),
                    ?current,
                  ],
                ),
                child: KeyedSubtree(
                  key: ValueKey('${_period.name}-$start'),
                  child: grid,
                ),
              ),
            ),
          ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
            children: [
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 150),
                  layoutBuilder: (current, previous) => Stack(
                    alignment: AlignmentDirectional.centerStart,
                    children: [...previous, ?current],
                  ),
                  child: Text(
                    _footer(start, end),
                    key: ValueKey(_footer(start, end)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 11.5,
                      color: _selected == null
                          ? AppColors.textMuted
                          : AppColors.signalBlack,
                      fontWeight:
                          _selected == null ? FontWeight.w500 : FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // Not const: rebuilds with the language.
              // ignore: prefer_const_constructors
              _Legend(),
            ],
          ),
          ),
        ],
      ),
    );
  }


  Widget _periodStrip(DateTime start, DateTime end) {
    final labels = {
      HeatmapPeriod.week: LocaleKeys.activity.week.tr(),
      HeatmapPeriod.month: LocaleKeys.activity.month.tr(),
      HeatmapPeriod.quarter: LocaleKeys.activity.quarter.tr(),
      HeatmapPeriod.year: LocaleKeys.activity.year.tr(),
      HeatmapPeriod.all: LocaleKeys.activity.all.tr(),
    };
    final chips = <Widget>[];
    for (final p in HeatmapPeriod.values) {
      if (p != _period) {
        chips.add(_StripChip(
          key: Key('heatmap_period_${p.name}'),
          label: labels[p]!,
          onTap: () => _setPeriod(p),
        ));
        continue;
      }
      if (p != HeatmapPeriod.all) {
        chips.add(_StripChip(
          key: const Key('heatmap_prev'),
          label: '',
          leading: Icons.chevron_left_rounded,
          tooltip: LocaleKeys.activity.previous.tr(),
          onTap: _canPrev ? () => _move(-1) : null,
          tonal: true,
        ));
      }
      chips.add(_StripChip(
        chipKey: Key('heatmap_period_${p.name}'),
        titleKey: const Key('heatmap_title'),
        label: _title(start, end),
        selected: true,
        onTap: () {},
      ));
      if (p != HeatmapPeriod.all) {
        chips.add(_StripChip(
          key: const Key('heatmap_next'),
          label: '',
          trailing: Icons.chevron_right_rounded,
          tooltip: LocaleKeys.activity.next.tr(),
          onTap: _canNext ? () => _move(1) : null,
          tonal: true,
        ));
      }
    }
    // Always whole: shrinks a little on narrow screens instead of being cut.
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < chips.length; i++) ...[
              if (i > 0) const SizedBox(width: 4),
              chips[i],
            ],
          ],
        ),
      ),
    );
  }

  // --- Grids -------------------------------------------------------------

  int _maxIn(Iterable<int> values) =>
      values.fold(0, (m, v) => v > m ? v : m);

  /// Weekday names in display order, from the locale's first day.
  List<DateTime> _weekdayDates() {
    final s = _weekStart(_today);
    return [for (var i = 0; i < 7; i++) DateTime(s.year, s.month, s.day + i)];
  }

  Widget _weekdayHeader({required String pattern}) {
    final style = TextStyle(
      fontSize: 10,
      color: AppColors.textMuted,
      fontWeight: FontWeight.w500,
      fontFamily: DefaultTextStyle.of(context).style.fontFamily,
    );
    return Row(
      children: [
        for (final d in _weekdayDates())
          Expanded(
            child: Text(
              DateFormat(pattern, _locale).format(d),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: style,
            ),
          ),
      ],
    );
  }

  Widget _weekGrid(DateTime start) {
    final days = [
      for (var i = 0; i < 7; i++) DateTime(start.year, start.month, start.day + i),
    ];
    final max = _maxIn(days.map(widget.activity.pagesOn));
    return Column(
      children: [
        _weekdayHeader(pattern: 'EEE'),
        const SizedBox(height: 4),
        Row(
          children: [
            for (final d in days)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: _dayCell(d, max,
                      height: 40, showPages: true, radius: 10, bare: true),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _monthGrid(DateTime start, DateTime end) {
    final first = _weekStart(start);
    final weeks = <List<DateTime>>[];
    var cursor = first;
    while (!cursor.isAfter(end)) {
      weeks.add([
        for (var i = 0; i < 7; i++)
          DateTime(cursor.year, cursor.month, cursor.day + i),
      ]);
      cursor = DateTime(cursor.year, cursor.month, cursor.day + 7);
    }
    final max = _maxIn([
      for (var d = start; !d.isAfter(end); d = DateTime(d.year, d.month, d.day + 1))
        widget.activity.pagesOn(d),
    ]);
    // A calendar across the card: only days with reading get a colour,
    // with their pages under the date.
    return Column(
      children: [
        _weekdayHeader(pattern: 'EEE'),
        const SizedBox(height: 4),
        for (final week in weeks)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                for (final d in week)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: d.month == start.month
                          ? _dayCell(d, max,
                              height: 36, showPages: true, radius: 10, bare: true)
                          : const SizedBox(height: 36),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  /// Columns are weeks, rows weekdays, like a contribution graph.
  Widget _quarterGrid(DateTime start, DateTime end) {
    final first = _weekStart(start);
    final columns = <List<DateTime>>[];
    var cursor = first;
    while (!cursor.isAfter(end)) {
      columns.add([
        for (var i = 0; i < 7; i++)
          DateTime(cursor.year, cursor.month, cursor.day + i),
      ]);
      cursor = DateTime(cursor.year, cursor.month, cursor.day + 7);
    }
    final max = _maxIn([
      for (final col in columns)
        for (final d in col)
          if (!d.isBefore(start) && !d.isAfter(end)) widget.activity.pagesOn(d),
    ]);
    final weekdays = _weekdayDates();
    final labelStyle = TextStyle(
      fontSize: 10,
      color: AppColors.textMuted,
      fontFamily: DefaultTextStyle.of(context).style.fontFamily,
    );
    return LayoutBuilder(builder: (context, box) {
      const labelW = 30.0;
      const gap = 3.0;
      final cell = ((box.maxWidth - labelW) / columns.length - gap).clamp(8.0, 20.0);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Month names over the week where each month begins.
          Row(
            children: [
              const SizedBox(width: labelW),
              for (final col in columns)
                SizedBox(
                  width: cell + gap,
                  height: 14,
                  child: OverflowBox(
                    alignment: AlignmentDirectional.centerStart,
                    maxWidth: 80,
                    child: Text(
                      col.any((d) => d.day == 1 && !d.isBefore(start) && !d.isAfter(end))
                          ? DateFormat('MMM', _locale).format(
                              col.firstWhere((d) => d.day == 1))
                          : '',
                      style: labelStyle,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          for (var r = 0; r < 7; r++)
            Padding(
              padding: const EdgeInsets.only(bottom: gap),
              child: Row(
                children: [
                  SizedBox(
                    width: labelW,
                    child: Text(
                      r.isEven ? DateFormat('EEE', _locale).format(weekdays[r]) : '',
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      style: labelStyle,
                    ),
                  ),
                  for (final col in columns)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: gap),
                      child: !col[r].isBefore(start) && !col[r].isAfter(end)
                          ? _dayCell(col[r], max, height: cell, width: cell, radius: 3)
                          : SizedBox.square(dimension: cell),
                    ),
                ],
              ),
            ),
        ],
      );
    });
  }

  /// One row per month, one column per day of the month.
  Widget _yearGrid(int year) {
    final max = _maxIn([
      for (var m = 1; m <= 12; m++)
        for (var d = 1; d <= DateTime(year, m + 1, 0).day; d++)
          widget.activity.pagesOn(DateTime(year, m, d)),
    ]);
    final labelStyle = TextStyle(
      fontSize: 10,
      color: AppColors.textMuted,
      fontFamily: DefaultTextStyle.of(context).style.fontFamily,
    );
    return LayoutBuilder(builder: (context, box) {
      final labelW = _locale == 'ar' ? 44.0 : 30.0;
      const gap = 2.0;
      final cell = ((box.maxWidth - labelW) / 31 - gap).clamp(5.0, 10.0);
      return Column(
        children: [
          for (var m = 1; m <= 12; m++)
            Padding(
              padding: const EdgeInsets.only(bottom: gap),
              child: Row(
                children: [
                  SizedBox(
                    width: labelW,
                    child: Text(
                      DateFormat('MMM', _locale).format(DateTime(year, m)),
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      style: labelStyle,
                    ),
                  ),
                  for (var d = 1; d <= 31; d++)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: gap),
                      child: d <= DateTime(year, m + 1, 0).day
                          ? _dayCell(DateTime(year, m, d), max,
                              height: cell, width: cell, radius: 2)
                          : SizedBox(width: cell, height: cell),
                    ),
                ],
              ),
            ),
        ],
      );
    });
  }

  /// Everything: one row per year, one cell per month.
  Widget _allGrid(int fromYear, int toYear) {
    final years = [for (var y = fromYear; y <= toYear; y++) y];
    final max = _maxIn([
      for (final y in years)
        for (var m = 1; m <= 12; m++) widget.activity.pagesInMonth(y, m),
    ]);
    final labelStyle = TextStyle(
      fontSize: 10,
      color: AppColors.textMuted,
      fontFamily: DefaultTextStyle.of(context).style.fontFamily,
    );
    const labelW = 38.0;
    return Column(
      children: [
        Row(
          children: [
            const SizedBox(width: labelW),
            for (var m = 1; m <= 12; m++)
              Expanded(
                child: Text(
                  DateFormat('MMMMM', _locale).format(DateTime(2026, m)),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: labelStyle,
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (final y in years)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                SizedBox(width: labelW, child: Text('$y', style: labelStyle)),
                for (var m = 1; m <= 12; m++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1.5),
                      child: _cell(
                        key: Key('heatmap_month_${y}_$m'),
                        day: DateTime(y, m, 1),
                        pages: widget.activity.pagesInMonth(y, m),
                        max: max,
                        height: 16,
                        isFuture: DateTime(y, m, 1).isAfter(_today),
                        isToday: y == _today.year && m == _today.month,
                        radius: 4,
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _dayCell(
    DateTime day,
    int max, {
    required double height,
    double? width,
    bool showPages = false,
    double radius = 8,
    bool bare = false,
  }) {
    return _cell(
      bare: bare,
      key: Key('heatmap_day_${day.year}_${day.month}_${day.day}'),
      day: day,
      pages: widget.activity.pagesOn(day),
      max: max,
      height: height,
      width: width,
      isFuture: day.isAfter(_today),
      isToday: day == _today,
      label: showPages ? '${day.day}' : null,
      radius: radius,
    );
  }

  Widget _cell({
    required Key key,
    required DateTime day,
    required int pages,
    required int max,
    required double height,
    double? width,
    required bool isFuture,
    required bool isToday,
    String? label,
    double radius = 8,
    bool bare = false,
  }) {
    final level = pages == 0 || max == 0 ? 0 : (pages * 4 / max).ceil().clamp(1, 4);
    final selected = _selected == day;
    final dark = level >= 3;
    final fg = dark ? AppColors.paper : AppColors.signalBlack;
    return Semantics(
      key: key,
      button: !isFuture,
      selected: selected,
      label: '${AppDateUtils.formatShortDate(day, _locale)}, '
          '${pages == 0 ? LocaleKeys.activity.no_reading.tr() : ReadingFormat.pages(pages)}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: isFuture ? null : () => _select(day),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: width,
          height: height,
          decoration: BoxDecoration(
            // Calendar days without reading are just their number.
            color: bare && level == 0
                ? Colors.transparent
                : isFuture
                    ? AppColors.secondaryNeutral.withValues(alpha: 0.4)
                    : _levelColor(level),
            borderRadius: BorderRadius.circular(radius),
            border: selected
                ? Border.all(color: AppColors.signalBlack, width: 1.5)
                : isToday
                    ? Border.all(color: AppColors.dustyGreenDark, width: 1.5)
                    : null,
          ),
          child: label == null
              ? null
              : FittedBox(
                  // Large text still fits its day.
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: bare ? 12 : 10,
                          height: 1.1,
                          fontWeight: pages > 0 ? FontWeight.w600 : FontWeight.w400,
                          color: isFuture
                              ? AppColors.mistGray
                              : pages > 0
                                  ? fg
                                  : AppColors.textMuted,
                        ),
                      ),
                      // Pages read, small, under the date.
                      if (bare && pages > 0)
                        Text(
                          '$pages',
                          style: TextStyle(
                            fontSize: 9,
                            height: 1.2,
                            fontWeight: FontWeight.w600,
                            color: fg.withValues(alpha: 0.85),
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

Color _levelColor(int level) => switch (level) {
      0 => AppColors.secondaryNeutral.withValues(alpha: 0.7),
      1 => AppColors.dustyGreen.withValues(alpha: 0.3),
      2 => AppColors.dustyGreen.withValues(alpha: 0.55),
      3 => AppColors.dustyGreen.withValues(alpha: 0.8),
      _ => AppColors.dustyGreenDark,
    };

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: 10,
      color: AppColors.textMuted,
      fontFamily: DefaultTextStyle.of(context).style.fontFamily,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(LocaleKeys.activity.less.tr(), style: style),
        const SizedBox(width: 4),
        for (var l = 0; l <= 4; l++)
          Container(
            width: 8,
            height: 8,
            margin: const EdgeInsets.symmetric(horizontal: 1),
            decoration: BoxDecoration(
              color: _levelColor(l),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        const SizedBox(width: 4),
        Text(LocaleKeys.activity.more.tr(), style: style),
      ],
    );
  }
}

/// A chip in the period strip: a period to switch to, the chosen one
/// (filled), or the period before or after it (with an arrow).
class _StripChip extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool selected;
  final bool tonal;
  final IconData? leading;
  final IconData? trailing;
  final String? tooltip;
  final Key? chipKey;
  final Key? titleKey;

  const _StripChip({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.tonal = false,
    this.leading,
    this.trailing,
    this.tooltip,
    this.chipKey,
    this.titleKey,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final fg = selected
        ? Colors.white
        : !enabled
            ? AppColors.mistGray
            : tonal
                ? AppColors.dustyGreenDark
                : AppColors.secondaryText;
    final style = TextStyle(
      fontSize: 13,
      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
      color: fg,
      fontFamily: DefaultTextStyle.of(context).style.fontFamily,
    );
    Widget chip = Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: tooltip,
      child: GestureDetector(
        key: chipKey,
        behavior: HitTestBehavior.opaque,
        onTap: enabled
            ? () {
                HapticFeedback.selectionClick();
                onTap!();
              }
            : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          height: 32,
          padding: label.isEmpty
              ? const EdgeInsets.symmetric(horizontal: 6)
              : const EdgeInsets.symmetric(horizontal: 11),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.dustyGreenDark
                : tonal
                    ? AppColors.paper
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leading != null) Icon(leading, size: 20, color: fg),
              if (label.isNotEmpty)
                Text(label, key: titleKey, maxLines: 1, style: style),
              if (trailing != null) Icon(trailing, size: 20, color: fg),
            ],
          ),
        ),
      ),
    );
    return chip;
  }
}
