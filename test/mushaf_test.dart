import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_constants.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_plan.dart';
import 'package:thirty_juz_in_7_days/core/services/notification_service.dart';
import 'package:thirty_juz_in_7_days/core/services/storage_service.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/day_portion.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/notifiers/challenge_providers.dart';
import 'package:thirty_juz_in_7_days/features/mushaf/data/mushaf.dart';
import 'package:thirty_juz_in_7_days/features/mushaf/data/mushaf_search.dart';
import 'package:thirty_juz_in_7_days/features/mushaf/presentation/kashida.dart';
import 'package:thirty_juz_in_7_days/features/mushaf/presentation/mushaf_reader_page.dart';
import 'package:thirty_juz_in_7_days/features/navigation/main_navigation_shell.dart';
import 'package:thirty_juz_in_7_days/features/mushaf/presentation/read_in_mushaf_tile.dart';
import 'test_helper.dart';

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

  @override
  Future<void> scheduleRamadanMessages({DateTime? readingFrom, DateTime? readingTo, String? languageCode}) async {}

  @override
  Future<void> initialize({void Function(int dayNumber)? onMarkCompleted, String? languageCode}) async {}

  @override
  Future<void> syncTimeZone() async {}

  @override
  Future<void> setLanguage(String languageCode) async {}

  @override
  Future<bool> canScheduleExact() async => true;

  @override
  Future<bool> areNotificationsEnabled() async => true;
}

