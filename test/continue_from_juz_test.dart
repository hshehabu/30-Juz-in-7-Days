import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_constants.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_plan.dart';
import 'package:thirty_juz_in_7_days/core/constants/quran_data.dart';
import 'package:thirty_juz_in_7_days/core/services/notification_service.dart';
import 'package:thirty_juz_in_7_days/core/services/storage_service.dart';
import 'package:thirty_juz_in_7_days/features/challenge/data/datasources/challenge_local_data_source.dart';
import 'package:thirty_juz_in_7_days/features/challenge/data/models/challenge_model.dart';
import 'package:thirty_juz_in_7_days/features/challenge/data/repositories/challenge_repository_impl.dart';
import 'package:thirty_juz_in_7_days/features/onboarding/presentation/pages/onboarding_flow_page.dart';
import 'test_helper.dart';

/// A reader who began a khatmah before installing the app tells it the juz
/// they reached; the plan covers only that juz to the end.

class _SilentNotifications extends NotificationService {
  @override
  Future<void> scheduleChallengeReminders({
    required DateTime startDate,
    TimeOfDay reminderTime = const TimeOfDay(hour: 19, minute: 0),
    required List<DefaultPortionData> schedule,
    Set<int> completedDays = const {},
    TimeOfDay? followUpTime,
    String? languageCode,
  }) async {}

  @override
  Future<void> cancelAll() async {}

  @override
  Future<void> cancelDayReminder(int dayNumber) async {}

  @override
  Future<void> showCompletionNotification() async {}
}

