import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/services/storage_service.dart';
import '../../../../core/utils/date_utils.dart';
import '../../domain/entities/challenge.dart';
import '../../domain/entities/day_portion.dart';
import '../../domain/entities/khatmah_series.dart';
import '../../domain/entities/plan_adjuster.dart';
import '../../domain/repositories/challenge_repository.dart';
import 'challenge_state.dart';

class ChallengeNotifier extends StateNotifier<ChallengeState> {
  final ChallengeRepository repository;
  final StorageService storageService;

  ChallengeNotifier({required this.repository, required this.storageService})
    : super(const ChallengeState(isLoading: true)) {
    _initialLoad = loadInitialData();
  }

  late final Future<void> _initialLoad;

  /// Completes once the first load has finished. Actions arriving early (e.g.
  /// a notification action that launched the app) wait for it so the initial
  /// load cannot overwrite their result.
  Future<void> get ready => _initialLoad;

  /// Loads the active challenge and history. The full-screen loading state is
  /// only used for the very first load; later calls refresh silently so the
  /// navigation shell (tab, scroll position, sheets) is never torn down.
  Future<void> loadInitialData() async {
    if (!state.isInitialized) {
      state = state.copyWith(isLoading: true);
    }
    try {
      var challenge = await repository.getActiveChallenge();
      var history = await repository.getHistory();
      var autoStarted = false;
      var series = _readSeries();

      // A series moves on by itself: the next khatmah starts the day after
      // one is finished, or once its days have run out.
      if (challenge != null && series != null && _isOver(challenge)) {
        final today = AppDateUtils.dateOnly(DateTime.now());
        // Past the last day (the app wasn't opened), nothing is left to plan.
        if (series.hasNext && !today.isAfter(series.end)) {
          final next = series.next();
          await repository.endChallengeAndArchive();
          challenge = await repository.startChallenge(
            startDate: today,
            reminderTime: challenge.reminderTime,
            totalDays: KhatmahSeries.lengthFor(
              today,
              next.end,
              next.total - next.index + 1,
            ),
            kahfOnFriday: storageService.isKahfOnFridays,
          );
          history = await repository.getHistory();
          await _saveSeries(next);
          series = next;
          autoStarted = true;
        } else {
          // The last one is done: the series ends here.
          await _saveSeries(null);
          series = null;
        }
      } else if (challenge != null && _shouldAutoContinue(challenge)) {
        await repository.endChallengeAndArchive();
        challenge = await repository.startChallenge(
          startDate: AppDateUtils.dateOnly(DateTime.now()),
          reminderTime: challenge.reminderTime,
          totalDays: challenge.totalDays,
          kahfOnFriday: storageService.isKahfOnFridays,
        );
        history = await repository.getHistory();
        autoStarted = true;
      }

      // Fix days ahead that were given pages already read.
      final repaired = challenge == null
          ? null
          : PlanAdjuster.repairOverlaps(challenge);
      if (repaired != null) {
        challenge = await repository.adjustRemainingPlan(repaired);
      }

      state = state.copyWith(
        isLoading: false,
        isInitialized: true,
        challenge: challenge,
        clearChallenge: challenge == null,
        history: history,
        hasCompletedOnboarding: storageService.hasCompletedOnboarding,
        autoStartedNewCycle: autoStarted,
        readingPlanParts: storageService.readingPlanParts,
        lastBackupAt: storageService.lastBackupAt,
        autoContinue: storageService.isAutoContinueEnabled,
        series: series,
        clearSeries: series == null,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        isInitialized: true,
        errorMessage: e.toString(),
      );
    }
  }

  /// Re-reads storage from disk (picking up notification-action writes made
  /// in a background isolate), refreshes state and re-plans reminders.
  Future<void> refreshFromDisk() async {
    await storageService.reloadFromDisk();
    await loadInitialData();
    await refreshReminders();
  }

  /// Continuous mode: once a khatmah is fully read and the day of its final
  /// completion has passed, the next 7-day cycle begins automatically.
  bool _shouldAutoContinue(Challenge challenge) {
    if (!storageService.isAutoContinueEnabled) return false;
    return _finishedBeforeToday(challenge);
  }

