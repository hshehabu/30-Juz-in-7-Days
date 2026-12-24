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
import 'package:thirty_juz_in_7_days/features/challenge/presentation/widgets/adjust_plan_sheet.dart';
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

  Challenge challengeOnDay(
    int day, {
    bool day1Completed = false,
    String id = 'adj',
  }) {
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

  Future<void> pumpSheet(
    WidgetTester tester,
    Challenge challenge,
    void Function(List<DayPortion>) onConfirm,
  ) async {
    await tester.pumpWidget(
      wrapWithLocalization(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => AdjustPlanSheet.show(
              context,
              challenge: challenge,
              onConfirm: onConfirm,
            ),
            child: const Text("open"),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text("open"));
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
      expect(
        sizes.reduce((a, b) => a > b ? a : b) -
            sizes.reduce((a, b) => a < b ? a : b),
        lessThanOrEqualTo(1),
      );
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

      final read = adjusted.copyWith(
        portions: [
          for (final p in adjusted.portions)
            p.dayNumber == 2 ? p.copyWith(isCompleted: true) : p,
        ],
      );
      // ~100 pages read counts as one day, not zero.
      expect(read.completedPortionsCount, 1);
      expect(read.isBehindSchedule, isFalse);

      final all = read.copyWith(
        portions: [
          for (final p in read.portions)
            p.dayNumber >= 2 ? p.copyWith(isCompleted: true) : p,
        ],
      );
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
            DayPortion.forRange(
              dayNumber: i + 1,
              range: slots[i],
            ).copyWith(isCompleted: i < 5),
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

    test('custom sizes cut the unread pages in order', () {
      final c = challengeOnDay(3, day1Completed: true);
      final even = PlanAdjuster.propose(c)!;
      expect(even.canCustomize, isTrue);
      expect(even.unreadPages, 499);

      final custom = PlanAdjuster.withSizes(c, [50, 149, 100, 100, 100])!;
      final days = custom.days.map((d) => d.after).toList();
      expect(days.map((d) => d.pageCount), [50, 149, 100, 100, 100]);
      expect(days.first.startPage, 106);
      for (var i = 1; i < days.length; i++) {
        expect(days[i].startPage, days[i - 1].endPage + 1);
      }
      expect(days.last.endPage, 604);
      expect(c.copyWith(portions: custom.portions).isBehindSchedule, isFalse);

      // Sizes that leave pages out, or a day with none, are refused.
      expect(PlanAdjuster.withSizes(c, [50, 100, 100, 100, 100]), isNull);
      expect(PlanAdjuster.withSizes(c, [0, 199, 100, 100, 100]), isNull);
      expect(PlanAdjuster.withSizes(c, [499]), isNull);
    });

    test('pages a missed day already read are skipped, not read again', () {
      // Day 1 stopped at page 72, day 2 untouched, today is day 3.
      final base = challengeOnDay(3);
      final c = base.copyWith(
        portions: [
          for (final p in base.portions)
            p.dayNumber == 1 ? p.copyWith(bookmarkPage: 72) : p,
        ],
      );
      final day1 = c.portions.first;
      final proposal = PlanAdjuster.propose(c)!;

      // Same number the home banner shows.
      expect(proposal.pagesToSpread, c.missedPagesCount);
      expect(proposal.missedDays, [1, 2]);
      expect(proposal.days.first.after.startPage, 73);
      expect(proposal.days.last.after.endPage, 604);
      expect(proposal.canCustomize, isTrue);

      // Day 1 keeps what it read and is closed with it.
      final byDay = {for (final p in proposal.portions) p.dayNumber: p};
      expect(byDay[1]!.isCompleted, isTrue);
      expect(byDay[1]!.startPage, day1.startPage);
      expect(byDay[1]!.endPage, 72);

      final adjusted = c.copyWith(portions: proposal.portions);
      expect(adjusted.isBehindSchedule, isFalse);
      expect(adjusted.pagesRead, c.pagesRead);
      // Reading every remaining day still finishes the khatmah.
      final done = adjusted.copyWith(
        portions: [
          for (final p in adjusted.portions) p.copyWith(isCompleted: true),
        ],
      );
      expect(done.isAllPortionsCompleted, isTrue);

      // Hand-picked sizes skip the same pages.
      final custom = PlanAdjuster.withSizes(c, [
        proposal.unreadPages - 4,
        1,
        1,
        1,
        1,
      ])!;
      expect(custom.days.first.after.startPage, 73);
    });

    test('a sitting ticked out of order is not skipped', () {
      final base = challengeOnDay(3);
      final c = base.copyWith(
        portions: [
          for (final p in base.portions)
            p.dayNumber == 1 ? p.copyWith(readParts: [2]) : p,
        ],
      );
      final proposal = PlanAdjuster.propose(c)!;
      expect(proposal.days.first.after.startPage, c.portions.first.startPage);
      final byDay = {for (final p in proposal.portions) p.dayNumber: p};
      expect(byDay[1]!.isCompleted, isFalse);
    });

    test('no hand sizing when a later day was already read', () {
      // Day 1 missed, today is day 2, day 4 read ahead: two separate runs.
      final base = challengeOnDay(2);
      final c = base.copyWith(
        portions: [
          for (final p in base.portions)
            p.dayNumber == 4 ? p.copyWith(isCompleted: true) : p,
        ],
      );
      expect(PlanAdjuster.propose(c)!.canCustomize, isFalse);
    });

    test('a second catch-up starts where the reader stopped', () {
      // 4 days from juz 20 (pages 382..604), as on the user's phone.
      Challenge onDay(int day, List<DayPortion> portions) {
        final start = DateTime.now().subtract(Duration(days: day - 1));
        return Challenge(
          id: 'twice',
          startDate: start,
          endDate: start.add(const Duration(days: 3)),
          portions: portions,
          reminderHour: 18,
          reminderMinute: 0,
          createdAt: start,
          totalDays: 4,
          startJuz: 20,
        );
      }

      final slots = KhatmahPlan.slots(4, fromJuz: 20);
      final fresh = [
        for (var i = 0; i < 4; i++)
          DayPortion.forRange(dayNumber: i + 1, range: slots[i]),
      ];

      // Day 2: day 1 stopped at page 427, spread.
      var c = onDay(2, [
        fresh[0].copyWith(bookmarkPage: 427),
        ...fresh.skip(1),
      ]);
      c = c.copyWith(portions: PlanAdjuster.propose(c)!.portions);
      expect(c.portions[1].startPage, 428);

      // Day 3: day 2 stopped at page 457 (end of Sad), spread again.
      c = onDay(3, [
        c.portions[0],
        c.portions[1].copyWith(bookmarkPage: 457),
        ...c.portions.skip(2),
      ]);
      final second = PlanAdjuster.propose(c)!;
      final byDay = {for (final p in second.portions) p.dayNumber: p};
      expect(byDay[3]!.startPage, 458);
      expect(byDay[4]!.endPage, 604);
      expect(
        byDay[3]!.pageCount - byDay[4]!.pageCount,
        inInclusiveRange(-1, 1),
      );
      expect(second.unreadPages, 604 - 458 + 1);
    });

    test('a plan that repeats pages already read is repaired', () {
      // What 2.0.2 saved on the user's phone.
      final start = DateTime.now().subtract(const Duration(days: 2));
      DayPortion day(int n, int from, int to, {bool done = false}) =>
          DayPortion.forRange(
            dayNumber: n,
            range: PageRange(from, to),
          ).copyWith(isCompleted: done);
      final c = Challenge(
        id: 'broken',
        startDate: start,
        endDate: start.add(const Duration(days: 3)),
        portions: [
          day(1, 382, 427, done: true),
          day(2, 428, 457, done: true),
          day(3, 382, 427),
          day(4, 458, 604),
        ],
        reminderHour: 18,
        reminderMinute: 0,
        createdAt: start,
        totalDays: 4,
        startJuz: 20,
      );
      final fixed = PlanAdjuster.repairOverlaps(c)!;
      expect(fixed[0].pageRange, const PageRange(382, 427));
      expect(fixed[1].pageRange, const PageRange(428, 457));
      expect(fixed[2].startPage, 458);
      expect(fixed[3].endPage, 604);
      expect(fixed[2].endPage + 1, fixed[3].startPage);

      // A sound plan is left alone.
      expect(PlanAdjuster.repairOverlaps(c.copyWith(portions: fixed)), isNull);
    });

    test('nothing to propose once the period has ended', () {
      expect(PlanAdjuster.propose(challengeOnDay(10)), isNull);
    });
  });

  group('Catch-up sheet', () {
    Finder sliderOf(int day) => find.descendant(
      of: find.byKey(Key('adjust_day_$day')),
      matching: find.byType(Slider),
    );
    String status(WidgetTester tester) => tester
        .widgetList<Text>(
          find.descendant(
            of: find.byKey(const Key('adjust_status')),
            matching: find.byType(Text),
          ),
        )
        .first
        .data!;
    bool applyEnabled(WidgetTester tester) => tester
        .widget<ElevatedButton>(find.byKey(const Key('adjust_apply')))
        .enabled;

    testWidgets('opens prefilled and evenly shared, applies in one tap', (
      tester,
    ) async {
      List<DayPortion>? result;
      await pumpSheet(
        tester,
        challengeOnDay(3, day1Completed: true),
        (p) => result = p,
      );

      expect(find.text('Catch up'), findsOneWidget);
      expect(find.text('You are 102 pages behind (day 2).'), findsOneWidget);
      expect(status(tester), 'All set');
      for (final d in [3, 4, 5, 6, 7]) {
        expect(sliderOf(d), findsOneWidget);
      }
      expect(applyEnabled(tester), isTrue);

      await tester.tap(find.byKey(const Key('adjust_apply')));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(find.text('Catch up'), findsNothing);
    });

    testWidgets('sliding a day down frees pages; Even out puts them back', (
      tester,
    ) async {
      List<DayPortion>? result;
      await pumpSheet(
        tester,
        challengeOnDay(3, day1Completed: true),
        (p) => result = p,
      );

      await tester.drag(sliderOf(3), const Offset(-120, 0));
      await tester.pumpAndSettle();
      expect(status(tester), endsWith(' left'));
      expect(applyEnabled(tester), isFalse);

      // A full day can only take pages that are free.
      final before = status(tester);
      await tester.drag(sliderOf(4), const Offset(400, 0));
      await tester.pumpAndSettle();
      expect(status(tester), 'All set');
      expect(before, isNot('All set'));
      expect(applyEnabled(tester), isTrue);

      await tester.tap(find.byKey(const Key('adjust_apply')));
      await tester.pumpAndSettle();
      final byDay = {for (final p in result!) p.dayNumber: p};
      // Day 3 got lighter, day 4 took the difference, nothing was lost.
      expect(byDay[3]!.pageCount, lessThan(byDay[5]!.pageCount));
      expect(byDay[4]!.pageCount, greaterThan(byDay[5]!.pageCount));
      expect(byDay[3]!.startPage, 106);
      expect(byDay[4]!.startPage, byDay[3]!.endPage + 1);
      expect(byDay[7]!.endPage, 604);
    });

    testWidgets('Even out restores the even split', (tester) async {
      await pumpSheet(tester, challengeOnDay(3), (_) {});
      await tester.drag(sliderOf(4), const Offset(-120, 0));
      await tester.pumpAndSettle();
      expect(status(tester), endsWith(' left'));

      await tester.tap(find.byKey(const Key('adjust_even_out')));
      await tester.pumpAndSettle();
      expect(status(tester), 'All set');
      expect(applyEnabled(tester), isTrue);
    });

    testWidgets('after the period ends there is nothing to adjust', (
      tester,
    ) async {
      await pumpSheet(tester, challengeOnDay(10), (_) {});
      expect(find.text('Nothing to adjust'), findsOneWidget);
      expect(find.text('Spread it'), findsNothing);
      expect(find.text('Close'), findsOneWidget);
    });

    testWidgets('applying from Home hides the banner', (tester) async {
      final initial = challengeOnDay(4); // Days 1-3 missed
      expect(initial.missedPortionsCount, 3);
      final fakeNotifier = _FakeChallengeNotifier(
        ChallengeState(
          isLoading: false,
          challenge: initial,
          hasCompletedOnboarding: true,
        ),
      );

      await tester.pumpWidget(
        wrapWithLocalization(
          ProviderScope(
            overrides: [
              challengeStateProvider.overrideWith((ref) => fakeNotifier),
            ],
            child: HomePage(onStartNewKhatmah: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining(' unread · '), findsOneWidget);
      await tester.tap(find.text('Spread them'));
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
    },
  );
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