Future<ChallengeRepositoryImpl> _repo() async {
  SharedPreferences.setMockInitialValues({});
  final storage = StorageService(await SharedPreferences.getInstance());
  return ChallengeRepositoryImpl(
    localDataSource: ChallengeLocalDataSourceImpl(storage),
    notificationService: _SilentNotifications(),
    storageService: storage,
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initTestLocalization();
  });

  group('Plan from a juz', () {
    test('juz 13 in 6 days: three juz a day, ending at An-Nas', () {
      final slots = KhatmahPlan.slots(6, fromJuz: 13);
      expect(slots, hasLength(6));
      expect(slots.first.start, KhatmahPlan.juzStartPage(13));
      expect(slots.first.end, KhatmahPlan.juzEndPage(15));
      expect(slots.last.end, QuranData.totalPages);
    });

    test('an uneven split still covers every page once, in order', () {
      for (final (juz, days) in [(13, 10), (2, 7), (25, 4), (30, 3)]) {
        final slots = KhatmahPlan.slots(days, fromJuz: juz);
        expect(slots.first.start, KhatmahPlan.juzStartPage(juz));
        expect(slots.last.end, QuranData.totalPages);
        for (var i = 1; i < slots.length; i++) {
          expect(slots[i].start, slots[i - 1].end + 1, reason: '$juz/$days');
        }
        expect(slots.every((s) => s.pageCount >= 1), isTrue);
      }
    });

    test('never more days than pages left', () {
      expect(KhatmahPlan.maxDaysFrom(1), KhatmahPlan.maxDays);
      expect(KhatmahPlan.maxDaysFrom(30), KhatmahPlan.pagesFrom(30));
      expect(KhatmahPlan.slots(60, fromJuz: 30), hasLength(KhatmahPlan.pagesFrom(30)));
    });

    test('from juz 1 the plans are unchanged', () {
      expect(KhatmahPlan.slots(7, fromJuz: 1), same(KhatmahPlan.slots(7)));
      expect(KhatmahPlan.slots(10).first, const PageRange(1, 61));
    });
  });

  group('A khatmah that continues', () {
    test('starts at the juz, counts only what is left, and is saved', () async {
      final repo = await _repo();
      final c = await repo.startChallenge(
        startDate: DateTime.now(),
        reminderTime: const TimeOfDay(hour: 19, minute: 0),
        totalDays: 6,
        startJuz: 13,
      );
      expect(c.startJuz, 13);
      expect(c.juzInPlan, 18);
      expect(c.portions.first.startPage, KhatmahPlan.juzStartPage(13));
      expect(c.portions.last.endPage, QuranData.totalPages);
      expect(c.totalPages, KhatmahPlan.pagesFrom(13));

      final saved = await repo.getActiveChallenge();
      expect(saved!.startJuz, 13);
      expect(saved.totalPages, KhatmahPlan.pagesFrom(13));
    });

    test('reading every day finishes it', () async {
      final repo = await _repo();
      final c = await repo.startChallenge(
        startDate: DateTime.now(),
        reminderTime: const TimeOfDay(hour: 19, minute: 0),
        totalDays: 3,
        startJuz: 28,
      );
      final done = c.copyWith(
        portions: [for (final p in c.portions) p.copyWith(isCompleted: true)],
      );
      expect(done.isAllPortionsCompleted, isTrue);
      expect(done.juzRead, 3);
      expect(
        KhatmahPlan.isComplete(3, [for (final p in done.portions) p.pageRange], fromJuz: 28),
        isTrue,
      );
    });

    test('restarting keeps the juz it continues from', () async {
      final repo = await _repo();
      await repo.startChallenge(
        startDate: DateTime.now(),
        reminderTime: const TimeOfDay(hour: 19, minute: 0),
        totalDays: 6,
        startJuz: 13,
      );
      final again = await repo.restartCurrentChallenge();
      expect(again.startJuz, 13);
    });

    test('a khatmah saved before this feature starts at juz 1', () {
      final json = ChallengeModel.fromEntity(
        ChallengeModel.fromJson({
          'id': 'old',
          'startDate': '2026-12-01T00:00:00.000',
          'endDate': '2026-12-07T00:00:00.000',
          'portions': <dynamic>[],
          'createdAt': '2026-12-01T00:00:00.000',
          'totalDays': 7,
        }),
      ).toJson();
      expect(json['startJuz'], 1);
    });
  });

  group('Onboarding', () {
    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        wrapWithLocalization(
          ProviderScope(
            child: Scaffold(body: OnboardingFlowPage(onCompleted: () {})),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final start = find.text('Start a khatmah').last;
      await tester.tap(start);
      await tester.pumpAndSettle();
    }

    Future<void> tapKey(WidgetTester tester, String key) async {
      final finder = find.byKey(ValueKey(key));
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    testWidgets('one quiet link; choosing a juz updates the daily amounts', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('I already started a khatmah'), findsOneWidget);
      // From the start, 7 days is about 87 pages a day.
      expect(find.textContaining('About 87 pages'), findsOneWidget);

      await tapKey(tester, 'start_juz');
      expect(find.text('Where are you in your khatmah?'), findsOneWidget);
      await tapKey(tester, 'juz_16');
      expect(tester.takeException(), isNull);

      // 15 juz left (pages 302–604): 7 days is about 44 pages a day.
      expect(find.text('Continuing from Juz 16'), findsOneWidget);
      expect(find.textContaining('About 44 pages'), findsOneWidget);

      await tapKey(tester, 'duration_7');
      await tapKey(tester, 'start_0');
      await tester.tap(find.text('Review Plan').last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Juz 16'), findsWidgets);
      expect(find.text('Pages 302–344'), findsOneWidget);
    });

    testWidgets('going back to the start restores the full plan', (tester) async {
      await pump(tester);
      await tapKey(tester, 'start_juz');
      await tapKey(tester, 'juz_30');
      // Juz 30 is 23 pages: the 30-day choice no longer fits.
      expect(find.byKey(const ValueKey('duration_30')), findsNothing);
      await tapKey(tester, 'start_juz');
      await tapKey(tester, 'juz_1');
      expect(find.byKey(const ValueKey('duration_30')), findsOneWidget);
      expect(find.text('I already started a khatmah'), findsOneWidget);
    });
  });
}