  /// Fully read, on a day before today.
  bool _finishedBeforeToday(Challenge challenge) {
    if (!challenge.isAllPortionsCompleted) return false;
    DateTime? lastCompletion;
    for (final p in challenge.portions) {
      final at = p.completedAt;
      if (at != null &&
          (lastCompletion == null || at.isAfter(lastCompletion))) {
        lastCompletion = at;
      }
    }
    final finishedOn = AppDateUtils.dateOnly(
      lastCompletion ?? challenge.endDate,
    );
    final today = AppDateUtils.dateOnly(DateTime.now());
    return finishedOn.isBefore(today);
  }

  /// A khatmah in a series is over once read (the day after) or once its
  /// last day has passed.
  bool _isOver(Challenge challenge) =>
      _finishedBeforeToday(challenge) ||
      (!challenge.isAllPortionsCompleted && challenge.isExpired);

  KhatmahSeries? _readSeries() {
    final raw = storageService.khatmahSeriesJson;
    if (raw == null) return null;
    try {
      return KhatmahSeries.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveSeries(KhatmahSeries? series) async {
    await storageService.setKhatmahSeriesJson(
      series == null ? null : jsonEncode(series.toJson()),
    );
  }

  /// [seriesCount] above 1 starts a series ending on [seriesEnd]; anything
  /// else is a single khatmah and ends a series in progress.
  Future<KhatmahSeries?> _beginSeries(
    int seriesCount,
    DateTime? seriesEnd,
  ) async {
    final series = seriesCount > 1 && seriesEnd != null
        ? KhatmahSeries(total: seriesCount, index: 1, end: seriesEnd)
        : null;
    await _saveSeries(series);
    return series;
  }

  Future<void> startChallenge({
    required DateTime startDate,
    required TimeOfDay reminderTime,
    int totalDays = 7,
    int startJuz = 1,
    int seriesCount = 1,
    DateTime? seriesEnd,
    bool kahfOnFriday = false,
  }) async {
    state = state.copyWith(isLoading: true);
    try {
      final series = await _beginSeries(seriesCount, seriesEnd);
      final challenge = await repository.startChallenge(
        startDate: startDate,
        reminderTime: reminderTime,
        totalDays: totalDays,
        startJuz: startJuz,
        kahfOnFriday: kahfOnFriday,
      );
      state = state.copyWith(
        isLoading: false,
        isInitialized: true,
        challenge: challenge,
        hasCompletedOnboarding: true,
        series: series,
        clearSeries: series == null,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.toString());
    }
  }

  Future<void> markDayCompleted(int dayNumber) async {
    await _initialLoad;
    var current = state.challenge;
    if (current == null) {
      current = await repository.getActiveChallenge();
      if (current == null) return;
    }

    final now = DateTime.now();
    final optimisticPortions = current.portions.map((p) {
      if (p.dayNumber == dayNumber && !p.isCompleted) {
        return p.copyWith(isCompleted: true, completedAt: now);
      }
      return p;
    }).toList();

    final wasCompletedBefore = current.isAllPortionsCompleted;
    final optimisticChallenge = current.copyWith(portions: optimisticPortions);
    final allDone = optimisticChallenge.isAllPortionsCompleted;

    // Optimistically update state immediately so all screens re-render instantaneously
    state = state.copyWith(
      challenge: optimisticChallenge.copyWith(isCompleted: allDone),
      showCelebration: !wasCompletedBefore && allDone,
    );

    try {
      final updated = await repository.markDayCompleted(dayNumber);
      state = state.copyWith(
        challenge: updated,
        showCelebration: !wasCompletedBefore && updated.isAllPortionsCompleted,
      );
    } catch (e) {
      // Revert if persistent save failed
      state = state.copyWith(
        challenge: current,
        showCelebration: false,
        errorMessage: e.toString(),
      );
    }
  }

  Future<void> undoDayCompletion(int dayNumber) async {
    var current = state.challenge;
    if (current == null) {
      current = await repository.getActiveChallenge();
      if (current == null) return;
    }

    final optimisticPortions = current.portions.map((p) {
      if (p.dayNumber == dayNumber) return p.reopened();
      return p;
    }).toList();

    final optimisticChallenge = current.copyWith(portions: optimisticPortions);

    // Optimistically update state immediately
    state = state.copyWith(
      challenge: optimisticChallenge.copyWith(
        isCompleted: optimisticChallenge.isAllPortionsCompleted,
      ),
      showCelebration: false,
    );

    try {
      final updated = await repository.undoDayCompletion(dayNumber);
      state = state.copyWith(challenge: updated);
    } catch (e) {
      state = state.copyWith(challenge: current, errorMessage: e.toString());
    }
  }

  /// Saves which parts (0..4) of [dayNumber]'s portion have been read.
  Future<void> setReadParts(int dayNumber, List<int> readParts) async {
    final current = state.challenge;
    if (current == null) return;

    state = state.copyWith(
      challenge: current.copyWith(
        portions: current.portions
            .map(
              (p) => p.dayNumber == dayNumber
                  ? p.copyWith(readParts: readParts)
                  : p,
            )
            .toList(),
      ),
    );

    try {
      final updated = await repository.updateReadParts(dayNumber, readParts);
      state = state.copyWith(challenge: updated);
    } catch (e) {
      state = state.copyWith(challenge: current, errorMessage: e.toString());
    }
  }

  /// Takes back reading counted from [page] on (pages turned past without
  /// reading them): the bookmark moves to just before it, and sittings that
  /// reach it are unticked.
  Future<void> markUnreadFrom(int dayNumber, int page) async {
    DayPortion? portion;
    for (final p in state.challenge?.portions ?? const <DayPortion>[]) {
      if (p.dayNumber == dayNumber) portion = p;
    }
    if (portion == null || portion.isCompleted) return;
    final parts = portion.parts;
    final keep = [
      for (final i in portion.readParts)
        if (i >= 0 && i < parts.length && parts[i].endPage < page) i,
    ];
    if (keep.length != portion.readParts.length) {
      await setReadParts(dayNumber, keep);
    }
    final bookmark = portion.validBookmark;
    if (bookmark != null && bookmark >= page) {
      await setBookmark(
          dayNumber, page - 1 >= portion.startPage ? page - 1 : null);
    }
  }

  /// Saves the exact ayah [dayNumber] stopped at ([AyahKey] value) on [page].
  Future<void> setStop(int dayNumber, {required int ayah, required int page, required bool lastOnPage}) async {
    final current = state.challenge;
    if (current == null) return;
    state = state.copyWith(
      challenge: current.copyWith(
        portions: [
          for (final p in current.portions)
            if (p.dayNumber == dayNumber && !p.isCompleted)
              stoppedAt(p, ayah: ayah, page: page, lastOnPage: lastOnPage)
            else
              p,
        ],
      ),
    );
    try {
      final updated = await repository.updateStop(dayNumber, ayah: ayah, page: page, lastOnPage: lastOnPage);
      state = state.copyWith(challenge: updated);
    } catch (e) {
      state = state.copyWith(challenge: current, errorMessage: e.toString());
    }
  }

  /// Saves "I stopped at page [page]" for an unfinished day (null clears).
  Future<void> setBookmark(int dayNumber, int? page) async {
    final current = state.challenge;
    if (current == null) return;

    state = state.copyWith(
      challenge: current.copyWith(
        portions: [
          for (final p in current.portions)
            if (p.dayNumber == dayNumber)
              page == null
                  ? p.copyWith(clearBookmark: true, clearStop: true)
                  : p.copyWith(bookmarkPage: page, clearStop: true)
            else
              p,
        ],
      ),
    );

    try {
      final updated = await repository.updateBookmark(dayNumber, page);
      state = state.copyWith(challenge: updated);
    } catch (e) {
      state = state.copyWith(challenge: current, errorMessage: e.toString());
    }
  }

  /// Puts a day back exactly as it was in [before] ("Undo").
  Future<void> restoreDay(DayPortion before) async {
    final current = state.challenge;
    if (current == null) return;
    final portions = [
      for (final p in current.portions)
        if (p.dayNumber == before.dayNumber) before else p,
    ];
    state = state.copyWith(challenge: current.copyWith(portions: portions));
    await adjustRemainingPlan(portions);
  }

  Future<void> adjustRemainingPlan(List<DayPortion> updatedPortions) async {
    try {
      final updated = await repository.adjustRemainingPlan(updatedPortions);
      state = state.copyWith(challenge: updated);
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
    }
  }

  Future<void> restartCurrentChallenge() async {
    try {
      final restarted = await repository.restartCurrentChallenge();
      final history = await repository.getHistory();
      state = state.copyWith(
        challenge: restarted,
        history: history,
        showCelebration: false,
      );
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
    }
  }

  Future<void> startNewChallenge({
    required DateTime startDate,
    required TimeOfDay reminderTime,
    int totalDays = 7,
    int startJuz = 1,
    int seriesCount = 1,
    DateTime? seriesEnd,
    bool kahfOnFriday = false,
  }) async {
    state = state.copyWith(isLoading: true);
    try {
      final series = await _beginSeries(seriesCount, seriesEnd);
      await repository.endChallengeAndArchive();
      final newChallenge = await repository.startChallenge(
        startDate: startDate,
        reminderTime: reminderTime,
        totalDays: totalDays,
        startJuz: startJuz,
        kahfOnFriday: kahfOnFriday,
      );
      final history = await repository.getHistory();
      state = state.copyWith(
        isLoading: false,
        challenge: newChallenge,
        history: history,
        showCelebration: false,
        series: series,
        clearSeries: series == null,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.toString());
    }
  }

  Future<void> updateReminderSettings({
    required bool enabled,
    required TimeOfDay reminderTime,
  }) async {
    try {
      await repository.updateReminderSettings(
        enabled: enabled,
        reminderTime: reminderTime,
      );
      final refreshed = await repository.getActiveChallenge();
      state = state.copyWith(
        challenge: refreshed,
        clearChallenge: refreshed == null,
      );
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
    }
  }

  Future<void> updateFollowUpSettings({
    required bool enabled,
    required TimeOfDay followUpTime,
  }) async {
    try {
      await repository.updateFollowUpSettings(
        enabled: enabled,
        followUpTime: followUpTime,
      );
      // Trigger a rebuild so settings reflect the stored values.
      state = state.copyWith();
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
    }
  }

  /// Changes the split for one day only (null = follow the default again).
  Future<void> setDayReadingPlan(int dayNumber, int? parts) async {
    try {
      final updated = await repository.setDayPartsCount(dayNumber, parts);
      state = state.copyWith(challenge: updated);
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
    }
  }

  /// Changes the daily reading plan split (0 = off).
  Future<void> setReadingPlanParts(int parts) async {
    try {
      final updated = await repository.setReadingPlanParts(parts);
      state = state.copyWith(challenge: updated, readingPlanParts: parts);
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
    }
  }

  Future<void> setAutoContinue(bool enabled) async {
    await storageService.setAutoContinueEnabled(enabled);
    state = state.copyWith(autoContinue: enabled);
  }

  /// Re-plans scheduled notifications (idempotent).
  Future<void> refreshReminders() async {
    try {
      await repository.refreshReminders();
    } catch (_) {}
  }

  /// Kept for existing callers (e.g. after exact-alarm permission changes).
  Future<void> rescheduleReminders() => refreshReminders();

  String exportBackup() => repository.exportBackup();

  Future<bool> importBackup(String raw) async {
    final ok = await repository.importBackup(raw);
    if (ok) await loadInitialData();
    return ok;
  }

  /// Records that a backup file was just saved.
  Future<void> markBackupSaved(DateTime at) async {
    await storageService.setLastBackupAt(at);
    state = state.copyWith(lastBackupAt: at);
  }

  void dismissCelebration() {
    state = state.copyWith(showCelebration: false);
  }
}
