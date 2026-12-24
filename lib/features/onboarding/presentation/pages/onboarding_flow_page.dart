import 'dart:ui' as ui show TextDirection;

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
import '../../../../core/constants/ramadan.dart';
import '../../../../core/widgets/app_confirmation_sheet.dart';
import '../../../../core/widgets/pull_down_sheet.dart';
import '../../../../core/widgets/soft_ui.dart';
import '../../../challenge/domain/entities/khatmah_series.dart';
import '../../../challenge/presentation/notifiers/challenge_providers.dart';
import '../../../../core/widgets/app_logo.dart';
import '../../../kahf/kahf_friday.dart';
import '../widgets/schedule_sheet.dart';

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

/// The questions, in order.
enum _Step { welcome, length, start, count, reminder, review }

/// Setting up a khatmah, one question at a time. What was answered stays on
/// top, each with a pencil to change it, and the review shows it all.
class _OnboardingFlowPageState extends ConsumerState<OnboardingFlowPage> {
  late final PageController _pageController;
  late int _currentPage;

  final DateTime _today = AppDateUtils.dateOnly(DateTime.now());
  late DateTime _startDate = _today;
  TimeOfDay _reminderTime = const TimeOfDay(hour: 19, minute: 0);

  /// Off when the reminder is skipped: then no permission is asked for either.
  bool _reminderOn = true;

  /// No length looks chosen until the reader has chosen one.
  bool _lengthChosen = false;

  /// The whole period in days: one khatmah, or all of a series.
  int _periodDays = KhatmahPlan.defaultDays;

  /// How many khatmahs fit in the period.
  int _count = 1;

  /// Whether the period is long enough to ask for more than one khatmah.
  bool _asksCount = false;

  /// The juz the reader continues from: 1 unless they began before.
  int _startJuz = 1;

  bool get _continuing => _startJuz > 1;

  /// Al-Kahf on Fridays: inside a Friday's portion where the days allow,
  /// else as a reading of its own.
  late bool _kahf = ref.read(kahfFridayProvider).enabled;

  /// The Friday (as a day from 1) whose portion can hold Al-Kahf, if any.
  int? get _kahfDay => KhatmahPlan.kahfDayFor(
    days: _firstLength,
    start: _startDate,
    fromJuz: _startJuz,
  );

  static const int _maxCount = 10;

  /// Longest period that can be planned at all.
  static const int _maxPeriod = 365;

  List<_Step> get _steps => [
    _Step.welcome,
    _Step.length,
    _Step.start,
    if (_asksCount) _Step.count,
    _Step.reminder,
    _Step.review,
  ];

  // First page shown; a returning user starts at the plan.
  int get _firstPage => widget.returning ? 1 : 0;

  /// The last day: a single khatmah may not need all of a long period.
  DateTime get _endDate => DateTime(
    _startDate.year,
    _startDate.month,
    _startDate.day + _periodDays.clamp(_periodMin, _periodMax) - 1,
  );

  /// Length of the first (or only) khatmah.
  int get _firstLength => KhatmahSeries.lengthFor(_startDate, _endDate, _count);

  /// Longest period the current number of khatmahs allows.
  int get _periodMax => _continuing
      ? KhatmahPlan.maxDaysFrom(_startJuz)
      : (KhatmahPlan.maxDays * _count).clamp(1, _maxPeriod);

  /// Shortest period the current number of khatmahs allows.
  int get _periodMin => KhatmahPlan.minDays * _count;

