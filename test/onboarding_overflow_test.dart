import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thirty_juz_in_7_days/features/onboarding/presentation/pages/onboarding_flow_page.dart';
import 'test_helper.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initTestLocalization();
  });

  Future<void> pumpOnboarding(WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      wrapWithLocalization(
        ProviderScope(
          child: Scaffold(body: OnboardingFlowPage(onCompleted: () {})),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    final finder = find.text(text).last;
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets(
      'Onboarding summary page renders without RenderFlex overflow on narrow screen',
      (tester) async {
    await pumpOnboarding(tester);

    // Welcome
    expect(find.text('Start a khatmah'), findsOneWidget);
    await tapText(tester, 'Start a khatmah');

    // Plan: length, dates and khatmahs on one page (7 days preselected)
    expect(find.text('Plan your khatmah'), findsOneWidget);
    expect(find.byKey(const ValueKey('duration_per_day')), findsOneWidget);
    await tapText(tester, 'Continue');

    // Reminder time
    expect(find.text('Review Plan'), findsOneWidget);
    await tapText(tester, 'Review Plan');

    // Summary
    expect(tester.takeException(), isNull);
    expect(find.text('Day 1 Portion'), findsOneWidget);
    expect(find.textContaining('Al-Baqarah → An-Nisa'), findsOneWidget);
    expect(find.text('7 days'), findsWidgets);
    expect(find.text('Start Khatmah'), findsOneWidget);
  });

  testWidgets('choosing 30 days shows a juz a day and a 30-day summary',
      (tester) async {
    await pumpOnboarding(tester);
    await tapText(tester, 'Start a khatmah');

    await tester.ensureVisible(find.byKey(const ValueKey('duration_30')));
    await tester.tap(find.byKey(const ValueKey('duration_30')));
    await tester.pumpAndSettle();
    expect(find.textContaining('About 21 pages a day'), findsOneWidget);

    await tapText(tester, 'Continue');
    await tapText(tester, 'Review Plan');

    expect(tester.takeException(), isNull);
    expect(find.text('30 days'), findsWidgets);
    // Day 1 of a 30-day plan is Juz 1: Al-Fatihah to Al-Baqarah.
    expect(find.textContaining('Al-Fatihah → Al-Baqarah'), findsOneWidget);
  });

  testWidgets('custom length is limited to 3–60 days', (tester) async {
    await pumpOnboarding(tester);
    await tapText(tester, 'Start a khatmah');

    await tester.ensureVisible(find.byKey(const ValueKey('duration_custom')));
    await tester.tap(find.byKey(const ValueKey('duration_custom')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('duration_custom_field')), '2');
    await tester.tap(find.byKey(const ValueKey('duration_custom_save')));
    await tester.pumpAndSettle();
    // Still open, with the allowed range shown as an error.
    expect(find.byKey(const ValueKey('duration_custom_field')), findsOneWidget);

    await tester.enterText(
        find.byKey(const ValueKey('duration_custom_field')), '20');
    await tester.tap(find.byKey(const ValueKey('duration_custom_save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('duration_custom_field')), findsNothing);
    expect(find.text('20 days'), findsOneWidget);
  });

  testWidgets('three khatmahs in 30 days: 10 days each, carried to the review',
      (tester) async {
    await pumpOnboarding(tester);
    await tapText(tester, 'Start a khatmah');

    await tester.ensureVisible(find.byKey(const ValueKey('duration_30')));
    await tester.tap(find.byKey(const ValueKey('duration_30')));
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await tester.ensureVisible(find.byKey(const ValueKey('plan_count_plus')));
      await tester.tap(find.byKey(const ValueKey('plan_count_plus')));
      await tester.pumpAndSettle();
    }
    expect(find.text('3 khatmahs, 10 days each'), findsOneWidget);
    // 10 days a khatmah: about 61 pages a day.
    expect(find.textContaining('About 61 pages a day'), findsOneWidget);

    await tapText(tester, 'Continue');
    await tapText(tester, 'Review Plan');
    expect(tester.takeException(), isNull);
    expect(find.text('10 days each'), findsOneWidget);
    expect(find.text('Khatmahs'), findsOneWidget);
  });

  testWidgets('fewer khatmahs is off when one would be over 60 days',
      (tester) async {
    await pumpOnboarding(tester);
    await tapText(tester, 'Start a khatmah');
    // One khatmah: no fewer possible.
    final minus = tester.widget<IconButton>(
        find.byKey(const ValueKey('plan_count_minus')));
    expect(minus.onPressed, isNull);
  });
}
