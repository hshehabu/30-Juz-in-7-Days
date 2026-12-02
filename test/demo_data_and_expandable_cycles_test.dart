import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_constants.dart';
import 'package:thirty_juz_in_7_days/core/services/storage_service.dart';
import 'package:thirty_juz_in_7_days/features/challenge/data/models/challenge_model.dart';
import 'package:thirty_juz_in_7_days/features/challenge/data/models/day_portion_model.dart';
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

  group('Expandable Cycle Cards Widget Tests in Step 2', () {
    List<DayPortion> createPortions({int completedDays = 7}) {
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

    List<DayPortionModel> createPortionModels({int completedDays = 7}) {
      return KhatmahConstants.traditionalSchedule.map((data) {
        return DayPortionModel(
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
        'Step 2 places month stepper at top, renders cycle cards, and expands downward on tap',
        (tester) async {
      // Dates are relative to "now" so the test does not depend on the
      // calendar month it runs in.
      final now = DateTime.now();
      DateTime monthDay(int monthOffset, int day) =>
          DateTime(now.year, now.month + monthOffset, day);

      final activeChallenge = Challenge(
        id: 'active_current_month_cycle',
        startDate: monthDay(0, 12),
        endDate: monthDay(0, 18),
        portions: createPortions(completedDays: 3),
        reminderHour: 19,
        reminderMinute: 0,
        createdAt: monthDay(0, 12),
      );

      final pastChallenges = [
        // Completed earlier in October
        ChallengeModel(
          id: 'past_oct_1',
          startDate: monthDay(0, 1),
          endDate: monthDay(0, 7),
          portions: createPortionModels(completedDays: 7),
          reminderHour: 19,
          reminderMinute: 0,
          createdAt: monthDay(0, 1),
        ),
        // September cycles
        ChallengeModel(
          id: 'past_sep_1',
          startDate: monthDay(-1, 1),
          endDate: monthDay(-1, 7),
          portions: createPortionModels(completedDays: 7),
          reminderHour: 19,
          reminderMinute: 0,
          createdAt: monthDay(-1, 1),
        ),
        ChallengeModel(
          id: 'past_sep_2',
          startDate: monthDay(-1, 10),
          endDate: monthDay(-1, 16),
          portions: createPortionModels(completedDays: 7),
          reminderHour: 19,
          reminderMinute: 0,
          createdAt: monthDay(-1, 10),
        ),
      ];

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final storage = StorageService(prefs);
      await storage.saveHistoryJsonList(
        pastChallenges.map((c) => jsonEncode(c.toJson())).toList(),
      );

      await tester.pumpWidget(
        wrapWithLocalization(
          ProviderScope(
            overrides: [
              storageServiceProvider.overrideWithValue(storage),
              challengeStateProvider.overrideWith(
                (ref) => _FakeNotifier(
                  ChallengeState(
                    isLoading: false,
                    challenge: activeChallenge,
                    history: pastChallenges,
                    hasCompletedOnboarding: true,
                    isInitialized: true,
                  ),
                ),
              ),
            ],
            child: ProgressPage(onStartNewKhatmah: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Navigate to Step 2
      await tester.tap(find.text('This khatmah'));
      await tester.pumpAndSettle();

      // Verify Month Stepper is rendered
      expect(find.byKey(const Key('journey_prev_month_button')), findsOneWidget);
      expect(find.byKey(const Key('journey_next_month_button')), findsOneWidget);

      // Khatmahs are numbered once, oldest first: the two from last month
      // are 1 and 2, this month's are 3 (past_oct_1) and 4 (active).
      expect(find.text('Khatmah 3'), findsOneWidget);
      expect(find.text('Khatmah 4'), findsOneWidget);

      // Tapping a card header toggles expansion smoothly
      await tester.ensureVisible(find.text('Khatmah 3'));
      await tester.tap(find.text('Khatmah 3'));
      await tester.pumpAndSettle();

      // Step backwards to September (previous month)
      await tester.ensureVisible(find.byKey(const Key('journey_prev_month_button')));
      await tester.tap(find.byKey(const Key('journey_prev_month_button')));
      await tester.pumpAndSettle();

      // September past cycles should appear below the top month stepper
      expect(find.text('Khatmah 1'), findsOneWidget);
      expect(find.text('Khatmah 2'), findsOneWidget);

      // Step backwards to June (empty month with no past cycles)
      await tester.tap(find.byKey(const Key('journey_prev_month_button'))); // August
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('journey_prev_month_button'))); // July
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('journey_prev_month_button'))); // June
      await tester.pumpAndSettle();

      // June has no data -> shows clean empty state
      expect(find.textContaining('No Khatmahs recorded in'), findsOneWidget);
      expect(find.byKey(const Key('journey_today_jump_button')), findsOneWidget);

      // Tapping Current Month restores current month view
      await tester.tap(find.byKey(const Key('journey_today_jump_button')));
      await tester.pumpAndSettle();

      expect(find.text('Khatmah 4'), findsOneWidget);
    });
  });
}

class _FakeNotifier extends StateNotifier<ChallengeState>
    implements ChallengeNotifier {
  _FakeNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
