import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/localization/app_language.dart';
import '../../../../core/localization/locale_keys.g.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/date_utils.dart';
import '../../../../core/utils/reading_format.dart';
import '../../domain/entities/challenge.dart';
import '../../domain/entities/day_portion.dart';
import '../../domain/entities/plan_adjuster.dart';

/// "Catch up" as a bottom sheet. The unread pages come already shared out
/// evenly over the days left; each day has a slider to take more or less,
/// and a status pill says how many pages are still to place. "Spread it"
/// works once every page has a day.
class AdjustPlanSheet extends StatefulWidget {
  final Challenge challenge;
  final void Function(List<DayPortion> updatedPortions) onConfirm;

  const AdjustPlanSheet({
    super.key,
    required this.challenge,
    required this.onConfirm,
  });

  static Future<void> show(
    BuildContext context, {
    required Challenge challenge,
    required void Function(List<DayPortion> updatedPortions) onConfirm,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.paper,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => AdjustPlanSheet(challenge: challenge, onConfirm: onConfirm),
    );
  }

  /// "1–2, 4, 6–13": consecutive day numbers folded into ranges.
  static String dayRanges(List<int> days, {required bool isAr}) {
    if (days.isEmpty) return '';
    final sorted = [...days]..sort();
    final parts = <String>[];
    var start = sorted.first;
    var prev = start;
    for (final d in sorted.skip(1)) {
      if (d == prev + 1) {
        prev = d;
        continue;
      }
      parts.add(start == prev ? '$start' : '$start–$prev');
      start = prev = d;
    }
    parts.add(start == prev ? '$start' : '$start–$prev');
    return parts.join(isAr ? '، ' : ', ');
  }

  @override
  State<AdjustPlanSheet> createState() => _AdjustPlanSheetState();
}

class _AdjustPlanSheetState extends State<AdjustPlanSheet> {
  AdjustProposal? _even;
  late List<int> _sizes;

  @override
  void initState() {
    super.initState();
    _even = PlanAdjuster.propose(widget.challenge);
    _sizes = _even?.sizes ?? const [];
  }

  int get _total => _even?.unreadPages ?? 0;
  int get _placed => _sizes.fold(0, (a, b) => a + b);
  int get _left => _total - _placed;
  bool get _isEven => listEquals(_sizes, _even?.sizes ?? const []);

  /// Highest value a day's slider reaches: twice the even share, so the even
  /// split sits mid-track and a page is a usable distance on it.
  int get _sliderMax {
    final even = _even!.sizes;
    final most = even.reduce((a, b) => a > b ? a : b);
    return (most * 2).clamp(most + 1, _total);
  }

  void _setSize(int index, double value) {
    // A day can only take pages that are still free.
    final next = value.round().clamp(1, _sizes[index] + _left);
    if (next == _sizes[index]) return;
    HapticFeedback.selectionClick();
    setState(() => _sizes = [..._sizes]..[index] = next);
  }

  void _evenOut() {
    HapticFeedback.lightImpact();
    setState(() => _sizes = _even!.sizes);
  }

  @override
  Widget build(BuildContext context) {
    final even = _even;
    if (even == null) return _nothingToAdjust(context);

    final theme = Theme.of(context);
    final isAr = AppLanguage.isArabic(context);
    final locale = context.locale.languageCode;
    final today = widget.challenge.currentDayNumber;
    final current = _left == 0
        ? (_isEven ? even : PlanAdjuster.withSizes(widget.challenge, _sizes))
        : null;
    final firstPage = even.days.first.after.startPage;
    final sliderMax = even.canCustomize ? _sliderMax : 0;

    var cursor = firstPage;
    final rows = <Widget>[];
    for (var i = 0; i < even.days.length; i++) {
      final day = even.days[i];
      final size = _sizes[i];
      final start = cursor;
      cursor += size;
      rows.add(_DayRow(
        key: Key('adjust_day_${day.dayNumber}'),
        dayNumber: day.dayNumber,
        dateLabel: day.dayNumber == today
            ? LocaleKeys.adjust_plan.today_tag.tr()
            : AppDateUtils.formatShortDate(
                widget.challenge.dateForDay(day.dayNumber), locale),
        isToday: day.dayNumber == today,
        pages: size,
        usual: day.before.pageCount,
        firstPage: start,
        lastPage: start + size - 1,
        sliderMax: sliderMax,
        onChanged: even.canCustomize ? (v) => _setSize(i, v) : null,
      ));
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.mistGray,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    LocaleKeys.adjust_plan.title.tr(),
                    style: AppTypography.appBarTitle(AppColors.signalBlack, isAr),
                  ),
                ),
                _StatusPill(left: _left, total: _total),
              ],
            ),
            if (even.missedDays.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                LocaleKeys.adjust_plan.behind.tr(args: [
                  ReadingFormat.pages(even.pagesToSpread),
                  (even.missedDays.length > 1
                          ? LocaleKeys.adjust_plan.days_list
                          : LocaleKeys.adjust_plan.day_list)
                      .tr(args: [
                    AdjustPlanSheet.dayRanges(even.missedDays, isAr: isAr),
                  ]),
                ]),
                key: const Key('adjust_missed'),
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: AppColors.textMuted),
              ),
            ],
            const SizedBox(height: 12),
            const Divider(height: 1, color: AppColors.secondaryNeutral),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 4),
                children: rows,
              ),
            ),
            const Divider(height: 1, color: AppColors.secondaryNeutral),
            if (current?.clearsProgress ?? false) ...[
              const SizedBox(height: 8),
              Text(
                LocaleKeys.adjust_plan.resets.tr(),
                key: const Key('adjust_clears_progress'),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: AppColors.textMuted),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                if (even.canCustomize)
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('adjust_even_out'),
                      onPressed: _isEven ? null : _evenOut,
                      icon: const Icon(Icons.balance_rounded, size: 18),
                      label: Text(LocaleKeys.adjust_plan.even_out.tr()),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppColors.standardRadius),
                        ),
                      ),
                    ),
                  )
                else
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppColors.standardRadius),
                        ),
                      ),
                      child: Text(LocaleKeys.adjust_plan.cancel.tr()),
                    ),
                  ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    key: const Key('adjust_apply'),
                    onPressed: current == null
                        ? null
                        : () {
                            widget.onConfirm(current.portions);
                            Navigator.of(context).pop();
                          },
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.circular(AppColors.standardRadius),
                      ),
                    ),
                    child: Text(LocaleKeys.adjust_plan.apply_plan.tr()),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _nothingToAdjust(BuildContext context) {
    final theme = Theme.of(context);
    final isAr = AppLanguage.isArabic(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              LocaleKeys.adjust_plan.concluded_title.tr(),
              style: AppTypography.appBarTitle(AppColors.signalBlack, isAr),
            ),
            const SizedBox(height: 8),
            Text(
              LocaleKeys.adjust_plan.concluded_desc.tr(),
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: AppColors.bodyGray, height: 1.45),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(LocaleKeys.adjust_plan.close.tr()),
            ),
          ],
        ),
      ),
    );
  }
}

