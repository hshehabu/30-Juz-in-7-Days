import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/localization/app_language.dart';
import '../../../../core/theme/theme_controller.dart';
import '../../../../core/localization/locale_keys.g.dart';
import '../../../../core/services/feedback_service.dart';
import '../../../../core/services/notification_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/date_utils.dart';
import '../../../../core/widgets/app_confirmation_sheet.dart';
import '../../../../core/widgets/soft_ui.dart';
import '../../../challenge/domain/entities/challenge.dart';
import '../../../challenge/presentation/notifiers/challenge_providers.dart';
import '../../../challenge/presentation/widgets/reading_plan_picker.dart';
import '../../../../core/widgets/app_logo.dart';
import '../../../kahf/kahf_friday.dart';
import '../widgets/settings_rows.dart';
import 'backup_settings_page.dart';
import 'reading_settings_page.dart';
import 'reminder_settings_page.dart';

class SettingsPage extends ConsumerStatefulWidget {
  final VoidCallback onStartNewKhatmah;

  /// Replays the quick tour on the Today page.
  final VoidCallback? onShowTour;

  /// Whether this tab is visible.
  final bool isCurrentTab;

  const SettingsPage({
    super.key,
    required this.onStartNewKhatmah,
    this.isCurrentTab = true,
    this.onShowTour,
  });

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage>
    with WidgetsBindingObserver {
  ReminderPermissionStatus? _permissionStatus;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkPermissionStatus();
  }

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isCurrentTab && !oldWidget.isCurrentTab) {
      _checkPermissionStatus();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermissionStatus();
    }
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

  void _confirmRestart(BuildContext context) async {
    final confirmed = await AppConfirmationSheet.show(
      context,
      title: LocaleKeys.settings.restart_dialog_title.tr(),
      message: LocaleKeys.settings.restart_dialog_desc.tr(),
      confirmLabel: LocaleKeys.settings.restart_confirm.tr(),
      cancelLabel: LocaleKeys.common.cancel.tr(),
      isDestructive: true,
      icon: Icons.refresh_rounded,
    );
    if (confirmed && mounted) {
      ref.read(challengeStateProvider.notifier).restartCurrentChallenge();
    }
  }

  void _confirmStartNew(BuildContext context) async {
    final confirmed = await AppConfirmationSheet.show(
      context,
      title: LocaleKeys.settings.new_dialog_title.tr(),
      message: LocaleKeys.settings.new_dialog_desc.tr(),
      confirmLabel: LocaleKeys.settings.new_confirm.tr(),
      cancelLabel: LocaleKeys.common.cancel.tr(),
      icon: Icons.add_circle_outline_rounded,
      iconColor: AppColors.dustyGreen,
    );
    if (confirmed && mounted) {
      widget.onStartNewKhatmah();
    }
  }

  static String _themeName(AppThemeMode mode) => switch (mode) {
    AppThemeMode.system => LocaleKeys.settings.theme_system.tr(),
    AppThemeMode.light => LocaleKeys.settings.theme_light.tr(),
    AppThemeMode.dark => LocaleKeys.settings.theme_dark.tr(),
  };

  void _showThemePicker(BuildContext context) {
    final current = ref.read(themeModeProvider);
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.paper,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(title: LocaleKeys.settings.appearance.tr()),
              const SizedBox(height: 16),
              SoftGroup(
                children: [
                  for (final mode in AppThemeMode.values)
                    Semantics(
                      selected: mode == current,
                      button: true,
                      child: InkWell(
                        key: Key('theme_${mode.name}'),
                        onTap: () {
                          Navigator.of(ctx).pop();
                          // Let the sheet close before the look changes.
                          Future.delayed(
                            const Duration(milliseconds: 220),
                            () =>
                                ref.read(themeModeProvider.notifier).set(mode),
                          );
                        },
                        child: Container(
                          color: mode == current ? AppColors.softTint : null,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                switch (mode) {
                                  AppThemeMode.system =>
                                    Icons.brightness_auto_rounded,
                                  AppThemeMode.light =>
                                    Icons.light_mode_rounded,
                                  AppThemeMode.dark => Icons.dark_mode_rounded,
                                },
                                size: 20,
                                color: AppColors.dustyGreenDark,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  _themeName(mode),
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.signalBlack,
                                  ),
                                ),
                              ),
                              if (mode == current)
                                const RoundMark(
                                  icon: Icons.check_rounded,
                                  filled: true,
                                  size: 24,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showLanguagePicker(BuildContext context) {
    final currentCode = context.locale.languageCode;

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.paper,
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SheetHeader(title: LocaleKeys.settings.choose_language.tr()),
                const SizedBox(height: 16),
                SoftGroup(
                  children: [
                    for (final locale in AppLanguage.supportedLocales)
                      Builder(
                        builder: (_) {
                          final isSelected = locale.languageCode == currentCode;
                          final name =
                              AppLanguage.languageNames[locale.languageCode] ??
                              locale.languageCode;
                          return Semantics(
                            selected: isSelected,
                            button: true,
                            child: InkWell(
                              onTap: () async {
                                Navigator.of(ctx).pop();
                                if (!isSelected) {
                                  await AppLanguage.switchLanguage(
                                    context,
                                    locale,
                                  );
                                }
                              },
                              child: Container(
                                color: isSelected ? AppColors.softTint : null,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 14,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        name,
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.signalBlack,
                                        ),
                                      ),
                                    ),
                                    if (isSelected)
                                      const RoundMark(
                                        icon: Icons.check_rounded,
                                        filled: true,
                                        size: 24,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// "8:00 PM · 10:00 PM", "Off", or what is wrong with them.
  (String, bool) _reminders(BuildContext context) {
    final storage = ref.watch(storageServiceProvider);
    if (!storage.isReminderEnabled) {
      return (LocaleKeys.settings.off.tr(), false);
    }
    final status = _permissionStatus;
    if (status != null && !status.isHealthy) {
      return (
        status.notificationsEnabled
            ? LocaleKeys.settings.health_inexact.tr()
            : LocaleKeys.settings.health_blocked.tr(),
        true,
      );
    }
    final times = [
      storage.reminderTime,
      if (storage.isFollowUpEnabled) storage.followUpTime,
    ];
    final locale = context.locale.languageCode;
    final in24 = MediaQuery.alwaysUse24HourFormatOf(context);
    return (
      [
        for (final t in times) AppDateUtils.formatTimeOfDay(t, locale, in24),
      ].join(' · '),
      false,
    );
  }

  Future<void> _open(Widget page) async {
    await SettingsSection.open(context, page);
    // Times, switches and permissions may be different now.
    if (mounted) await _checkPermissionStatus();
  }

  Future<void> _sendFeedback() async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = LocaleKeys.settings.no_browser.tr();
    if (await FeedbackService.open(context.locale.languageCode)) return;
    messenger.showSnackBar(SnackBar(content: Text(failed)));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(challengeStateProvider);
    final theme = Theme.of(context);
    final locale = context.locale.languageCode;
    final (reminders, needsCare) = _reminders(context);
    final kahfOn = ref.watch(kahfFridayProvider.select((k) => k.enabled));
    final lastBackup = state.lastBackupAt;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          LocaleKeys.settings.title.tr(),
          style: AppTypography.appBarTitle(AppColors.signalBlack),
        ),
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _khatmahCard(state.challenge, theme, locale),
            const SizedBox(height: 18),
            SoftGroup(
              dividerIndent: 68,
              children: [
                SettingsRow(
                  key: const Key('settings_reminders'),
                  icon: Icons.notifications_none_rounded,
                  title: LocaleKeys.settings.reminders.tr(),
                  subtitle: reminders,
                  warning: needsCare,
                  onTap: () => _open(const ReminderSettingsPage()),
                ),
                SettingsRow(
                  key: const Key('settings_reading'),
                  icon: Icons.menu_book_rounded,
                  title: LocaleKeys.settings.reading.tr(),
                  subtitle: [
                    ReadingPlanPicker.label(state.readingPlanParts),
                    if (kahfOn) LocaleKeys.kahf.title.tr(),
                  ].join(' · '),
                  onTap: () => _open(const ReadingSettingsPage()),
                ),
                SettingsRow(
                  key: const Key('appearance_row'),
                  icon: Icons.contrast_rounded,
                  title: LocaleKeys.settings.appearance.tr(),
                  subtitle: _themeName(ref.watch(themeModeProvider)),
                  onTap: () => _showThemePicker(context),
                ),
                SettingsRow(
                  key: const Key('settings_language'),
                  icon: Icons.translate_rounded,
                  title: LocaleKeys.settings.language.tr(),
                  subtitle: AppLanguage.languageNames[locale] ?? 'English',
                  onTap: () => _showLanguagePicker(context),
                ),
              ],
            ),
            const SizedBox(height: 14),
            SoftGroup(
              dividerIndent: 68,
              children: [
                SettingsRow(
                  key: const Key('settings_backup'),
                  icon: Icons.save_alt_rounded,
                  title: LocaleKeys.settings.backup.tr(),
                  subtitle: lastBackup == null
                      ? null
                      : LocaleKeys.settings.last_backup.tr(
                          args: [
                            AppDateUtils.formatDateWithYear(lastBackup, locale),
                          ],
                        ),
                  onTap: () => _open(const BackupSettingsPage()),
                ),
                if (widget.onShowTour != null)
                  SettingsRow(
                    key: const Key('settings_quick_tour'),
                    icon: Icons.auto_awesome_outlined,
                    title: LocaleKeys.tour.replay.tr(),
                    leads: false,
                    onTap: widget.onShowTour,
                  ),
                SettingsRow(
                  key: const Key('settings_send_feedback'),
                  icon: Icons.chat_bubble_outline_rounded,
                  title: LocaleKeys.settings.send_feedback.tr(),
                  leads: false,
                  onTap: _sendFeedback,
                ),
              ],
            ),
            const SizedBox(height: 28),
            const Center(child: AppLogo(size: 48)),
            const SizedBox(height: 10),
            Text(
              LocaleKeys.common.app_name.tr(),
              textAlign: TextAlign.center,
              style: AppTypography.appName(AppColors.signalBlack, size: 18),
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                LocaleKeys.settings.app_desc.tr(),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.textMuted,
                  height: 1.45,
                ),
              ),
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  /// Where the khatmah stands, and starting it (or another) again.
  Widget _khatmahCard(Challenge? challenge, ThemeData theme, String locale) {
    String standing(Challenge c) {
      if (c.isExpired) {
        return LocaleKeys.settings.ended_progress.tr(
          args: ['${c.completedPortionsCount}', '${c.totalDays}'],
        );
      }
      if (c.isUpcoming) {
        return c.daysUntilStart <= 1
            ? LocaleKeys.home.starts_tomorrow.tr()
            : LocaleKeys.home.starts_in_days.tr(args: ['${c.daysUntilStart}']);
      }
      return LocaleKeys.settings.active_progress.tr(
        args: [
          '${c.displayDayNumber}',
          '${c.totalDays}',
          '${c.completedPortionsCount}',
          '${c.totalDays}',
        ],
      );
    }

    return SoftCard(
      gradient: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            LocaleKeys.settings.management_section.tr(),
            style: theme.textTheme.labelSmall?.copyWith(
              color: AppColors.textMuted,
              letterSpacing: 0.6,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            challenge == null
                ? LocaleKeys.settings.no_active_khatmah.tr()
                : standing(challenge),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          if (challenge != null) ...[
            const SizedBox(height: 2),
            Text(
              '${AppDateUtils.formatDate(challenge.startDate, locale)} – ${AppDateUtils.formatDateWithYear(challenge.endDate, locale)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.bodyGray,
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              if (challenge != null) ...[
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _confirmRestart(context),
                    child: _fitted(LocaleKeys.settings.restart_button.tr()),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: ElevatedButton(
                  onPressed: () => _confirmStartNew(context),
                  child: _fitted(LocaleKeys.settings.new_button.tr()),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static Widget _fitted(String text) =>
      FittedBox(fit: BoxFit.scaleDown, child: Text(text, maxLines: 1));
}
