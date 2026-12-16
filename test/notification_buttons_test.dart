import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_constants.dart';
import 'package:thirty_juz_in_7_days/core/services/notification_service.dart';
import 'package:thirty_juz_in_7_days/core/services/reminder_planner.dart';
import 'package:thirty_juz_in_7_days/features/challenge/data/models/challenge_model.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/day_portion.dart';

/// The two buttons on a day's reminder: "Read now" and "Remind in an hour".
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  /// What is scheduled now, by id, as the phone would hold it.
  final scheduled = <int, Map<Object?, Object?>>{};

  final today = DateTime.now();
  final start = DateTime(today.year, today.month, today.day);

  ChallengeModel challenge({bool firstDone = false, DateTime? startDate}) => ChallengeModel(
        id: 'c',
        startDate: startDate ?? start,
        endDate: (startDate ?? start).add(const Duration(days: 6)),
        portions: [
          for (final d in KhatmahConstants.traditionalSchedule)
            DayPortion(
              dayNumber: d.dayNumber,
              startSurah: d.startSurah,
              endSurah: d.endSurah,
              startSurahAr: d.startSurahAr,
              endSurahAr: d.endSurahAr,
              surahCount: d.surahCount,
              isCompleted: firstDone && d.dayNumber == 1,
            ),
        ],
        reminderHour: 0,
        reminderMinute: 0,
        isCompleted: false,
        createdAt: start,
      );

  Future<void> store(ChallengeModel c, {String language = 'en'}) async => SharedPreferences.setMockInitialValues({
        'active_khatmah_challenge': jsonEncode(c.toJson()),
        'app_language_code': language,
      });

  setUp(() {
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    scheduled.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'canScheduleExactNotifications':
          return true;
        case 'zonedSchedule':
          final args = call.arguments as Map<Object?, Object?>;
          scheduled[args['id']! as int] = args;
        case 'cancel':
          scheduled.remove((call.arguments as Map<Object?, Object?>)['id']);
        case 'cancelAll':
          scheduled.clear();
        case 'initialize':
          return true;
      }
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  List<Object?> buttons(int id) {
    final android = scheduled[id]!['platformSpecifics']! as Map<Object?, Object?>;
    return [for (final a in (android['actions'] as List<Object?>? ?? const [])) (a! as Map<Object?, Object?>)['title']];
  }

  Future<void> plan(NotificationService service, {Set<int> completed = const {}, DateTime? startDate}) =>
      service.scheduleChallengeReminders(
        startDate: startDate ?? start,
        reminderTime: const TimeOfDay(hour: 0, minute: 0),
        schedule: [for (final p in challenge().portions) p.reminderData],
        completedDays: completed,
      );

  test('a day\'s reminder has both buttons; other reminders have none', () async {
    await store(challenge());
    final service = NotificationService();
    await plan(service);
    expect(buttons(2), ['Read now', 'Remind in an hour']);
    final habits = scheduled.keys.where((id) => id >= 100 && id < 200);
    for (final id in habits) {
      expect(buttons(id), isEmpty);
    }
    await service.setLanguage('ar');
    await plan(service);
    expect(buttons(2), ['اقرأ الآن', 'ذكّرني بعد ساعة']);
  });

  test('remind in an hour posts the same day again, an hour on', () async {
    await store(challenge());
    await NotificationService.remindLaterInBackground(1);
    final args = scheduled[1]!;
    expect(args['payload'], '1');
    expect(args['body'], contains('Day 1'));
    expect(buttons(1), ['Read now', 'Remind in an hour']);
    final when = DateTime.parse('${args['scheduledDateTime']}Z');
    expect(when.difference(DateTime.now()).inMinutes, inInclusiveRange(58, 60));
    expect(args['timeZoneName'], 'UTC');
  });

  test('it outlives the app re-planning its reminders', () async {
    await store(challenge());
    await NotificationService.remindLaterInBackground(1);
    await plan(NotificationService());
    expect(scheduled.containsKey(1), isTrue);
    await plan(NotificationService());
    expect(scheduled.containsKey(1), isTrue);
  });

  test('a finished day, a new khatmah, or reminders turned off end it', () async {
    await store(challenge());
    await NotificationService.remindLaterInBackground(1);
    await plan(NotificationService(), completed: {1});
    expect(scheduled.containsKey(1), isFalse);

    await NotificationService.remindLaterInBackground(1);
    await plan(NotificationService(), startDate: start.subtract(const Duration(days: 1)));
    expect(scheduled.containsKey(1), isFalse);

    await NotificationService.remindLaterInBackground(1);
    final service = NotificationService();
    await service.cancelAll();
    await plan(service);
    expect(scheduled.containsKey(1), isFalse);
  });

  test('nothing is posted for a day already finished', () async {
    await store(challenge(firstDone: true));
    await NotificationService.remindLaterInBackground(1);
    expect(scheduled, isEmpty);
  });

  test('putting off the follow-up replaces the first one', () async {
    await store(challenge());
    await NotificationService.remindLaterInBackground(1);
    await NotificationService.remindLaterInBackground(ReminderPlanner.followUpId(1));
    expect(scheduled.keys, [ReminderPlanner.followUpId(1)]);
    expect(scheduled.values.single['payload'], '1');
  });

  test('a broken note in storage is ignored', () {
    for (final raw in [null, '', 'x', '1|2', 'a|b|c', '1|5|nope']) {
      expect(SnoozedReminder.decode(raw), isNull);
    }
  });
}
