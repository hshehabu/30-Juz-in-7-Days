import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../localization/locale_keys.g.dart';
import '../theme/app_colors.dart';
import '../utils/date_utils.dart';
import 'month_calendar.dart';
import 'soft_ui.dart';

/// Time and date choosers as bottom sheets, in place of the system popups,
/// so every choice in the app opens the same way.
class PickerSheets {
  PickerSheets._();

  static Future<T?> _show<T>(BuildContext context, Widget child) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.paper,
      builder: (_) => child,
    );
  }

  /// A time wheel. Returns null when closed without "Save".
  static Future<TimeOfDay?> time(
    BuildContext context, {
    required TimeOfDay initial,
    String? title,
  }) {
    return _show<TimeOfDay>(
      context,
      _TimeSheet(initial: initial, title: title),
    );
  }

  /// A month calendar. Tapping a day marks it; "Confirm" takes it. Returns
  /// null when closed without it.
  static Future<DateTime?> date(
    BuildContext context, {
    required DateTime initial,
    required DateTime first,
    required DateTime last,
  }) {
    return _show<DateTime>(
      context,
      _DateSheet(initial: initial, first: first, last: last),
    );
  }
}

class _SheetFrame extends StatelessWidget {
  final String? title;
  final Widget child;
  final List<Widget> actions;

  const _SheetFrame({
    required this.title,
    required this.child,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetHeader(title: title),
            const SizedBox(height: 10),
            // Scrolls on a short screen; the buttons stay in view.
            Flexible(child: SingleChildScrollView(child: child)),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 12),
              Row(children: actions),
            ],
          ],
        ),
      ),
    );
  }
}

class _TimeSheet extends StatefulWidget {
  final TimeOfDay initial;
  final String? title;

  const _TimeSheet({required this.initial, this.title});

  @override
  State<_TimeSheet> createState() => _TimeSheetState();
}

class _TimeSheetState extends State<_TimeSheet> {
  late TimeOfDay _value = widget.initial;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return _SheetFrame(
      title: widget.title,
      actions: [
        Expanded(
          child: OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(LocaleKeys.common.cancel.tr()),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: ElevatedButton(
            key: const Key('time_sheet_save'),
            onPressed: () => Navigator.of(context).pop(_value),
            child: Text(LocaleKeys.common.save.tr()),
          ),
        ),
      ],
      child: Container(
        height: 200,
        decoration: BoxDecoration(
          color: AppColors.controlSurface,
          borderRadius: BorderRadius.circular(AppColors.listRadius),
        ),
        child: CupertinoTheme(
          data: const CupertinoThemeData(
            textTheme: CupertinoTextThemeData(
              dateTimePickerTextStyle: TextStyle(
                fontSize: 22,
                color: AppColors.signalBlack,
              ),
            ),
          ),
          child: CupertinoDatePicker(
            key: const Key('time_sheet_wheel'),
            mode: CupertinoDatePickerMode.time,
            use24hFormat: MediaQuery.alwaysUse24HourFormatOf(context),
            initialDateTime: DateTime(now.year, now.month, now.day,
                widget.initial.hour, widget.initial.minute),
            onDateTimeChanged: (d) =>
                _value = TimeOfDay(hour: d.hour, minute: d.minute),
          ),
        ),
      ),
    );
  }
}

class _DateSheet extends StatefulWidget {
  final DateTime initial;
  final DateTime first;
  final DateTime last;

  const _DateSheet({
    required this.initial,
    required this.first,
    required this.last,
  });

  @override
  State<_DateSheet> createState() => _DateSheetState();
}

class _DateSheetState extends State<_DateSheet> {
  late DateTime _value = widget.initial;

  @override
  Widget build(BuildContext context) {
    final locale = context.locale.languageCode;
    return _SheetFrame(
      // The day as it stands, so it is clear what "Confirm" takes.
      title: AppDateUtils.formatDateWithYear(_value, locale),
      actions: [
        Expanded(
          child: ElevatedButton(
            key: const ValueKey('date_sheet_confirm'),
            onPressed: () => Navigator.of(context).pop(_value),
            child: Text(LocaleKeys.common.confirm.tr()),
          ),
        ),
      ],
      child: MonthCalendar(
        selected: _value,
        first: widget.first,
        last: widget.last,
        onPicked: (d) => setState(() => _value = d),
      ),
    );
  }
}
