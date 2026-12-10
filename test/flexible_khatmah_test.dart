import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_constants.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_plan.dart';
import 'package:thirty_juz_in_7_days/core/constants/quran_data.dart';
import 'package:thirty_juz_in_7_days/core/localization/notification_copy.dart';
import 'package:thirty_juz_in_7_days/core/services/notification_service.dart';
import 'package:thirty_juz_in_7_days/core/services/storage_service.dart';
import 'package:thirty_juz_in_7_days/features/challenge/data/datasources/challenge_local_data_source.dart';
import 'package:thirty_juz_in_7_days/features/challenge/data/models/challenge_model.dart';
import 'package:thirty_juz_in_7_days/features/challenge/data/models/challenge_schema.dart';
import 'package:thirty_juz_in_7_days/features/challenge/data/repositories/challenge_repository_impl.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/challenge.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/day_portion.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/notifiers/challenge_notifier.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/notifiers/challenge_providers.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/notifiers/challenge_state.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/pages/home_page.dart';
import 'package:thirty_juz_in_7_days/features/home_widget/home_widget_service.dart';
import 'test_helper.dart';

class _RecordingNotifications extends NotificationService {
  List<DefaultPortionData> lastSchedule = const [];

  @override
  Future<void> scheduleChallengeReminders({
    required DateTime startDate,
    TimeOfDay reminderTime = const TimeOfDay(hour: 19, minute: 0),
    required List<DefaultPortionData> schedule,
    Set<int> completedDays = const {},
    TimeOfDay? followUpTime,
    String? languageCode,
  }) async {
    lastSchedule = schedule;
  }

  @override
  Future<void> cancelDayReminder(int dayNumber) async {}

  @override
  Future<void> cancelAll() async {}

  @override
  Future<void> showCompletionNotification() async {}
}

class _FakeNotifier extends StateNotifier<ChallengeState>
    implements ChallengeNotifier {
  _FakeNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<(ChallengeRepositoryImpl, _RecordingNotifications)> _repo() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final storage = StorageService(prefs);
  final notif = _RecordingNotifications();
  return (
    ChallengeRepositoryImpl(
      localDataSource: ChallengeLocalDataSourceImpl(storage),
      notificationService: notif,
      storageService: storage,
    ),
    notif,
  );
}