/// "All set" with a tick once every page has a day, otherwise a ring
/// filling up and "12 left".
class _StatusPill extends StatelessWidget {
  final int left;
  final int total;

  const _StatusPill({required this.left, required this.total});

  @override
  Widget build(BuildContext context) {
    final done = left == 0;
    final color = done ? AppColors.dustyGreenDark : AppColors.terracotta;
    final label = done
        ? LocaleKeys.adjust_plan.all_set.tr()
        : LocaleKeys.adjust_plan.left_to_place.tr(args: [left.toString()]);
    return AnimatedContainer(
      key: const Key('adjust_status'),
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsetsDirectional.fromSTEB(8, 6, 12, 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: 18,
            child: done
                ? Icon(Icons.check_circle_rounded, size: 18, color: color)
                : CircularProgressIndicator(
                    value: total == 0 ? 0 : (total - left) / total,
                    strokeWidth: 2.5,
                    color: color,
                    backgroundColor: color.withValues(alpha: 0.2),
                  ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w700,
              fontSize: 13,
              fontFamily: DefaultTextStyle.of(context).style.fontFamily,
            ),
          ),
        ],
      ),
    );
  }
}

class _DayRow extends StatelessWidget {
  final int dayNumber;
  final String dateLabel;
  final bool isToday;
  final int pages;
  final int usual;
  final int firstPage;
  final int lastPage;
  final int sliderMax;
  final ValueChanged<double>? onChanged;

  const _DayRow({
    super.key,
    required this.dayNumber,
    required this.dateLabel,
    required this.isToday,
    required this.pages,
    required this.usual,
    required this.firstPage,
    required this.lastPage,
    required this.sliderMax,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(color: AppColors.textMuted);
    final extra = pages - usual;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 84,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  LocaleKeys.common.day_number.tr(args: [dayNumber.toString()]),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppColors.signalBlack,
                    fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
                Text(
                  dateLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: small?.copyWith(
                    color: isToday ? AppColors.dustyGreenDark : null,
                    fontWeight: isToday ? FontWeight.w700 : null,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: onChanged == null
                ? Text(
                    LocaleKeys.adjust_plan.pages_short
                        .tr(args: [firstPage.toString(), lastPage.toString()]),
                    style: small,
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 4,
                          overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 16),
                          thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 9),
                        ),
                        child: Slider(
                          value: pages.clamp(1, sliderMax).toDouble(),
                          min: 1,
                          max: sliderMax.toDouble(),
                          activeColor: AppColors.dustyGreen,
                          inactiveColor: AppColors.secondaryNeutral,
                          semanticFormatterCallback: (v) =>
                              LocaleKeys.common.pages_count
                                  .tr(args: [v.round().toString()]),
                          onChanged: onChanged,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          LocaleKeys.adjust_plan.pages_short.tr(
                              args: [firstPage.toString(), lastPage.toString()]),
                          style: small?.copyWith(fontSize: 11),
                        ),
                      ),
                    ],
                  ),
          ),
          SizedBox(
            width: 48,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '$pages',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: AppColors.signalBlack,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (extra != 0)
                  Text(
                    extra > 0 ? '+$extra' : '−${-extra}',
                    // The sign reads before the number in Arabic too.
                    textDirection: TextDirection.ltr,
                    style: small?.copyWith(
                      color: extra > 0
                          ? AppColors.dustyGreenDark
                          : AppColors.textMuted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
