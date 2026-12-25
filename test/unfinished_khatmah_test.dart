import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_plan.dart';
import 'package:thirty_juz_in_7_days/core/services/storage_service.dart';
import 'package:thirty_juz_in_7_days/core/utils/date_utils.dart';
import 'package:thirty_juz_in_7_days/features/challenge/data/models/challenge_model.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/challenge.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/day_portion.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/reading_activity.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/widgets/unfinished_card.dart';
import 'test_helper.dart';

/// Four days from juz 20 that ended yesterday, [done] of them read.
Challenge _ended({int done = 3, DayPortion Function(DayPortion)? last}) {
  final today = AppDateUtils.dateOnly(DateTime.now());
  final start = DateTime(today.year, today.month, today.day - 4);
  final slots = KhatmahPlan.slots(4, fromJuz: 20);
  return Challenge(
    id: 'ended',
    startDate: start,
    endDate: DateTime(today.year, today.month, today.day - 1),
    totalDays: 4,
    startJuz: 20,
    portions: [
      for (final (i, r) in slots.indexed)
        switch (DayPortion.forRange(dayNumber: i + 1, range: r)) {
          final p when i < done => p.copyWith(
            isCompleted: true,
            completedAt: DateTime(start.year, start.month, start.day + i, 20),
          ),
          final p => i == 3 && last != null ? last(p) : p,
        },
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

  group('A khatmah whose days have passed', () {
    test('can still be finished, day by day', () {
      final c = _ended(done: 2);
      expect(c.isOpen, isTrue);
      expect(c.unfinishedPortions.map((p) => p.dayNumber), [3, 4]);
      expect(c.canMarkCompleted(c.portions[2]), isTrue);
      expect(c.canMarkCompleted(c.portions[3]), isTrue);
      final finished = _ended(done: 4);
      expect(finished.isOpen, isFalse);
      expect(finished.unfinishedPortions, isEmpty);
    });

    test('a day whose pages moved to a later one is not asked for twice', () {
      final c = _ended(done: 2);
      final third = c.portions[2], fourth = c.portions[3];
      final moved = c.copyWith(
        portions: [
          ...c.portions.take(3),
          DayPortion.forRange(dayNumber: 4, range: PageRange(third.startPage, fourth.endPage)),
        ],
      );
      expect(moved.unfinishedPortions.map((p) => p.dayNumber), [4]);
    });

    testWidgets('Today says what is left, and has the days to tick', (tester) async {
      final c = _ended(last: (p) => p.copyWith(bookmarkPage: p.startPage + 15));
      final left = c.portions.last.pagesLeft;
      await tester.pumpWidget(
        wrapWithLocalization(
          ProviderScope(
            child: SingleChildScrollView(
              child: UnfinishedCard(challenge: c, onRead: (_) {}, onTick: (_) {}, onPeek: (_) {}, onStartNew: () {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('$left pages left'), findsOneWidget);
      expect(find.text('Day 4'), findsOneWidget);
      expect(find.text('Day 3'), findsNothing);
      expect(find.text('Read in the mushaf'), findsOneWidget);
      expect(find.text('Start New Khatmah'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Pages read count on the day they were read', () {
    final now = DateTime.now();
    final today = AppDateUtils.dateOnly(now);
    final yesterday = DateTime(today.year, today.month, today.day - 1);

    test('a day read in part is on the map', () {
      final c = _ended(
        last: (p) =>
            p.copyWith(bookmarkPage: p.startPage + 15).readingLogged(p, yesterday.add(const Duration(hours: 9))),
      );
      expect(ReadingActivity.from([c]).pagesOn(yesterday), 16);
    });

    test('finished today: only the rest counts today', () {
      final c = _ended(
        last: (p) {
          final part = p.copyWith(bookmarkPage: p.startPage + 15).readingLogged(p, yesterday);
          return part.copyWith(isCompleted: true, completedAt: now);
        },
      );
      final map = ReadingActivity.from([c]);
      expect(map.pagesOn(yesterday), 16);
      expect(map.pagesOn(today), c.portions.last.pageCount - 16);
    });

    test('pages taken back leave the latest day first', () {
      final p = _ended().portions.last;
      final first = p.copyWith(bookmarkPage: p.startPage + 9).readingLogged(p, yesterday);
      final second = first.copyWith(bookmarkPage: p.startPage + 14).readingLogged(first, now);
      expect(second.readOn, {yesterday: 10, today: 5});
      final back = second.copyWith(bookmarkPage: p.startPage + 7).readingLogged(second, now);
      expect(back.readOn, {yesterday: 8});
    });

    test('and are kept across a restart', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageService(await SharedPreferences.getInstance());
      final c = _ended(last: (p) => p.copyWith(bookmarkPage: p.startPage + 3).readingLogged(p, yesterday));
      await storage.saveActiveChallengeJson(jsonEncode(ChallengeModel.fromEntity(c).toJson()));
      final back = ChallengeModel.fromJson(jsonDecode(storage.getActiveChallengeJson()!) as Map<String, dynamic>);
      expect(back.portions.last.readOn, {yesterday: 4});
    });
  });
}
