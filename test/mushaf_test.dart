import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_constants.dart';
import 'package:thirty_juz_in_7_days/core/constants/quran_data.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_plan.dart';
import 'package:thirty_juz_in_7_days/core/services/notification_service.dart';
import 'package:thirty_juz_in_7_days/core/services/storage_service.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/day_portion.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/notifiers/challenge_providers.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/widgets/portion_actions.dart';
import 'package:thirty_juz_in_7_days/features/kahf/kahf_friday.dart';
import 'package:thirty_juz_in_7_days/features/mushaf/data/mushaf.dart';
import 'package:thirty_juz_in_7_days/features/mushaf/data/mushaf_search.dart';
import 'package:thirty_juz_in_7_days/features/mushaf/presentation/kashida.dart';
import 'package:thirty_juz_in_7_days/features/mushaf/presentation/mushaf_page_view.dart';
import 'package:thirty_juz_in_7_days/features/mushaf/presentation/mushaf_reader_page.dart';
import 'package:thirty_juz_in_7_days/features/mushaf/presentation/portion_peek.dart';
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

Mushaf _realMushaf() => Mushaf.fromJson(jsonDecode(File(mushafAsset).readAsStringSync()) as Map<String, dynamic>);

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
      phone(tester);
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

    testWidgets('holding the page number brings the page slider', (tester) async {
      phone(tester);
      await pumpReader(tester, startJuz: 16);
      expect(find.byKey(const ValueKey('mushaf_scrubber')), findsNothing);
      // With the bars showing, the title is held; once they step aside, the page number.
      final number = find.byKey(const ValueKey('mushaf_title'));
      final hold = await tester.startGesture(tester.getCenter(number));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mushaf_scrubber')), findsOneWidget);
      // Slide toward the end of the mushaf (left), let go: a jump, with a way back.
      await hold.moveBy(const Offset(-120, 0));
      await tester.pump();
      await hold.up();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mushaf_scrubber')), findsNothing);
      expect(find.text('Back to page 302'), findsOneWidget);
      // A jump reads nothing.
      expect(bookmark(), isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the page just turned past can be taken back', (tester) async {
      phone(tester);
      await pumpReader(tester, startJuz: 16);
      final view = tester.widget<PageView>(find.byType(PageView));
      view.controller!.jumpToPage(302);
      await tester.pumpAndSettle(const Duration(seconds: 3));
      expect(bookmark(), 302);
      await tester.tapAt(const Offset(200, 400));
      await tester.pumpAndSettle();
      expect(find.text('Page 302 not read'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mushaf_not_read')).hitTestable());
      await tester.pumpAndSettle(const Duration(seconds: 3));
      expect(bookmark(), isNull);
      expect(find.byKey(const ValueKey('mushaf_not_read')), findsNothing);
    });

    testWidgets('pages turned past can be marked not read', (tester) async {
      phone(tester);
      await pumpReader(tester, startJuz: 16);
      final view = tester.widget<PageView>(find.byType(PageView));
      Future<void> turnTo(int page) async {
        view.controller!.jumpToPage(page - 1);
        await tester.pumpAndSettle(const Duration(seconds: 3));
      }

      await turnTo(303);
      await turnTo(304);
      await turnTo(305);
      expect(bookmark(), 304);
      // Back on a page counted as read: the way to take it back shows.
      await turnTo(303);
      expect(find.byKey(const ValueKey('mushaf_not_read')), findsOneWidget);
      // The bars have stepped aside: a tap on the page brings them back.
      await tester.tapAt(const Offset(200, 400));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mushaf_not_read')).hitTestable());
      await tester.pumpAndSettle(const Duration(seconds: 3));
      expect(bookmark(), 302);
      // Now the page before, still read, can be taken back in turn.
      expect(find.text('Page 302 not read'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the panel names the sitting and what is left of it', (tester) async {
      phone(tester);
      await pumpReader(tester, startJuz: 16);
      // Day 1: pages 302–331 in five sittings of six pages.
      expect(find.text('After Fajr · 6 pages left'), findsOneWidget);
      expect(find.text('Page 1 of 30'), findsOneWidget);
    });

    DayPortion day() => container.read(challengeStateProvider).challenge!.portions.first;

    testWidgets('a stop mid-page counts the pages before it; its last ayah counts the page', (tester) async {
      await pumpReader(tester, startJuz: 16);
      final mushaf = _realMushaf();
      final ayahs = mushaf.ayahsOn(309);
      // Day 1: pages 302–331 in sittings of six; the first two ticked.
      final ticked = day().copyWith(readParts: [0, 1]);
      final mid = stoppedAt(ticked, ayah: ayahs[2], page: 309, lastOnPage: false);
      expect(mid.bookmarkPage, 308);
      expect(mid.validStop, ayahs[2]);
      // The second sitting (308–313) is past the stop: no longer ticked.
      expect(mid.readParts, [0]);
      final end = stoppedAt(ticked, ayah: ayahs.last, page: 309, lastOnPage: true);
      expect(end.bookmarkPage, 309);
      expect(end.validStop, ayahs.last);
      // On the first page, before its last ayah: nothing whole read yet.
      final first = stoppedAt(day(), ayah: mushaf.ayahsOn(302).first, page: 302, lastOnPage: false);
      expect(first.bookmarkPage, isNull);
      expect(first.validStop, isNotNull);
      // A page bookmark saved later leaves the ayah behind.
      expect(mid.copyWith(bookmarkPage: 310).validStop, isNull);
    });

    testWidgets('holding an ayah marks it to continue from, with undo, and it shows on return', (tester) async {
      phone(tester);
      await pumpReader(tester, startJuz: 16);
      await tester.pumpAndSettle(const Duration(seconds: 3));
      final page = find.byType(MushafPageView);
      await tester.longPress(page);
      await tester.pump(const Duration(milliseconds: 300));
      final stop = day().stopAyah;
      expect(stop, isNotNull);
      expect(day().stopPage, 302);
      expect(day().bookmarkPage, isNull);
      // The one held is the next to read: only what is before it is read.
      final ayahs = _realMushaf().ayahsOn(302);
      final held = tester.widget<MushafPageView>(page).highlight!;
      expect(ayahs.indexOf(held), greaterThan(0));
      expect(stop, ayahs[ayahs.indexOf(held) - 1]);
      expect(tester.widget<MushafPageView>(page).stop, stop);
      expect(find.text('Continue from ${QuranData.surah(held ~/ 1000).nameEn} ${held % 1000}'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mushaf_note_action')));
      await tester.pumpAndSettle();
      expect(day().stopAyah, isNull);
      expect(tester.widget<MushafPageView>(page).stop, isNull);

      await tester.longPress(page);
      await tester.pumpAndSettle(const Duration(seconds: 6));
      expect(day().stopAyah, stop);
      expect(find.byKey(const ValueKey('mushaf_note_action')), findsNothing);

      // Opened again: on page 302, that same ayah softly marked.
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: wrapWithLocalization(const MushafReaderPage(key: ValueKey('again'), dayNumber: 1)),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 3));
      expect(tester.widget<MushafPageView>(find.byType(MushafPageView)).highlight, held);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the bars never cover a line of the page', (tester) async {
      phone(tester);
      await pumpReader(tester, startJuz: 16);
      final view = tester.widget<MushafPageView>(find.byType(MushafPageView));
      final page = tester.getRect(find.byType(MushafPageView));
      final top = tester.getRect(find.byTooltip('Close the mushaf')).bottom;
      final panel = tester.getRect(find.text('Page 1 of 30')).top;
      expect(page.top + view.room!.value.top, greaterThanOrEqualTo(top));
      expect(page.bottom - view.room!.value.bottom, lessThanOrEqualTo(panel));
      // Once they step aside, the page takes its room back.
      await tester.pumpAndSettle(const Duration(seconds: 3));
      expect(view.room!.value, EdgeInsets.zero);
    });

    testWidgets('the mushaf tile names the ayah to continue from', (tester) async {
      phone(tester);
      await pumpReader(
        tester,
        startJuz: 16,
        home: Consumer(
          builder: (context, ref, _) => Scaffold(
            body: ReadInMushafTile(portion: ref.watch(challengeStateProvider).challenge!.portions.first, onTap: () {}),
          ),
        ),
      );
      final mushaf = _realMushaf();
      final ayahs = mushaf.ayahsOn(305);
      await tester.runAsync(
        () => container.read(challengeStateProvider.notifier).setStop(1, ayah: ayahs[1], page: 305, lastOnPage: false),
      );
      await tester.pumpAndSettle();
      final next = AyahKey(ayahs[2]);
      final surah = QuranData.surah(next.surah).nameEn;
      expect(find.text('Continue from $surah ${next.ayah} · page 305'), findsOneWidget);
      expect(find.text(mushaf.opening(305, from: next.value)), findsOneWidget);
    });

    Widget opener(Future<void> Function(BuildContext, WidgetRef) open) => Consumer(
      builder: (context, ref, _) => Scaffold(
        body: Center(
          child: TextButton(onPressed: () => open(context, ref), child: const Text('open')),
        ),
      ),
    );

    testWidgets('"Mark where I stopped": the mushaf opens after the next sitting, one tap marks', (tester) async {
      phone(tester);
      await pumpReader(
        tester,
        startJuz: 16,
        home: opener((context, ref) => PortionActions.markStop(context, ref, day())),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      // Sittings of six pages: after Fajr ends on page 307.
      expect(find.text("Tap the ayah you'll continue from"), findsOneWidget);
      MushafPageView shown() => tester.widget<MushafPageView>(find.byType(MushafPageView));
      expect(shown().pageNumber, 308);
      // Another sitting is a tap away, at its first page.
      await tester.ensureVisible(find.byKey(const ValueKey('mushaf_sitting_2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mushaf_sitting_2')));
      await tester.pumpAndSettle();
      expect(shown().pageNumber, 314);
      expect(day().bookmarkPage, isNull, reason: 'looking for the page reads nothing');
      await tester.tap(find.byType(MushafPageView));
      await tester.pump(const Duration(milliseconds: 300));
      expect(day().stopPage, 314);
      expect(find.textContaining('Continue from'), findsOneWidget);
      // It closes by itself, with undo on the page behind.
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(MushafReaderPage), findsNothing);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(day().stopAyah, isNull);
      expect(day().bookmarkPage, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a page\'s first ayah marks the page before as read; the day\'s first, nothing', (tester) async {
      phone(tester);
      await pumpReader(tester, startJuz: 16);
      final mushaf = _realMushaf();
      Future<void> hold(int page, int ayah) async {
        tester.widget<PageView>(find.byType(PageView)).controller!.jumpToPage(page - 1);
        await tester.pumpAndSettle();
        final view = tester
            .widgetList<MushafPageView>(find.byType(MushafPageView))
            .firstWhere((v) => v.pageNumber == page);
        await tester.runAsync(() async => view.onAyahPress!(ayah));
        await tester.pumpAndSettle(const Duration(seconds: 6));
      }

      final first = mushaf.ayahsOn(305).first;
      await hold(305, first);
      expect(day().bookmarkPage, 304);
      expect(readingPlaceName(mushaf, day(), isAr: false), endsWith(' ${first % 1000}'));
      expect(MushafReaderPage.markingPage(day(), planOn: true), 305);
      await hold(302, mushaf.ayahsOn(302).first);
      expect(day().pagesReadHere, 0);
      expect(day().stopAyah, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('marking outside the portion says so, with the way back', (tester) async {
      phone(tester);
      await pumpReader(
        tester,
        startJuz: 16,
        home: opener((context, ref) => PortionActions.markStop(context, ref, day())),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mushaf_to_portion')), findsNothing);
      tester.widget<PageView>(find.byType(PageView)).controller!.jumpToPage(99);
      await tester.pumpAndSettle();
      expect(find.text('Page 100 is not in your portion'), findsOneWidget);
      expect(find.text('Your portion is pages 302–331'), findsOneWidget);
      await tester.tap(find.byType(MushafPageView));
      await tester.pumpAndSettle();
      expect(day().stopAyah, isNull);
      await tester.tap(find.byKey(const ValueKey('mushaf_to_portion')));
      await tester.pumpAndSettle();
      expect(tester.widget<MushafPageView>(find.byType(MushafPageView)).pageNumber, 308);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a look at a sitting: its first and last pages, whole, a swipe apart', (tester) async {
      phone(tester);
      await pumpReader(
        tester,
        startJuz: 16,
        home: opener((context, ref) => PortionActions.peek(context, ref, day(), part: 1)),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final mushaf = _realMushaf();
      String place(int ayah) => '${QuranData.surah(ayah ~/ 1000).nameEn} ${ayah % 1000}';
      expect(find.text('After Dhuhr'), findsOneWidget);
      expect(find.text(place(mushaf.ayahsOn(308).first)), findsOneWidget);
      expect(find.text(place(mushaf.ayahsOn(313).last)), findsOneWidget);
      Rect page(int number) => tester.getRect(find.byKey(ValueKey('peek_page_$number')));
      expect(page(308).center.dx, closeTo(tester.view.physicalSize.width / tester.view.devicePixelRatio / 2, 1));
      // "From" is on the right, like its page; "To" on the left.
      double at(int end) => tester.getCenter(find.byKey(ValueKey('peek_end_$end'))).dx;
      expect(at(0), greaterThan(at(1)));
      expect(page(308).center.dx, greaterThan(page(313).center.dx));
      await tester.tap(find.byKey(const ValueKey('peek_end_1')));
      await tester.pumpAndSettle();
      expect(page(313).center.dx, closeTo(tester.view.physicalSize.width / tester.view.devicePixelRatio / 2, 1));
      // Reading from there: the mushaf at its first page.
      await tester.tap(find.byKey(const ValueKey('peek_read')));
      await tester.pumpAndSettle();
      expect(tester.widget<MushafPageView>(find.byType(MushafPageView)).pageNumber, 308);
      expect(day().bookmarkPage, isNull);
      expect(tester.takeException(), isNull);
    });

    test('a look starts at the exact ayah reading continues from', () {
      final mushaf = _realMushaf();
      final portion = DayPortion.forRange(dayNumber: 1, range: const PageRange(302, 331));
      PeekReading part(DayPortion p, int i) =>
          PeekReading.of(p, title: '', first: p.parts[i].startPage, last: p.parts[i].endPage);
      final ayahs = mushaf.ayahsOn(304);
      final stopped = stoppedAt(portion, ayah: ayahs[1], page: 304, lastOnPage: false);
      final now = part(stopped, 0);
      expect((now.from, now.to), (304, 307));
      expect(now.ayahs(mushaf), (ayahs[2], mushaf.ayahsOn(307).last));
      final next = part(stopped, 1);
      expect((next.from, next.to), (308, 313));
      expect(next.ayahs(mushaf), (mushaf.ayahsOn(308).first, mushaf.ayahsOn(313).last));
    });

    test("a look at Friday's Al-Kahf starts at its first ayah, not Al-Isra's", () {
      final mushaf = _realMushaf();
      final kahf = const KahfFriday(enabled: true).portionOn(DateTime(2026, 12, 25));
      final reading = PeekReading.of(kahf, title: '', first: kahf.startPage, last: kahf.endPage);
      expect(reading.ayahs(mushaf), (18001, 18110));
      expect(readingPlace(mushaf, kahf), (page: 293, ayah: 18001));
    });

    testWidgets('turned on its side, the page fills the width and scrolls', (tester) async {
      tester.view.physicalSize = const Size(2340, 1080);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await pumpReader(tester, startJuz: 16);
      final page = tester.getSize(find.byType(MushafPageView).first);
      expect(page.width, greaterThan(780 * 0.75));
      expect(page.height, greaterThan(360), reason: 'taller than the screen: it scrolls');
      await tester.drag(find.byType(MushafPageView).first, const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('the index opens at the surah being read', (tester) async {
      phone(tester);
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
