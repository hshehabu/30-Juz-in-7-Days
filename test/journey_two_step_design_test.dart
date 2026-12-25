import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_constants.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/challenge.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/day_portion.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/notifiers/challenge_notifier.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/notifiers/challenge_providers.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/notifiers/challenge_state.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/pages/progress_page.dart';
import 'test_helper.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initTestLocalization();
  });

  List<DayPortion> createPortions({int completedDays = 2}) {
    return KhatmahConstants.traditionalSchedule.map((data) {
      return DayPortion(
        dayNumber: data.dayNumber,
        startSurah: data.startSurah,
        endSurah: data.endSurah,
        startSurahAr: data.startSurahAr,
        endSurahAr: data.endSurahAr,
        surahCount: data.surahCount,
        isCompleted: data.dayNumber <= completedDays,
      );
    }).toList();
  }

  testWidgets(
    'Journey tab initially renders Step 1 ("What do I do now?"), answers today reading with prominence',
    (tester) async {
      final now = DateTime.now();
      final challenge = Challenge(
        id: 'step_test_1',
        startDate: now.subtract(const Duration(days: 2)), // Today is Day 3
        endDate: now.add(const Duration(days: 4)),
        portions: createPortions(
          completedDays: 2,
        ), // Day 1 & 2 done, Day 3 is Today
        reminderHour: 18,
        reminderMinute: 0,
        createdAt: now.subtract(const Duration(days: 2)),
      );

      await tester.pumpWidget(
        wrapWithLocalization(
          ProviderScope(
            overrides: [
              challengeStateProvider.overrideWith(
                (ref) => _FakeNotifier(
                  ChallengeState(
                    isLoading: false,
                    challenge: challenge,
                    hasCompletedOnboarding: true,
                  ),
                ),
              ),
            ],
            child: ProgressPage(onStartNewKhatmah: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Step 1 header; no greeting, no week strip.
      expect(find.text('Your Journey'), findsOneWidget);
      expect(find.text('Khatmah in 7 days'), findsOneWidget);
      expect(find.text('Assalamu Alaikum'), findsNothing);

      // Summary card: the Quran actually read.
      expect(find.text('This khatmah'), findsOneWidget);
      expect(find.text('In Progress'), findsNothing);
      expect(
        find.textContaining('%'),
        findsOneWidget,
      ); // the ring holds only the share
      expect(find.textContaining('of 30 juz read'), findsOneWidget);
      expect(find.textContaining('pages read · '), findsOneWidget);
      expect(find.textContaining('days read'), findsNothing);

      // Day by day, without the subtitle.
      expect(find.text('Day by day'), findsOneWidget);
      expect(
        find.text('Every day of this khatmah, in mushaf order'),
        findsNothing,
      );

      // Verify Surah ranges are visible
      expect(find.text('Al-Fatihah → An-Nisa'), findsOneWidget);
      expect(find.text("Al-Ma'idah → At-Tawbah"), findsOneWidget);
      expect(find.text('Yunus → An-Nahl'), findsOneWidget);

      // Day 3 is Today -> renders Today badge
      expect(find.text('Today'), findsWidgets);
    },
  );

  testWidgets(
    'Tapping Current Cycle card in Step 1 navigates to Step 2 ("Where am I in the plan?"), back button returns to Step 1',
    (tester) async {
      final now = DateTime.now();
      final challenge = Challenge(
        id: 'step_test_2',
        startDate: now.subtract(const Duration(days: 2)),
        endDate: now.add(const Duration(days: 4)),
        portions: createPortions(completedDays: 2),
        reminderHour: 18,
        reminderMinute: 0,
        createdAt: now.subtract(const Duration(days: 2)),
      );

      await tester.pumpWidget(
        wrapWithLocalization(
          ProviderScope(
            overrides: [
              challengeStateProvider.overrideWith(
                (ref) => _FakeNotifier(
                  ChallengeState(
                    isLoading: false,
                    challenge: challenge,
                    hasCompletedOnboarding: true,
                  ),
                ),
              ),
            ],
            child: ProgressPage(onStartNewKhatmah: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap on Current Cycle card
      await tester.tap(find.text('This khatmah'));
      await tester.pumpAndSettle();

      // Step 2 view is now active:
      // Header title is "Journey" with a back chevron
      expect(find.text('Journey'), findsOneWidget);
      expect(
        find.byKey(const Key('journey_step2_back_button')),
        findsOneWidget,
      );

      // Cycle card is visible (new minimal design — just cycle label + completion text)
      expect(find.text('Khatmah 1'), findsOneWidget);
      // Completion summary shows "In Progress" (since cycle is active)
      expect(find.text('In Progress'), findsOneWidget);

      // Now tap the back button on the top-left of the AppBar
      await tester.tap(find.byKey(const Key('journey_step2_back_button')));
      await tester.pumpAndSettle();

      // Back to Step 1!
      expect(find.text('Your Journey'), findsOneWidget);
      expect(find.text('Day by day'), findsOneWidget);
    },
  );

  testWidgets(
    'The full plan button opens the full Journey: every khatmah in one list, no month picker or calendar button',
    (tester) async {
      final now = DateTime.now();
      final challenge = Challenge(
        id: 'step_test_month_switch',
        startDate: now.subtract(const Duration(days: 1)),
        endDate: now.add(const Duration(days: 5)),
        portions: createPortions(completedDays: 1),
        reminderHour: 18,
        reminderMinute: 0,
        createdAt: now.subtract(const Duration(days: 1)),
      );

      await tester.pumpWidget(
        wrapWithLocalization(
          ProviderScope(
            overrides: [
              challengeStateProvider.overrideWith(
                (ref) => _FakeNotifier(
                  ChallengeState(
                    isLoading: false,
                    challenge: challenge,
                    hasCompletedOnboarding: true,
                  ),
                ),
              ),
            ],
            child: ProgressPage(onStartNewKhatmah: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The summary card is the way in; no chip or app-bar button.
      expect(find.text('Full Plan'), findsNothing);
      expect(find.byKey(const Key('journey_full_plan_button')), findsNothing);
      await tester.tap(find.byKey(const Key('journey_summary_card')));
      await tester.pumpAndSettle();

      // Now in Step 2:
      expect(find.text('Journey'), findsOneWidget);
      expect(find.text('Khatmah 1'), findsOneWidget);

      // Plain status, no month picker, no calendar button.
      expect(find.text('All khatmahs'), findsOneWidget);
      expect(find.text('In Progress'), findsOneWidget);
      expect(find.byKey(const Key('journey_prev_month_button')), findsNothing);
      expect(find.byIcon(Icons.calendar_today_rounded), findsNothing);
    },
  );
}

class _FakeNotifier extends StateNotifier<ChallengeState>
    implements ChallengeNotifier {
  _FakeNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
