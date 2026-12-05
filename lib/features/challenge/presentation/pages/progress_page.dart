import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/localization/app_language.dart';
import '../../../../core/localization/locale_keys.g.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/date_utils.dart';
import '../../../../core/utils/reading_format.dart';
import '../../domain/entities/challenge.dart';
import '../../domain/entities/day_portion.dart';
import '../notifiers/challenge_notifier.dart';
import '../notifiers/challenge_providers.dart';
import '../widgets/circular_progress_badge.dart';
import '../widgets/lifetime_stats_card.dart';
import '../widgets/portion_actions.dart';
import '../../../../core/widgets/soft_ui.dart';

enum DayStatus { completed, today, upcoming, missed }

enum JourneyStep {
  whatDoIDoNow, // Step 1: Your Journey
  whereAmIInThePlan, // Step 2: Journey Detail
}

class ProgressPage extends ConsumerStatefulWidget {
  final VoidCallback onStartNewKhatmah;
  final VoidCallback? onBackToHome;
  final JourneyStep initialStep;

  /// Whether this tab is visible. Back-button interception is only active
  /// while it is, so it never traps the user on other tabs.
  final bool isCurrentTab;

  const ProgressPage({
    super.key,
    required this.onStartNewKhatmah,
    this.onBackToHome,
    this.initialStep = JourneyStep.whatDoIDoNow,
    this.isCurrentTab = true,
  });

  @override
  ConsumerState<ProgressPage> createState() => ProgressPageState();
}

class ProgressPageState extends ConsumerState<ProgressPage> {
  late JourneyStep _currentStep;
  bool _openedFromHome = false;
  final Set<String> _expandedCycleIds = <String>{};
  final Set<DateTime> _openFolds = <DateTime>{};

  @override
  void initState() {
    super.initState();
    _currentStep = widget.initialStep;
  }

  void resetToStep1() {
    if (_currentStep != JourneyStep.whatDoIDoNow || _openedFromHome) {
      if (mounted) {
        setState(() {
          _currentStep = JourneyStep.whatDoIDoNow;
          _openedFromHome = false;
        });
      }
    }
  }

  void openStep2FromHome() {
    if (mounted) {
      setState(() {
        _currentStep = JourneyStep.whereAmIInThePlan;
        _openedFromHome = true;
      });
    }
  }

  void _toggleCycleExpansion(String cycleId) {
    setState(() {
      if (_expandedCycleIds.contains(cycleId)) {
        _expandedCycleIds.remove(cycleId);
      } else {
        _expandedCycleIds.add(cycleId);
      }
    });
  }

