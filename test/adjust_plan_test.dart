import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_constants.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_plan.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/plan_adjuster.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/challenge.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/day_portion.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/notifiers/challenge_notifier.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/notifiers/challenge_providers.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/notifiers/challenge_state.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/pages/home_page.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/widgets/adjust_plan_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thirty_juz_in_7_days/core/services/storage_service.dart';
import 'package:thirty_juz_in_7_days/features/settings/presentation/pages/settings_page.dart';
import 'test_helper.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initTestLocalization();
  });

  List<DayPortion> createDefaultPortions({bool day1Completed = false}) {
    return KhatmahConstants.traditionalSchedule.map((data) {
      return DayPortion(
        dayNumber: data.dayNumber,
        startSurah: data.startSurah,
        endSurah: data.endSurah,
        startSurahAr: data.startSurahAr,
        endSurahAr: data.endSurahAr,
        surahCount: data.surahCount,
        isCompleted: data.dayNumber == 1 ? day1Completed : false,
      );
    }).toList();
  }

  Challenge challengeOnDay(int day, {bool day1Completed = false, String id = 'adj'}) {
    final start = DateTime.now().subtract(Duration(days: day - 1));
    return Challenge(
      id: id,
      startDate: start,
      endDate: start.add(const Duration(days: 6)),
      portions: createDefaultPortions(day1Completed: day1Completed),
      reminderHour: 18,
      reminderMinute: 0,
      createdAt: start,
    );
  }

  Future<void> pumpDialog(WidgetTester tester, Challenge challenge,
      void Function(List<DayPortion>) onConfirm) async {
    await tester.pumpWidget(
      wrapWithLocalization(
        AdjustPlanDialog(challenge: challenge, onConfirm: onConfirm),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('PlanAdjuster', () {
    test('spreads unread pages evenly over today and the days left', () {
      final c = challengeOnDay(3, day1Completed: true); // Day 2 missed
      final proposal = PlanAdjuster.propose(c)!;

      expect(proposal.missedDays, [2]);
      expect(proposal.days.map((d) => d.dayNumber), [3, 4, 5, 6, 7]);
      // Pages 106..604 = 499 pages over 5 days.
      final sizes = proposal.days.map((d) => d.after.pageCount).toList();
      expect(sizes.reduce((a, b) => a + b), 499);
      expect(sizes.reduce((a, b) => a > b ? a : b) -
          sizes.reduce((a, b) => a < b ? a : b), lessThanOrEqualTo(1));
      expect(proposal.days.first.after.startPage, 106);
      expect(proposal.days.first.after.startSurah, 'Al-Ma\'idah');
      expect(proposal.days.last.after.endPage, 604);

      // Past days are untouched.
      final byDay = {for (final p in proposal.portions) p.dayNumber: p};
      expect(byDay[1]!.isCompleted, isTrue);
      expect(byDay[1]!.pageRange, c.portions[0].pageRange);
      expect(byDay[2]!.pageRange, c.portions[1].pageRange);
      expect(byDay[3]!.isAdjusted, isTrue);
    });

    test('applying clears behind-schedule; reading the new day counts', () {
      final c = challengeOnDay(2); // Day 1 missed
      expect(c.isBehindSchedule, isTrue);
      final adjusted = c.copyWith(portions: PlanAdjuster.propose(c)!.portions);

      expect(adjusted.isBehindSchedule, isFalse);
      expect(adjusted.missedPortionsCount, 0);
      expect(adjusted.rescheduledToDay(adjusted.portions.first), 2);

      final read = adjusted.copyWith(portions: [
        for (final p in adjusted.portions)
          p.dayNumber == 2 ? p.copyWith(isCompleted: true) : p,
      ]);
      // ~100 pages read counts as one day, not zero.
      expect(read.completedPortionsCount, 1);
      expect(read.isBehindSchedule, isFalse);

      final all = read.copyWith(portions: [
        for (final p in read.portions)
          p.dayNumber >= 2 ? p.copyWith(isCompleted: true) : p,
      ]);
      expect(all.isAllPortionsCompleted, isTrue);
      expect(all.completedPortionsCount, 7);
    });

    test('works for long khatmahs too', () {
      final start = DateTime.now().subtract(const Duration(days: 9)); // Day 10
      final slots = KhatmahPlan.slots(30);
      final c = Challenge(
        id: 'thirty',
        startDate: start,
        endDate: start.add(const Duration(days: 29)),
        totalDays: 30,
        portions: [
          for (var i = 0; i < 30; i++)
            DayPortion.forRange(dayNumber: i + 1, range: slots[i])
                .copyWith(isCompleted: i < 5),
        ],
        reminderHour: 18,
        reminderMinute: 0,
        createdAt: start,
      );
      final proposal = PlanAdjuster.propose(c)!;
      expect(proposal.missedDays, [6, 7, 8, 9]);
      expect(proposal.days, hasLength(21));
      final adjusted = c.copyWith(portions: proposal.portions);
      expect(adjusted.isBehindSchedule, isFalse);
    });

    test('nothing to propose once the period has ended', () {
      expect(PlanAdjuster.propose(challengeOnDay(10)), isNull);
    });
  });

  group('Adjust plan dialog', () {
    testWidgets('shows pages a day and the days ahead, applies in one tap',
        (tester) async {
      List<DayPortion>? result;
      await pumpDialog(tester, challengeOnDay(3, day1Completed: true),
          (p) => result = p);

      expect(find.text('Catch up'), findsOneWidget);
      // One clear answer: 499 pages over 5 days, next to the usual amount.
      expect(
          tester.widget<Text>(find.byKey(const Key('adjust_headline'))).data,
          endsWith('pages a day'));
      expect(find.textContaining('Usually '), findsOneWidget);
      expect(find.text('You are 102 pages behind (day 2).'), findsOneWidget);
      // What to read today, then the days folded away until asked for.
      expect(find.byKey(const Key('adjust_today')), findsOneWidget);
      expect(find.byKey(const Key('adjust_day_3')), findsNothing);
      await tester.tap(find.byKey(const Key('adjust_toggle_days')));
      await tester.pumpAndSettle();
      for (final d in [3, 4, 5, 6, 7]) {
        expect(find.byKey(Key('adjust_day_$d')), findsOneWidget);
      }

      await tester.tap(find.byKey(const Key('adjust_apply')));
      await tester.pumpAndSettle();
      // No second confirmation step.
      expect(result, isNotNull);
      expect(find.text('Catch up'), findsNothing);
    });

    testWidgets('Keep my plan closes without changes', (tester) async {
      var confirmed = false;
      await pumpDialog(tester, challengeOnDay(3), (_) => confirmed = true);

      final keep = find.text('Not now');
      final apply = find.text('Spread it');
      expect(keep, findsOneWidget);
      expect(apply, findsOneWidget);
      // Side by side.
      expect(tester.getCenter(keep).dy, tester.getCenter(apply).dy);

      await tester.tap(keep);
      await tester.pumpAndSettle();
      expect(confirmed, isFalse);
      expect(find.text('Catch up'), findsNothing);
    });

    testWidgets('after the period ends there is nothing to adjust',
        (tester) async {
      await pumpDialog(tester, challengeOnDay(10), (_) {});
      expect(find.text('Nothing to adjust'), findsOneWidget);
      expect(find.text('Spread it'), findsNothing);
      expect(find.text('Close'), findsOneWidget);
    });

    testWidgets('applying from Home hides the banner', (tester) async {
      final initial = challengeOnDay(4); // Days 1-3 missed
      expect(initial.missedPortionsCount, 3);
      final fakeNotifier = _FakeChallengeNotifier(ChallengeState(
        isLoading: false,
        challenge: initial,
        hasCompletedOnboarding: true,
      ));

      await tester.pumpWidget(
        wrapWithLocalization(
          ProviderScope(
            overrides: [
              challengeStateProvider.overrideWith((ref) => fakeNotifier),
            ],
            child: HomePage(onNavigateToProgress: () {}, onStartNewKhatmah: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining(' unread · '), findsOneWidget);
      await tester.tap(find.text('Spread missed pages'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('adjust_apply')));
      await tester.pumpAndSettle();

      expect(find.textContaining(' unread · '), findsNothing);
      expect(fakeNotifier.state.challenge!.isBehindSchedule, isFalse);
      // Today's portion now starts where the unread reading begins.
      expect(find.textContaining('Al-Baqarah →'), findsWidgets);
    });
  });

  testWidgets(
      'Settings page does NOT display adjust plan button even when behind schedule',
      (tester) async {
    final challenge = challengeOnDay(3);
    expect(challenge.isBehindSchedule, isTrue);

    final prefs = await SharedPreferences.getInstance();
    final storageService = StorageService(prefs);

    await tester.pumpWidget(
      wrapWithLocalization(
        ProviderScope(
          overrides: [
            storageServiceProvider.overrideWithValue(storageService),
            challengeStateProvider.overrideWith(
              (ref) => _FakeChallengeNotifier(
                ChallengeState(
                  isLoading: false,
                  challenge: challenge,
                  hasCompletedOnboarding: true,
                ),
              ),
            ),
          ],
          child: SettingsPage(onStartNewKhatmah: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Spread missed pages'), findsNothing);
    expect(find.byIcon(Icons.auto_fix_high_rounded), findsNothing);
  });
}

class _FakeChallengeNotifier extends StateNotifier<ChallengeState>
    implements ChallengeNotifier {
  _FakeChallengeNotifier(super.state);

  @override
  Future<void> adjustRemainingPlan(List<DayPortion> updatedPortions) async {
    final cur = state.challenge;
    if (cur != null) {
      state = state.copyWith(
        challenge: cur.copyWith(portions: updatedPortions),
      );
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

