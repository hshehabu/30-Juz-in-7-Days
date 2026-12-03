import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/localization/app_language.dart';
import '../../../../core/localization/locale_keys.g.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/picker_sheets.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/date_utils.dart';
import '../../../../core/utils/reading_format.dart';
import '../../../../core/constants/khatmah_plan.dart';
import '../../../../core/constants/quran_data.dart';
import '../../../../core/widgets/app_confirmation_sheet.dart';
import '../../../challenge/presentation/notifiers/challenge_providers.dart';

class OnboardingFlowPage extends ConsumerStatefulWidget {
  final VoidCallback onCompleted;

  /// Starting another khatmah: skip the welcome page and begin from the
  /// previous length and reminder time.
  final bool returning;

  const OnboardingFlowPage({
    super.key,
    required this.onCompleted,
    this.returning = false,
  });

  @override
  ConsumerState<OnboardingFlowPage> createState() => _OnboardingFlowPageState();
}

class _OnboardingFlowPageState extends ConsumerState<OnboardingFlowPage> {
  late final PageController _pageController;
  late int _currentPage;

  DateTime _selectedStartDate = AppDateUtils.dateOnly(DateTime.now());
  TimeOfDay _selectedReminderTime = const TimeOfDay(hour: 19, minute: 0);
  int _selectedDays = KhatmahPlan.defaultDays;

  static const int _stepCount = 5;

  // First page shown; a returning user starts at the length choice.
  int get _firstPage => widget.returning ? 1 : 0;