  bool get _canAddKhatmah =>
      _count < _maxCount && _periodDays >= KhatmahPlan.minDays * (_count + 1);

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
        _setLength(KhatmahPlan.clampDays(previous.totalDays));
        _lengthChosen = true;
        _reminderTime = previous.reminderTime;
      }
      _reminderOn = ref.read(storageServiceProvider).isReminderEnabled;
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _nextPage() {
    if (_currentPage < _steps.length - 1) _goToPage(_currentPage + 1);
  }

  void _goTo(_Step step) => _goToPage(_steps.indexOf(step));

  void _goToPage(int page) => _pageController.animateToPage(
    page,
    duration: const Duration(milliseconds: 280),
    curve: Curves.easeInOut,
  );

  void _setLength(int days) {
    _periodDays = days;
    // In a week or so there is rarely more than one: don't ask. Nor when
    // finishing a khatmah begun before: that is one khatmah.
    _asksCount = !_continuing && days >= KhatmahPlan.defaultDays * 2;
    if (!_asksCount) _count = 1;
    while (_count > 1 && days < KhatmahPlan.minDays * _count) {
      _count--;
    }
  }

  void _chooseLength(int days) {
    setState(() {
      _setLength(days);
      _lengthChosen = true;
    });
    _nextPage();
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

  /// Returns whether a day was chosen. The last day moves along with it.
  Future<bool> _pickStartDate() async {
    final picked = await PickerSheets.date(
      context,
      initial: _startDate,
      first: _today,
      last: DateTime(_today.year, _today.month, _today.day + 365),
    );
    if (picked == null || !mounted) return false;
    setState(() => _startDate = AppDateUtils.dateOnly(picked));
    return true;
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
        initial: _periodDays.clamp(KhatmahPlan.minDays, _maxDays),
        max: _maxDays,
      ),
    );
    if (result != null && mounted) _chooseLength(result);
  }

  /// Longest single khatmah: fewer days when only a little is left to read.
  int get _maxDays => KhatmahPlan.maxDaysFrom(_startJuz);

  /// Where the khatmah begins: the start, or a juz reached before.
  Future<void> _pickStartJuz() async {
    final juz = await showPullDownSheet<int>(
      context,
      builder: (_) => _StartJuzSheet(selected: _startJuz),
    );
    if (juz == null || !mounted) return;
    setState(() {
      _startJuz = juz;
      _setLength(_periodDays.clamp(KhatmahPlan.minDays, _periodMax));
    });
  }

  /// "Juz 13", or "Al-Fatihah" for a khatmah from the start.
  String get _startLabel => _continuing
      ? LocaleKeys.onboarding.juz_number.tr(args: ['$_startJuz'])
      : LocaleKeys.onboarding.from_beginning_short.tr();

  /// Leaves the reminder question with it on or off.
  void _answerReminder(bool on) {
    setState(() => _reminderOn = on);
    _nextPage();
  }

  Future<void> _askReminderPermissions() async {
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
  }

  Future<void> _finishAndStart() async {
    if (_reminderOn) await _askReminderPermissions();
    if (!mounted) return;
    // Saved first: starting the khatmah schedules by it.
    try {
      await ref.read(storageServiceProvider).setReminderEnabled(_reminderOn);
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
    final startJuz = _startJuz;
    final kahf = _kahf;
    try {
      await ref.read(kahfFridayProvider.notifier).setEnabled(kahf);
    } catch (_) {}
    if (!mounted) return;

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
        startJuz: startJuz,
        seriesCount: count,
        seriesEnd: end,
        kahfOnFriday: kahf,
      );
    } else {
      await notifier.startChallenge(
        startDate: startDate,
        reminderTime: _reminderTime,
        totalDays: totalDays,
        startJuz: startJuz,
        seriesCount: count,
        seriesEnd: end,
        kahfOnFriday: kahf,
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
                              Icon(
                                Icons.translate_rounded,
                                size: 14,
                                color: AppColors.dustyGreenDark,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                isAr ? 'English' : 'العربية',
                                style: TextStyle(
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
                    for (final step in _steps)
                      switch (step) {
                        _Step.welcome => _welcomeStep(),
                        _Step.length => _lengthStep(),
                        _Step.start => _startStep(),
                        _Step.count => _countStep(),
                        _Step.reminder => _reminderStep(),
                        _Step.review => _reviewStep(),
                      },
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// A short bar for each question.
  Widget _progress() {
    return SizedBox(
      width: 120,
      child: Row(
        children: [
          for (var i = 1; i < _steps.length; i++) ...[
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
  Widget _step(
    _Step step, {
    required String title,
    String? subtitle,
    required List<Widget> children,
    String? button,
    VoidCallback? onPressed,
    Widget? aboveButton,
    Widget? belowButton,
  }) {
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (step != _Step.length && step != _Step.review) ...[
                  _trail(step),
                  const SizedBox(height: 22),
                ],
                Text(
                  title,
                  style: TextStyle(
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
                    style: TextStyle(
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
        ?aboveButton,
        if (button != null) _bottomButton(button, onPressed),
        ?belowButton,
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
              style: TextStyle(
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
                  decoration: BoxDecoration(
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
                  style: TextStyle(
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

  // --- What was chosen so far ---

  /// The answers given before [step], each with a pencil that leads back to
  /// its question.
  Widget _trail(_Step step) {
    final locale = context.locale.languageCode;
    return SoftGroup(
      children: [
        _answer(
          _Step.length,
          _continuing
              ? '${ReadingFormat.days(_periodDays)} · $_startLabel'
              : ReadingFormat.days(_periodDays),
          step == _Step.start ? null : _dateRange(_startDate, _endDate, locale),
        ),
        if (_asksCount && step.index > _Step.count.index)
          _answer(_Step.count, ReadingFormat.khatmahs(_count)),
      ],
    );
  }

  Widget _answer(_Step step, String text, [String? detail]) {
    return Semantics(
      button: true,
      child: InkWell(
        key: ValueKey('edit_${step.name}'),
        onTap: () => _goTo(step),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      text,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.signalBlack,
                      ),
                    ),
                    if (detail != null)
                      Text(
                        detail,
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const RoundMark(icon: Icons.edit_outlined, size: 34),
            ],
          ),
        ),
      ),
    );
  }

  String _dateRange(DateTime from, DateTime to, String locale) =>
      '${AppDateUtils.formatShortDate(from, locale)} – '
      '${AppDateUtils.formatShortDate(to, locale)}';

  /// "Today", "Tomorrow" or the date.
  String _dayName(DateTime day, String locale) =>
      switch (AppDateUtils.calendarDaysBetween(DateTime.now(), day)) {
        0 => LocaleKeys.onboarding.option_today.tr(),
        1 => LocaleKeys.onboarding.option_tomorrow.tr(),
        _ => AppDateUtils.formatShortDate(day, locale),
      };

  /// "About 21 pages a day (~32m)" for a khatmah of [days].
  String _perDay(int days) {
    final pages = (KhatmahPlan.pagesFrom(_startJuz) / days).ceil();
    return LocaleKeys.onboarding.duration_per_day.tr(
      args: [
        ReadingFormat.pages(pages),
        ReadingFormat.duration(QuranData.estimatedMinutes(pages)),
      ],
    );
  }

  /// One answer to a question. Tapping it is the answer: no button to press.
  Widget _choice({
    Key? key,
    IconData? icon,
    required String title,
    String? subtitle,
    bool strongSubtitle = false,
    bool selected = false,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      child: Container(
        color: selected ? AppColors.softTint : null,
        padding: EdgeInsets.symmetric(
          horizontal: 16,
          vertical: icon == null ? 13 : 18,
        ),
        child: Row(
          children: [
            if (icon != null) ...[
              RoundMark(icon: icon, size: 42),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.signalBlack,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: strongSubtitle ? FontWeight.w700 : null,
                        color: strongSubtitle
                            ? AppColors.signalBlack
                            : AppColors.textMuted,
                        height: 1.35,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- How long ---
  Widget _lengthStep() {
    final isAr = AppLanguage.isArabic(context);
    final isCustom =
        _lengthChosen && !KhatmahPlan.presets.contains(_periodDays);
    return _step(
      _Step.length,
      title: LocaleKeys.onboarding.duration_title.tr(),
      children: [
        SoftGroup(
          children: [
            for (final d in KhatmahPlan.presets)
              if (d <= _maxDays)
              _choice(
                key: ValueKey('duration_$d'),
                title: ReadingFormat.days(d),
                subtitle: _perDay(d),
                // Hours of reading every day: not to be missed.
                strongSubtitle: d == KhatmahPlan.minDays,
                selected: _lengthChosen && _periodDays == d,
                onTap: () => _chooseLength(d),
              ),
            _choice(
              key: const ValueKey('duration_custom'),
              title: isCustom
                  ? ReadingFormat.days(_periodDays)
                  : LocaleKeys.onboarding.duration_custom.tr(),
              subtitle: isCustom
                  ? _perDay(KhatmahPlan.clampDays(_periodDays))
                  : null,
              selected: isCustom,
              onTap: _pickCustomDays,
            ),
          ],
        ),
        // Most begin at the start; the few who began before can say where
        // they are, and the days above count only what is left.
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const ValueKey('start_juz'),
            onPressed: _pickStartJuz,
            icon: Icon(
              _continuing ? Icons.bookmark_rounded : Icons.bookmark_add_outlined,
              size: 18,
            ),
            label: Text(
              _continuing
                  ? LocaleKeys.onboarding.continuing_from.tr(args: ['$_startJuz'])
                  : LocaleKeys.onboarding.already_started.tr(),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          LocaleKeys.onboarding.duration_estimate.tr(),
          style: TextStyle(
            fontSize: 13,
            color: AppColors.textMuted,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 14),
        Text(
          '${LocaleKeys.onboarding.duration_hadith.tr()}  '
          '${LocaleKeys.onboarding.duration_hadith_ref.tr()}',
          style: AppTypography.scholarlyQuote(
            AppColors.textMuted,
            isAr,
          ).copyWith(fontSize: isAr ? 14 : 12.5, height: 1.5),
        ),
      ],
    );
  }

  // --- First day ---
  Widget _startStep() {
    final locale = context.locale.languageCode;
    final tomorrow = DateTime(_today.year, _today.month, _today.day + 1);
    final other = _startDate.isAfter(tomorrow);
    void choose(DateTime day) {
      setState(() => _startDate = day);
      _nextPage();
    }

    return _step(
      _Step.start,
      title: LocaleKeys.onboarding.step2_title.tr(),
      children: [
        SoftGroup(
          children: [
            for (final (i, day) in [_today, tomorrow].indexed)
              _choice(
                key: ValueKey('start_$i'),
                title: _dayName(day, locale),
                subtitle: AppDateUtils.formatDateWithYear(day, locale),
                selected: _startDate == day,
                onTap: () => choose(day),
              ),
            _choice(
              key: const ValueKey('start_other'),
              title: LocaleKeys.onboarding.option_future.tr(),
              subtitle: other
                  ? AppDateUtils.formatDateWithYear(_startDate, locale)
                  : null,
              selected: other,
              onTap: () async {
                if (await _pickStartDate()) _nextPage();
              },
            ),
          ],
        ),
      ],
    );
  }

  // --- How many khatmahs in these dates ---
  Widget _countStep() {
    Widget button(IconData icon, String tip, VoidCallback? onTap, Key key) {
      return IconButton(
        key: key,
        onPressed: onTap,
        tooltip: tip,
        icon: Icon(icon, size: 24),
        style: IconButton.styleFrom(
          backgroundColor: AppColors.paper,
          foregroundColor: AppColors.dustyGreenDark,
          disabledBackgroundColor: AppColors.paper.withValues(alpha: 0.5),
          disabledForegroundColor: AppColors.mistGray,
          minimumSize: const Size(52, 52),
        ),
      );
    }

    return _step(
      _Step.count,
      title: LocaleKeys.onboarding.count_title.tr(),
      button: LocaleKeys.onboarding.continue_button.tr(),
      onPressed: _nextPage,
      children: [
        SoftCard(
          gradient: true,
          padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 18),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  button(
                    Icons.remove_rounded,
                    LocaleKeys.onboarding.fewer_khatmahs.tr(),
                    _count > 1 ? () => setState(() => _count--) : null,
                    const ValueKey('plan_count_minus'),
                  ),
                  SizedBox(
                    width: 96,
                    child: Text(
                      '$_count',
                      key: const ValueKey('plan_count'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 52,
                        fontWeight: FontWeight.w700,
                        color: AppColors.signalBlack,
                        height: 1.1,
                      ),
                    ),
                  ),
                  button(
                    Icons.add_rounded,
                    LocaleKeys.onboarding.more_khatmahs.tr(),
                    _canAddKhatmah ? () => setState(() => _count++) : null,
                    const ValueKey('plan_count_plus'),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              // What that asks of each day.
              Text(
                _perDay(_firstLength),
                key: const ValueKey('duration_per_day'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.signalBlack,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _lengthSummary,
                key: const ValueKey('plan_series_summary'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.dustyGreenDark,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// "29 days", "3 khatmahs, 10 days each", or "about 15 days each" when the
  /// days don't share out evenly.
  String get _lengthSummary {
    final days = ReadingFormat.days(_firstLength);
    if (_count == 1) return days;
    final even =
        KhatmahSeries.daysInclusive(_startDate, _endDate) ==
        _firstLength * _count;
    return (even
            ? LocaleKeys.onboarding.series_each
            : LocaleKeys.onboarding.series_about)
        .tr(args: [ReadingFormat.khatmahs(_count), days]);
  }

  /// How the dates stand to Ramadan, when it is near them.
  String? _ramadanNote(String locale) {
    final ramadan = Ramadan.around(_startDate);
    if (ramadan == null) return null;
    String day(DateTime d) => AppDateUtils.formatShortDate(d, locale);
    if (!_startDate.isBefore(ramadan.start)) {
      return _endDate.isAfter(ramadan.last)
          ? LocaleKeys.ramadan.ends_during.tr(args: [day(ramadan.last)])
          : LocaleKeys.ramadan.inside.tr();
    }
    if (!_endDate.isBefore(ramadan.start)) {
      return LocaleKeys.ramadan.begins_during.tr(args: [day(ramadan.start)]);
    }
    final gap = AppDateUtils.calendarDaysBetween(_endDate, ramadan.start);
    return gap > 30
        ? null
        : LocaleKeys.ramadan.before.tr(args: [ReadingFormat.days(gap)]);
  }

  /// Sad 29, exactly as in the Madinah mushaf.
  static const String _reflectionAyah =
      'كِتَٰبٌ أَنزَلۡنَٰهُ إِلَيۡكَ مُبَٰرَكٞ لِّيَدَّبَّرُوٓاْ ءَايَٰتِهِۦ وَلِيَتَذَكَّرَ أُوْلُواْ ٱلۡأَلۡبَٰبِ ٢٩';

  /// Why we read, before the khatmah begins.
  Widget _reflection() {
    return Column(
      key: const ValueKey('reflection'),
      children: [
        Text(
          LocaleKeys.onboarding.reflect.tr(),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: AppColors.dustyGreenDark,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _reflectionAyah,
          textAlign: TextAlign.center,
          textDirection: ui.TextDirection.rtl,
          style: TextStyle(
            fontFamily: 'UthmanicHafs',
            fontSize: 22,
            height: 1.65,
            color: AppColors.signalBlack,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'سورة ص',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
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
        style: TextStyle(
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
              style: TextStyle(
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
      _Step.reminder,
      title: LocaleKeys.onboarding.step3_title.tr(),
      button: LocaleKeys.onboarding.review_plan.tr(),
      onPressed: () => _answerReminder(true),
      belowButton: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextButton(
          key: const ValueKey('skip_reminder'),
          onPressed: () => _answerReminder(false),
          child: Text(LocaleKeys.onboarding.skip_reminder.tr()),
        ),
      ),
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
                AppDateUtils.formatTimeOfDay(_reminderTime, locale, MediaQuery.alwaysUse24HourFormatOf(context)),
                style: TextStyle(
                  fontSize: 38,
                  fontWeight: FontWeight.w700,
                  color: AppColors.signalBlack,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                LocaleKeys.onboarding.tap_to_change.tr(),
                style: TextStyle(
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

  /// The first three days' pages, and the way to all of them.
  Widget _schedulePreview() {
    final label = TextStyle(fontSize: 14.5, color: AppColors.secondaryText);
    return SoftGroup(
      children: [
        for (final (i, pages)
            in KhatmahPlan.slots(
              _firstLength,
              fromJuz: _startJuz,
              kahfDay: _kahf ? _kahfDay : null,
            ).take(3).indexed)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Row(
              children: [
                Text(
                  LocaleKeys.common.day_number.tr(args: ['${i + 1}']),
                  style: label,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    LocaleKeys.common.page_range.tr(
                      args: ['${pages.start}', '${pages.end}'],
                    ),
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.signalBlack,
                    ),
                  ),
                ),
              ],
            ),
          ),
        InkWell(
          key: const ValueKey('view_schedule'),
          onTap: () => ScheduleSheet.show(
            context,
            start: _startDate,
            end: _endDate,
            count: _count,
            startJuz: _startJuz,
            kahfOnFriday: _kahf,
          ),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 13, 10, 13),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    LocaleKeys.onboarding.view_schedule.tr(),
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.dustyGreenDark,
                    ),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 22,
                  color: AppColors.dustyGreenDark,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Where Al-Kahf goes on Fridays.
  String _kahfNote(String locale) {
    final day = _kahfDay;
    if (day == null) return LocaleKeys.kahf.own.tr();
    DateTime date(int day) =>
        DateTime(_startDate.year, _startDate.month, _startDate.day + day - 1);
    final fridays = [
      for (var d = 1; d <= _firstLength; d++)
        if (KahfFriday.isFriday(date(d))) d,
    ].length;
    return [
      LocaleKeys.kahf.in_plan.tr(
        args: [AppDateUtils.formatDate(date(day), locale)],
      ),
      if (fridays > 1) LocaleKeys.kahf.others.tr(),
    ].join('\n');
  }

  Widget _kahfRow(String locale) => MergeSemantics(
    child: InkWell(
      onTap: () => setState(() => _kahf = !_kahf),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 9, 10, 9),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    LocaleKeys.kahf.title.tr(),
                    style: TextStyle(
                      fontSize: 14.5,
                      color: AppColors.secondaryText,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _kahfNote(locale),
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Switch(
              key: const ValueKey('plan_kahf'),
              value: _kahf,
              activeThumbColor: AppColors.buttonText,
              activeTrackColor: AppColors.ink,
              onChanged: (on) => setState(() => _kahf = on),
            ),
          ],
        ),
      ),
    ),
  );

  // --- Review ---
  Widget _reviewStep() {
    final locale = context.locale.languageCode;
    final ramadanNote = _ramadanNote(locale);

    // A value in a pill can be changed right here.
    Widget row(String label, String value, {Key? key, VoidCallback? onTap}) =>
        InkWell(
          key: key,
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 16,
              vertical: onTap == null ? 14 : 9,
            ),
            child: Row(
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 14.5,
                    color: AppColors.secondaryText,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    // Shrinks rather than overflows at a large font.
                    child: onTap != null
                        ? FittedBox(
                            fit: BoxFit.scaleDown,
                            child: _valuePill(value),
                          )
                        : Text(
                            value,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.signalBlack,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        );

    return _step(
      _Step.review,
      title: LocaleKeys.onboarding.step4_title.tr(),
      button: LocaleKeys.onboarding.start_khatmah.tr(),
      onPressed: _finishAndStart,
      aboveButton: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
        child: Text(
          LocaleKeys.onboarding.begins_on.tr(
            args: [AppDateUtils.formatDate(_startDate, locale)],
          ),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: AppColors.textMuted),
        ),
      ),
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
                      _lengthSummary,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.signalBlack,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _perDay(_firstLength),
                      style: TextStyle(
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
              LocaleKeys.onboarding.begins_at.tr(),
              _startLabel,
              key: const ValueKey('plan_start_juz'),
              onTap: _pickStartJuz,
            ),
            row(
              LocaleKeys.onboarding.start_date.tr(),
              AppDateUtils.formatDateWithYear(_startDate, locale),
              key: const ValueKey('plan_start'),
              onTap: _pickStartDate,
            ),
            row(
              LocaleKeys.onboarding.end_date.tr(),
              AppDateUtils.formatDateWithYear(_endDate, locale),
              key: const ValueKey('plan_end'),
              onTap: _pickEndDate,
            ),
            if (_asksCount)
              row(
                LocaleKeys.onboarding.khatmahs.tr(),
                '$_count',
                onTap: () => _goTo(_Step.count),
              ),
            row(
              LocaleKeys.onboarding.daily_reminder.tr(),
              _reminderOn
                  ? AppDateUtils.formatTimeOfDay(_reminderTime, locale, MediaQuery.alwaysUse24HourFormatOf(context))
                  : LocaleKeys.onboarding.reminder_off.tr(),
              key: const ValueKey('plan_reminder'),
              onTap: () => _goTo(_Step.reminder),
            ),
            _kahfRow(locale),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          [LocaleKeys.onboarding.days_included.tr(), ?ramadanNote].join('\n'),
          style: TextStyle(
            fontSize: 13,
            color: AppColors.textMuted,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 16),
        _schedulePreview(),
        const SizedBox(height: 18),
        _reflection(),
      ],
    );
  }
}

/// Number-of-days input in a sheet above the keyboard. Owns its controller
/// so it is disposed only after the sheet has fully closed.
/// Where an unfinished khatmah continues from: the start, or a juz.
class _StartJuzSheet extends StatelessWidget {
  final int selected;

  const _StartJuzSheet({required this.selected});

  @override
  Widget build(BuildContext context) {
    Widget juz(int n) {
      final on = n == selected;
      return Semantics(
        button: true,
        selected: on,
        label: LocaleKeys.onboarding.juz_number.tr(args: ['$n']),
        excludeSemantics: true,
        child: InkWell(
          key: ValueKey('juz_$n'),
          customBorder: const CircleBorder(),
          onTap: () => Navigator.of(context).pop(n),
          child: Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: on ? AppColors.dustyGreen : AppColors.softTint,
            ),
            child: Text(
              '$n',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: on ? Colors.white : AppColors.signalBlack,
              ),
            ),
          ),
        ),
      );
    }

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetHeader(title: LocaleKeys.onboarding.start_juz_title.tr()),
            const SizedBox(height: 6),
            Text(
              LocaleKeys.onboarding.start_juz_hint.tr(),
              style: TextStyle(
                fontSize: 13.5,
                color: AppColors.textMuted,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 14),
            SoftGroup(
              children: [
                InkWell(
                  key: const ValueKey('juz_1'),
                  onTap: () => Navigator.of(context).pop(1),
                  child: Container(
                    color: selected == 1 ? AppColors.softTint : null,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            LocaleKeys.onboarding.from_beginning.tr(),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: AppColors.signalBlack,
                            ),
                          ),
                        ),
                        if (selected == 1)
                          Icon(
                            Icons.check_rounded,
                            color: AppColors.dustyGreen,
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                for (var n = 2; n <= KhatmahPlan.totalJuz; n++) juz(n),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CustomDaysSheet extends StatefulWidget {
  final int initial;

  /// Most days allowed: fewer when only a little is left to read.
  final int max;

  const _CustomDaysSheet({required this.initial, this.max = KhatmahPlan.maxDays});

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
    args: ['${KhatmahPlan.minDays}', '${widget.max}'],
  );

  void _save() {
    final n = int.tryParse(_controller.text.trim());
    if (n == null || n < KhatmahPlan.minDays || n > widget.max) {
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
