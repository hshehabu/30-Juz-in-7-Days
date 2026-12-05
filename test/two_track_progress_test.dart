import 'package:flutter_test/flutter_test.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_plan.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/challenge.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/day_portion.dart';

Challenge _challenge(int totalDays, DayPortion Function(DayPortion) edit) {
  final now = DateTime.now();
  final start = DateTime(now.year, now.month, now.day);
  final slots = KhatmahPlan.slots(totalDays);
  return Challenge(
    id: 'c',
    startDate: start,
    endDate: DateTime(start.year, start.month, start.day + totalDays - 1),
    portions: [
      for (var i = 0; i < totalDays; i++)
        edit(DayPortion.forRange(dayNumber: i + 1, range: slots[i])),
    ],
    reminderHour: 19,
    reminderMinute: 0,
    createdAt: start,
    totalDays: totalDays,
  );
}

void main() {
  group('Quran progress is separate from days ticked', () {
    test('a finished day of a 30-day khatmah is one juz', () {
      final c = _challenge(
          30, (p) => p.dayNumber == 1 ? p.copyWith(isCompleted: true) : p);
      expect(c.juzRead, 1);
      expect(c.completedPortionsCount, 1);
    });

    test('reading counts before the day is marked done', () {
      // Day 1 of 15 is juz 1–2 (pages 1–41); stopped on its last page.
      final c = _challenge(
          15, (p) => p.dayNumber == 1 ? p.copyWith(bookmarkPage: 41) : p);
      expect(c.juzRead, 2);
      expect(c.pagesRead, 41);
      expect(c.completedPortionsCount, 0);
    });

    test('half a juz is not a juz', () {
      final c = _challenge(
          15, (p) => p.dayNumber == 1 ? p.copyWith(bookmarkPage: 10) : p);
      expect(c.juzRead, 0);
      expect(c.pagesRead, 10);
    });

    test('nothing read, nothing counted', () {
      expect(_challenge(7, (p) => p).juzRead, 0);
    });
  });
}