  @override
  void initState() {
    super.initState();
    _currentPage = _firstPage;
    _pageController = PageController(initialPage: _firstPage);
    if (widget.returning) {
      final state = ref.read(challengeStateProvider);
      final previous = state.challenge ??
          (state.history.isEmpty ? null : state.history.first);
      if (previous != null) {
        _selectedDays = KhatmahPlan.clampDays(previous.totalDays);
        _selectedReminderTime = previous.reminderTime;
      }
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _nextPage() {
    if (_currentPage < _stepCount - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeInOut,
      );
    }
  }

  void _prevPage() {
    if (_currentPage <= _firstPage) {
      Navigator.of(context).maybePop();
      return;
    }
    if (_currentPage > 0) {
      _pageController.previousPage(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeInOut,
      );
    }
  }

  Future<void> _pickStartDate() async {
    final now = AppDateUtils.dateOnly(DateTime.now());
    final picked = await PickerSheets.date(
      context,
      initial: _selectedStartDate,
      first: now,
      last: now.add(const Duration(days: 365)),
    );

    if (picked != null) {
      setState(() {
        _selectedStartDate = AppDateUtils.dateOnly(picked);
      });
    }
  }

  Future<void> _pickReminderTime() async {
    final picked = await PickerSheets.time(
      context,
      initial: _selectedReminderTime,
    );

    if (picked != null) {
      setState(() {
        _selectedReminderTime = picked;
      });
    }
  }

  Future<void> _finishAndStart() async {
    final notificationService = ref.read(notificationServiceProvider);
    await notificationService.requestPermissions();

    // Exact alarms (Android 12+) open a system settings page, so explain why
    // first and let the user decide instead of jumping there unannounced.
    try {
      if (!await notificationService.canScheduleExact() && mounted) {
        final allow = await AppConfirmationSheet.show(
          context,
          title: LocaleKeys.permissions.explainer_title.tr(),
          message: LocaleKeys.permissions.explainer_desc.tr(),
          confirmLabel: LocaleKeys.permissions.open_settings.tr(),
          cancelLabel: LocaleKeys.permissions.not_now.tr(),
          icon: Icons.alarm_rounded,
          iconColor: AppColors.dustyGreen,
        );
        if (allow) await notificationService.requestExactAlarmsPermission();
      }
    } catch (_) {}
    if (!mounted) return;

    // Trigger completion callback first to pop the dialog gracefully
    // before the global loading state unmounts the navigation shell.
    widget.onCompleted();

    final challengeState = ref.read(challengeStateProvider);
    final notifier = ref.read(challengeStateProvider.notifier);

    if (challengeState.challenge != null) {
      await notifier.startNewChallenge(
        startDate: _selectedStartDate,
        reminderTime: _selectedReminderTime,
        totalDays: _selectedDays,
      );
    } else {
      await notifier.startChallenge(
        startDate: _selectedStartDate,
        reminderTime: _selectedReminderTime,
        totalDays: _selectedDays,
      );
    }
  }

  void _toggleLanguage() async {
    final newLocale = AppLanguage.isArabic(context)
        ? const Locale('en')
        : const Locale('ar');
    await AppLanguage.switchLanguage(context, newLocale);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isAr = AppLanguage.isArabic(context);

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // Top Bar: Step Indicator & Language Switcher
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                children: [
                  if (_currentPage > 0)
                    IconButton(
                      icon: const Icon(
                        Icons.arrow_back_ios_new_rounded,
                        size: 18,
                      ),
                      onPressed: _prevPage,
                      color: AppColors.ink,
                      tooltip: LocaleKeys.common.back.tr(),
                    )
                  else
                    const SizedBox(width: 18),
                  const Spacer(),
                  // Step Indicator Bars
                  Row(
                    children: List.generate(_stepCount, (index) {
                      final isActive = index == _currentPage;
                      return Container(
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: isActive ? 20 : 6,
                        height: 4,
                        decoration: BoxDecoration(
                          color: isActive
                              ? AppColors.ink
                              : AppColors.secondaryNeutral,
                          borderRadius: BorderRadius.circular(AppColors.standardRadius),
                        ),
                      );
                    }),
                  ),
                  const Spacer(),
                  // Language quick toggle
                  InkWell(
                    onTap: _toggleLanguage,
                    borderRadius: BorderRadius.circular(AppColors.standardRadius),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.controlSurface,
                        borderRadius: BorderRadius.circular(AppColors.standardRadius),
                        border: Border.all(color: AppColors.secondaryBorder),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.translate_rounded,
                            size: 14,
                            color: AppColors.ink,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            isAr ? 'English' : 'العربية',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: AppColors.ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Page View
            Expanded(
              child: PageView(
                controller: _pageController,
                physics: const NeverScrollableScrollPhysics(),
                onPageChanged: (index) {
                  setState(() {
                    _currentPage = index;
                  });
                },
                children: [
                  _buildWelcomeStep(theme),
                  _buildDurationStep(theme),
                  _buildStartDateStep(theme),
                  _buildReminderStep(theme),
                  _buildConfirmStep(theme),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- Step 1: Welcome ---
  Widget _buildWelcomeStep(ThemeData theme) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 20, 28, 28),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight - 48),
            child: IntrinsicHeight(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const Spacer(),
                  // Scholarly app logo
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppColors.standardRadius),
                    child: Image.asset(
                      'assets/images/app_logo.png',
                      width: 88,
                      height: 88,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => Container(
                        width: 88,
                        height: 88,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(AppColors.standardRadius),
                          color: AppColors.controlSurface,
                          border: Border.all(
                            color: AppColors.mistGray,
                            width: 1.0,
                          ),
                        ),
                        child: const Center(
                          child: Icon(
                            Icons.auto_stories_rounded,
                            size: 38,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),

                  Text(
                    LocaleKeys.onboarding.step1_title.tr(),
                    style: AppTypography.appName(AppColors.signalBlack, size: 44),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 14),

                  Text(
                    LocaleKeys.onboarding.step1_tagline.tr(),
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: AppColors.secondaryText,
                      height: 1.5,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),

                  // Hadith reference banner
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.controlSurface,
                      borderRadius: BorderRadius.circular(AppColors.standardRadius),
                      border: Border.all(color: AppColors.mistGray),
                    ),
                    child: Column(
                      children: [
                        Text(
                          LocaleKeys.onboarding.hadith_quote.tr(),
                          style: AppTypography.scholarlyQuote(
                            AppColors.ink,
                            true,
                          ).copyWith(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            fontStyle: FontStyle.normal,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          LocaleKeys.onboarding.hadith_ref.tr(),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppColors.secondaryText,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  const SizedBox(height: 16),

                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _nextPage,
                      child: Text(LocaleKeys.onboarding.step1_cta.tr()),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // --- Step 2: Choose Start Date ---
  Widget _buildStartDateStep(ThemeData theme) {
    final isToday = _selectedStartDate.day == DateTime.now().day &&
        _selectedStartDate.month == DateTime.now().month &&
        _selectedStartDate.year == DateTime.now().year;

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 20, 28, 28),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight - 48),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 20),
                  Text(
                    LocaleKeys.onboarding.step2_title.tr(),
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.signalBlack,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    LocaleKeys.onboarding.step2_desc
                        .tr(args: [ReadingFormat.days(_selectedDays)]),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: AppColors.secondaryText,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 32),

                  // Option: Today
                  InkWell(
                    onTap: () {
                      setState(() {
                        _selectedStartDate = AppDateUtils.dateOnly(DateTime.now());
                      });
                    },
                    borderRadius: BorderRadius.circular(AppColors.standardRadius),
                    child: Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: isToday
                            ? AppColors.paper
                            : AppColors.controlSurface,
                        borderRadius: BorderRadius.circular(AppColors.standardRadius),
                        border: Border.all(
                          color: isToday
                              ? AppColors.ink
                              : AppColors.mistGray,
                          width: isToday ? 1.5 : 1.0,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isToday
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_off_rounded,
                            color: isToday
                                ? AppColors.ink
                                : AppColors.secondaryText,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  LocaleKeys.onboarding.option_today.tr(),
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.ink,
                                  ),
                                ),
                                Text(
                                  AppDateUtils.formatDate(DateTime.now(), context.locale.languageCode),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: AppColors.secondaryText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Option: Pick Future Date
                  InkWell(
                    onTap: _pickStartDate,
                    borderRadius: BorderRadius.circular(AppColors.standardRadius),
                    child: Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: !isToday
                            ? AppColors.paper
                            : AppColors.controlSurface,
                        borderRadius: BorderRadius.circular(AppColors.standardRadius),
                        border: Border.all(
                          color: !isToday
                              ? AppColors.ink
                              : AppColors.mistGray,
                          width: !isToday ? 1.5 : 1.0,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            !isToday
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_off_rounded,
                            color: !isToday
                                ? AppColors.ink
                                : AppColors.secondaryText,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  LocaleKeys.onboarding.option_future.tr(),
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.ink,
                                  ),
                                ),
                                Text(
                                  !isToday
                                      ? AppDateUtils.formatDate(_selectedStartDate, context.locale.languageCode)
                                      : LocaleKeys.onboarding.select_future_date.tr(),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: !isToday
                                        ? AppColors.ink
                                        : AppColors.secondaryText,
                                    fontWeight: !isToday
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            Icons.calendar_today_rounded,
                            color: AppColors.ink,
                            size: 20,
                          ),
                        ],
                      ),
                    ),
                  ),

                  const Spacer(),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _nextPage,
                      child: Text(LocaleKeys.onboarding.continue_button.tr()),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // --- Step 2: Length ---
  Widget _buildDurationStep(ThemeData theme) {
    final isAr = AppLanguage.isArabic(context);
    final isCustom = !KhatmahPlan.presets.contains(_selectedDays);
    final perDay = (QuranData.totalPages / _selectedDays).ceil();

    Widget chip(String label, bool selected, VoidCallback onTap,
        {String? sub, Key? key}) {
      return InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppColors.standardRadius),
        child: Container(
          width: 96,
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          decoration: BoxDecoration(
            color: selected ? AppColors.secondaryNeutral : AppColors.paper,
            borderRadius: BorderRadius.circular(AppColors.standardRadius),
            border: Border.all(
              color: selected ? AppColors.ink : AppColors.mistGray,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: selected ? AppColors.dustyGreenDark : AppColors.signalBlack,
                ),
              ),
              if (sub != null)
                Text(
                  sub,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: AppColors.dustyGreenDark,
                    fontSize: 10,
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 20, 28, 28),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight - 48),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 20),
                  Text(
                    LocaleKeys.onboarding.duration_title.tr(),
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.signalBlack,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    LocaleKeys.onboarding.duration_hadith.tr(),
                    style: AppTypography.scholarlyQuote(AppColors.bodyGray, isAr)
                        .copyWith(fontSize: isAr ? 16 : 14.5, height: 1.5),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    LocaleKeys.onboarding.duration_hadith_ref.tr(),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.textMuted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final d in KhatmahPlan.presets)
                        chip(
                          ReadingFormat.days(d),
                          _selectedDays == d,
                          () => setState(() => _selectedDays = d),
                          sub: d == KhatmahPlan.defaultDays
                              ? LocaleKeys.onboarding.duration_sunnah.tr()
                              : null,
                          key: ValueKey('duration_$d'),
                        ),
                      chip(
                        isCustom
                            ? ReadingFormat.days(_selectedDays)
                            : LocaleKeys.onboarding.duration_custom.tr(),
                        isCustom,
                        _pickCustomDays,
                        key: const ValueKey('duration_custom'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Container(
                    key: const ValueKey('duration_per_day'),
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.controlSurface,
                      borderRadius: BorderRadius.circular(AppColors.standardRadius),
                      border: Border.all(color: AppColors.mistGray),
                    ),
                    child: Text(
                      LocaleKeys.onboarding.duration_per_day.tr(args: [
                        ReadingFormat.pages(perDay),
                        ReadingFormat.duration(QuranData.estimatedMinutes(perDay)),
                      ]),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: AppColors.signalBlack,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const Spacer(),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _nextPage,
                      child: Text(LocaleKeys.onboarding.continue_button.tr()),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _pickCustomDays() async {
    final result = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.paper,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => _CustomDaysSheet(initial: _selectedDays),
    );
    if (result != null && mounted) setState(() => _selectedDays = result);
  }

  // --- Step 3: Daily Reminder ---
  Widget _buildReminderStep(ThemeData theme) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 20, 28, 28),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight - 48),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 20),
                  Text(
                    LocaleKeys.onboarding.step3_title.tr(),
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.signalBlack,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    LocaleKeys.onboarding.step3_desc.tr(),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: AppColors.secondaryText,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 32),

                  // Time selector tile
                  InkWell(
                    onTap: _pickReminderTime,
                    borderRadius: BorderRadius.circular(AppColors.standardRadius),
                    child: Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: AppColors.controlSurface,
                        borderRadius: BorderRadius.circular(AppColors.standardRadius),
                        border: Border.all(
                          color: AppColors.mistGray,
                          width: 1.0,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.access_time_rounded,
                                  color: AppColors.ink,
                                  size: 24,
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Text(
                                    LocaleKeys.onboarding.reminder_at.tr(),
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.ink,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.paper,
                              borderRadius: BorderRadius.circular(AppColors.standardRadius),
                              border: Border.all(color: AppColors.secondaryBorder),
                            ),
                            child: Text(
                              AppDateUtils.formatTimeOfDay(_selectedReminderTime, context.locale.languageCode),
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: AppColors.ink,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Explanation note
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.controlSurface,
                      borderRadius: BorderRadius.circular(AppColors.standardRadius),
                      border: Border.all(color: AppColors.mistGray),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.notifications_active_outlined,
                          color: AppColors.ink,
                          size: 20,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            '${LocaleKeys.onboarding.reminder_note.tr()}\n${LocaleKeys.onboarding.permission_note.tr()}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: AppColors.secondaryText,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const Spacer(),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _nextPage,
                      child: Text(LocaleKeys.onboarding.review_plan.tr()),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // --- Step 4: Confirm Summary ---
  Widget _buildConfirmStep(ThemeData theme) {
    final endDate = DateTime(_selectedStartDate.year, _selectedStartDate.month,
        _selectedStartDate.day + _selectedDays - 1);
    final firstSlot = KhatmahPlan.slots(_selectedDays).first;
    final isAr = AppLanguage.isArabic(context);
    final firstFrom = QuranData.surahAtPage(firstSlot.start).name(isAr);
    final firstTo = QuranData.surahAtPage(firstSlot.end).name(isAr);

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 20, 28, 28),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight - 48),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 20),
                  Text(
                    LocaleKeys.onboarding.step4_title.tr(),
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.signalBlack,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    LocaleKeys.onboarding.step4_desc.tr(),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: AppColors.secondaryText,
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Summary Card
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.paper,
                      borderRadius: BorderRadius.circular(AppColors.standardRadius),
                      border: Border.all(color: AppColors.mistGray),
                    ),
                    child: Column(
                      children: [
                        _buildSummaryRow(
                          LocaleKeys.onboarding.duration_label.tr(),
                          ReadingFormat.days(_selectedDays),
                          theme,
                        ),
                        const Divider(height: 22, color: AppColors.secondaryNeutral),
                        _buildSummaryRow(
                           LocaleKeys.onboarding.start_date.tr(),
                          AppDateUtils.formatDateWithYear(_selectedStartDate, context.locale.languageCode),
                          theme,
                        ),
                        const Divider(height: 22, color: AppColors.secondaryNeutral),
                        _buildSummaryRow(
                          LocaleKeys.onboarding.end_date.tr(),
                          AppDateUtils.formatDateWithYear(endDate, context.locale.languageCode),
                          theme,
                        ),
                        const Divider(height: 22, color: AppColors.secondaryNeutral),
                        _buildSummaryRow(
                          LocaleKeys.onboarding.day1_portion.tr(),
                          '$firstFrom ${isAr ? "←" : "→"} $firstTo · ${ReadingFormat.pages(firstSlot.pageCount)}',
                          theme,
                        ),
                        const Divider(height: 22, color: AppColors.secondaryNeutral),
                        _buildSummaryRow(
                          LocaleKeys.onboarding.daily_reminder.tr(),
                          AppDateUtils.formatTimeOfDay(_selectedReminderTime, context.locale.languageCode),
                          theme,
                        ),
                      ],
                    ),
                  ),

                  const Spacer(),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _finishAndStart,
                      child: Text(LocaleKeys.onboarding.start_khatmah.tr()),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSummaryRow(String label, String value, ThemeData theme) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: AppColors.secondaryText,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: AppColors.ink,
            ),
          ),
        ),
      ],
    );
  }
}

