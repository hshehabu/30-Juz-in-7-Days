import 'package:flutter_test/flutter_test.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_plan.dart';
import 'package:thirty_juz_in_7_days/core/utils/date_utils.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/challenge.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/day_portion.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/widgets/adjust_plan_dialog.dart';

Challenge _challenge({required int totalDays, required int today, Set<int> done = const {}}) {
  final now = DateTime.now();
  final start = DateTime(now.year, now.month, now.day - (today - 1));
  final slots = KhatmahPlan.slots(totalDays);
  return Challenge(
    id: 'c',
    startDate: start,
    endDate: DateTime(start.year, start.month, start.day + totalDays - 1),
    portions: [
      for (var i = 0; i < totalDays; i++)
        DayPortion.forRange(dayNumber: i + 1, range: slots[i])
            .copyWith(isCompleted: done.contains(i + 1)),
    ],
    reminderHour: 19,
    reminderMinute: 0,
    createdAt: start,
    totalDays: totalDays,
  );
}

void main() {
  group('calendarDaysBetween', () {
    test('counts calendar days, not 24-hour blocks', () {
      expect(AppDateUtils.calendarDaysBetween(
              DateTime(2026, 3, 28, 23, 30), DateTime(2026, 3, 29, 0, 10)),
          1);
      expect(AppDateUtils.calendarDaysBetween(
              DateTime(2026, 11, 29), DateTime(2027, 1, 27)),
          59);
      expect(AppDateUtils.calendarDaysBetween(
              DateTime(2026, 12, 2), DateTime(2026, 11, 25)),
          -7);
    });

    test('day number across a month boundary', () {
      expect(
          AppDateUtils.calculateCurrentDayNumber(
              DateTime(2026, 11, 29), DateTime(2026, 12, 2, 7)),
          4);
    });
  });

  group('catch-up wording helpers', () {
    test('folds consecutive missed days into ranges', () {
      expect(AdjustPlanDialog.dayRanges([1, 2, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13], isAr: false),
          '1–2, 4–13');
      expect(AdjustPlanDialog.dayRanges([2], isAr: false), '2');
      expect(AdjustPlanDialog.dayRanges([3, 1], isAr: true), '1، 3');
    });

    test('missed pages are the unread pages of missed days', () {
      final c = _challenge(totalDays: 60, today: 4, done: {3});
      expect(c.missedPortionsCount, 2);
      expect(c.missedPagesCount,
          c.portions[0].pageCount + c.portions[1].pageCount);
    });
  });

  group('portion titles', () {
    test('a portion inside one surah shows its name once', () {
      final c = _challenge(totalDays: 60, today: 1);
      final inBaqarah = c.portions[3];
      expect(inBaqarah.startSurah, inBaqarah.endSurah);
      expect(inBaqarah.rangeDisplay, 'Al-Baqarah');
      expect(c.portions[0].rangeDisplay, 'Al-Fatihah → Al-Baqarah');
    });
  });
}
