import 'dart:ui' as ui show TextDirection;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import '../constants/ramadan.dart';
import '../localization/locale_keys.g.dart';
import '../theme/app_colors.dart';
import '../utils/date_utils.dart';

/// A month to pick a day from. The days of Ramadan stand on a warm band, and
/// a line under the calendar names its dates and leads to them.
class MonthCalendar extends StatefulWidget {
  final DateTime selected;
  final DateTime first;
  final DateTime last;

  final ValueChanged<DateTime> onPicked;

  const MonthCalendar({
    super.key,
    required this.selected,
    required this.first,
    required this.last,
    required this.onPicked,
  });

  @override
  State<MonthCalendar> createState() => _MonthCalendarState();
}

class _MonthCalendarState extends State<MonthCalendar> {
  static const double _rowHeight = 44;

  late DateTime _month = _monthOf(widget.selected);
  bool _forward = true;

  static DateTime _monthOf(DateTime d) => DateTime(d.year, d.month);

  DateTime get _previous => DateTime(_month.year, _month.month - 1);
  DateTime get _next => DateTime(_month.year, _month.month + 1);
  bool get _hasPrevious => !_previous.isBefore(_monthOf(widget.first));
  bool get _hasNext => !_next.isAfter(_monthOf(widget.last));
  bool get _rtl => Directionality.of(context) == ui.TextDirection.rtl;

  void _show(DateTime month) => setState(() {
    _forward = month.isAfter(_month);
    _month = month;
  });

  void _onSwipe(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (velocity.abs() < 200) return;
    if ((velocity < 0) != _rtl) {
      if (_hasNext) _show(_next);
    } else if (_hasPrevious) {
      _show(_previous);
    }
  }

  @override
  Widget build(BuildContext context) {
    final locale = context.locale.languageCode;
    final texts = MaterialLocalizations.of(context);
    final ramadan = Ramadan.around(widget.first);

    Widget arrow(IconData icon, String tip, VoidCallback? onPressed) =>
        IconButton(
          onPressed: onPressed,
          tooltip: tip,
          icon: Icon(icon, size: 24),
          color: AppColors.dustyGreenDark,
          disabledColor: AppColors.mistGray,
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                AppDateUtils.formatMonthYear(_month, locale),
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.signalBlack,
                ),
              ),
            ),
            arrow(
              Icons.chevron_left_rounded,
              texts.previousMonthTooltip,
              _hasPrevious ? () => _show(_previous) : null,
            ),
            arrow(
              Icons.chevron_right_rounded,
              texts.nextMonthTooltip,
              _hasNext ? () => _show(_next) : null,
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    // 4 January 2026 was a Sunday.
                    AppDateUtils.formatWeekday(
                      DateTime(2026, 1, 4 + texts.firstDayOfWeekIndex + i),
                      locale,
                    ),
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragEnd: _onSwipe,
          // Six weeks tall for every month, so the arrows never move.
          child: SizedBox(
            height: _rowHeight * 6,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.topCenter,
                children: [...previous, ?current],
              ),
              transitionBuilder: (child, shown) => FadeTransition(
                opacity: shown,
                child: SlideTransition(
                  position: Tween(
                    begin: Offset(_forward != _rtl ? 0.06 : -0.06, 0),
                    end: Offset.zero,
                  ).animate(shown),
                  child: child,
                ),
              ),
              child: Column(
                key: ValueKey(_month),
                children: _weeks(texts, locale),
              ),
            ),
          ),
        ),
        if (ramadan != null && !ramadan.start.isAfter(widget.last)) ...[
          const SizedBox(height: 10),
          RamadanDates(
            ramadan: ramadan,
            onTap: () => _show(
              _monthOf(
                ramadan.start.isBefore(widget.first)
                    ? widget.first
                    : ramadan.start,
              ),
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _weeks(MaterialLocalizations texts, String locale) {
    final offset = (_month.weekday - texts.firstDayOfWeekIndex) % 7;
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    return [
      for (var cell = 0; cell < offset + days; cell += 7)
        SizedBox(
          height: _rowHeight,
          child: Row(
            children: [
              for (var i = cell; i < cell + 7; i++)
                Expanded(
                  child: i < offset || i >= offset + days
                      ? const SizedBox.shrink()
                      : _day(
                          DateTime(_month.year, _month.month, i - offset + 1),
                          days,
                          i % 7,
                          locale,
                        ),
                ),
            ],
          ),
        ),
    ];
  }

  Widget _day(DateTime day, int daysInMonth, int column, String locale) {
    final selected = day == widget.selected;
    final enabled = !day.isBefore(widget.first) && !day.isAfter(widget.last);
    final today = day == AppDateUtils.dateOnly(DateTime.now());
    final ramadan = Ramadan.contains(day);
    // The band is rounded where Ramadan, the week or the month starts or ends.
    final opens =
        column == 0 ||
        day.day == 1 ||
        !Ramadan.contains(DateTime(day.year, day.month, day.day - 1));
    final closes =
        column == 6 ||
        day.day == daysInMonth ||
        !Ramadan.contains(DateTime(day.year, day.month, day.day + 1));
    const round = Radius.circular(14);

    return Semantics(
      button: enabled,
      selected: selected,
      label: [
        AppDateUtils.formatDateWithYear(day, locale),
        if (ramadan) LocaleKeys.ramadan.name.tr(),
      ].join(', '),
      onTap: enabled ? () => widget.onPicked(day) : null,
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey('day_${day.year}_${day.month}_${day.day}'),
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? () => widget.onPicked(day) : null,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 3),
          decoration: ramadan
              ? BoxDecoration(
                  color: AppColors.ramadanBand,
                  borderRadius: BorderRadiusDirectional.horizontal(
                    start: opens ? round : Radius.zero,
                    end: closes ? round : Radius.zero,
                  ),
                )
              : null,
          alignment: Alignment.center,
          child: Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? AppColors.dustyGreenDark : null,
              borderRadius: const BorderRadius.all(round),
              border: today && !selected
                  ? Border.all(color: AppColors.dustyGreen)
                  : null,
            ),
            child: Text(
              '${day.day}',
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: selected
                    ? AppColors.paper
                    : enabled
                    ? AppColors.signalBlack
                    : AppColors.secondaryBorder,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Ramadan is expected Feb 8 – Mar 8, 2027", on the calendar's Ramadan colour.
class RamadanDates extends StatelessWidget {
  final Ramadan ramadan;
  final VoidCallback onTap;

  const RamadanDates({super.key, required this.ramadan, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final locale = context.locale.languageCode;
    return Material(
      color: AppColors.ramadanBand,
      borderRadius: BorderRadius.circular(AppColors.standardRadius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey('ramadan_dates'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              const Icon(
                Icons.nightlight_round,
                size: 18,
                color: AppColors.dustyGreenDark,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      LocaleKeys.ramadan.dates.tr(
                        args: [
                          // Some years it runs over New Year.
                          ramadan.start.year == ramadan.last.year
                              ? AppDateUtils.formatShortDate(
                                  ramadan.start,
                                  locale,
                                )
                              : AppDateUtils.formatShortDateWithYear(
                                  ramadan.start,
                                  locale,
                                ),
                          AppDateUtils.formatShortDateWithYear(
                            ramadan.last,
                            locale,
                          ),
                        ],
                      ),
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.bodyGray,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      LocaleKeys.ramadan.moon.tr(),
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: AppColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
