import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_constants.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_plan.dart';
import 'package:thirty_juz_in_7_days/core/constants/quran_data.dart';
import 'package:thirty_juz_in_7_days/core/services/notification_service.dart';
import 'package:thirty_juz_in_7_days/core/services/storage_service.dart';
import 'package:thirty_juz_in_7_days/core/utils/date_utils.dart';
import 'package:thirty_juz_in_7_days/features/challenge/data/models/challenge_model.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/challenge.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/day_portion.dart';
import 'package:thirty_juz_in_7_days/features/home_widget/home_widget_service.dart';
import 'package:thirty_juz_in_7_days/features/kahf/kahf_friday.dart';
import 'package:thirty_juz_in_7_days/features/mushaf/data/mushaf.dart';

/// What the home screen widgets show, and what a tick on them saves.

class _NoNotifications extends NotificationService {
  @override
  Future<void> initialize({void Function(int dayNumber)? onMarkCompleted, String? languageCode}) async {}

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

final _today = AppDateUtils.dateOnly(DateTime.now());

/// A khatmah of [days] days that began [ago] days ago, [done] of them read.
Challenge _plan({int days = 7, int ago = 0, int done = 0, DayPortion Function(DayPortion)? next}) {
  final start = DateTime(_today.year, _today.month, _today.day - ago);
  return Challenge(
    id: 'w',
    startDate: start,
    endDate: DateTime(start.year, start.month, start.day + days - 1),
    totalDays: days,
    portions: [
      for (final (i, r) in KhatmahPlan.slots(days).indexed)
        switch (DayPortion.forRange(dayNumber: i + 1, range: r)) {
          final p when i < done => p.copyWith(
            isCompleted: true,
            completedAt: DateTime(start.year, start.month, start.day + i, 20),
          ),
          final p => i == done && next != null ? next(p) : p,
        },
    ],
    reminderHour: 19,
    reminderMinute: 0,
    createdAt: start,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final mushaf = Mushaf.fromJson(
    jsonDecode(File('assets/mushaf/mushaf.json').readAsStringSync()) as Map<String, dynamic>,
  );

  Future<Map<String, dynamic>> payload(
    Challenge? c, {
    String language = 'en',
    KahfFriday kahf = const KahfFriday(),
    bool sittings = true,
    DateTime? now,
  }) => HomeWidgetService.buildPayload(c, language, mushaf: mushaf, kahf: kahf, sittings: sittings, now: now);

  /// The states of today, and the one shown.
  (List<Map<String, dynamic>>, Map<String, dynamic>) today(Map<String, dynamic> payload, [String? section]) {
    final dates = payload['dates'] as Map<String, dynamic>;
    final found = (section == null ? dates[AppDateUtils.key(_today)] : payload[section]) as Map<String, dynamic>;
    final states = (found['states'] as List).cast<Map<String, dynamic>>();
    return (states, states[found['at'] as int]);
  }

  group('Today', () {
    test('the exact ayah to read from, its words, and what is left', () async {
      final c = _plan(ago: 1, done: 1);
      final p = c.portions[1];
      final (states, shown) = today(await payload(c));
      final first = mushaf.ayahsOn(p.startPage).first;
      final place = '${QuranData.surah(first ~/ 1000).nameEn} ${first % 1000}';
      expect(shown['title'], '${p.pageCount} pages left');
      expect(shown['detail'], 'Day 2 of 7');
      expect(shown['row'], place);
      expect(shown['place'], '$place · Page ${p.startPage}');
      expect(shown['ayah'], startsWith(mushaf.opening(p.startPage)));
      expect((shown['tick'], shown['day'], shown['percent']), ('mark', 2, c.percentRead));
      // Once ticked: read, and what comes next. That is written ahead.
      expect(states[1]['title'], "Today's portion is read");
      expect(states[1]['tick'], 'done');
      expect(states[1]['place'], startsWith('Next: '));
      expect(states[1]['place'], endsWith('Page ${c.portions[2].startPage}'));
      expect(states[1]['percent'] as int, greaterThan(c.percentRead));
    });

    test('stopped partway down a page: the ayah after', () async {
      final c = _plan(next: (p) => stoppedAt(p, ayah: mushaf.ayahsOn(20)[1], page: 20, lastOnPage: false));
      final (_, shown) = today(await payload(c));
      final next = mushaf.ayahsOn(20)[2];
      expect(shown['row'], 'Al-Baqarah ${next % 1000}');
      expect(shown['ayah'], startsWith(mushaf.opening(20, from: next)));
      expect(shown['rowDetail'], 'Page 20 · ${c.portions.first.pagesLeft} pages left');
    });

    test('a day already read shows so', () async {
      final (_, shown) = today(await payload(_plan(done: 1)));
      expect(shown['tick'], 'done');
      expect(shown['detail'], 'Day 1 of 7');
    });

    test('in Arabic', () async {
      final data = await payload(_plan(), language: 'ar');
      final (_, shown) = today(data);
      expect(data['rtl'], isTrue);
      expect(shown['detail'], 'اليوم 1 من 7');
      expect(shown['row'], 'الفاتحة 1');
      expect(shown['title'], startsWith('بقي '));
    });

    test('a long khatmah is written some weeks ahead, not all of it', () async {
      final dates = (await payload(_plan(days: 60, ago: 5, done: 5)))['dates'] as Map<String, dynamic>;
      expect(dates.keys.first, AppDateUtils.key(_today));
      expect(dates, hasLength(22));
    });
  });

  group('Outside the khatmah', () {
    test('days left once the last has passed, one after the other', () async {
      final c = _plan(ago: 9, done: 5);
      final (states, shown) = today(await payload(c), 'after');
      expect(states.map((s) => s['day']), [6, 7, null]);
      expect(shown['title'], '${c.portions[5].pageCount + c.portions[6].pageCount} pages left');
      expect(shown['detail'], 'Day 6');
      expect(states[1]['title'], '${c.portions[6].pageCount} pages left');
      expect(states.last['title'], 'Khatmah completed');
    });

    test('finished, not begun, and none', () async {
      final (_, done) = today(await payload(_plan(ago: 7, done: 7)), 'after');
      expect((done['title'], done['percent'], done['tick']), ('Khatmah completed', 100, null));
      final (_, before) = today(await payload(_plan(ago: -3)), 'before');
      expect(before['detail'], startsWith('Starts '));
      expect(before['tick'], isNull);
      final (_, none) = today(await payload(null), 'after');
      expect(none['title'], 'Start a khatmah');
    });
  });

  group('Sittings', () {
    List<Map<String, dynamic>> rows(Map<String, dynamic> state) => (state['rows'] as List).cast<Map<String, dynamic>>();

    test('each with its pages, and whether it is read', () async {
      final c = _plan(next: (p) => p.copyWith(readParts: const [1]));
      final (states, shown) = today(await payload(c));
      final parts = c.portions.first.parts;
      expect(rows(shown).map((r) => r['done']), [false, true, false, false, false]);
      expect(rows(shown).first['label'], 'After Fajr');
      expect(rows(shown).first['pages'], 'p. ${parts.first.startPage}–${parts.first.endPage}');
      expect(rows(states[1]).every((r) => r['done'] == true), isTrue);
    });

    test('without a reading plan, the day is one row', () async {
      final (_, shown) = today(await payload(_plan(), sittings: false));
      expect(rows(shown), hasLength(1));
      expect(rows(shown).single['label'], 'Day 1');
    });

    test("Al-Kahf on Fridays, unless in the day's portion", () async {
      final friday = DateTime(2026, 12, 25);
      var kahf = const KahfFriday(enabled: true);
      Future<Map<String, dynamic>?> shown([Challenge? c]) async =>
          (await payload(c, kahf: kahf, now: friday))['kahf'] as Map<String, dynamic>?;
      expect((await shown())!['pages'], 'p. 293–304');
      expect((await shown())!['doneOn'], isNull);
      kahf = kahf.reading(kahf.portionOn(friday).copyWith(bookmarkPage: 298), friday);
      expect((await shown())!['left'], {'2026-12-25': '6 pages left'});
      kahf = kahf.reading(KahfFriday.marked(kahf.portionOn(friday), read: true, now: friday), friday);
      expect((await shown())!['doneOn'], '2026-12-25');
      final c = _plan(days: 3);
      final holds = c.portions.indexWhere((p) => p.pageRange.contains(KhatmahPlan.kahf));
      expect((await shown(c))!['skip'], [AppDateUtils.key(c.dateForDay(holds + 1))]);
      kahf = const KahfFriday();
      expect(await shown(), isNull);
    });
  });

  test('the map has every day with reading, and the pages of the month', () async {
    final now = DateTime(2026, 12, 25);
    final kahf = KahfFriday(enabled: true, readOn: {now: 12, DateTime(2026, 12, 18): 3, DateTime(2025, 1, 1): 9});
    final map = (await payload(null, kahf: kahf, now: now))['map'] as Map<String, dynamic>;
    expect(map['days'], {'2026-12-25': 4, '2026-12-18': 1});
    expect(map['months'], {'2026-12': 'Dec · 15 pages'});
  });

  group('A tick on a widget', () {
    late StorageService storage;

    Future<void> start(Challenge c) async {
      SharedPreferences.setMockInitialValues({'kahf_on_fridays': true});
      storage = StorageService(await SharedPreferences.getInstance());
      await storage.saveActiveChallengeJson(jsonEncode(ChallengeModel.fromEntity(c).toJson()));
    }

    Future<DayPortion> tap(String uri, {int day = 1}) async {
      await HomeWidgetService.act(Uri.parse('thirtyjuz://$uri'), storage, _NoNotifications());
      final json = jsonDecode(storage.getActiveChallengeJson()!) as Map<String, dynamic>;
      return ChallengeModel.fromJson(json).portions[day - 1];
    }

    test('marks the day, and takes it back', () async {
      await start(_plan());
      expect((await tap('mark?day=1')).isCompleted, isTrue);
      expect((await tap('undo?day=1')).isCompleted, isFalse);
      // The button of a widget drawn by an older version.
      expect((await tap('markdone?day=1')).isCompleted, isTrue);
    });

    test('marks a sitting, and the last one the day', () async {
      await start(_plan());
      expect((await tap('sitting?day=1&part=2&read=1')).readPartIndexes, {2});
      expect((await tap('sitting?day=1&part=2&read=1')).readPartIndexes, {2}, reason: 'twice is once');
      for (final part in [0, 1, 3]) {
        expect((await tap('sitting?day=1&part=$part&read=1')).isCompleted, isFalse);
      }
      expect((await tap('sitting?day=1&part=4&read=1')).isCompleted, isTrue);
      final back = await tap('sitting?day=1&part=1&read=0');
      expect(back.isCompleted, isFalse);
      expect(back.readPartIndexes, {0, 2, 3, 4});
    });

    test('takes back a sitting read in the mushaf', () async {
      await start(_plan(next: (p) => p.copyWith(bookmarkPage: p.parts[2].endPage)));
      final p = await tap('sitting?day=1&part=1&read=0');
      expect(p.readPartIndexes, {0, 2});
      expect(p.bookmarkPage, p.parts[0].endPage);
    });

    test('still finishes a khatmah whose days have passed', () async {
      await start(_plan(ago: 9, done: 6));
      expect((await tap('mark?day=7', day: 7)).isCompleted, isTrue);
    });

    test('marks Al-Kahf for its Friday only', () async {
      await start(_plan());
      final now = DateTime.now();
      await tap('kahf?date=2020-01-03&read=1');
      expect(KahfFriday.from(storage).readOn, isEmpty);
      await tap('kahf?date=${AppDateUtils.key(now)}&read=1');
      expect(KahfFriday.from(storage).portionOn(now).isCompleted, isTrue);
      expect(KahfFriday.from(storage).readOn, {_today: 12});
      await tap('kahf?date=${AppDateUtils.key(now)}&read=0');
      expect(KahfFriday.from(storage).readOn, isEmpty);
    });
  });
}
