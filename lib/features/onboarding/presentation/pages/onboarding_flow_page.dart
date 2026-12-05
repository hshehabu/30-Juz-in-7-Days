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
import '../../../../core/widgets/pull_down_sheet.dart';
import '../../../../core/widgets/soft_ui.dart';
import '../../../challenge/domain/entities/khatmah_series.dart';
import '../../../challenge/presentation/notifiers/challenge_providers.dart';
import '../../../../core/widgets/app_logo.dart';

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

/// Setting up a khatmah: welcome, plan, reminder, review. Every step has the
/// same shape: a title and one line, soft content, and one button pinned at
/// the bottom.
class _OnboardingFlowPageState extends ConsumerState<OnboardingFlowPage> {
  late final PageController _pageController;
  late int _currentPage;

  DateTime _startDate = AppDateUtils.dateOnly(DateTime.now());
  TimeOfDay _reminderTime = const TimeOfDay(hour: 19, minute: 0);

  /// The whole period in days: one khatmah, or all of a series.
  int _periodDays = KhatmahPlan.defaultDays;

  /// How many khatmahs fit in the period.
  int _count = 1;

  static const int _stepCount = 4;
  static const int _maxCount = 10;

  /// Longest period that can be planned at all.
  static const int _maxPeriod = 365;

  // First page shown; a returning user starts at the plan.
  int get _firstPage => widget.returning ? 1 : 0;

  DateTime get _endDate => DateTime(
    _startDate.year,
    _startDate.month,
    _startDate.day + _periodDays - 1,
  );

  /// Length of the first (or only) khatmah.
  int get _firstLength => KhatmahSeries.lengthFor(_startDate, _endDate, _count);

  /// Longest period the current number of khatmahs allows.
  int get _periodMax => (KhatmahPlan.maxDays * _count).clamp(1, _maxPeriod);

  /// Shortest period the current number of khatmahs allows.
  int get _periodMin => KhatmahPlan.minDays * _count;

  bool get _canAddKhatmah =>
      _count < _maxCount && _periodDays >= KhatmahPlan.minDays * (_count + 1);

  bool get _canRemoveKhatmah =>
      _count > 1 && _periodDays <= KhatmahPlan.maxDays * (_count - 1);