  void _openPortionDetail(
    BuildContext context,
    DayPortion portion,
    Challenge targetChallenge,
  ) {
    PortionActions.showDetail(
      context,
      ref,
      challenge: targetChallenge,
      portion: portion,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(challengeStateProvider);
    final notifier = ref.read(challengeStateProvider.notifier);
    final challenge = state.challenge;
    final theme = Theme.of(context);
    final isAr = AppLanguage.isArabic(context);
    final locale = context.locale.languageCode;

    final historyChallenges = state.history;

    final challengeMap = <String, Challenge>{};
    if (challenge != null) {
      challengeMap[challenge.id] = challenge;
    }
    for (final c in historyChallenges) {
      challengeMap.putIfAbsent(c.id, () => c);
    }
    final allChallenges = challengeMap.values.toList();

    if (challenge == null && allChallenges.isEmpty) {
      return Scaffold(
        appBar: AppBar(
          title: Text(
            LocaleKeys.progress.title.tr(),
            style: AppTypography.appBarTitle(AppColors.signalBlack, isAr),
          ),
        ),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                LocaleKeys.home.concluded_desc.tr(),
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: widget.onStartNewKhatmah,
                child: Text(LocaleKeys.onboarding.step1_cta.tr()),
              ),
            ],
          ),
        ),
      );
    }

    final activeCycle = challenge ?? allChallenges.first;
    final currentDay = activeCycle.currentDayNumber;
    final completedCount = activeCycle.completedPortionsCount;
    final isFinished =
        challenge != null &&
        (challenge.isAllPortionsCompleted || challenge.isExpired);

    return PopScope(
      canPop: !widget.isCurrentTab,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_currentStep == JourneyStep.whereAmIInThePlan) {
          if (_openedFromHome && widget.onBackToHome != null) {
            widget.onBackToHome!();
          } else {
            setState(() {
              _currentStep = JourneyStep.whatDoIDoNow;
            });
          }
        } else {
          if (widget.onBackToHome != null) {
            widget.onBackToHome!();
          }
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.paper,
        appBar: _buildAppBar(context, isAr),
        body: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            20,
            14,
            20,
            14 + MediaQuery.paddingOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Concluded / Expired Banner (Preserved for tests & state clarity)
              if (isFinished) ...[
                _buildConcludedBanner(context, challenge, completedCount, isAr),
                const SizedBox(height: 18),
              ],

              // 2-Step Conditional Rendering
              if (_currentStep == JourneyStep.whatDoIDoNow)
                _buildStep1WhatDoIDoNow(
                  context: context,
                  challenge: activeCycle,
                  currentDay: currentDay,
                  completedCount: completedCount,
                  notifier: notifier,
                  isAr: isAr,
                  locale: locale,
                )
              else
                _buildStep2WhereAmIInThePlan(
                  context: context,
                  challenge: activeCycle,
                  allChallenges: allChallenges,
                  currentDay: currentDay,
                  completedCount: completedCount,
                  notifier: notifier,
                  isAr: isAr,
                  locale: locale,
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // APP BARS
  // ───────────────────────────────────────────────────────────────────────────

  PreferredSizeWidget _buildAppBar(BuildContext context, bool isAr) {
    if (_currentStep == JourneyStep.whatDoIDoNow) {
      return AppBar(
        backgroundColor: AppColors.paper,
        elevation: 0,
        scrolledUnderElevation: 0,
        automaticallyImplyLeading: false,
        titleSpacing: 20,
        title: Row(
          children: [
            // App Logo Badge
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppColors.dustyGreenDark,
                borderRadius: BorderRadius.circular(AppColors.standardRadius),
              ),
              alignment: Alignment.center,
              child: const Icon(
                Icons.menu_book_rounded,
                color: Colors.white,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    LocaleKeys.progress.title.tr(),
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: AppColors.signalBlack,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    switch (ref.read(challengeStateProvider).challenge) {
                      final c? => LocaleKeys.progress.length_days.tr(
                        args: [ReadingFormat.days(c.totalDays)],
                      ),
                      null => '',
                    },
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w400,
                      color: AppColors.secondaryText,
                      height: 1.15,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 18),
            child: Tooltip(
              message: LocaleKeys.progress.plan_details.tr(),
              child: InkWell(
                key: const Key('journey_full_plan_button'),
                onTap: () {
                  setState(() {
                    _currentStep = JourneyStep.whereAmIInThePlan;
                  });
                },
                borderRadius: BorderRadius.circular(AppColors.standardRadius),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.paper,
                    borderRadius: BorderRadius.circular(
                      AppColors.standardRadius,
                    ),
                    border: Border.all(color: AppColors.mistGray),
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.calendar_view_month_rounded,
                    color: AppColors.signalBlack,
                    size: 20,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    } else {
      // Step 2 AppBar: centred title with a back arrow.
      return AppBar(
        backgroundColor: AppColors.paper,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          key: const Key('journey_step2_back_button'),
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 24,
            color: AppColors.signalBlack,
          ),
          onPressed: () {
            if (_openedFromHome && widget.onBackToHome != null) {
              widget.onBackToHome!();
            } else {
              setState(() {
                _currentStep = JourneyStep.whatDoIDoNow;
              });
            }
          },
        ),
        centerTitle: true,
        title: Text(
          LocaleKeys.progress.journey_title_step2.tr(),
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.signalBlack,
          ),
        ),
      );
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // STEP 1: "WHAT DO I DO NOW?"
  // ───────────────────────────────────────────────────────────────────────────

  Widget _buildStep1WhatDoIDoNow({
    required BuildContext context,
    required Challenge challenge,
    required int currentDay,
    required int completedCount,
    required ChallengeNotifier notifier,
    required bool isAr,
    required String locale,
  }) {
    // Same count as the Today header: days after today.
    final daysRemaining = challenge.daysRemaining;
    final quranPercent = challenge.isAllPortionsCompleted
        ? 100
        : challenge.totalPages == 0
        ? 0
        : (challenge.pagesRead * 100 ~/ challenge.totalPages).clamp(0, 99);
    final daysLeft = daysRemaining > 1
        ? LocaleKeys.progress.days_remaining_count.tr(
            args: [ReadingFormat.days(daysRemaining)],
          )
        : daysRemaining == 1
        ? LocaleKeys.progress.day_remaining_single.tr()
        : LocaleKeys.progress.ends_today.tr();
    final daysRead = LocaleKeys.progress.days_read.tr(
      args: ['$completedCount', ReadingFormat.days(challenge.totalDays)],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // This khatmah at a glance; a tap opens the full Journey.
        Material(
          color: Colors.transparent,
          child: InkWell(
            key: const Key('journey_summary_card'),
            onTap: () =>
                setState(() => _currentStep = JourneyStep.whereAmIInThePlan),
            borderRadius: BorderRadius.circular(20),
            child: Ink(
              padding: const EdgeInsets.fromLTRB(16, 16, 10, 16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: AlignmentDirectional.topStart,
                  end: AlignmentDirectional.bottomEnd,
                  colors: [Color(0xFFEFF6F2), Color(0xFFF8F5EC)],
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  // How much of the Quran is actually read: pages, bookmarks
                  // and sittings included, not days ticked off.
                  CircularProgressBadge(
                    completed: quranPercent,
                    total: 100,
                    centerLabel: '$quranPercent%',
                    // Just the share read; the card says what of.
                    sublabel: '',
                    size: 68,
                    strokeWidth: 6.0,
                    progressColor: AppColors.dustyGreenDark,
                    trackColor: Colors.white,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          LocaleKeys.progress.current_cycle.tr(),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.signalBlack,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          LocaleKeys.progress.juz_read.tr(
                            args: ['${challenge.juzRead}'],
                          ),
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.dustyGreenDark,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          challenge.isAllPortionsCompleted
                              ? daysRead
                              : '$daysRead · $daysLeft',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.secondaryText,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.dustyGreenDark,
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 26),

        Text(
          LocaleKeys.progress.todays_journey.tr(),
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: AppColors.signalBlack,
          ),
        ),
        const SizedBox(height: 10),

        // Every day in one soft list; today is tinted.
        Container(
          decoration: BoxDecoration(
            color: AppColors.paper,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.secondaryNeutral),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < challenge.portions.length; i++) ...[
                if (i > 0)
                  const Divider(
                    height: 1,
                    thickness: 1,
                    indent: 64,
                    color: AppColors.secondaryNeutral,
                  ),
                _buildStep1PortionCard(
                  context,
                  portion: challenge.portions[i],
                  portionDate: challenge.dateForDay(i + 1),
                  status: challenge.portions[i].isCompleted
                      ? DayStatus.completed
                      : challenge.portions[i].dayNumber == currentDay &&
                            challenge.isActive
                      ? DayStatus.today
                      : challenge.portions[i].dayNumber < currentDay
                      ? DayStatus.missed
                      : DayStatus.upcoming,
                  isAr: isAr,
                  locale: locale,
                  onTap: () => _openPortionDetail(
                    context,
                    challenge.portions[i],
                    challenge,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  /// One day: a round mark (number, or a check once read), what to read,
  /// and when. Only today and missed days carry a word.
  Widget _buildStep1PortionCard(
    BuildContext context, {
    required DayPortion portion,
    required DateTime portionDate,
    required DayStatus status,
    required bool isAr,
    required String locale,
    required VoidCallback onTap,
  }) {
    final isToday = status == DayStatus.today;
    final isCompleted = status == DayStatus.completed;
    final isMissed = status == DayStatus.missed;

    final Widget mark = Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isToday || isCompleted
            ? AppColors.dustyGreenDark
            : const Color(0xFFF2F5F3),
      ),
      child: isCompleted
          ? const Icon(Icons.check_rounded, size: 18, color: Colors.white)
          : Text(
              '${portion.dayNumber}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: isToday
                    ? Colors.white
                    : isMissed
                    ? AppColors.textMuted
                    : AppColors.signalBlack,
              ),
            ),
    );

    Widget? trailing;
    if (isToday) {
      trailing = Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
          color: AppColors.dustyGreenDark,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          LocaleKeys.common.today.tr(),
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      );
    } else if (isMissed) {
      trailing = Text(
        LocaleKeys.common.missed.tr(),
        style: const TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: AppColors.textMuted,
        ),
      );
    }

    return InkWell(
      onTap: onTap,
      child: Container(
        color: isToday ? const Color(0xFFF1F7F3) : null,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Row(
          children: [
            mark,
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isAr ? portion.rangeDisplayAr : portion.rangeDisplay,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: isCompleted || isMissed
                          ? AppColors.secondaryText
                          : AppColors.signalBlack,
                      fontFamily: isAr ? 'Tajawal' : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${AppDateUtils.formatShortDate(portionDate, locale)} • '
                    '${ReadingFormat.pagesAndTime(portion.pageCount, portion.estimatedMinutes)}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 8), trailing],
          ],
        ),
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // STEP 2: "WHERE AM I IN THE PLAN?"
  // ───────────────────────────────────────────────────────────────────────────

  Widget _buildStep2WhereAmIInThePlan({
    required BuildContext context,
    required Challenge challenge,
    required List<Challenge> allChallenges,
    required int currentDay,
    required int completedCount,
    required ChallengeNotifier notifier,
    required bool isAr,
    required String locale,
  }) {
    // Number every khatmah once, oldest first, so each keeps its number.
    final chronological = [...allChallenges]
      ..sort((a, b) {
        final byStart = a.startDate.compareTo(b.startDate);
        return byStart != 0 ? byStart : a.createdAt.compareTo(b.createdAt);
      });
    final numberOf = {
      for (var i = 0; i < chronological.length; i++) chronological[i].id: i + 1,
    };
    // A khatmah left unfinished when a newer one began ends the day before
    // that one, so the dates in the list don't overlap.
    final endOf = <String, DateTime>{};
    for (var i = 0; i < chronological.length; i++) {
      final c = chronological[i];
      var end = c.dateForDay(c.totalDays);
      if (i + 1 < chronological.length && !c.isAllPortionsCompleted) {
        final nextStart = chronological[i + 1].startDate;
        final dayBefore = DateTime(
          nextStart.year,
          nextStart.month,
          nextStart.day - 1,
        );
        if (dayBefore.isBefore(end)) {
          end = dayBefore.isBefore(c.startDate) ? c.startDate : dayBefore;
        }
      }
      endOf[c.id] = end;
    }
    final newestFirst = chronological.reversed.toList();
    final currentId = ref.read(challengeStateProvider).challenge?.id;

    // Started and left before reading anything.
    bool earlyRestart(Challenge c) =>
        c.id != currentId && !c.isAllPortionsCompleted && c.pagesRead == 0;
    final byMonth = <DateTime, List<Challenge>>{};
    for (final c in newestFirst) {
      byMonth
          .putIfAbsent(DateTime(c.startDate.year, c.startDate.month), () => [])
          .add(c);
    }
    final months = byMonth.keys.toList();
    Widget cycleRow(Challenge cycle) => _buildExpandableCycleCard(
          context: context,
          cycle: cycle,
          cycleNumber: numberOf[cycle.id]!,
          shownEnd: endOf[cycle.id]!,
          isCurrent: cycle.id == currentId,
          isExpanded: _expandedCycleIds.contains(cycle.id),
          onToggle: () => _toggleCycleExpansion(cycle.id),
          notifier: notifier,
          isAr: isAr,
          locale: locale,
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LifetimeStatsCard(challenges: allChallenges),
        const SizedBox(height: 26),
        SectionTitle(LocaleKeys.progress.all_title.tr()),
        // By the month each began, newest first. Khatmahs left before any
        // reading fold into one line per month.
        for (final month in months) ...[
          GroupLabel(AppDateUtils.formatMonthYear(month, locale)),
          SoftGroup(
            dividerIndent: 62,
            children: [
              for (final cycle in byMonth[month]!.where((c) => !earlyRestart(c)))
                cycleRow(cycle),
              if (byMonth[month]!.where(earlyRestart).toList()
                  case final restarts when restarts.isNotEmpty) ...[
                _restartsFold(
                  key: Key('journey_restarts_${month.year}_${month.month}'),
                  count: restarts.length,
                  open: _openFolds.contains(month),
                  onTap: () => setState(() {
                    if (!_openFolds.remove(month)) _openFolds.add(month);
                  }),
                ),
                if (_openFolds.contains(month))
                  for (final cycle in restarts) cycleRow(cycle),
              ],
            ],
          ),
          const SizedBox(height: 18),
        ],
        const SizedBox(height: 24),
      ],
    );
  }

  /// "4 restarted early", opening to show them.
  Widget _restartsFold({
    required Key key,
    required int count,
    required bool open,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            const SizedBox(
              width: 34,
              child: Center(
                child: RoundMark(
                    icon: Icons.replay_rounded, muted: true, size: 30),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                LocaleKeys.progress.restarted_early.tr(args: ['$count']),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textMuted,
                ),
              ),
            ),
            AnimatedRotation(
              turns: open ? 0.5 : 0,
              duration: const Duration(milliseconds: 220),
              child: const Icon(Icons.keyboard_arrow_down_rounded,
                  size: 20, color: AppColors.secondaryText),
            ),
          ],
        ),
      ),
    );
  }

  /// One khatmah: a clear mark, its number and dates, how it stands, and
  /// its days when opened.
  Widget _buildExpandableCycleCard({
    required BuildContext context,
    required Challenge cycle,
    required int cycleNumber,
    required DateTime shownEnd,
    required bool isCurrent,
    required bool isExpanded,
    required VoidCallback onToggle,
    required ChallengeNotifier notifier,
    required bool isAr,
    required String locale,
  }) {
    final theme = Theme.of(context);
    final cycleCurrentDay = cycle.currentDayNumber;
    final done = cycle.isAllPortionsCompleted;

    // A khatmah replaced by a newer one never counts as running, even while
    // its original dates are still going.
    final running = isCurrent && cycle.isActive;
    final upcoming = isCurrent && cycle.isUpcoming;

    final String status = done
        ? LocaleKeys.common.completed.tr()
        : running
        ? LocaleKeys.progress.in_progress.tr()
        : upcoming
        ? LocaleKeys.progress.not_started.tr()
        : LocaleKeys.progress.not_finished.tr();
    final String? count = done || upcoming
        ? null
        : LocaleKeys.progress.past_partial.tr(
            args: [
              '${cycle.completedPortionsCount}',
              ReadingFormat.days(cycle.totalDays),
            ],
          );

    final Widget mark = done
        ? const RoundMark(icon: Icons.check_rounded, filled: true, size: 34)
        : SizedBox.square(
            dimension: 30,
            child: CircularProgressIndicator(
              value: cycle.totalPages == 0
                  ? 0
                  : cycle.pagesRead / cycle.totalPages,
              strokeWidth: 3.5,
              strokeCap: StrokeCap.round,
              color: running
                  ? AppColors.dustyGreenDark
                  : AppColors.statusMissed,
              backgroundColor: AppColors.secondaryNeutral,
            ),
          );

    return Container(
      key: Key('journey_cycle_${cycle.id}'),
      width: double.infinity,
      // Finished khatmahs are tinted, like today's row on the Journey.
      color: done ? AppColors.softTint : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              child: Row(
                children: [
                  SizedBox(width: 34, child: Center(child: mark)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          LocaleKeys.progress.cycle_label.tr(
                            args: [cycleNumber.toString()],
                          ),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: AppColors.signalBlack,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          AppDateUtils.dateOnly(shownEnd) ==
                                  AppDateUtils.dateOnly(cycle.startDate)
                              ? AppDateUtils.formatShortDate(
                                  cycle.startDate,
                                  locale,
                                )
                              : '${AppDateUtils.formatShortDate(cycle.startDate, locale)} – '
                                    '${AppDateUtils.formatShortDate(shownEnd, locale)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        status,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: done || running
                              ? AppColors.dustyGreenDark
                              : AppColors.textMuted,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (count != null)
                        Text(
                          count,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppColors.textMuted,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: isExpanded ? 0.5 : 0.0,
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeInOutCubic,
                    child: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 20,
                      color: AppColors.secondaryText,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOutCubic,
            alignment: Alignment.topCenter,
            child: isExpanded
                ? Column(
                    children: [
                      const Divider(
                        height: 1,
                        thickness: 1,
                        color: AppColors.secondaryNeutral,
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 4,
                        ),
                        child: Column(
                          children: [
                            for (var i = 0; i < cycle.portions.length; i++) ...[
                              if (i > 0)
                                const Divider(
                                  height: 1,
                                  color: AppColors.secondaryNeutral,
                                ),
                              _cycleDayRow(
                                context,
                                cycle: cycle,
                                portion: cycle.portions[i],
                                cycleCurrentDay: cycleCurrentDay,
                                running: running,
                                isCurrent: isCurrent,
                                isAr: isAr,
                                locale: locale,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  Widget _cycleDayRow(
    BuildContext context, {
    required Challenge cycle,
    required DayPortion portion,
    required int cycleCurrentDay,
    required bool running,
    required bool isCurrent,
    required bool isAr,
    required String locale,
  }) {
    final DayStatus status;
    if (portion.isCompleted) {
      status = DayStatus.completed;
    } else if (portion.dayNumber == cycleCurrentDay && running) {
      status = DayStatus.today;
    } else if (portion.dayNumber < cycleCurrentDay || !isCurrent) {
      status = DayStatus.missed;
    } else {
      status = DayStatus.upcoming;
    }
    return _buildStep2PortionRow(
      context,
      portion: portion,
      portionDate: cycle.dateForDay(portion.dayNumber),
      status: status,
      movedTo: status == DayStatus.missed
          ? cycle.rescheduledToDay(portion)
          : null,
      isAr: isAr,
      locale: locale,
      onTap: () => _openPortionDetail(context, portion, cycle),
    );
  }

  /// A day inside an opened khatmah: mark, day, surahs and pages.
  Widget _buildStep2PortionRow(
    BuildContext context, {
    required DayPortion portion,
    required DateTime portionDate,
    required DayStatus status,
    int? movedTo,
    required bool isAr,
    required String locale,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final isToday = status == DayStatus.today;
    final isCompleted = status == DayStatus.completed;
    final isMissed = status == DayStatus.missed;

    final Widget indicator = isCompleted
        ? const RoundMark(icon: Icons.check_rounded, filled: true, size: 28)
        : movedTo != null
        ? const RoundMark(icon: Icons.redo_rounded, muted: true, size: 28)
        : RoundMark(
            text: '${portion.dayNumber}',
            filled: isToday,
            muted: isMissed,
            size: 28,
          );

    final String? tag = isToday
        ? LocaleKeys.common.today.tr()
        : movedTo != null
        ? LocaleKeys.day_detail.rescheduled_to.tr(args: ['$movedTo'])
        : null;
    final dayLabel = LocaleKeys.common.day_number.tr(
      args: ['${portion.dayNumber}'],
    );

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            indicator,
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$dayLabel · ${AppDateUtils.formatShortDate(portionDate, locale)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: isToday
                          ? AppColors.dustyGreenDark
                          : AppColors.textMuted,
                      fontWeight: isToday ? FontWeight.w700 : null,
                    ),
                  ),
                  Text(
                    isAr ? portion.rangeDisplayAr : portion.rangeDisplay,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: isMissed
                          ? AppColors.secondaryText
                          : AppColors.signalBlack,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  ReadingFormat.pages(portion.pageCount),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),
                if (tag != null)
                  Text(
                    tag,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: isToday
                          ? AppColors.dustyGreenDark
                          : AppColors.textMuted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // CONCLUDED BANNER
  // ───────────────────────────────────────────────────────────────────────────

  Widget _buildConcludedBanner(
    BuildContext context,
    Challenge challenge,
    int completedCount,
    bool isAr,
  ) {
    final theme = Theme.of(context);

    return SoftCard(
      gradient: true,
      padding: const EdgeInsets.all(22),
      child: Column(
        children: [
          Text(
            challenge.isAllPortionsCompleted
                ? LocaleKeys.completion_dialog.title.tr()
                : LocaleKeys.progress.concluded_banner_title.tr(),
            style: AppTypography.appBarTitle(AppColors.signalBlack, isAr),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            challenge.isAllPortionsCompleted
                ? LocaleKeys.completion_dialog.subtitle.tr()
                : LocaleKeys.progress.concluded_banner_desc.tr(
                    args: [
                      completedCount.toString(),
                      ReadingFormat.days(challenge.totalDays),
                    ],
                  ),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppColors.bodyGray,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: widget.onStartNewKhatmah,
            child: Text(
              challenge.isAllPortionsCompleted
                  ? LocaleKeys.completion_dialog.start_another.tr()
                  : LocaleKeys.home.start_new.tr(),
            ),
          ),
        ],
      ),
    );
  }
}
