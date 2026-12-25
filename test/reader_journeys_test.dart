import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_constants.dart';
import 'package:thirty_juz_in_7_days/core/services/notification_service.dart';
import 'package:thirty_juz_in_7_days/core/services/storage_service.dart';
import 'package:thirty_juz_in_7_days/core/theme/app_theme.dart';
import 'package:thirty_juz_in_7_days/core/utils/date_utils.dart';
import 'package:thirty_juz_in_7_days/features/challenge/data/datasources/challenge_local_data_source.dart';
import 'package:thirty_juz_in_7_days/features/challenge/data/repositories/challenge_repository_impl.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/challenge.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/day_portion.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/khatmah_series.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/plan_adjuster.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/reading_activity.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/notifiers/challenge_notifier.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/notifiers/challenge_providers.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/pages/home_page.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/pages/progress_page.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/widgets/behind_schedule_banner.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/widgets/unfinished_card.dart';
import 'package:thirty_juz_in_7_days/features/home_widget/home_widget_service.dart';
import 'test_helper.dart';

class _Quiet extends NotificationService {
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

/// containsAll, quick on whole mushafs of pages.
Matcher _holds(Set<int> all) => predicate<Set<int>>((has) => has.containsAll(all), 'has all of $all');

DateTime _day(int offset) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + offset);
}

/// Someone using the app, day after day, on its real logic and storage. A
/// night passes by moving every saved date a day back.
class Reader {
  Reader._(this.prefs, this.storage);

  final SharedPreferences prefs;
  final StorageService storage;
  late ChallengeNotifier app;
  final log = <String>[];