Challenge _plan(int days, {int startedDaysAgo = 0, int completed = 0}) {
  final now = DateTime.now();
  final start = DateTime(now.year, now.month, now.day - startedDaysAgo);
  final slots = KhatmahPlan.slots(days);
  return Challenge(
    id: 'p$days',
    startDate: start,
    endDate: DateTime(start.year, start.month, start.day + days - 1),
    totalDays: days,
    portions: [
      for (var i = 0; i < days; i++)
        DayPortion.forRange(
          dayNumber: i + 1,
          range: slots[i],
        ).copyWith(isCompleted: i < completed),
    ],
    reminderHour: 19,
    reminderMinute: 0,
    createdAt: start,
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initTestLocalization();
  });

  group('KhatmahPlan slots', () {
    for (final days in [3, 5, 7, 10, 15, 20, 30, 45, 60]) {
      test('$days days cover the mushaf once, in order', () {
        final slots = KhatmahPlan.slots(days);
        expect(slots, hasLength(days));
        expect(slots.last.end, QuranData.totalPages);
        for (var i = 1; i < slots.length; i++) {
          expect(slots[i].start, slots[i - 1].end + 1);
        }
      });
    }

    test('7 days keeps the traditional seven-part division', () {
      final slots = KhatmahPlan.slots(7);
      expect(slots.first, const PageRange(1, 105)); // Al-Fatihah..An-Nisa
      expect(slots.last.start, QuranData.startPageOf(50)); // Qaf
    });

    test('30 days is one juz a day; 10 days is three', () {
      final thirty = KhatmahPlan.slots(30);
      expect(thirty.first, const PageRange(1, 21));
      expect(thirty[1], const PageRange(22, 41));
      expect(thirty.last, const PageRange(582, 604));
      expect(KhatmahPlan.slots(10).first, const PageRange(1, 61));
    });

    test('other lengths split pages evenly', () {
      final sizes = KhatmahPlan.slots(20).map((s) => s.pageCount);
      expect(
        sizes.reduce((a, b) => a > b ? a : b) -
            sizes.reduce((a, b) => a < b ? a : b),
        lessThanOrEqualTo(1),
      );
    });
  });

  group('Long khatmahs', () {
    test('a 30-day khatmah tracks days, pages and completion', () {
      final c = _plan(30, startedDaysAgo: 9, completed: 10);
      expect(c.currentDayNumber, 10);
      expect(c.isActive, isTrue);
      expect(c.daysRemaining, 20);
      expect(c.completedPortionsCount, 10);
      expect(c.isBehindSchedule, isFalse);
      expect(Challenge.juzLabelFor(c.portions[3]), '4');
      expect(_plan(30, completed: 30).isAllPortionsCompleted, isTrue);
    });

    test('period ends after its own length, not after 7 days', () {
      expect(_plan(30, startedDaysAgo: 10).isExpired, isFalse);
      expect(_plan(10, startedDaysAgo: 10).isExpired, isTrue);
    });

    test('repository starts a 30-day khatmah with juz-based days', () async {
      final (repo, notif) = await _repo();
      final c = await repo.startChallenge(
        startDate: DateTime.now(),
        reminderTime: const TimeOfDay(hour: 20, minute: 0),
        totalDays: 30,
      );
      expect(c.totalDays, 30);
      expect(c.portions, hasLength(30));
      expect(c.portions.first.startPage, 1);
      expect(c.portions.first.startSurah, 'Al-Fatihah');
      expect(AppDateDiff.days(c.startDate, c.endDate), 29);
      // Reminders are planned for every day.
      expect(notif.lastSchedule, hasLength(30));

      // Persisted and read back with its length.
      final reloaded = await repo.getActiveChallenge();
      expect(reloaded!.totalDays, 30);
      expect(reloaded.portions[29].endPage, 604);
    });

    test('lengths outside 3–60 are clamped', () async {
      final (repo, _) = await _repo();
      final c = await repo.startChallenge(
        startDate: DateTime.now(),
        reminderTime: const TimeOfDay(hour: 20, minute: 0),
        totalDays: 1,
      );
      expect(c.totalDays, KhatmahPlan.minDays);
    });
  });

  group('Schema v3', () {
    test('older saved khatmahs become 7-day ones with page ranges', () {
      final legacy = {
        'schemaVersion': 2,
        'id': 'old',
        'startDate': DateTime(2026, 11, 1).toIso8601String(),
        'endDate': DateTime(2026, 11, 7).toIso8601String(),
        'reminderHour': 19,
        'reminderMinute': 0,
        'createdAt': DateTime(2026, 11, 1).toIso8601String(),
        'portions': [
          for (final d in KhatmahConstants.traditionalSchedule)
            {
              'dayNumber': d.dayNumber,
              'startSurah': d.startSurah,
              'endSurah': d.endSurah,
              'surahCount': d.surahCount,
            },
        ],
      };
      final upgraded = ChallengeSchema.upgrade(legacy);
      expect(upgraded['schemaVersion'], 4);
      expect(upgraded['totalDays'], 7);
      final first = (upgraded['portions'] as List).first as Map;
      expect(first['startPage'], 1); // Al-Fatihah is part of Day 1
      expect(first['startSurah'], 'Al-Fatihah');
      expect(first['endPage'], 105);

      final model = ChallengeModel.fromJson(legacy);
      expect(model.totalDays, 7);
      expect(jsonDecode(jsonEncode(model.toJson()))['totalDays'], 7);
    });
  });

  group('Schema v4', () {
    test(
      'a saved 7-day plan that skipped Al-Fatihah gets it back on Day 1',
      () {
        final saved = {
          'schemaVersion': 3,
          'id': 'v3',
          'startDate': DateTime(2026, 12, 1).toIso8601String(),
          'endDate': DateTime(2026, 12, 7).toIso8601String(),
          'createdAt': DateTime(2026, 12, 1).toIso8601String(),
          'totalDays': 7,
          'portions': [
            {
              'dayNumber': 1,
              'startSurah': 'Al-Baqarah',
              'endSurah': 'An-Nisa',
              'startSurahAr': 'البقرة',
              'endSurahAr': 'النساء',
              'surahCount': 3,
              'isCompleted': true,
              'readParts': [0, 1, 2, 3, 4],
              'startPage': 2,
              'endPage': 105,
            },
            {
              'dayNumber': 2,
              'startSurah': "Al-Ma'idah",
              'endSurah': 'At-Tawbah',
              'surahCount': 5,
              'startPage': 106,
              'endPage': 207,
            },
          ],
        };
        final c = ChallengeModel.fromJson(saved);
        final day1 = c.portions.first;
        expect(day1.startPage, 1);
        expect(day1.rangeDisplay, 'Al-Fatihah → An-Nisa');
        expect(day1.rangeDisplayAr, 'الفاتحة ← النساء');
        expect(day1.isCompleted, isTrue); // progress is kept
        expect(c.portions[1].startPage, 106); // later days are untouched
      },
    );
  });

  group('Bookmark and pages left', () {
    test('a bookmark counts pages up to it and sets where to continue', () {
      final day = _plan(7).portions.first; // pages 1..105
      final marked = day.copyWith(bookmarkPage: 41);
      expect(marked.pagesReadHere, 41);
      expect(marked.pagesLeft, 64);
      expect(marked.continueFromPage, 42);
      expect(marked.readingProgress, closeTo(41 / 105, 0.001));
      // Out-of-range bookmarks are ignored.
      expect(day.copyWith(bookmarkPage: 300).pagesReadHere, 0);
    });

    test('bookmark and ticked parts combine', () {
      final day = _plan(7).portions.first.copyWith(readParts: [2]);
      final part = day.parts[2];
      final both = day.copyWith(bookmarkPage: day.startPage + 9);
      expect(both.pagesReadHere, 10 + part.pageCount);
    });

    test(
      'repository saves the bookmark and the follow-up names pages left',
      () async {
        final (repo, notif) = await _repo();
        await repo.startChallenge(
          startDate: DateTime.now(),
          reminderTime: const TimeOfDay(hour: 20, minute: 0),
        );
        final updated = await repo.updateBookmark(1, 50);
        expect(updated.portions.first.bookmarkPage, 50);
        expect(notif.lastSchedule.first.pagesLeft, 55); // 105 - 50
        expect(notif.lastSchedule[1].pagesLeft, isNull);

        final cleared = await repo.updateBookmark(1, null);
        expect(cleared.portions.first.bookmarkPage, isNull);
        expect(
          (await repo.getActiveChallenge())!.portions.first.bookmarkPage,
          isNull,
        );
      },
    );

    test('notifications name the pages, and where to continue', () {
      final en = NotificationCopy.of('en');
      expect(
        en.portionBody(3, 'Yunus → An-Nahl', from: 208, to: 281),
        'Day 3 · pages 208–281 · Yunus → An-Nahl',
      );
      expect(
        en.followUpBody(
          3,
          'Yunus → An-Nahl',
          from: 208,
          to: 281,
          pagesLeft: 12,
          nextPage: 270,
        ),
        '12 pages left · continue from page 270',
      );
      // Not started yet: the day's pages again.
      expect(
        en.followUpBody(3, 'Yunus → An-Nahl', from: 208, to: 281),
        'Day 3 · pages 208–281 · Yunus → An-Nahl',
      );
    });

    testWidgets('today card shows pages left and the bookmark', (tester) async {
      final c = _plan(7);
      final withBookmark = c.copyWith(
        portions: [
          c.portions.first.copyWith(
            bookmarkPage: c.portions.first.startPage + 19,
          ),
          ...c.portions.skip(1),
        ],
      );
      await tester.pumpWidget(
        wrapWithLocalization(
          ProviderScope(
            overrides: [
              challengeStateProvider.overrideWith(
                (ref) => _FakeNotifier(
                  ChallengeState(
                    isInitialized: true,
                    hasCompletedOnboarding: true,
                    challenge: withBookmark,
                  ),
                ),
              ),
            ],
            child: HomePage(onStartNewKhatmah: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('pages_left_today')), findsOneWidget);
      expect(find.textContaining('85 pages left today'), findsOneWidget);
      final stopAt = withBookmark.portions.first.bookmarkPage;
      expect(find.text('Stopped at page $stopAt'), findsOneWidget);
    });
  });

  reopenTests();

  group('Widget payload for other lengths', () {
    test(
      '30-day khatmah: header names the length, bar shows pages read',
      () async {
        final c = _plan(30, startedDaysAgo: 14, completed: 14);
        final payload = await HomeWidgetService.buildPayload(c, 'en');
        final dates = payload['dates'] as Map<String, dynamic>;
        expect(dates, hasLength(30));
        final now = DateTime.now();
        final key =
            '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
        final today = dates[key] as Map<String, dynamic>;
        expect(today['header'], 'Day 15 of 30');
        expect(today['range'], startsWith('Pages '));
        // 14 of 30 days read: just under half the pages.
        expect(today['progress'], inInclusiveRange(40, 50));
      },
    );

    test('3-day khatmah names its length', () async {
      final payload = await HomeWidgetService.buildPayload(_plan(3), 'en');
      final first =
          (payload['dates'] as Map<String, dynamic>).values.first as Map;
      expect(first['detail'], startsWith('Day 1 of 3 · '));
    });
  });
}

/// Whole days between two dates.
class AppDateDiff {
  static int days(DateTime a, DateTime b) => DateTime(
    b.year,
    b.month,
    b.day,
  ).difference(DateTime(a.year, a.month, a.day)).inDays;
}

void reopenTests() {
  group('Undo completion', () {
    DayPortion day() => _plan(7).portions.first; // pages 1..105, 5 parts

    test('all parts ticked: the last tick is rolled back', () {
      final done = day().copyWith(
        readParts: [0, 1, 2, 3, 4],
        isCompleted: true,
      );
      final reopened = done.reopened();
      expect(reopened.isCompleted, isFalse);
      expect(reopened.completedAt, isNull);
      expect(reopened.readParts, [0, 1, 2, 3]);
      expect(reopened.pagesLeft, greaterThan(0));
    });

    test('bookmark on the last page moves back before the last part', () {
      final d = day();
      final done = d.copyWith(bookmarkPage: d.endPage, isCompleted: true);
      final reopened = done.reopened();
      expect(reopened.bookmarkPage, d.parts.last.startPage - 1);
      expect(reopened.readPartCount, 4);
    });

    test('nothing read: progress stays empty', () {
      final reopened = day().copyWith(isCompleted: true).reopened();
      expect(reopened.readParts, isEmpty);
      expect(reopened.bookmarkPage, isNull);
    });

    test(
      'repository undo leaves the day partly read, not 0 pages left',
      () async {
        final (repo, _) = await _repo();
        await repo.startChallenge(
          startDate: DateTime.now(),
          reminderTime: const TimeOfDay(hour: 20, minute: 0),
        );
        await repo.updateReadParts(1, [0, 1, 2, 3, 4]);
        await repo.markDayCompleted(1);
        final undone = await repo.undoDayCompletion(1);
        final first = undone.portions.first;
        expect(first.isCompleted, isFalse);
        expect(first.pagesLeft, first.parts.last.pageCount);
      },
    );
  });
}
