import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thirty_juz_in_7_days/core/constants/quran_data.dart';
import 'package:thirty_juz_in_7_days/core/constants/ramadan.dart';
import 'package:thirty_juz_in_7_days/core/services/ramadan_messages.dart';
import 'package:thirty_juz_in_7_days/features/onboarding/presentation/pages/onboarding_flow_page.dart';
import 'test_helper.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initTestLocalization();
  });

  Future<void> pumpOnboarding(WidgetTester tester) async {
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
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    final finder = find.text(text).last;
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final finder = find.byKey(ValueKey(key));
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Onboarding summary page renders without RenderFlex overflow on narrow screen',
    (tester) async {
      await pumpOnboarding(tester);

      // Welcome
      expect(find.text('Start a khatmah'), findsOneWidget);
      await tapText(tester, 'Start a khatmah');

      // One question a page; the answers stay on top.
      await tapKey(tester, 'duration_7');
      expect(find.text('7 days'), findsOneWidget);
      await tapKey(tester, 'start_0');

      // Reminder time
      expect(find.text('Review Plan'), findsOneWidget);
      await tapText(tester, 'Review Plan');

      // Summary
      expect(tester.takeException(), isNull);
      expect(
        find.text('The first and last days are both included.'),
        findsOneWidget,
      );
      // The first days' pages are right there; the sheet has every day.
      expect(find.text('Pages 1–105'), findsOneWidget);
      expect(
        find.textContaining('Your daily reading begins on'),
        findsOneWidget,
      );
      await tapKey(tester, 'view_schedule');
      expect(find.text('Al-Fatihah – An-Nisa'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tapAt(const Offset(160, 5));
      await tester.pumpAndSettle();
      expect(find.text('7 days'), findsWidgets);
      expect(find.text('Start Khatmah'), findsOneWidget);
    },
  );

  testWidgets('choosing 30 days shows a juz a day and a 30-day summary', (
    tester,
  ) async {
    await pumpOnboarding(tester);
    await tapText(tester, 'Start a khatmah');

    await tapKey(tester, 'duration_30');
    await tapKey(tester, 'start_0');
    expect(find.textContaining('About 21 pages a day'), findsOneWidget);

    await tapText(tester, 'Continue');
    await tapText(tester, 'Review Plan');

    expect(tester.takeException(), isNull);
    expect(find.text('30 days'), findsWidgets);
    // Day 1 of a 30-day plan is Juz 1.
    await tapKey(tester, 'view_schedule');
    expect(find.text('Al-Fatihah – Al-Baqarah'), findsOneWidget);
    expect(find.text('Pages 1–21'), findsWidgets);
  });

  testWidgets('custom length is limited to 3–60 days', (tester) async {
    await pumpOnboarding(tester);
    await tapText(tester, 'Start a khatmah');

    await tapKey(tester, 'duration_custom');
    await tester.enterText(
      find.byKey(const ValueKey('duration_custom_field')),
      '2',
    );
    await tester.tap(find.byKey(const ValueKey('duration_custom_save')));
    await tester.pumpAndSettle();
    // Still open, with the allowed range shown as an error.
    expect(find.byKey(const ValueKey('duration_custom_field')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('duration_custom_field')),
      '20',
    );
    await tester.tap(find.byKey(const ValueKey('duration_custom_save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('duration_custom_field')), findsNothing);
    expect(find.text('20 days'), findsOneWidget);
  });

  testWidgets(
    'three khatmahs in 30 days: 10 days each, carried to the review',
    (tester) async {
      await pumpOnboarding(tester);
      await tapText(tester, 'Start a khatmah');

      await tapKey(tester, 'duration_30');
      await tapKey(tester, 'start_0');
      for (var i = 0; i < 2; i++) {
        await tester.ensureVisible(
          find.byKey(const ValueKey('plan_count_plus')),
        );
        await tester.tap(find.byKey(const ValueKey('plan_count_plus')));
        await tester.pumpAndSettle();
      }
      expect(find.text('3 khatmahs, 10 days each'), findsOneWidget);
      // 10 days a khatmah: about 61 pages a day.
      expect(find.textContaining('About 61 pages a day'), findsOneWidget);

      await tapText(tester, 'Continue');
      await tapText(tester, 'Review Plan');
      expect(tester.takeException(), isNull);
      expect(find.text('3 khatmahs, 10 days each'), findsOneWidget);
      expect(find.text('Khatmahs'), findsOneWidget);
    },
  );

  testWidgets('the calendar shows Ramadan, and the review says how it fits', (
    tester,
  ) async {
    await pumpOnboarding(tester);
    await tapText(tester, 'Start a khatmah');
    await tapKey(tester, 'duration_15');
    await tapKey(tester, 'start_other');

    final today = DateTime.now();
    final ramadan = Ramadan.around(
      DateTime(today.year, today.month, today.day),
    )!;
    // While it is going on, its first day can't be picked any more.
    if (!ramadan.start.isAfter(today)) return;
    final key =
        'day_${ramadan.start.year}_${ramadan.start.month}_${ramadan.start.day}';
    await tapKey(tester, 'ramadan_dates');
    expect(find.textContaining(', ${ramadan.last.year}'), findsWidgets);
    await tapKey(tester, key);
    // Marked, not taken yet.
    expect(find.byKey(ValueKey(key)), findsOneWidget);
    await tapKey(tester, 'date_sheet_confirm');
    expect(tester.takeException(), isNull);

    // Back to change the number of khatmahs from the answers on top.
    await tapKey(tester, 'plan_count_plus');
    await tapText(tester, 'Continue');
    await tapKey(tester, 'edit_count');
    expect(find.text('How many khatmahs?'), findsOneWidget);
    await tapText(tester, 'Continue');
    await tapText(tester, 'Review Plan');
    expect(find.text('2 khatmahs, about 8 days each'), findsOneWidget);
    expect(find.textContaining('Your khatmah is in Ramadan.'), findsOneWidget);
    expect(find.byKey(const ValueKey('reflection')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the reminder can be skipped, and turned back on from the review',
    (tester) async {
      await pumpOnboarding(tester);
      await tapText(tester, 'Start a khatmah');
      await tapKey(tester, 'duration_7');
      await tapKey(tester, 'start_0');
      await tapKey(tester, 'skip_reminder');
      expect(find.text('Off'), findsOneWidget);
      await tapKey(tester, 'plan_reminder');
      await tapText(tester, 'Review Plan');
      expect(find.text('Off'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  test('Ramadan messages: before, during and after, fitted to the khatmah', () {
    final messages = RamadanMessage.plan(
      now: DateTime(2026, 12, 8, 12),
      from: DateTime(2027, 2, 1),
      to: DateTime(2027, 2, 28),
    );
    final first = messages.take(6).toList();
    expect(
      [for (final m in first) m.when],
      [
        DateTime(2027, 1, 9, 10),
        DateTime(2027, 2, 1, 10),
        DateTime(2027, 2, 7, 10),
        DateTime(2027, 2, 27, 17),
        DateTime(2027, 3, 5, 10),
        DateTime(2027, 3, 12, 10),
      ],
    );
    expect(
      [for (final m in first) m.reading],
      [false, true, true, true, false, false],
    );
    expect(first.first.text(isArabic: false).body, contains('Start a khatmah'));
    // The Ramadan after is planned too, and no two messages share an id.
    expect(messages, hasLength(12));
    expect({for (final m in messages) m.id}, hasLength(12));
    // Nothing that has passed; the message after Eid still comes.
    final late = RamadanMessage.plan(now: DateTime(2027, 3, 10));
    expect(late.first.moment, RamadanMoment.after);
  });

  test('Ramadan: the one going on, or the next', () {
    expect(Ramadan.around(DateTime(2026, 12, 7))!.start, DateTime(2027, 2, 8));
    expect(Ramadan.around(DateTime(2027, 3, 8))!.start, DateTime(2027, 2, 8));
    expect(Ramadan.around(DateTime(2027, 3, 9))!.start, DateTime(2028, 1, 28));
    expect(Ramadan.around(DateTime(2100)), isNull);
    expect(Ramadan.contains(DateTime(2027, 2, 7)), isFalse);
    expect(Ramadan.contains(DateTime(2027, 2, 7), orEve: true), isTrue);
    expect(Ramadan.contains(DateTime(2027, 3, 8)), isTrue);
  });

  test('a portion starts with the surah at the top of its page', () {
    int top(int page) => QuranData.surahAtTopOf(page).number;
    expect([top(1), top(42), top(50), top(604)], [1, 2, 3, 112]);
    // Hud starts further down the page: Yunus is at its top.
    expect(top(221), 10);
    // The seven-day division splits here inside a page.
    expect(top(106), 5);
    expect(QuranData.surahAtPage(105).number, 4);
  });
}