  @override
  void initState() {
    super.initState();
    _currentPage = _firstPage;
    _pageController = PageController(initialPage: _firstPage);
    if (widget.returning) {
      final state = ref.read(challengeStateProvider);
      final previous =
          state.challenge ??
          (state.history.isEmpty ? null : state.history.first);
      if (previous != null) {
        _periodDays = KhatmahPlan.clampDays(previous.totalDays);
        _reminderTime = previous.reminderTime;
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
    _pageController.previousPage(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeInOut,
    );
  }

  Future<void> _pickStartDate() async {
    final now = AppDateUtils.dateOnly(DateTime.now());
    final picked = await PickerSheets.date(
      context,
      initial: _startDate,
      first: now,
      last: now.add(const Duration(days: 365)),
    );
    // The length stays; the end moves with the start.
    if (picked != null) {
      setState(() => _startDate = AppDateUtils.dateOnly(picked));
    }
  }

  Future<void> _pickEndDate() async {
    DateTime day(int offset) =>
        DateTime(_startDate.year, _startDate.month, _startDate.day + offset);
    final picked = await PickerSheets.date(
      context,
      initial: _endDate,
      first: day(_periodMin - 1),
      last: day(_periodMax - 1),
    );
    if (picked != null) {
      setState(
        () => _periodDays = KhatmahSeries.daysInclusive(
          _startDate,
          picked,
        ).clamp(_periodMin, _periodMax),
      );
    }
  }

  Future<void> _pickReminderTime() async {
    final picked = await PickerSheets.time(context, initial: _reminderTime);
    if (picked != null) setState(() => _reminderTime = picked);
  }

  Future<void> _pickCustomDays() async {
    final result = await showPullDownSheet<int>(
      context,
      builder: (_) => _CustomDaysSheet(
        initial: _periodDays,
        min: _periodMin,
        max: _periodMax,
      ),
    );
    if (result != null && mounted) setState(() => _periodDays = result);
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

    // A first khatmah gets the quick tour once the Today page is up.
    if (!widget.returning) {
      try {
        await ref.read(storageServiceProvider).setTourPending(true);
      } catch (_) {}
      if (!mounted) return;
    }

    final startDate = _startDate;
    final totalDays = _firstLength;
    final count = _count;
    final end = _endDate;

    // Trigger completion callback first to pop the dialog gracefully
    // before the global loading state unmounts the navigation shell.
    widget.onCompleted();

    final challengeState = ref.read(challengeStateProvider);
    final notifier = ref.read(challengeStateProvider.notifier);

    if (challengeState.challenge != null) {
      await notifier.startNewChallenge(
        startDate: startDate,
        reminderTime: _reminderTime,
        totalDays: totalDays,
        seriesCount: count,
        seriesEnd: end,
      );
    } else {
      await notifier.startChallenge(
        startDate: startDate,
        reminderTime: _reminderTime,
        totalDays: totalDays,
        seriesCount: count,
        seriesEnd: end,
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
    final isAr = AppLanguage.isArabic(context);

    // The phone's back button steps back through the pages, like the
    // arrow, and leaves only from the first one.
    return PopScope(
      canPop: _currentPage <= _firstPage,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _prevPage();
      },
      child: Scaffold(
        backgroundColor: AppColors.paper,
        body: SafeArea(
          child: Column(
            children: [
              // Back, where we are, and the language.
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
                child: Row(
                  children: [
                    SizedBox(
                      width: 48,
                      child: _currentPage > 0
                          ? IconButton(
                              icon: const Icon(
                                Icons.arrow_back_rounded,
                                size: 22,
                              ),
                              onPressed: _prevPage,
                              color: AppColors.signalBlack,
                              tooltip: LocaleKeys.common.back.tr(),
                            )
                          : null,
                    ),
                    Expanded(
                      child: _currentPage == 0
                          ? const SizedBox.shrink()
                          : Center(child: _progress()),
                    ),
                    Material(
                      color: AppColors.controlSurface,
                      shape: const StadiumBorder(),
                      child: InkWell(
                        onTap: _toggleLanguage,
                        customBorder: const StadiumBorder(),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.translate_rounded,
                                size: 14,
                                color: AppColors.dustyGreenDark,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                isAr ? 'English' : 'العربية',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.dustyGreenDark,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: PageView(
                  controller: _pageController,
                  physics: const NeverScrollableScrollPhysics(),
                  onPageChanged: (index) =>
                      setState(() => _currentPage = index),
                  children: [
                    _welcomeStep(),
                    _planStep(),
                    _reminderStep(),
                    _reviewStep(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Three short bars for plan, reminder and review.
  Widget _progress() {
    return SizedBox(
      width: 120,
      child: Row(
        children: [
          for (var i = 1; i < _stepCount; i++) ...[
            if (i > 1) const SizedBox(width: 6),
            Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 240),
                height: 4,
                decoration: BoxDecoration(
                  color: i <= _currentPage
                      ? AppColors.dustyGreenDark
                      : AppColors.secondaryNeutral,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// The shape every step shares.
  Widget _step({
    required String title,
    String? subtitle,
    required List<Widget> children,
    required String button,
    required VoidCallback? onPressed,
  }) {
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    color: AppColors.signalBlack,
                    height: 1.2,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 15,
                      color: AppColors.secondaryText,
                      height: 1.45,
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                ...children,
              ],
            ),
          ),
        ),
        _bottomButton(button, onPressed),
      ],
    );
  }

  Widget _bottomButton(String label, VoidCallback? onPressed) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      child: SizedBox(
        width: double.infinity,
        height: 52,
        child: ElevatedButton(onPressed: onPressed, child: Text(label)),
      ),
    );
  }

  // --- Welcome ---
  Widget _welcomeStep() {
    Widget point(IconData icon, String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      child: Row(
        children: [
          RoundMark(icon: icon, size: 36),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: AppColors.signalBlack,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
            child: Column(
              children: [
                Container(
                  width: 128,
                  height: 128,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: AppColors.softGradient,
                  ),
                  child: const AppLogo(size: 84),
                ),
                const SizedBox(height: 22),
                Text(
                  LocaleKeys.onboarding.step1_title.tr(),
                  style: AppTypography.appName(AppColors.signalBlack, size: 44),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 10),
                Text(
                  LocaleKeys.onboarding.step1_tagline.tr(),
                  style: const TextStyle(
                    fontSize: 15.5,
                    color: AppColors.secondaryText,
                    height: 1.5,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 28),
                SoftGroup(
                  dividerIndent: 66,
                  children: [
                    point(
                      Icons.menu_book_rounded,
                      LocaleKeys.onboarding.welcome_point1.tr(),
                    ),
                    point(
                      Icons.notifications_none_rounded,
                      LocaleKeys.onboarding.welcome_point2.tr(),
                    ),
                    point(
                      Icons.favorite_border_rounded,
                      LocaleKeys.onboarding.welcome_point3.tr(),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        _bottomButton(LocaleKeys.onboarding.step1_cta.tr(), _nextPage),
      ],
    );
  }

  // --- Plan: how long, which dates, how many khatmahs ---
  Widget _planStep() {
    final isAr = AppLanguage.isArabic(context);
    final locale = context.locale.languageCode;
    final isCustom = !KhatmahPlan.presets.contains(_periodDays);
    final perDay = (QuranData.totalPages / _firstLength).ceil();

    Widget chip(
      String label,
      bool selected,
      VoidCallback onTap, {
      String? sub,
      Key? key,
    }) {
      return Material(
        key: key,
        color: selected ? AppColors.softTint : AppColors.controlSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppColors.standardRadius),
          side: BorderSide(
            color: selected ? AppColors.dustyGreenDark : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppColors.standardRadius),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: selected
                        ? AppColors.dustyGreenDark
                        : AppColors.signalBlack,
                  ),
                ),
                if (sub != null)
                  Text(
                    sub,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: AppColors.dustyGreenDark,
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    final chips = [
      for (final d in KhatmahPlan.presets)
        chip(
          ReadingFormat.days(d),
          !isCustom && _periodDays == d,
          () => setState(() => _periodDays = d.clamp(_periodMin, _periodMax)),
          sub: d == KhatmahPlan.defaultDays
              ? LocaleKeys.onboarding.duration_sunnah.tr()
              : null,
          key: ValueKey('duration_$d'),
        ),
      chip(
        isCustom
            ? ReadingFormat.days(_periodDays)
            : LocaleKeys.onboarding.duration_custom.tr(),
        isCustom,
        _pickCustomDays,
        key: const ValueKey('duration_custom'),
      ),
    ];

    Widget dateRow(String label, DateTime date, VoidCallback onTap, Key key) {
      return InkWell(
        key: key,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppColors.signalBlack,
                ),
              ),
              const SizedBox(width: 12),
              // A long date at a large font shrinks rather than overflows.
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: _valuePill(
                      AppDateUtils.formatDateWithYear(date, locale),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    Widget roundButton(
      IconData icon,
      String tooltip,
      VoidCallback? onTap,
      Key key,
    ) {
      return IconButton(
        key: key,
        onPressed: onTap,
        tooltip: tooltip,
        icon: Icon(icon, size: 20),
        style: IconButton.styleFrom(
          backgroundColor: AppColors.controlSurface,
          foregroundColor: AppColors.dustyGreenDark,
          disabledBackgroundColor: AppColors.controlSurface,
          disabledForegroundColor: AppColors.mistGray,
          minimumSize: const Size(40, 40),
        ),
      );
    }

    return _step(
      title: LocaleKeys.onboarding.plan_title.tr(),
      subtitle: LocaleKeys.onboarding.plan_desc.tr(),
      button: LocaleKeys.onboarding.continue_button.tr(),
      onPressed: _nextPage,
      children: [
        GroupLabel(LocaleKeys.onboarding.how_long.tr()),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 10.0;
            final width = (constraints.maxWidth - gap * 2) / 3;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final c in chips) SizedBox(width: width, child: c),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        Text(
          '${LocaleKeys.onboarding.duration_hadith.tr()}  '
          '${LocaleKeys.onboarding.duration_hadith_ref.tr()}',
          style: AppTypography.scholarlyQuote(
            AppColors.textMuted,
            isAr,
          ).copyWith(fontSize: isAr ? 14 : 12.5, height: 1.5),
        ),
        const SizedBox(height: 24),
        GroupLabel(LocaleKeys.onboarding.dates.tr()),
        SoftGroup(
          children: [
            dateRow(
              LocaleKeys.onboarding.starts.tr(),
              _startDate,
              _pickStartDate,
              const ValueKey('plan_start'),
            ),
            dateRow(
              LocaleKeys.onboarding.ends.tr(),
              _endDate,
              _pickEndDate,
              const ValueKey('plan_end'),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 10, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          LocaleKeys.onboarding.khatmahs.tr(),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: AppColors.signalBlack,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          LocaleKeys.onboarding.khatmahs_hint.tr(),
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textMuted,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  roundButton(
                    Icons.remove_rounded,
                    LocaleKeys.onboarding.fewer_khatmahs.tr(),
                    _canRemoveKhatmah ? () => setState(() => _count--) : null,
                    const ValueKey('plan_count_minus'),
                  ),
                  SizedBox(
                    width: 34,
                    child: Text(
                      '$_count',
                      key: const ValueKey('plan_count'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.signalBlack,
                      ),
                    ),
                  ),
                  roundButton(
                    Icons.add_rounded,
                    LocaleKeys.onboarding.more_khatmahs.tr(),
                    _canAddKhatmah ? () => setState(() => _count++) : null,
                    const ValueKey('plan_count_plus'),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        // What this plan asks of each day.
        SoftCard(
          gradient: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                LocaleKeys.onboarding.duration_per_day.tr(
                  args: [
                    ReadingFormat.pages(perDay),
                    ReadingFormat.duration(QuranData.estimatedMinutes(perDay)),
                  ],
                ),
                key: const ValueKey('duration_per_day'),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.signalBlack,
                  height: 1.35,
                ),
              ),
              if (_count > 1) ...[
                const SizedBox(height: 4),
                Text(
                  LocaleKeys.onboarding.series_each.tr(
                    args: ['$_count', ReadingFormat.days(_firstLength)],
                  ),
                  key: const ValueKey('plan_series_summary'),
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.dustyGreenDark,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// A tappable value at the end of a row.
  Widget _valuePill(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.controlSurface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
          color: AppColors.dustyGreenDark,
        ),
      ),
    );
  }

  // --- Reminder ---
  Widget _reminderStep() {
    final locale = context.locale.languageCode;
    Widget note(IconData icon, String text) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: AppColors.dustyGreenDark),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 13.5,
                color: AppColors.secondaryText,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );

    return _step(
      title: LocaleKeys.onboarding.step3_title.tr(),
      subtitle: LocaleKeys.onboarding.step3_desc.tr(),
      button: LocaleKeys.onboarding.review_plan.tr(),
      onPressed: _nextPage,
      children: [
        SoftCard(
          key: const ValueKey('reminder_time_card'),
          gradient: true,
          onTap: _pickReminderTime,
          padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 18),
          child: Column(
            children: [
              const RoundMark(icon: Icons.alarm_rounded, size: 44),
              const SizedBox(height: 12),
              Text(
                AppDateUtils.formatTimeOfDay(_reminderTime, locale),
                style: const TextStyle(
                  fontSize: 38,
                  fontWeight: FontWeight.w700,
                  color: AppColors.signalBlack,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                LocaleKeys.onboarding.tap_to_change.tr(),
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SoftGroup(
          dividerIndent: 48,
          children: [
            note(
              Icons.check_circle_outline_rounded,
              LocaleKeys.onboarding.reminder_note.tr(),
            ),
            note(
              Icons.notifications_none_rounded,
              LocaleKeys.onboarding.permission_note.tr(),
            ),
          ],
        ),
      ],
    );
  }

  // --- Review ---
  Widget _reviewStep() {
    final locale = context.locale.languageCode;
    final isAr = AppLanguage.isArabic(context);
    final length = _firstLength;
    final firstSlot = KhatmahPlan.slots(length).first;
    final firstFrom = QuranData.surahAtPage(firstSlot.start).name(isAr);
    final firstTo = QuranData.surahAtPage(firstSlot.end).name(isAr);
    final perDay = (QuranData.totalPages / length).ceil();

    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 14.5,
              color: AppColors.secondaryText,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: AppColors.signalBlack,
              ),
            ),
          ),
        ],
      ),
    );

    return _step(
      title: LocaleKeys.onboarding.step4_title.tr(),
      subtitle: LocaleKeys.onboarding.step4_desc.tr(),
      button: LocaleKeys.onboarding.start_khatmah.tr(),
      onPressed: _finishAndStart,
      children: [
        SoftCard(
          gradient: true,
          child: Row(
            children: [
              const RoundMark(icon: Icons.auto_stories_rounded, size: 44),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _count > 1
                          ? LocaleKeys.onboarding.series_each.tr(
                              args: ['$_count', ReadingFormat.days(length)],
                            )
                          : ReadingFormat.days(length),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.signalBlack,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      LocaleKeys.onboarding.duration_per_day.tr(
                        args: [
                          ReadingFormat.pages(perDay),
                          ReadingFormat.duration(
                            QuranData.estimatedMinutes(perDay),
                          ),
                        ],
                      ),
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: AppColors.dustyGreenDark,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SoftGroup(
          children: [
            row(
              LocaleKeys.onboarding.duration_label.tr(),
              _count > 1
                  ? LocaleKeys.onboarding.length_each.tr(
                      args: [ReadingFormat.days(length)],
                    )
                  : ReadingFormat.days(length),
            ),
            if (_count > 1) row(LocaleKeys.onboarding.khatmahs.tr(), '$_count'),
            row(
              LocaleKeys.onboarding.start_date.tr(),
              AppDateUtils.formatDateWithYear(_startDate, locale),
            ),
            row(
              LocaleKeys.onboarding.end_date.tr(),
              AppDateUtils.formatDateWithYear(_endDate, locale),
            ),
            row(
              LocaleKeys.onboarding.day1_portion.tr(),
              '$firstFrom ${isAr ? "←" : "→"} $firstTo · '
              '${ReadingFormat.pages(firstSlot.pageCount)}',
            ),
            row(
              LocaleKeys.onboarding.daily_reminder.tr(),
              AppDateUtils.formatTimeOfDay(_reminderTime, locale),
            ),
          ],
        ),
      ],
    );
  }
}

/// Number-of-days input in a sheet above the keyboard. Owns its controller
/// so it is disposed only after the sheet has fully closed.
class _CustomDaysSheet extends StatefulWidget {
  final int initial;
  final int min;
  final int max;

  const _CustomDaysSheet({
    required this.initial,
    this.min = KhatmahPlan.minDays,
    this.max = KhatmahPlan.maxDays,
  });

  @override
  State<_CustomDaysSheet> createState() => _CustomDaysSheetState();
}

class _CustomDaysSheetState extends State<_CustomDaysSheet> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial.toString(),
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _rangeHint => LocaleKeys.onboarding.duration_range_hint.tr(
    args: [widget.min.toString(), widget.max.toString()],
  );

  void _save() {
    final n = int.tryParse(_controller.text.trim());
    if (n == null || n < widget.min || n > widget.max) {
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
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(
                title: LocaleKeys.onboarding.duration_custom_title.tr(),
              ),
              const SizedBox(height: 14),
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
