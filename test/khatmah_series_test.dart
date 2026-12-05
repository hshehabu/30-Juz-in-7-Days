import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_constants.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_plan.dart';
import 'package:thirty_juz_in_7_days/core/services/notification_service.dart';
import 'package:thirty_juz_in_7_days/core/services/storage_service.dart';
import 'package:thirty_juz_in_7_days/features/challenge/data/datasources/challenge_local_data_source.dart';
import 'package:thirty_juz_in_7_days/features/challenge/data/models/challenge_model.dart';
import 'package:thirty_juz_in_7_days/features/challenge/data/repositories/challenge_repository_impl.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/challenge.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/day_portion.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/khatmah_series.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/notifiers/challenge_notifier.dart';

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

DateTime _day(int offset) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + offset);
}

/// A khatmah that began [startOffset] days from today, all read if [read].
Challenge _khatmah(int startOffset, int days, {bool read = false}) {
  final start = _day(startOffset);
  final slots = KhatmahPlan.slots(days);
  return Challenge(
    id: 'k$startOffset',
    startDate: start,
    endDate: DateTime(start.year, start.month, start.day + days - 1),
    portions: [
      for (var i = 0; i < days; i++)
        DayPortion.forRange(dayNumber: i + 1, range: slots[i]).copyWith(
          isCompleted: read,
          completedAt: read ? _day(-1).add(const Duration(hours: 20)) : null,
        ),
    ],
    reminderHour: 19,
    reminderMinute: 0,
    createdAt: start,
    totalDays: days,
  );
}

Future<(ChallengeNotifier, StorageService)> _notifier({
  Challenge? active,
  KhatmahSeries? series,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final storage = StorageService(prefs);
  if (active != null) {
    await storage.saveActiveChallengeJson(
        jsonEncode(ChallengeModel.fromEntity(active).toJson()));
    await storage.setOnboardingCompleted(true);
  }
  if (series != null) {
    await storage.setKhatmahSeriesJson(jsonEncode(series.toJson()));
  }
  final notifier = ChallengeNotifier(
    repository: ChallengeRepositoryImpl(
      localDataSource: ChallengeLocalDataSourceImpl(storage),
      notificationService: _SilentNotifications(),
      storageService: storage,
    ),
    storageService: storage,
  );
  await notifier.ready;
  return (notifier, storage);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Sharing the days out', () {
    test('three khatmahs in 30 days are 10 days each', () {
      expect(KhatmahSeries.lengthFor(_day(0), _day(29), 3), 10);
    });

    test('uneven days: earlier khatmahs take the extra day', () {
      // 30 days for 4: 8, then 22 left for 3 is 8, then 14 for 2 is 7.
      expect(KhatmahSeries.lengthFor(_day(0), _day(29), 4), 8);
      expect(KhatmahSeries.lengthFor(_day(8), _day(29), 3), 8);
      expect(KhatmahSeries.lengthFor(_day(16), _day(29), 2), 7);
    });

    test('days are counted on dates across a clock change', () {
      // Spans the end of daylight saving in many zones.
      expect(KhatmahSeries.daysInclusive(
          DateTime(2026, 10, 20), DateTime(2026, 11, 10)), 22);
    });

    test('round-trips through JSON, and rejects nonsense', () {
      final s = KhatmahSeries(total: 3, index: 2, end: DateTime(2027, 3, 10));
      final back = KhatmahSeries.fromJson(jsonDecode(jsonEncode(s.toJson())))!;
      expect([back.total, back.index, back.end], [3, 2, DateTime(2027, 3, 10)]);
      expect(KhatmahSeries.fromJson({'total': 1, 'index': 1, 'end': '2027-03-10'}),
          isNull);
      expect(KhatmahSeries.fromJson({'total': 3, 'index': 4, 'end': '2027-03-10'}),
          isNull);
    });
  });

  group('A series in the app', () {
    test('starting with several khatmahs saves the series', () async {
      final (notifier, storage) = await _notifier();
      await notifier.startChallenge(
        startDate: _day(0),
        reminderTime: const TimeOfDay(hour: 19, minute: 0),
        totalDays: KhatmahSeries.lengthFor(_day(0), _day(29), 3),
        seriesCount: 3,
        seriesEnd: _day(29),
      );
      expect(notifier.state.challenge!.totalDays, 10);
      expect(notifier.state.series!.index, 1);
      expect(notifier.state.series!.total, 3);
      expect(storage.khatmahSeriesJson, isNotNull);
    });

    test('a single khatmah clears a series in progress', () async {
      final (notifier, storage) = await _notifier(
        active: _khatmah(-2, 10),
        series: KhatmahSeries(total: 3, index: 1, end: _day(27)),
      );
      await notifier.startNewChallenge(
        startDate: _day(0),
        reminderTime: const TimeOfDay(hour: 19, minute: 0),
        totalDays: 7,
      );
      expect(notifier.state.series, isNull);
      expect(storage.khatmahSeriesJson, isNull);
    });

    test('the day after one is finished, the next begins with the days left',
        () async {
      // Khatmah 1 of 3 began 8 days ago and was finished yesterday; the
      // series ends in 19 days, so 20 days remain for the last two.
      final (notifier, _) = await _notifier(
        active: _khatmah(-8, 10, read: true),
        series: KhatmahSeries(total: 3, index: 1, end: _day(19)),
      );
      final state = notifier.state;
      expect(state.series!.index, 2);
      expect(state.challenge!.startDate, _day(0));
      expect(state.challenge!.totalDays, 10);
      expect(state.history.first.id, 'k-8');
      expect(state.autoStartedNewCycle, isTrue);
    });

    test('a khatmah whose days ran out unfinished also moves on', () async {
      final (notifier, _) = await _notifier(
        active: _khatmah(-10, 10),
        series: KhatmahSeries(total: 3, index: 1, end: _day(19)),
      );
      expect(notifier.state.series!.index, 2);
      expect(notifier.state.challenge!.startDate, _day(0));
    });

    test('a khatmah still in progress stays', () async {
      final (notifier, _) = await _notifier(
        active: _khatmah(-3, 10),
        series: KhatmahSeries(total: 3, index: 1, end: _day(26)),
      );
      expect(notifier.state.series!.index, 1);
      expect(notifier.state.challenge!.id, 'k-3');
    });

    test('after the last one, the series ends', () async {
      final (notifier, storage) = await _notifier(
        active: _khatmah(-8, 10, read: true),
        series: KhatmahSeries(total: 3, index: 3, end: _day(1)),
      );
      expect(notifier.state.series, isNull);
      expect(storage.khatmahSeriesJson, isNull);
      expect(notifier.state.challenge!.id, 'k-8');
    });

    test('opened only after the last day: the series ends, nothing starts',
        () async {
      final (notifier, storage) = await _notifier(
        active: _khatmah(-20, 10),
        series: KhatmahSeries(total: 3, index: 2, end: _day(-1)),
      );
      expect(notifier.state.series, isNull);
      expect(storage.khatmahSeriesJson, isNull);
      expect(notifier.state.challenge!.id, 'k-20');
    });

    test('the series travels in backups', () async {
      final (_, storage) = await _notifier(
        active: _khatmah(-2, 10),
        series: KhatmahSeries(total: 3, index: 1, end: _day(27)),
      );
      final backup = storage.exportBackup();
      await storage.setKhatmahSeriesJson(null);
      expect(await storage.importBackup(backup), isTrue);
      expect(KhatmahSeries.fromJson(jsonDecode(storage.khatmahSeriesJson!))!.total,
          3);
    });
  });
}
