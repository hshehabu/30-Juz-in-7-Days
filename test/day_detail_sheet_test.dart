import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/day_portion.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/widgets/day_detail_sheet.dart';
import 'test_helper.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initTestLocalization();
  });

  final testPortionDay1 = DayPortion(
    dayNumber: 1,
    startSurah: 'Al-Baqarah',
    endSurah: 'An-Nisa',
    startSurahAr: 'البقرة',
    endSurahAr: 'النساء',
    surahCount: 3,
    isCompleted: false,
  );

  final testPortionDay3 = DayPortion(
    dayNumber: 3,
    startSurah: 'Yunus',
    endSurah: 'Al-Isra',
    startSurahAr: 'يونس',
    endSurahAr: 'الإسراء',
    surahCount: 8,
    isCompleted: false,
  );

  testWidgets('Current day portion displays normal "Mark as Completed" button',
      (tester) async {
    bool toggled = false;

    await tester.pumpWidget(
      wrapWithLocalization(
        DayDetailSheet(
          portion: testPortionDay1,
          portionDate: DateTime.now(),
          currentDayNumber: 1,
          onToggleCompletion: () {
            toggled = true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mark as Completed'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);

    // The sheet now includes page counts and a sitting split, so scroll the
    // action into view before tapping.
    await tester.ensureVisible(find.text('Mark as Completed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark as Completed'));
    await tester.pumpAndSettle();

    expect(toggled, isTrue);
  });

  testWidgets(
      'Upcoming day portion has no "Mark as Completed" button rendered',
      (tester) async {
    await tester.pumpWidget(
      wrapWithLocalization(
        DayDetailSheet(
          portion: testPortionDay3,
          portionDate: DateTime.now().add(const Duration(days: 2)),
          currentDayNumber: 1,
          onToggleCompletion: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Button should be completely removed, not rendered
    expect(find.text('Mark as Completed'), findsNothing);
    expect(find.byType(ElevatedButton), findsNothing);
  });

  testWidgets(
      'Missed past day portion has no "Mark as Completed" button rendered',
      (tester) async {
    await tester.pumpWidget(
      wrapWithLocalization(
        DayDetailSheet(
          portion: testPortionDay1,
          portionDate: DateTime.now().subtract(const Duration(days: 2)),
          currentDayNumber: 3,
          onToggleCompletion: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Missed'), findsOneWidget);
    // Button should be completely removed, not rendered
    expect(find.text('Mark as Completed'), findsNothing);
    expect(find.byType(ElevatedButton), findsNothing);
  });

  testWidgets(
      'Adjusted day portion renders without RenderFlex overflow on narrow screen',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      wrapWithLocalization(
        DayDetailSheet(
          portion: testPortionDay1.copyWith(isAdjusted: true),
          portionDate: DateTime.now(),
          currentDayNumber: 1,
          onToggleCompletion: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Schedule Status'), findsOneWidget);
    expect(find.text('Changed when the plan was adjusted'), findsOneWidget);
  });
}