Mushaf _realMushaf() =>
    Mushaf.fromJson(jsonDecode(File(mushafAsset).readAsStringSync()) as Map<String, dynamic>);

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initTestLocalization();
  });

  group('The mushaf data', () {
    final mushaf = _realMushaf();

    test('604 pages of up to 15 lines; every ayah ends once', () {
      var ends = 0;
      for (var n = 1; n <= Mushaf.pageCount; n++) {
        final page = mushaf.page(n);
        expect(page.lines.length, inInclusiveRange(1, Mushaf.linesPerPage), reason: 'page $n');
        ends += page.lines.expand((l) => l.words).where((w) => w.isAyahEnd).length;
      }
      expect(ends, 6236);
    });

    test('Al-Fatihah opens the mushaf; page 3 is Al-Baqarah 6 onwards', () {
      final first = mushaf.page(1);
      expect(first.lines.first.kind, MushafLineKind.surahTitle);
      expect(first.lines.first.surah, 1);
      expect(mushaf.page(3).lines, hasLength(15));
      expect(mushaf.opening(1), startsWith('بِسۡمِ'));
    });

    test('stretching only adds strokes, never changes a word', () {
      for (var n = 1; n <= Mushaf.pageCount; n++) {
        for (final word in mushaf.page(n).lines.expand((l) => l.words)) {
          final place = bestKashida(word.text);
          if (place == null) continue;
          final out = elongate(word.text, 2);
          expect(out.substring(0, place.index) + out.substring(place.index + 2), word.text);
        }
      }
    });
  });

  group('Reading a day in the mushaf', () {
    late ProviderContainer container;

    Future<void> pumpReader(WidgetTester tester, {int startJuz = 1, Widget? home}) async {
      // The challenge loads on real time: created and awaited inside runAsync.
      await tester.runAsync(() async {
        SharedPreferences.setMockInitialValues({});
        final storage = StorageService(await SharedPreferences.getInstance());
        container = ProviderContainer(
          overrides: [
            storageServiceProvider.overrideWithValue(storage),
            notificationServiceProvider.overrideWithValue(_SilentNotifications()),
            mushafProvider.overrideWith((ref) async => _realMushaf()),
          ],
        );
        final notifier = container.read(challengeStateProvider.notifier);
        await notifier.ready;
        await notifier.startChallenge(
          startDate: DateTime.now(),
          reminderTime: const TimeOfDay(hour: 19, minute: 0),
          totalDays: 10,
          startJuz: startJuz,
        );
      });
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: wrapWithLocalization(home ?? const MushafReaderPage(dayNumber: 1)),
        ),
      );
      await tester.pumpAndSettle();
    }

    void phone(WidgetTester tester) {
      tester.view.physicalSize = const Size(400, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    int? bookmark() => container.read(challengeStateProvider).challenge!.portions.first.bookmarkPage;

    testWidgets('opens on the day\'s first page, with where it is', (tester) async {
      await pumpReader(tester, startJuz: 16);
      expect(tester.takeException(), isNull);
      // Day 1 of 10 from juz 16: pages 302–331.
      expect(find.textContaining('Page 302'), findsOneWidget);
      expect(find.text('Page 1 of 30'), findsOneWidget);
      expect(bookmark(), isNull);
    });

    testWidgets('a reminder\'s "Read now" opens its day, once', (tester) async {
      phone(tester);
      await pumpReader(tester, startJuz: 16, home: const MainNavigationShell());
      expect(find.byType(MushafReaderPage), findsNothing);
      final request = container.read(notificationServiceProvider).readRequest;
      request.value = 1;
      await tester.pumpAndSettle();
      expect(find.textContaining('Page 302'), findsOneWidget);
      expect(request.value, isNull);
      // Tapped again while reading: still the one page, left as it was.
      request.value = 1;
      await tester.pumpAndSettle();
      expect(find.byType(MushafReaderPage, skipOffstage: false), findsOneWidget);
      // Closing it lands on Today, and it opens again after that.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(MushafReaderPage), findsNothing);
      request.value = 1;
      await tester.pumpAndSettle();
      expect(find.byType(MushafReaderPage), findsOneWidget);
      // A day this khatmah doesn't have only opens the app.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      request.value = 99;
      await tester.pumpAndSettle();
      expect(find.byType(MushafReaderPage), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tap on the slider\'s handle picks a juz', (tester) async {
      phone(tester);
      await pumpReader(tester, startJuz: 16);
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('mushaf_slider')), matching: find.text('Juz 16')));
      await tester.pumpAndSettle();
      // All thirty are there at once, the one being read marked.
      for (final juz in [1, 16, 30]) {
        expect(find.byKey(ValueKey('mushaf_juz_$juz')).hitTestable(), findsOneWidget);
      }
      await tester.tap(find.byKey(const ValueKey('mushaf_juz_5')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Page 82'), findsOneWidget);
      expect(bookmark(), isNull);
    });

    testWidgets('the index opens at the surah being read', (tester) async {
      await pumpReader(tester, startJuz: 16);
      await tester.tap(find.byTooltip('Index'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // Page 302 is in Al-Kahf.
      final row = find.byKey(const ValueKey('surah_18'));
      expect(row.hitTestable(), findsOneWidget);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.textContaining('Page 293'), findsOneWidget);
    });
  });

  group('The bookmark follows the pages read', () {
    // Five sittings of six pages: 302–307, 308–313, 314–319, 320–325, 326–331.
    final day = DayPortion.forRange(dayNumber: 1, range: const PageRange(302, 331));

    test('only the first unread page moves it', () {
      expect(MushafReaderPage.bookmarkAfter(day, 302), 302);
      expect(MushafReaderPage.bookmarkAfter(day, 303), isNull);
      // Jumped ahead: the pages skipped are not counted as read.
      expect(MushafReaderPage.bookmarkAfter(day, 331), isNull);
    });

    test('never backwards, and never from outside the day', () {
      final reading = day.copyWith(bookmarkPage: 310);
      expect(MushafReaderPage.bookmarkAfter(reading, 305), isNull);
      expect(MushafReaderPage.bookmarkAfter(reading, 311), 311);
      expect(MushafReaderPage.bookmarkAfter(day, 312, pending: 315), isNull);
      expect(MushafReaderPage.bookmarkAfter(day, 316, pending: 315), 316);
      expect(MushafReaderPage.bookmarkAfter(day, 301), isNull);
      expect(MushafReaderPage.bookmarkAfter(day, 332), isNull);
    });

    test('Isha ticked first: reading still starts from the top', () {
      final isha = day.copyWith(readParts: [4]);
      expect(resumePage(isha), 302);
      expect(MushafReaderPage.bookmarkAfter(isha, 302), 302);
      expect(MushafReaderPage.bookmarkAfter(isha, 326), isNull);
      expect(isha.pagesLeft, 24);
    });

    test('ticked sittings are stepped over', () {
      final dhuhr = day.copyWith(readParts: [1], bookmarkPage: 307);
      expect(resumePage(dhuhr), 314);
      expect(MushafReaderPage.bookmarkAfter(dhuhr, 308), isNull);
      expect(MushafReaderPage.bookmarkAfter(dhuhr, 314), 314);
    });

    test('all read but not finished: opens on the last page, to finish', () {
      final all = day.copyWith(readParts: [0, 1, 2, 3, 4]);
      expect(resumePage(all), 331);
      expect(MushafReaderPage.bookmarkAfter(all, 331), isNull);
    });

    test('a finished day is left as it is, and opens at its start', () {
      final done = day.copyWith(isCompleted: true);
      expect(MushafReaderPage.bookmarkAfter(done, 302), isNull);
      expect(resumePage(done), 302);
    });
  });

  group('Searching the mushaf', () {
    final mushaf = _realMushaf();
    late MushafSearch search;
    setUpAll(() async => search = await MushafSearch.build(mushaf));

    test('every ayah, numbered within its surah, on its page', () {
      expect(mushaf.ayahs, hasLength(6236));
      final first = mushaf.ayahs.first;
      expect((first.surah, first.number, first.page), (1, 1, 1));
      final kursi = mushaf.ayahs.firstWhere((a) => a.surah == 2 && a.number == 255);
      expect(kursi.page, 42);
      final last = mushaf.ayahs.last;
      expect((last.surah, last.number, last.page), (114, 6, 604));
    });

    bool finds(String query, int surah, int ayah) =>
        search.find(query).ayahs.any((a) => a.surah == surah && a.number == ayah);

    test('today\'s spelling finds the Uthmani one', () {
      expect(finds('الرحمن الرحيم', 1, 1), isTrue);
      expect(finds('ويقيمون الصلاة', 2, 3), isTrue);
      expect(finds('الملائكة', 2, 30), isTrue);
      expect(finds('الله لا إله إلا هو الحي القيوم', 2, 255), isTrue);
      expect(finds('قل هو الله أحد', 112, 1), isTrue);
    });

    test('by reference, number or name', () {
      final ref = search.find('2:255');
      expect(ref.ayahs.single.page, 42);
      expect(ref.surahs.single.number, 2);
      expect(search.find('٢:٢٥٥').ayahs.single.number, 255);
      expect(search.find('18').surahs.single.number, 18);
      expect(search.find('baqara').surahs.single.number, 2);
      expect(search.find('الكهف').surahs.map((s) => s.number), contains(18));
    });

    test('nothing for a single letter or nonsense', () {
      expect(search.find('ب').ayahs, isEmpty);
      expect(search.find('zzzz').isEmpty, isTrue);
    });
  });
}
