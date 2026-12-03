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
        'Full Journey lists every khatmah newest first and opens one into its days',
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

      // No month stepper: all four khatmahs in one list, numbered oldest
      // first, newest at the top.
      expect(find.byKey(const Key('journey_prev_month_button')), findsNothing);
      for (var n = 1; n <= 4; n++) {
        expect(find.text('Khatmah $n'), findsOneWidget);
      }
      expect(tester.getTopLeft(find.text('Khatmah 4')).dy,
          lessThan(tester.getTopLeft(find.text('Khatmah 1')).dy));
      expect(find.text('Completed'), findsNWidgets(3));

      // Opening a khatmah shows its days, labelled and with page counts.
      await tester.ensureVisible(find.text('Khatmah 3'));
      await tester.tap(find.text('Khatmah 3'));
      await tester.pumpAndSettle();
      final card = find.byKey(const Key('journey_cycle_past_oct_1'));
      expect(
          find.descendant(of: card, matching: find.textContaining('Day 7 · ')),
          findsOneWidget);
      expect(
          find.descendant(of: card, matching: find.textContaining(' pages')),
          findsNWidgets(7));
    });
  });
}

class _FakeNotifier extends StateNotifier<ChallengeState>
    implements ChallengeNotifier {
  _FakeNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
