import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_plan.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/challenge.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/day_portion.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/reading_activity.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/widgets/reading_heatmap.dart';
import 'test_helper.dart';

final _today = DateTime(2026, 12, 2);

/// A 7-day khatmah whose day N was finished on [doneOn][N].
Challenge _khatmah(String id, DateTime start, Map<int, DateTime> doneOn) {
  final slots = KhatmahPlan.slots(7);
  return Challenge(
    id: id,
    startDate: start,
    endDate: start.add(const Duration(days: 6)),
    portions: [
      for (var i = 0; i < 7; i++)
        DayPortion.forRange(dayNumber: i + 1, range: slots[i]).copyWith(
          isCompleted: doneOn.containsKey(i + 1),
          completedAt: doneOn[i + 1],
        ),
    ],
    reminderHour: 18,
    reminderMinute: 0,
    createdAt: start,
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initTestLocalization();
  });

  final slots = KhatmahPlan.slots(7);
  final active = _khatmah('now', DateTime(2026, 12, 1), {
    1: DateTime(2026, 12, 1, 21),
    2: DateTime(2026, 12, 2, 7),
  });
  final old = _khatmah('old', DateTime(2026, 11, 3), {
    1: DateTime(2026, 11, 3, 20),
    // Read two days on the same evening.
    2: DateTime(2026, 11, 5, 22),
    3: DateTime(2026, 11, 5, 23),
  });

  group('ReadingActivity', () {
    test('counts pages on the day they were finished, each khatmah once', () {
      final a = ReadingActivity.from([active, old, active]);
      expect(a.pagesOn(DateTime(2026, 12, 1)), slots[0].pageCount);
      expect(a.pagesOn(DateTime(2026, 12, 2)), slots[1].pageCount);
      expect(a.pagesOn(DateTime(2026, 11, 5)),
          slots[1].pageCount + slots[2].pageCount);
      expect(a.pagesOn(DateTime(2026, 11, 4)), 0);
      expect(a.firstDay, DateTime(2026, 11, 3));
      final nov = a.between(DateTime(2026, 11, 1), DateTime(2026, 11, 30));
      expect(nov.days, 2);
      expect(nov.pages, a.pagesInMonth(2026, 11));
    });
  });

  group('ReadingHeatmap', () {
    final activity = ReadingActivity.from([active, old]);

    Future<void> pump(WidgetTester tester, {Locale locale = const Locale('en')}) async {
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(wrapWithLocalization(
        SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ReadingHeatmap(activity: activity, today: _today),
        ),
        locale: locale,
      ));
      await tester.pumpAndSettle();
    }

    String title(WidgetTester tester) =>
        tester.widget<Text>(find.byKey(const Key('heatmap_title'))).data!;

    testWidgets('opens on this month; tapping a day shows its pages',
        (tester) async {
      await pump(tester);
      expect(title(tester), 'Dec 2026');
      expect(find.textContaining('pages over 2 days'), findsOneWidget);

      await tester.tap(find.byKey(const Key('heatmap_day_2026_12_1')));
      await tester.pumpAndSettle();
      expect(find.textContaining('${slots[0].pageCount} pages'), findsWidgets);
      expect(find.textContaining('Dec 1'), findsOneWidget);

      // Nothing ahead of this month; last month had reading.
      await tester.tap(find.byKey(const Key('heatmap_next')));
      await tester.pumpAndSettle();
      expect(title(tester), 'Dec 2026');
      await tester.tap(find.byKey(const Key('heatmap_prev')));
      await tester.pumpAndSettle();
      expect(title(tester), 'Nov 2026');
      expect(find.textContaining('pages over 2 days'), findsOneWidget);
    });

    testWidgets('a swipe moves between periods', (tester) async {
      await pump(tester);
      await tester.fling(find.byKey(const Key('heatmap_day_2026_12_9')),
          const Offset(300, 0), 1000);
      await tester.pumpAndSettle();
      expect(title(tester), 'Nov 2026');
    });

    for (final locale in const [Locale('en'), Locale('ar')]) {
      testWidgets('every period fits a narrow phone (${locale.languageCode})',
          (tester) async {
        await pump(tester, locale: locale);
        for (final p in HeatmapPeriod.values) {
          await tester.ensureVisible(find.byKey(Key('heatmap_period_${p.name}')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(Key('heatmap_period_${p.name}')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: p.name);
        }
        // Everything, by month: November and December have reading.
        expect(find.byKey(const Key('heatmap_month_2026_11')), findsOneWidget);
        await tester.tap(find.byKey(const Key('heatmap_month_2026_11')));
        await tester.pumpAndSettle();
        expect(find.textContaining('2026'), findsWidgets);
      });
    }

    testWidgets('the week view starts on the locale\'s first day',
        (tester) async {
      await pump(tester);
      await tester.ensureVisible(find.byKey(const Key('heatmap_period_week')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('heatmap_period_week')));
      await tester.pumpAndSettle();
      // English weeks start on Sunday: Nov 29 – Dec 5.
      expect(title(tester), 'Nov 29 – Dec 5');
      expect(find.byKey(const Key('heatmap_day_2026_11_29')), findsOneWidget);
    });
  });
}
