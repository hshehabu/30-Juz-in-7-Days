import '../../../../core/widgets/theme_toggle_button.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/ramadan.dart';
import '../../../../core/localization/app_language.dart';
import '../../../../core/localization/locale_keys.g.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/soft_ui.dart';
import '../../../../core/utils/date_utils.dart';
import '../../../../core/utils/reading_format.dart';
import '../../../backup/backup_actions.dart';
import '../../../kahf/kahf_card.dart';
import '../../../kahf/kahf_friday.dart';
import '../../domain/entities/challenge.dart';
import '../../domain/entities/day_portion.dart';
import '../../domain/entities/plan_adjuster.dart';
import '../../domain/entities/reading_activity.dart';
import '../notifiers/challenge_providers.dart';
import '../notifiers/challenge_state.dart';
import '../widgets/adjust_plan_sheet.dart';
import '../widgets/behind_schedule_banner.dart';
import '../widgets/challenge_completed_sheet.dart';
import '../widgets/portion_actions.dart';
import '../widgets/portion_card.dart';
import '../widgets/reading_heatmap.dart';
import '../widgets/reading_plan_picker.dart';
import '../widgets/share_actions.dart';
import '../widgets/unfinished_card.dart';
import '../../../updates/update_card.dart';

class HomePage extends ConsumerStatefulWidget {
  final VoidCallback onStartNewKhatmah;

  /// Put on Today's card so the quick tour can light it up.
  final Key? todayCardKey;

  const HomePage({
    super.key,
    required this.onStartNewKhatmah,
    this.todayCardKey,
  });

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  final ScrollController _scrollController = ScrollController();

  /// Folded away for this khatmah at this many missed days; kept across
  /// launches so "Continue today" sticks until another day is missed.
  String? _dismissedToken;
  bool _dismissedLoaded = false;

  bool _bannerDismissed(Challenge c) {
    if (!_dismissedLoaded) {
      _dismissedLoaded = true;
      try {
        _dismissedToken = ref
            .read(storageServiceProvider)
            .behindBannerDismissedFor;
      } catch (_) {} // No storage (tests): remember for this session only.
    }
    return _dismissedToken == '${c.id}:${c.missedPortionsCount}';
  }

  void _setBannerDismissed(Challenge c, bool dismissed) {
    _dismissedToken = dismissed ? '${c.id}:${c.missedPortionsCount}' : null;
    try {
      ref
          .read(storageServiceProvider)
          .setBehindBannerDismissedFor(_dismissedToken);
    } catch (_) {}
  }

  bool _celebrationOpen = false;