/// Number-of-days input in a sheet above the keyboard. Owns its controller
/// so it is disposed only after the sheet has fully closed.
class _CustomDaysSheet extends StatefulWidget {
  final int initial;

  const _CustomDaysSheet({required this.initial});

  @override
  State<_CustomDaysSheet> createState() => _CustomDaysSheetState();
}

class _CustomDaysSheetState extends State<_CustomDaysSheet> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial.toString());
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _rangeHint => LocaleKeys.onboarding.duration_range_hint.tr(args: [
        KhatmahPlan.minDays.toString(),
        KhatmahPlan.maxDays.toString(),
      ]);

  void _save() {
    final n = int.tryParse(_controller.text.trim());
    if (n == null || n < KhatmahPlan.minDays || n > KhatmahPlan.maxDays) {
      setState(() => _error = _rangeHint);
      return;
    }
    Navigator.of(context).pop(n);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      // Rise above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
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
              const SizedBox(height: 16),
              Text(
                LocaleKeys.onboarding.duration_custom_title.tr(),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: AppColors.signalBlack,
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('duration_custom_field'),
                controller: _controller,
                autofocus: true,
                keyboardType: TextInputType.number,
                onSubmitted: (_) => _save(),
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  helperText: _rangeHint,
                  errorText: _error,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(LocaleKeys.common.cancel.tr()),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      key: const ValueKey('duration_custom_save'),
                      onPressed: _save,
                      child: Text(LocaleKeys.common.save.tr()),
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
}
