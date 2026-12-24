import 'dart:async';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/localization/locale_keys.g.dart';
import '../../../../core/services/notification_service.dart';
import '../../../../core/services/reminder_planner.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/date_utils.dart';
import '../../../../core/widgets/picker_sheets.dart';
import '../../../../core/widgets/soft_ui.dart';
import '../../../challenge/domain/entities/challenge.dart';
import '../../../challenge/presentation/notifiers/challenge_providers.dart';
import '../widgets/settings_rows.dart';

/// The daily reminder, the one after it, and what keeps them from arriving.
class ReminderSettingsPage extends ConsumerStatefulWidget {
  const ReminderSettingsPage({super.key});

  @override
  ConsumerState<ReminderSettingsPage> createState() =>
      _ReminderSettingsPageState();
}

class _ReminderSettingsPageState extends ConsumerState<ReminderSettingsPage>
    with WidgetsBindingObserver {
  ReminderPermissionStatus? _permissionStatus;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkPermissionStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkPermissionStatus();
  }

  Future<void> _checkPermissionStatus() async {
    try {
      final previous = _permissionStatus;
      final status = await ref
          .read(notificationServiceProvider)
          .getPermissionStatus();
      if (!mounted) return;
      setState(() => _permissionStatus = status);
      // Exact alarms just became available: re-plan with precise timing.
      if (previous != null &&
          !previous.exactAlarmsAllowed &&
          status.exactAlarmsAllowed) {
        ref.read(challengeStateProvider.notifier).refreshReminders();
      }
    } catch (_) {}
  }

  Future<void> _fixPermissions() async {
    final notifService = ref.read(notificationServiceProvider);
    final status = _permissionStatus;
    if (status != null && !status.notificationsEnabled) {
      await notifService.requestPermissions();
    } else {
      await notifService.requestExactAlarmsPermission();
    }
    await _checkPermissionStatus();
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  Future<TimeOfDay?> _pickTime(TimeOfDay initial) {
    return PickerSheets.time(context, initial: initial);
  }

  static int _minutesOf(TimeOfDay t) => t.hour * 60 + t.minute;

  Future<void> _setReminder(bool on, TimeOfDay time) async {
    if (on) {
      await ref.read(notificationServiceProvider).requestPermissions();
    }
    await ref
        .read(challengeStateProvider.notifier)
        .updateReminderSettings(enabled: on, reminderTime: time);
    await _checkPermissionStatus();
  }

  Future<void> _changeReminder(
    TimeOfDay time, {
    required TimeOfDay? followUp,
  }) async {
    final picked = await _pickTime(time);
    if (picked == null) return;
    final notifier = ref.read(challengeStateProvider.notifier);
    await notifier.updateReminderSettings(enabled: true, reminderTime: picked);
    // Keep the follow-up after the main reminder.
    if (followUp != null && _minutesOf(followUp) <= _minutesOf(picked)) {
      await notifier.updateFollowUpSettings(
        enabled: false,
        followUpTime: followUp,
      );
      if (mounted) _showSnack(LocaleKeys.settings.follow_up_must_be_later.tr());
    }
  }

  Future<void> _setFollowUp(
    bool on,
    TimeOfDay time, {
    required TimeOfDay reminder,
  }) async {
    if (on && _minutesOf(time) <= _minutesOf(reminder)) {
      // Default to two hours after the daily reminder.
      final m = (_minutesOf(reminder) + 120).clamp(0, 23 * 60 + 59);
      time = TimeOfDay(hour: m ~/ 60, minute: m % 60);
    }
    await ref
        .read(challengeStateProvider.notifier)
        .updateFollowUpSettings(enabled: on, followUpTime: time);
  }

  Future<void> _changeFollowUp(
    TimeOfDay time, {
    required TimeOfDay reminder,
  }) async {
    final picked = await _pickTime(time);
    if (picked == null) return;
    if (_minutesOf(picked) <= _minutesOf(reminder)) {
      if (mounted) _showSnack(LocaleKeys.settings.follow_up_must_be_later.tr());
      return;
    }
    await ref
        .read(challengeStateProvider.notifier)
        .updateFollowUpSettings(enabled: true, followUpTime: picked);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(challengeStateProvider);
    final storage = ref.watch(storageServiceProvider);
    final locale = context.locale.languageCode;
    final on = storage.isReminderEnabled;
    final time = storage.reminderTime;
    final followUpOn = storage.isFollowUpEnabled;
    final followUp = storage.followUpTime;
    final status = _permissionStatus;
    String clock(TimeOfDay t) => AppDateUtils.formatTimeOfDay(
      t,
      locale,
      MediaQuery.alwaysUse24HourFormatOf(context),
    );

    return SettingsSection(
      title: LocaleKeys.settings.reminders.tr(),
      children: [
        if (on && status != null && !status.isHealthy) ...[
          _healthWarning(status),
          const SizedBox(height: 12),
        ],
        SoftGroup(
          children: [
            SettingsSwitch(
              title: LocaleKeys.settings.daily_reminder.tr(),
              subtitle: LocaleKeys.settings.daily_reminder_desc.tr(),
              value: on,
              onChanged: (value) => _setReminder(value, time),
            ),
            if (on) ...[
              SettingsRow(
                icon: Icons.access_time_rounded,
                title: LocaleKeys.settings.reminder_time.tr(),
                subtitle: clock(time),
                onTap: () => _changeReminder(
                  time,
                  followUp: followUpOn ? followUp : null,
                ),
              ),
              _NextReminderRow(
                challenge: state.challenge,
                reminderTime: time,
                followUpTime: followUpOn ? followUp : null,
              ),
            ],
          ],
        ),
        if (on) ...[
          const SizedBox(height: 14),
          SoftGroup(
            children: [
              SettingsSwitch(
                title: LocaleKeys.settings.follow_up.tr(),
                subtitle: LocaleKeys.settings.follow_up_desc.tr(),
                value: followUpOn,
                onChanged: (value) =>
                    _setFollowUp(value, followUp, reminder: time),
              ),
              if (followUpOn)
                SettingsRow(
                  icon: Icons.nightlight_round,
                  title: LocaleKeys.settings.follow_up_time.tr(),
                  subtitle: clock(followUp),
                  onTap: () => _changeFollowUp(followUp, reminder: time),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _healthWarning(ReminderPermissionStatus status) {
    final theme = Theme.of(context);
    final blocked = !status.notificationsEnabled;
    return Container(
      key: const Key('reminder_health_warning'),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: AppColors.warningTint,
        borderRadius: BorderRadius.circular(AppColors.cardRadius),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            blocked ? Icons.notifications_off_rounded : Icons.alarm_off_rounded,
            color: AppColors.terracotta,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  blocked
                      ? LocaleKeys.settings.health_blocked.tr()
                      : LocaleKeys.settings.health_inexact.tr(),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.signalBlack,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  blocked
                      ? LocaleKeys.settings.health_blocked_desc.tr()
                      : LocaleKeys.settings.health_inexact_desc.tr(),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.bodyGray,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: _fixPermissions,
            child: Text(LocaleKeys.settings.fix.tr()),
          ),
        ],
      ),
    );
  }
}

/// Live countdown to the next reminder that is actually scheduled (computed
/// with the same [ReminderPlanner] rules as the scheduler). Only this row
/// rebuilds each second.
class _NextReminderRow extends StatefulWidget {
  final Challenge? challenge;
  final TimeOfDay reminderTime;
  final TimeOfDay? followUpTime;

  const _NextReminderRow({
    required this.challenge,
    required this.reminderTime,
    required this.followUpTime,
  });

  @override
  State<_NextReminderRow> createState() => _NextReminderRowState();
}

class _NextReminderRowState extends State<_NextReminderRow> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _format(DateTime? next, DateTime now) {
    if (next == null) return LocaleKeys.settings.next_reminder_none.tr();
    final diff = next.difference(now);
    if (diff.inSeconds < 60 &&
        diff.inSeconds >= -1 &&
        next.minute == now.minute) {
      return LocaleKeys.settings.due_now.tr();
    }
    final hours = diff.inHours;
    final minutes = diff.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = diff.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (hours > 0) {
      return LocaleKeys.settings.countdown_hms.tr(
        args: [hours.toString(), minutes, seconds],
      );
    }
    if (diff.inMinutes > 0) {
      return LocaleKeys.settings.countdown_ms.tr(
        args: [diff.inMinutes.toString(), seconds],
      );
    }
    return LocaleKeys.settings.countdown_s.tr(
      args: [diff.inSeconds.clamp(0, 59).toString()],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final challenge = widget.challenge;
    DateTime? next;
    if (challenge != null) {
      final plan = ReminderPlanner.plan(
        now: now,
        startDate: challenge.startDate,
        reminderTime: widget.reminderTime,
        totalDays: challenge.portions.length,
        completedDays: challenge.portions
            .where((p) => p.isCompleted)
            .map((p) => p.dayNumber)
            .toSet(),
        followUpTime: widget.followUpTime,
      );
      if (plan.isNotEmpty) next = plan.first.when;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Icon(Icons.hourglass_top_rounded, size: 16, color: AppColors.ink),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              LocaleKeys.settings.next_reminder_in.tr(),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppColors.bodyGray,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.secondaryNeutral,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              _format(next, now),
              style: theme.textTheme.labelMedium?.copyWith(
                color: AppColors.ink,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