  static Future<Reader> install() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final r = Reader._(prefs, StorageService(prefs));
    await r.open();
    return r;
  }

  Challenge get k => app.state.challenge!;
  DayPortion get today => k.todayPortion!;

  Future<void> open() async {
    app = ChallengeNotifier(
      repository: ChallengeRepositoryImpl(
        localDataSource: ChallengeLocalDataSourceImpl(storage),
        notificationService: _Quiet(),
        storageService: storage,
      ),
      storageService: storage,
    );
    await app.ready;
    expect(app.state.errorMessage, isNull);
  }

  Future<void> start(int days, {int juz = 1, int from = 0, int series = 1, DateTime? end}) async {
    await app.startNewChallenge(
      startDate: _day(from),
      reminderTime: const TimeOfDay(hour: 19, minute: 0),
      totalDays: days,
      startJuz: juz,
      seriesCount: series,
      seriesEnd: end,
    );
    check('start $days from juz $juz');
  }

  static final _date = RegExp(r'(\d{4})-(\d\d)-(\d\d)(?=[T"])');
  static String _back(String json) => json.replaceAllMapped(
    _date,
    (m) => AppDateUtils.key(DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!) - 1)),
  );

  Future<void> sleep([int nights = 1]) async {
    final done = {
      for (final p in k.portions)
        if (p.isCompleted) p.dayNumber,
    };
    final id = k.id;
    for (var n = 0; n < nights; n++) {
      final active = storage.getActiveChallengeJson();
      if (active != null) await storage.saveActiveChallengeJson(_back(active));
      final series = storage.khatmahSeriesJson;
      if (series != null) await storage.setKhatmahSeriesJson(_back(series));
      final history = storage.getHistoryJsonList().map(_back).toList();
      if (history.isNotEmpty) await storage.saveHistoryJsonList(history);
      await storage.reloadFromDisk();
    }
    await open();
    if (k.id == id) {
      expect(
        {
          for (final p in k.portions)
            if (p.isCompleted) p.dayNumber,
        },
        _holds(done),
        reason: _why('days read stay read'),
      );
    }
    check('woke up after $nights');
  }

  Future<void> tick(int day) async {
    expect(k.canMarkCompleted(k.portions[day - 1]), isTrue, reason: _why('day $day can be ticked'));
    await app.markDayCompleted(day);
    // Nobody ticks days within a moment of each other, as this test does.
    final at = _day(0).add(Duration(seconds: 2 * log.length));
    await app.adjustRemainingPlan([for (final p in k.portions) p.dayNumber == day ? p.copyWith(completedAt: at) : p]);
    check('ticked day $day');
  }

  Future<void> untick(int day) async {
    await app.undoDayCompletion(day);
    check('unticked day $day');
  }

  Future<void> stopAfter(int pages) async {
    await app.setBookmark(today.dayNumber, today.startPage + pages - 1);
    check('stopped after $pages');
  }

  Future<void> spread([List<int>? sizes]) async {
    log.add('about to spread');
    final p = sizes == null ? PlanAdjuster.propose(k) : PlanAdjuster.withSizes(k, sizes);
    expect(p, isNotNull, reason: _why('has something to spread'));
    final before = k.completedPages;
    final started = k.portions.firstWhere((d) => d.dayNumber == k.currentDayNumber);
    await app.adjustRemainingPlan(p!.portions);
    check('spread');
    if (p.keepsToday) {
      expect(today.pageRange, started.pageRange, reason: _why('today stays'));
      expect(today.pagesReadHere, started.pagesReadHere, reason: _why('with what is read of it'));
    }
    expect(
      started.pagesReadHere > 0 && !started.isCompleted && k.daysRemaining > 0 && !p.keepsToday && p.clearsProgress,
      isFalse,
      reason: _why('nothing read today is asked for again'),
    );
    expect(k.isBehindSchedule, isFalse, reason: _why('on track once spread'));
    expect(k.completedPages, greaterThanOrEqualTo(before), reason: _why('no finished day is lost'));
  }

  String _why(String what) =>
      '$what\n  ${log.join('\n  ')}\n'
      '  now: day ${k.currentDayNumber}/${k.totalDays} '
      '${[for (final p in k.portions) '${p.dayNumber}:${p.startPage}-${p.endPage}${p.isCompleted ? '✓' : ''}${p.pagesLeft < p.pageCount && !p.isCompleted ? '(-${p.pagesReadHere})' : ''}${p.isAdjusted ? '*' : ''}'].join(' ')}';

  /// What must hold whatever the reader did.
  void check(String did) {
    log.add(did);
    if (app.state.challenge == null) return;
    expect(app.state.errorMessage, isNull, reason: _why('no error'));
    final c = k;
    final plan = {
      for (final s in c.slots)
        for (var p = s.start; p <= s.end; p++) p,
    };
    Set<int> pagesOf(Iterable<DayPortion> days) => {
      for (final d in days)
        for (var p = d.startPage; p <= d.endPage; p++) p,
    };
    final read = c.readPages;
    final day = c.currentDayNumber;
    expect(pagesOf(c.portions), _holds(plan), reason: _why('no page is lost from the plan'));
    expect(
      c.isAllPortionsCompleted,
      pagesOf(c.portions.where((p) => p.isCompleted)).containsAll(plan),
      reason: _why('finished only once every page is'),
    );

    // Pages neither read nor still ahead are missed, and the reader is told.
    final ahead = pagesOf(c.portions.where((p) => p.dayNumber >= day));
    final missed = plan.difference(read).difference(ahead);
    if (c.isActive) {
      if (missed.isNotEmpty) {
        expect(c.isBehindSchedule, isTrue, reason: _why('${missed.length} pages missed, and says so'));
      }
      if (c.isBehindSchedule) {
        final told = pagesOf(c.missedPortions);
        expect(told, _holds(missed), reason: _why('every missed page is in a missed day'));
        expect(c.missedPortions.every(c.canMarkCompleted), isTrue, reason: _why('missed days can be ticked'));
      }
    }
    if (c.isExpired) {
      expect(pagesOf(c.unfinishedPortions), _holds(plan.difference(read)), reason: _why('all that is left is shown'));
      expect(c.unfinishedPortions.every(c.canMarkCompleted), isTrue, reason: _why('and can be ticked'));
      expect(c.unfinishedPortions, isNotEmpty, reason: _why('something to do'));
    }
    // "Moved to day N" only when all of its unread pages are in a later day.
    for (final p in c.portions.where((p) => !p.isCompleted && p.dayNumber < day)) {
      if (c.rescheduledToDay(p) == null) continue;
      final later = pagesOf(c.portions.where((q) => q.dayNumber > p.dayNumber));
      expect({...later, ...read}, _holds(pagesOf([p])), reason: _why('day ${p.dayNumber} really moved'));
    }
    final map = ReadingActivity.from([c]);
    expect(
      map.pagesByDay.values.fold<int>(0, (a, b) => a + b),
      greaterThanOrEqualTo(read.length),
      reason: _why('the map has what was read'),
    );
    expect(map.pagesByDay.keys.every((d) => !d.isAfter(_day(0))), isTrue, reason: _why('nothing read in the future'));
    expect(map.pagesByDay.values.every((n) => n > 0), isTrue, reason: _why('no empty map days'));
    expect(c.percentRead == 100, c.isAllPortionsCompleted, reason: _why('100% only when finished'));
    expect(jsonDecode(storage.getActiveChallengeJson()!)['id'], c.id, reason: _why('saved'));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await initTestLocalization();
    // The app's own fonts: the test one is far wider.
    Future<void> font(String family, String file) => (FontLoader(
      family,
    )..addFont(Future.value(ByteData.sublistView(File('assets/google_fonts/$file.ttf').readAsBytesSync())))).load();
    for (final (n, f) in [('regular', 'Regular'), ('500', 'Medium'), ('600', 'SemiBold'), ('700', 'Bold')]) {
      await font('PlusJakartaSans_$n', 'PlusJakartaSans-$f');
      if (n != '600') await font('Tajawal_$n', 'Tajawal-$f');
    }
    await font('Amiri_regular', 'Amiri-Regular');
    await font('Amiri_700', 'Amiri-Bold');
  });

  test('Amina: seven days, every day ticked', () async {
    final r = await Reader.install();
    await r.start(7);
    for (var d = 1; d <= 7; d++) {
      expect(r.k.currentDayNumber, d);
      expect(r.k.isBehindSchedule, isFalse);
      await r.tick(d);
      if (d < 7) await r.sleep();
    }
    expect(r.app.state.showCelebration, isTrue);
    expect(r.k.percentRead, 100);
    expect(ReadingActivity.from([r.k]).pagesByDay.length, 7);
    await r.untick(7);
    expect(r.k.isActive, isTrue);
    await r.tick(7);
    await r.sleep();
    expect(r.k.isAllPortionsCompleted, isTrue, reason: 'stays finished, no new one by itself');
    await r.start(30);
    expect(r.app.state.completedKhatmahCount, 1);
    expect(ReadingActivity.from([r.k, ...r.app.state.history]).pagesByDay.values.reduce((a, b) => a + b), 604);
  });

  test('Bilal: thirty days, busy, misses days and spreads them twice', () async {
    final r = await Reader.install();
    await r.start(30);
    await r.tick(1);
    await r.sleep();
    await r.stopAfter(8);
    await r.sleep(3);
    expect(r.k.missedPortions.map((p) => p.dayNumber), [2, 3, 4]);
    await r.spread();
    await r.tick(5);
    await r.sleep(4);
    expect(r.k.missedPortions.map((p) => p.dayNumber), [6, 7, 8]);
    await r.spread();
    while (r.k.currentDayNumber < 30) {
      await r.tick(r.k.currentDayNumber);
      await r.sleep();
    }
    await r.tick(30);
    expect(r.k.isAllPortionsCompleted, isTrue);
  });

  test('Bilal again: after spreading, one more missed day is noticed', () async {
    final r = await Reader.install();
    await r.start(30);
    await r.sleep(2);
    await r.spread();
    await r.sleep();
    expect(r.k.missedPortions.map((p) => p.dayNumber), [3]);
    await r.tick(3);
    expect(r.k.isBehindSchedule, isFalse);
  });

  test('Hafsa: reads some of today, then spreads yesterday', () async {
    final r = await Reader.install();
    await r.start(7);
    await r.sleep();
    await r.stopAfter(10);
    final before = r.today;
    await r.spread();
    expect(r.today.pagesReadHere, 10);
    expect(r.today.pageRange, before.pageRange);
    expect(r.k.pagesRead, 10);
    // Yesterday's pages come next, in days of their own.
    expect(r.k.portions[2].startPage, r.k.portions[0].startPage);
    await r.tick(2);
    for (var d = 3; d <= 7; d++) {
      await r.sleep();
      await r.tick(d);
    }
    expect(r.k.isAllPortionsCompleted, isTrue);
  });

  test('Khadija: goes on from juz 20 in four days, ends late', () async {
    final r = await Reader.install();
    await r.start(4, juz: 20);
    await r.tick(1);
    await r.sleep(2);
    await r.spread();
    await r.stopAfter(5);
    await r.sleep(5);
    expect(r.k.isExpired, isTrue);
    for (final p in r.k.unfinishedPortions) {
      await r.tick(p.dayNumber);
    }
    expect(r.k.isAllPortionsCompleted, isTrue);
  });

  test('Yusuf: three khatmahs in a month, one of them left unfinished', () async {
    final r = await Reader.install();
    await r.start(KhatmahSeries.lengthFor(_day(0), _day(29), 3), series: 3, end: _day(29));
    for (var d = 1; d <= 8; d++) {
      await r.tick(d);
      // Reads ahead on the eighth day by spreading nothing: just on time.
      await r.sleep();
    }
    await r.tick(9);
    await r.sleep();
    await r.tick(10);
    await r.sleep();
    expect([r.app.state.series!.index, r.k.totalDays, r.k.currentDayNumber], [2, 10, 1]);
    await r.sleep(10);
    expect([r.app.state.series!.index, r.k.totalDays], [3, 10]);
    for (var d = 1; d <= 10; d++) {
      await r.tick(d);
      await r.sleep();
    }
    expect(r.app.state.series, isNull);
    expect(r.app.state.completedKhatmahCount, 2);
  });

  test('Maryam: starts next week, sixty days, continuous', () async {
    final r = await Reader.install();
    await r.app.setAutoContinue(true);
    await r.start(60, from: 7);
    expect(r.k.isUpcoming, isTrue);
    expect(r.k.canMarkCompleted(r.k.portions.first), isFalse);
    await r.sleep(7);
    for (var d = 1; d <= 60; d++) {
      await r.tick(d);
      if (d < 60) await r.sleep();
    }
    await r.sleep(3);
    expect(r.k.currentDayNumber, 1);
    expect(r.k.pagesRead, 0);
    expect(r.app.state.history.length, 1);
  });

  test('Omar: three days, all left to the last', () async {
    final r = await Reader.install();
    await r.start(3);
    await r.sleep(2);
    await r.spread();
    expect(r.today.pageCount, 604);
    await r.stopAfter(300);
    await r.untick(3);
    await r.sleep();
    expect(r.k.unfinishedPortions.single.pagesLeft, 304);
    await r.tick(3);
    expect(r.k.isAllPortionsCompleted, isTrue);
  });

  test('Zaynab: days read in between stay read when all the rest is left to the last', () async {
    final r = await Reader.install();
    await r.start(5);
    await r.tick(1);
    await r.sleep(2);
    await r.tick(3);
    await r.sleep(2);
    expect(r.k.missedPortions.map((p) => p.dayNumber), [2, 4]);
    await r.spread();
    await r.sleep();
    expect(r.k.portions[2].isCompleted, isTrue);
    await r.tick(5);
    expect(r.k.isAllPortionsCompleted, isTrue);
  });

  group('Today and Journey tell it right', () {
    for (final (language, scale) in [('en', 1.0), ('ar', 1.0), ('en', 1.6), ('ar', 1.6)]) {
      testWidgets('$language, text at $scale', (tester) async {
        tester.view
          ..physicalSize = const Size(1080, 2340)
          ..devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        final r = (await tester.runAsync(Reader.install))!;
        await tester.runAsync(() => r.start(10));
        Future<void> look(String when) async {
          for (final page in [HomePage(onStartNewKhatmah: () {}), ProgressPage(onStartNewKhatmah: () {})]) {
            await tester.pumpWidget(const SizedBox());
            await tester.pumpWidget(
              wrapWithLocalization(
                locale: Locale(language),
                MediaQuery.withClampedTextScaling(
                  minScaleFactor: scale,
                  maxScaleFactor: scale,
                  child: ProviderScope(
                    overrides: [
                      storageServiceProvider.overrideWithValue(r.storage),
                      challengeStateProvider.overrideWith((ref) => r.app),
                    ],
                    child: Theme(data: AppTheme.lightTheme, child: page),
                  ),
                ),
              ),
            );
            await tester.pump(const Duration(seconds: 1));
            expect(tester.takeException(), isNull, reason: '$when, ${page.runtimeType}');
            final behind = r.k.isBehindSchedule, expired = r.k.isExpired;
            if (page is HomePage) {
              expect(find.byType(BehindScheduleBanner), behind ? findsOneWidget : findsNothing, reason: when);
              expect(find.byType(UnfinishedCard), expired ? findsOneWidget : findsNothing, reason: when);
            }
            // Leaving the page lets go of the app's state: open it again.
            await tester.pumpWidget(const SizedBox());
            await tester.runAsync(r.open);
          }
        }

        await look('first day');
        await tester.runAsync(() => r.sleep(3));
        await look('three days missed');
        await tester.runAsync(r.spread);
        await look('spread');
        await tester.runAsync(r.sleep);
        expect(r.k.isBehindSchedule, isTrue);
        await look('missed again');
        await tester.runAsync(() => r.stopAfter(9));
        await look('some of today read');
        await tester.runAsync(() => r.sleep(7));
        await look('days over');
        await tester.runAsync(() async {
          while (!r.k.isAllPortionsCompleted) {
            await r.tick(r.k.unfinishedPortions.first.dayNumber);
          }
        });
        await look('finished');
      });
    }
  });

  for (var part = 0; part < 6; part++) {
    test(
      'Anyone: khatmahs read in every odd way, ${part + 1}',
      () => _anyone(part * 8, 8),
      timeout: const Timeout(Duration(minutes: 2)),
    );
  }
}

