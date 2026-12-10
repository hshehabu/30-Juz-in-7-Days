import 'package:flutter_test/flutter_test.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_constants.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/challenge.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/day_portion.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/widgets/challenge_completed_sheet.dart';
import 'package:thirty_juz_in_7_days/features/home_widget/home_widget_service.dart';
import 'test_helper.dart';

Challenge _challenge(DateTime start, {int completedDays = 0}) {
  final s = DateTime(start.year, start.month, start.day);
  return Challenge(
    id: 'w',
    startDate: s,
    endDate: s.add(const Duration(days: 6)),
    portions: KhatmahConstants.traditionalSchedule
        .map(
          (d) => DayPortion(
            dayNumber: d.dayNumber,
            startSurah: d.startSurah,
            endSurah: d.endSurah,
            startSurahAr: d.startSurahAr,
            endSurahAr: d.endSurahAr,
            surahCount: d.surahCount,
            isCompleted: d.dayNumber <= completedDays,
          ),
        )
        .toList(),
    reminderHour: 19,
    reminderMinute: 0,
    createdAt: s,
  );
}

String _key(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initTestLocalization();
  });

  group('Home widget payload', () {
    Map<String, dynamic> todayOf(Map<String, dynamic> payload) =>
        (payload['dates'] as Map<String, dynamic>)[_key(DateTime.now())]
            as Map<String, dynamic>;

    test('leads with the pages to read, then the day and surahs', () async {
      final c = _challenge(DateTime.now());
      final payload = await HomeWidgetService.buildPayload(c, 'en');
      final dates = payload['dates'] as Map<String, dynamic>;
      expect(dates, hasLength(7));
      final today = todayOf(payload);
      final p = c.portions.first;
      expect(today['range'], 'Pages ${p.startPage}–${p.endPage}');
      expect(today['detail'], 'Day 1 of 7 · Al-Fatihah → An-Nisa');
      expect(today['header'], 'Day 1 of 7');
      expect(today['canMark'], isTrue);
      expect(today['day'], 1);
      expect(today['showProgress'], isTrue);
      expect(today['rtl'], isFalse);
    });

    test('a started day says where to continue and what is left', () async {
      final base = _challenge(DateTime.now());
      final c = base.copyWith(
        portions: [
          for (final p in base.portions)
            p.dayNumber == 1 ? p.copyWith(bookmarkPage: 72) : p,
        ],
      );
      final today = todayOf(await HomeWidgetService.buildPayload(c, 'en'));
      expect(today['range'], 'Continue from page 73');
      expect(today['fromPage'], 'Page 73');
      expect(today['fromName'], 'Aal-Imran');
      expect(
        today['detail'],
        'Day 1 of 7 · ${c.portions.first.pagesLeft} pages left',
      );
    });

    test('once read, it shows the next pages instead', () async {
      final c = _challenge(DateTime.now(), completedDays: 1);
      final today = todayOf(await HomeWidgetService.buildPayload(c, 'en'));
      final next = c.portions[1];
      expect(today['range'], 'Completed today');
      expect(today['done'], isTrue);
      // The day's reading stays in view.
      expect(today['fromName'], 'Al-Fatihah');
      expect(today['toPage'], 'Page 105');
      expect(today['detail'], 'Next: pages ${next.startPage}–${next.endPage}');
      expect(today['canMark'], isFalse);
    });

    test('Arabic payload uses Arabic text', () async {
      final today = todayOf(
        await HomeWidgetService.buildPayload(_challenge(DateTime.now()), 'ar'),
      );
      expect(today['header'], 'اليوم 1 من 7');
      expect(today['range'], startsWith('الصفحات '));
      expect(today['detail'], 'اليوم 1 من 7 · الفاتحة ← النساء');
      expect(today['markLabel'], 'تمت القراءة');
      expect(today['rtl'], isTrue);
    });

    test('completed khatmah shows the completed state, no button', () async {
      final payload = await HomeWidgetService.buildPayload(
        _challenge(DateTime.now(), completedDays: 7),
        'en',
      );
      final entries = (payload['dates'] as Map<String, dynamic>).values;
      expect(entries.every((e) => (e as Map)['canMark'] == false), isTrue);
      expect((payload['after'] as Map)['range'], 'Khatmah completed');
      expect((payload['after'] as Map)['progress'], 100);
    });

    test('future start shows the first pages and the start date', () async {
      final c = _challenge(DateTime.now().add(const Duration(days: 5)));
      final payload = await HomeWidgetService.buildPayload(c, 'en');
      final before = payload['before'] as Map;
      expect(before['header'], 'Your khatmah begins soon');
      expect(before['range'], startsWith('Pages '));
      expect(before['detail'], startsWith('Starts '));
      expect(payload['start'], isNotEmpty);
    });

    test('no challenge yields a setup prompt', () async {
      final payload = await HomeWidgetService.buildPayload(null, 'en');
      expect((payload['after'] as Map)['range'], 'Start a khatmah');
      expect((payload['after'] as Map)['showProgress'], isFalse);
    });
  });

  testWidgets('Completion sheet offers Share when a handler is provided', (
    tester,
  ) async {
    var shared = false;
    await tester.pumpWidget(
      wrapWithLocalization(
        ChallengeCompletedSheet(
          onStartAnother: () {},
          onDismiss: () {},
          onShare: () => shared = true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share'));
    expect(shared, isTrue);
  });
}
