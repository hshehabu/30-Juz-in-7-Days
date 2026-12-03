import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../localization/locale_keys.g.dart';
import '../theme/app_colors.dart';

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
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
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

  /// A month calendar; tapping a day picks it.
  static Future<DateTime?> date(
    BuildContext context, {
    required DateTime initial,
    required DateTime first,
    required DateTime last,
    String? title,
  }) {
    return _show<DateTime>(
      context,
      _DateSheet(initial: initial, first: first, last: last, title: title),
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
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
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
            if (title != null) ...[
              const SizedBox(height: 16),
              Text(
                title!,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: AppColors.signalBlack,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ],
            const SizedBox(height: 8),
            child,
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
      child: SizedBox(
        height: 200,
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

class _DateSheet extends StatelessWidget {
  final DateTime initial;
  final DateTime first;
  final DateTime last;
  final String? title;

  const _DateSheet({
    required this.initial,
    required this.first,
    required this.last,
    this.title,
  });

  @override
  Widget build(BuildContext context) {
    return _SheetFrame(
      title: title,
      child: Theme(
        data: Theme.of(context).copyWith(
          colorScheme: Theme.of(context).colorScheme.copyWith(
                primary: AppColors.ink,
                onPrimary: AppColors.paper,
              ),
        ),
        child: CalendarDatePicker(
          initialDate: initial,
          firstDate: first,
          lastDate: last,
          onDateChanged: (d) => Navigator.of(context).pop(d),
        ),
      ),
    );
  }
}