  @override
  void initState() {
    super.initState();
    // The final portion may have been completed from a notification before
    // this page existed (e.g. the action launched the app). Show the
    // celebration that would otherwise be missed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(challengeStateProvider).showCelebration) {
        _showCelebration();
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// With continuous khatmah on, says when the next one begins on its own.
  String? _nextKhatmahNote() {
    final state = ref.read(challengeStateProvider);
    // In a series the next khatmah follows by itself.
    final series = state.series;
    if (series != null && series.hasNext) {
      return LocaleKeys.home.series_next.tr(
        args: ['${series.index + 1}', '${series.total}'],
      );
    }
    if (!state.autoContinue) return null;
    final challenge = state.challenge;
    if (challenge == null) return null;
    return LocaleKeys.home.next_starts_tomorrow.tr(
      args: [ReadingFormat.days(challenge.totalDays)],
    );
  }

  void _showCelebration() {
    if (_celebrationOpen) return;
    _celebrationOpen = true;
    final notifier = ref.read(challengeStateProvider.notifier);
    ChallengeCompletedSheet.show(
      context,
      nextNote: _nextKhatmahNote(),
      onStartAnother: () {
        notifier.dismissCelebration();
        widget.onStartNewKhatmah();
      },
      onDismiss: () {
        notifier.dismissCelebration();
      },
      onShare: () {
        final challenge = ref.read(challengeStateProvider).challenge;
        if (challenge != null) ShareActions.shareCompletion(context, challenge);
      },
    ).whenComplete(() => _celebrationOpen = false);
  }

  void _openAdjustPlan(Challenge challenge) {
    final notifier = ref.read(challengeStateProvider.notifier);
    AdjustPlanSheet.show(
      context,
      challenge: challenge,
      onConfirm: (newPortions) {
        notifier.adjustRemainingPlan(newPortions);
        if (mounted) {
          setState(() {
            _setBannerDismissed(challenge, false);
          });
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                duration: const Duration(seconds: 3),
                content: Row(
                  children: [
                    Icon(Icons.check_circle_rounded, color: AppColors.dustyGreen, size: 20),
                    const SizedBox(width: 12),
                    Expanded(child: Text(LocaleKeys.confirmation.apply_plan_toast.tr())),
                  ],
                ),
              ),
            );
        }
      },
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

    // Listen for completion celebration trigger
    ref.listen<ChallengeState>(challengeStateProvider, (prev, next) {
      if (next.showCelebration && !(prev?.showCelebration ?? false)) {
        _showCelebration();
      }
    });

    if (challenge == null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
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
        ),
      );
    }

    final isAllCompleted = challenge.isAllPortionsCompleted;
    final isExpired = challenge.isExpired;
    final isActive = challenge.isActive;
    final isUpcoming = challenge.isUpcoming;

    // Header subtitle based on lifecycle state
    String subtitleText;
    if (isAllCompleted) {
      subtitleText = LocaleKeys.common.completed.tr();
    } else if (isExpired) {
      subtitleText = LocaleKeys.home.concluded_title.tr();
    } else if (isUpcoming) {
      subtitleText = _startsInText(challenge.daysUntilStart);
    } else {
      final currentDay = challenge.currentDayNumber;
      final daysRemaining = challenge.daysRemaining;
      final series = state.series;
      subtitleText = series != null
          ? '${LocaleKeys.home.series_label.tr(args: ['${series.index}', '${series.total}'])} • ${LocaleKeys.common.day_x_of_n.tr(args: [currentDay.toString(), challenge.totalDays.toString()])}'
          : '${LocaleKeys.common.day_x_of_n.tr(args: [currentDay.toString(), challenge.totalDays.toString()])} • ${daysRemaining == 0 ? LocaleKeys.progress.ends_today.tr() : LocaleKeys.progress.days_left.tr(args: [ReadingFormat.days(daysRemaining)])}';
    }

    // Today's portion during an active challenge (Day 1 before the start)
    final displayDay = challenge.displayDayNumber;
    DayPortion todayPortion = challenge.portions.first;
    for (final p in challenge.portions) {
      if (p.dayNumber == displayDay) {
        todayPortion = p;
        break;
      }
    }

    final isBehindSchedule =
        challenge.isBehindSchedule && !_bannerDismissed(challenge);
    final readingPlanOn = state.isReadingPlanOn;
    final hasToday = isActive && !isAllCompleted && !isExpired;
    final kahf = KahfToday.of(ref, today: hasToday ? todayPortion : null);

    return Scaffold(
      appBar: AppBar(
        actions: const [ThemeToggleButton()],
        title: Column(
          children: [
            Text(
              LocaleKeys.common.app_name.tr(),
              style: AppTypography.appName(AppColors.deepBrown),
            ),
            const SizedBox(height: 2),
            Text(
              subtitleText,
              style: theme.textTheme.labelMedium?.copyWith(
                color: isAllCompleted
                    ? AppColors.brassGoldDark
                    : (isExpired ? AppColors.textMuted : AppColors.brassGold),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
      body: RefreshIndicator(
        color: AppColors.brassGold,
        backgroundColor: AppColors.parchmentLight,
        onRefresh: notifier.refreshFromDisk,
        child: SingleChildScrollView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            16 + MediaQuery.paddingOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // A new version from Play, when there is one.
              const UpdateCard(),
              if (kahf == KahfToday.own) ...[
                const KahfCard(),
                const SizedBox(height: 16),
              ],
              // 1. All portions completed
              if (isAllCompleted) ...[
                _buildCompletedCard(context, challenge, isAr, locale),
                const SizedBox(height: 20),
              ]
              // 2. Its days have passed with pages still to read
              else if (isExpired) ...[
                UnfinishedCard(
                  challenge: challenge,
                  onRead: (day) =>
                      PortionActions.read(context, ref, day.dayNumber),
                  onTick: (day) =>
                      PortionActions.markCompleted(context, ref, day.dayNumber),
                  onPeek: (day) => PortionActions.peek(context, ref, day),
                  onStartNew: widget.onStartNewKhatmah,
                ),
                const SizedBox(height: 20),
              ]
              // 3. Scheduled to start on a future date
              else if (isUpcoming) ...[
                _buildUpcomingCard(context, challenge, isAr, locale),
                const SizedBox(height: 16),
                PortionCard(
                  key: widget.todayCardKey,
                  portion: todayPortion,
                  currentDayNumber: 0,
                  eyebrow: LocaleKeys.home.first_portion.tr(),
                  showCompletionAction: false,
                  onMarkCompleted: () {},
                  onUndoCompleted: () {},
                ),
                const SizedBox(height: 20),
              ]
              // 4. Active challenge tracking
              else if (isActive) ...[
                if (isBehindSchedule) ...[
                  BehindScheduleBanner(
                    missed: challenge.missedPortions,
                    todayPages: todayPortion.pageCount,
                    onTick: (day) => PortionActions.markCompleted(
                      context,
                      ref,
                      day.dayNumber,
                    ),
                    onPeek: (day) => PortionActions.peek(context, ref, day),
                    onRead: () => PortionActions.read(
                      context,
                      ref,
                      challenge.missedPortions.first.dayNumber,
                    ),
                    onAdjustPlan: PlanAdjuster.propose(challenge) == null
                        ? null
                        : () => _openAdjustPlan(challenge),
                    // Folds the banner away; the slim bar keeps it one tap
                    // away, so no confirmation or undo is needed.
                    onFold: () {
                      setState(() => _setBannerDismissed(challenge, true));
                    },
                  ),
                  const SizedBox(height: 20),
                ] else if (challenge.isBehindSchedule &&
                    _bannerDismissed(challenge)) ...[
                  // Collapsed bar: user never loses access to adjust plan
                  _buildCollapsedBehindBar(context, challenge),
                  const SizedBox(height: 20),
                ],

                // Today's Portion Main Card
                PortionCard(
                  key: widget.todayCardKey,
                  portion: todayPortion,
                  currentDayNumber: displayDay,
                  onTogglePart: readingPlanOn
                      ? (index) => PortionActions.toggleReadingPart(
                          context,
                          ref,
                          todayPortion.dayNumber,
                          index,
                        )
                      : null,
                  onCustomizePlan: () =>
                      ReadingPlanPicker.showForDay(context, ref, todayPortion),
                  onBookmark: () =>
                      PortionActions.markStop(context, ref, todayPortion),
                  onScan: PortionActions.canScan(ref)
                      ? () => PortionActions.markStop(
                          context,
                          ref,
                          todayPortion,
                          scan: true,
                        )
                      : null,
                  onRead: () => PortionActions.read(
                    context,
                    ref,
                    todayPortion.dayNumber,
                  ),
                  onPeek: (part) => PortionActions.peek(
                    context,
                    ref,
                    todayPortion,
                    part: part,
                  ),
                  note: kahf == KahfToday.inPortion
                      ? LocaleKeys.kahf.in_today.tr()
                      : null,
                  onMarkCompleted: () => PortionActions.markCompleted(
                    context,
                    ref,
                    todayPortion.dayNumber,
                  ),
                  onUndoCompleted: () => PortionActions.confirmUndo(
                    context,
                    ref,
                    todayPortion.dayNumber,
                  ),
                ),
                const SizedBox(height: 20),
              ],

              ReadingHeatmap(
                activity: ReadingActivity.from([
                  challenge,
                  ...state.history,
                ], others: ref.watch(kahfFridayProvider.select((k) => k.readOn))),
              ),
              const SizedBox(height: 28),
            ],
          ),
        ),
      ),
    );
  }

  /// Offer a backup after a finished khatmah unless one was saved since.
  bool _needsBackupPrompt(Challenge challenge) {
    DateTime? finished;
    for (final p in challenge.portions) {
      final at = p.completedAt;
      if (at != null && (finished == null || at.isAfter(finished))) {
        finished = at;
      }
    }
    if (finished == null) return false;
    final last = ref.read(challengeStateProvider).lastBackupAt;
    return last == null || last.isBefore(finished);
  }

  String _startsInText(int days) {
    if (days <= 1) return LocaleKeys.home.starts_tomorrow.tr();
    return LocaleKeys.home.starts_in_days.tr(args: [days.toString()]);
  }

  Widget _buildUpcomingCard(
    BuildContext context,
    Challenge challenge,
    bool isAr,
    String locale,
  ) {
    final theme = Theme.of(context);
    return SoftCard(
      gradient: true,
      padding: const EdgeInsets.all(22),
      child: Column(
        children: [
          Icon(Icons.event_available_rounded, color: AppColors.ink, size: 36),
          const SizedBox(height: 12),
          Text(
            Ramadan.contains(challenge.startDate, orEve: true)
                ? LocaleKeys.home.ramadan_title.tr()
                : LocaleKeys.home.upcoming_title.tr(),
            style: AppTypography.appBarTitle(AppColors.signalBlack, isAr),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            _startsInText(challenge.daysUntilStart),
            style: theme.textTheme.titleSmall?.copyWith(
              color: AppColors.dustyGreenDark,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            LocaleKeys.home.upcoming_desc.tr(
              args: [
                AppDateUtils.formatDateWithYear(challenge.startDate, locale),
              ],
            ),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppColors.bodyGray,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: () => ref
                .read(challengeStateProvider.notifier)
                .restartCurrentChallenge(),
            icon: const Icon(Icons.play_arrow_rounded, size: 18),
            label: Text(LocaleKeys.home.start_today_instead.tr()),
          ),
        ],
      ),
    );
  }

  /// All read: a quiet check, thanks, and what may come next.
  Widget _buildCompletedCard(
    BuildContext context,
    Challenge challenge,
    bool isAr,
    String locale,
  ) {
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.textMuted,
    );
    return SoftCard(
      gradient: true,
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(
            child: RoundMark(icon: Icons.check_rounded, filled: true, size: 52),
          ),
          const SizedBox(height: 14),
          Text(
            LocaleKeys.completion_dialog.title.tr(),
            style: AppTypography.appBarTitle(AppColors.signalBlack, isAr),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            LocaleKeys.completion_dialog.subtitle.tr(),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppColors.bodyGray,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            '${AppDateUtils.formatDate(challenge.startDate, locale)} – ${AppDateUtils.formatDate(challenge.endDate, locale)}',
            style: quiet,
            textAlign: TextAlign.center,
          ),
          if (_nextKhatmahNote() case final note?) ...[
            const SizedBox(height: 12),
            Text(
              note,
              key: const Key('home_next_khatmah_note'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppColors.dustyGreenDark,
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
          ],
          const SizedBox(height: 20),
          ElevatedButton(
            onPressed: widget.onStartNewKhatmah,
            style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
            child: Text(LocaleKeys.completion_dialog.start_another.tr()),
          ),
          const SizedBox(height: 4),
          // Sharing it, and keeping it safe until a backup is saved.
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              Builder(
                builder: (buttonContext) => TextButton.icon(
                  onPressed: () =>
                      ShareActions.shareCompletion(buttonContext, challenge),
                  icon: const Icon(Icons.share_rounded, size: 18),
                  label: Text(LocaleKeys.share.button.tr()),
                ),
              ),
              if (_needsBackupPrompt(challenge))
                Builder(
                  builder: (buttonContext) => TextButton.icon(
                    key: const Key('home_backup_prompt'),
                    onPressed: () =>
                        BackupActions.saveBackupFile(buttonContext, ref),
                    icon: const Icon(Icons.save_alt_rounded, size: 18),
                    label: Text(LocaleKeys.settings.save_backup_file.tr()),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCollapsedBehindBar(BuildContext context, Challenge challenge) {
    final theme = Theme.of(context);
    return SoftCard(
      padding: const EdgeInsetsDirectional.only(
        start: 16,
        end: 4,
        top: 4,
        bottom: 4,
      ),
      child: Row(
        children: [
          Icon(Icons.schedule_rounded, color: AppColors.dustyGreen, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              LocaleKeys.home.behind_schedule_title.tr(),
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: AppColors.signalBlack,
              ),
            ),
          ),
          if (PlanAdjuster.propose(challenge) != null)
            TextButton(
              onPressed: () => _openAdjustPlan(challenge),
              child: Text(
                LocaleKeys.home.adjust_plan.tr(),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          IconButton(
            icon: const Icon(Icons.unfold_more_rounded, size: 18),
            tooltip: LocaleKeys.confirmation.show_banner.tr(),
            color: AppColors.bodyGray,
            onPressed: () {
              setState(() {
                _setBannerDismissed(challenge, false);
              });
            },
          ),
        ],
      ),
    );
  }
}
