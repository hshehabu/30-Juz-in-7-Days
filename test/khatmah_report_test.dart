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

  Challenge khatmah(String id, DateTime start, {int done = 0}) => Challenge(
        id: id,
        startDate: start,
        endDate: start.add(const Duration(days: 6)),
        portions: [
          for (final d in KhatmahConstants.traditionalSchedule)
            DayPortion(
              dayNumber: d.dayNumber,
              startSurah: d.startSurah,
              endSurah: d.endSurah,
              startSurahAr: d.startSurahAr,
              endSurahAr: d.endSurahAr,
              surahCount: d.surahCount,
              isCompleted: d.dayNumber <= done,
              completedAt: d.dayNumber <= done
                  ? start.add(Duration(days: d.dayNumber - 1))
                  : null,
            ),
        ],
        reminderHour: 18,
        reminderMinute: 0,
        createdAt: start,
      );

  testWidgets(
      'the report folds khatmahs left before any reading and leads with pages read',
      (tester) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final current = khatmah('current', today, done: 1);
    final history = [
      current,
      for (var i = 1; i <= 3; i++)
        khatmah('restart_$i', today.subtract(Duration(minutes: i))),
    ];
    await tester.pumpWidget(wrapWithLocalization(ProviderScope(
      overrides: [
        challengeStateProvider.overrideWith((ref) => _FakeNotifier(ChallengeState(
              isLoading: false,
              challenge: current,
              history: history,
              hasCompletedOnboarding: true,
            ))),
      ],
      child: ProgressPage(
        onStartNewKhatmah: () {},
        initialStep: JourneyStep.whereAmIInThePlan,
      ),
    )));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('lifetime_report')), findsOneWidget);
    expect(find.text('Pages read'), findsOneWidget);
    expect(find.text('3 restarted early'), findsOneWidget);
    // Folded: only the current one is listed.
    expect(find.textContaining('Khatmah '), findsOneWidget);

    await tester.tap(find.text('3 restarted early'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Khatmah '), findsNWidgets(4));
  });
}

class _FakeNotifier extends StateNotifier<ChallengeState>
    implements ChallengeNotifier {
  _FakeNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