Future<void> _anyone(int first, int count) async {
  for (var seed = first; seed < first + count; seed++) {
    final random = Random(seed);
    final r = await Reader.install();
    r.log.add('seed $seed');
    final juz = random.nextBool() ? 1 : 1 + random.nextInt(30);
    await r.start(3 + random.nextInt(random.nextBool() ? 8 : 58), juz: juz);
    final diligence = random.nextDouble();
    for (var step = 0; step < 60 && !r.k.isAllPortionsCompleted; step++) {
      final open = [
        for (final p in r.k.portions)
          if (r.k.canMarkCompleted(p)) p.dayNumber,
      ];
      final x = random.nextDouble();
      if (r.k.isExpired) {
        await r.tick(r.k.unfinishedPortions.first.dayNumber);
      } else if (r.k.isBehindSchedule && x < .35) {
        final p = PlanAdjuster.propose(r.k);
        if (p == null) {
          // Today is the last day, and done: the missed ones are ticked instead.
          expect(
            r.k.portions.any((p) => p.dayNumber >= r.k.currentDayNumber && !p.isCompleted),
            isFalse,
            reason: r._why('can spread'),
          );
          await r.tick(r.k.missedPortions.first.dayNumber);
        } else if (p.canCustomize && random.nextBool()) {
          final sizes = [...p.sizes];
          final a = random.nextInt(sizes.length), b = random.nextInt(sizes.length);
          if (sizes[a] > 1) {
            sizes[a]--;
            sizes[b]++;
          }
          await r.spread(sizes);
        } else {
          await r.spread();
        }
      } else if (x < .45 && open.isNotEmpty) {
        final p = r.k.portions[open[random.nextInt(open.length)] - 1];
        await r.app.setBookmark(p.dayNumber, p.startPage + random.nextInt(p.pageCount));
        r.check('bookmark in day ${p.dayNumber}');
      } else if (x < .52 && open.isNotEmpty) {
        final p = r.k.portions[open[random.nextInt(open.length)] - 1];
        await r.app.setReadParts(p.dayNumber, [random.nextInt(p.parts.length)]);
        r.check('a sitting of day ${p.dayNumber}');
      } else if (x < .57) {
        final done = [
          for (final p in r.k.portions)
            if (p.isCompleted) p.dayNumber,
        ];
        if (done.isNotEmpty) await r.untick(done[random.nextInt(done.length)]);
      } else if (x < .57 + diligence * .3 && open.isNotEmpty) {
        await r.tick(open[random.nextInt(open.length)]);
      } else {
        await r.sleep(1 + random.nextInt(2));
      }
    }
    if (seed % 20 == 0) await HomeWidgetService.buildPayload(r.k, seed % 40 == 0 ? 'ar' : 'en');
    while (!r.k.isExpired && !r.k.isAllPortionsCompleted) {
      await r.sleep();
    }
    for (var i = 0; !r.k.isAllPortionsCompleted; i++) {
      expect(i, lessThan(70), reason: r._why('can be finished'));
      await r.tick(r.k.unfinishedPortions.first.dayNumber);
    }
    expect(r.k.pagesRemaining, 0);
  }
}
