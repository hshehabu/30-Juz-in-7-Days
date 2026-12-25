import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_plan.dart';
import 'package:thirty_juz_in_7_days/core/constants/quran_data.dart';
import 'package:thirty_juz_in_7_days/core/services/storage_service.dart';
import 'package:thirty_juz_in_7_days/features/challenge/data/models/challenge_model.dart';
import 'package:thirty_juz_in_7_days/features/challenge/data/models/day_portion_model.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/challenge.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/day_portion.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/reading_activity.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/notifiers/challenge_providers.dart';
import 'package:thirty_juz_in_7_days/features/kahf/kahf_friday.dart';
import 'package:thirty_juz_in_7_days/features/kahf/kahf_card.dart';
import 'test_helper.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initTestLocalization();
  });

  group('A khatmah with Al-Kahf on a Friday', () {
    test('Al-Kahf is pages 293 to 304', () {
      expect((KhatmahPlan.kahf.start, KhatmahPlan.kahf.end), (293, 304));
    });

    test('whatever the length and the first day, the plan stays whole and fair', () {
      var held = 0, plans = 0;
      for (final juz in [1, 10, 16]) {
        for (var days = 3; days <= 60; days++) {
          if (days > KhatmahPlan.maxDaysFrom(juz)) continue;
          final usual = KhatmahPlan.slots(days, fromJuz: juz);
          for (var i = 0; i < 7; i++) {
            final start = DateTime(2026, 12, 21 + i);
            final day = KhatmahPlan.kahfDayFor(days: days, start: start, fromJuz: juz);
            plans++;
            if (day == null) continue;
            held++;
            final date = DateTime(start.year, start.month, start.day + day - 1);
            final plan = KhatmahPlan.slots(days, fromJuz: juz, kahfDay: day);
            expect(date.weekday, DateTime.friday);
            expect(plan, hasLength(usual.length));
            expect(plan[day - 1].contains(KhatmahPlan.kahf), isTrue, reason: '$days days from $start');
            // Every page once, in order.
            expect(plan.first.start, usual.first.start);
            expect(plan.last.end, QuranData.totalPages);
            for (var d = 1; d < plan.length; d++) {
              expect(plan[d].start, plan[d - 1].end + 1);
            }
            final longest = plan.map((r) => r.pageCount).reduce((a, b) => a > b ? a : b);
            final pages = plan.fold(0, (sum, r) => sum + r.pageCount);
            expect(longest, lessThanOrEqualTo((pages / plan.length * 1.35).ceil()));
          }
        }
      }
      expect(held, greaterThan(plans ~/ 10));
    });

    test('from juz 17 on there is no Al-Kahf to place', () {
      expect(KhatmahPlan.kahfDayFor(days: 7, start: DateTime(2026, 12, 21), fromJuz: 17), isNull);
    });

    test('the day is kept with the khatmah', () {
      final start = DateTime(2026, 12, 21);
      final day = KhatmahPlan.kahfDayFor(days: 7, start: start)!;
      final model = ChallengeModel.fromEntity(
        Challenge(
          id: 'k',
          startDate: start,
          endDate: DateTime(2026, 12, 27),
          totalDays: 7,
          kahfDay: day,
          portions: [
            for (final (i, r) in KhatmahPlan.slots(7, kahfDay: day).indexed)
              DayPortion.forRange(dayNumber: i + 1, range: r),
          ],
          reminderHour: 19,
          reminderMinute: 0,
          createdAt: start,
        ),
      );
      final back = ChallengeModel.fromJson(model.toJson());
      expect(back.kahfDay, day);
      expect(back.slots.map((r) => r.start), model.slots.map((r) => r.start));
    });
  });

  group('Al-Kahf as its own reading', () {
    final friday = DateTime(2026, 12, 25, 10);
    late StorageService storage;
    late ProviderContainer container;
    late DateTime now;

    Future<void> set({required bool on, required DateTime at}) async {
      SharedPreferences.setMockInitialValues({'kahf_on_fridays': on});
      storage = StorageService(await SharedPreferences.getInstance());
      now = at;
      container = ProviderContainer(
        overrides: [storageServiceProvider.overrideWithValue(storage), clockProvider.overrideWithValue(() => now)],
      );
      addTearDown(container.dispose);
    }

    test('read on one Friday, unread on the next', () async {
      await set(on: true, at: friday);
      final kahf = container.read(kahfFridayProvider.notifier);
      expect(kahf.portion.pagesLeft, 12);
      await kahf.save(kahf.portion.copyWith(bookmarkPage: 298));
      expect(kahf.portion.pagesLeft, 6);
      // Kept across a restart.
      final again = KahfFridayNotifier(storage, () => now);
      expect(again.portion.pagesLeft, 6);
      await kahf.setRead(true);
      expect(kahf.portion.isCompleted, isTrue);
      now = friday.add(const Duration(days: 7));
      expect(kahf.portion.isCompleted, isFalse);
      expect(kahf.portion.pagesLeft, 12);
    });

    test('the reading map has it, on its Friday, until it is taken back', () async {
      await set(on: true, at: friday);
      final kahf = container.read(kahfFridayProvider.notifier);
      ReadingActivity map() => ReadingActivity.from(const [], others: container.read(kahfFridayProvider).readOn);
      expect(map().pagesOn(friday), 0);
      await kahf.setRead(true);
      expect(map().pagesOn(friday), 12);
      now = friday.add(const Duration(days: 7));
      await kahf.save(kahf.portion.copyWith(bookmarkPage: 298));
      expect(map().pagesOn(friday), 12);
      expect(map().pagesOn(now), 6);
      await kahf.setRead(false);
      expect(map().pagesOn(now), 0);
      expect(KahfFriday.from(storage).readOn, {DateTime(2026, 12, 25): 12});
    });

    test('ticked before its Fridays were kept: still on the map', () async {
      await set(on: true, at: friday);
      final done = KahfFriday.marked(container.read(kahfFridayProvider.notifier).portion, read: true, now: friday);
      await storage.setKahfFridayJson(
        jsonEncode({
          'day': DateTime(2026, 12, 25).toIso8601String(),
          'portion': DayPortionModel.fromEntity(done).toJson(),
        }),
      );
      expect(storage.kahfReadJson, isNull);
      expect(KahfFriday.from(storage).readOn, {DateTime(2026, 12, 25): 12});
    });

    Future<KahfToday> today(WidgetTester tester, {DayPortion? portion}) async {
      late KahfToday found;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: wrapWithLocalization(
            Consumer(
              builder: (context, ref, _) {
                found = KahfToday.of(ref, today: portion);
                return Scaffold(body: found == KahfToday.own ? const KahfCard() : const SizedBox());
              },
            ),
          ),
        ),
      );
      await tester.pump();
      return found;
    }

    testWidgets('only on a Friday, only when wanted, and not twice', (tester) async {
      await tester.runAsync(() => set(on: false, at: friday));
      expect(await today(tester), KahfToday.no);
      await tester.runAsync(() => set(on: true, at: friday.subtract(const Duration(days: 1))));
      expect(await today(tester), KahfToday.no);
      await tester.runAsync(() => set(on: true, at: friday));
      final with18 = DayPortion.forRange(dayNumber: 4, range: const PageRange(280, 310));
      final without = DayPortion.forRange(dayNumber: 4, range: const PageRange(300, 330));
      expect(await today(tester, portion: with18), KahfToday.inPortion);
      expect(await today(tester, portion: without), KahfToday.own);
    });

    testWidgets('a tick marks it read, another takes it back', (tester) async {
      await tester.runAsync(() => set(on: true, at: friday));
      await today(tester);
      expect(find.text('Surah Al-Kahf'), findsOneWidget);
      expect(find.text('p. 293–304'), findsOneWidget);
      expect(find.text('Read in the mushaf'), findsOneWidget);
      final kahf = container.read(kahfFridayProvider.notifier);
      await tester.tap(find.text('Surah Al-Kahf'));
      await tester.pumpAndSettle();
      expect(kahf.portion.isCompleted, isTrue);
      expect(find.text('Read in the mushaf'), findsNothing);
      await tester.tap(find.text('Surah Al-Kahf'));
      await tester.pumpAndSettle();
      expect(kahf.portion.isCompleted, isFalse);
      expect(kahf.portion.pagesLeft, 12);
      expect(tester.takeException(), isNull);
    });
  });
}
