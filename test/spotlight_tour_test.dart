import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thirty_juz_in_7_days/core/widgets/spotlight_tour.dart';

void main() {
  final a = GlobalKey();
  final b = GlobalKey();
  final missing = GlobalKey();

  Future<BuildContext> pumpPage(WidgetTester tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (c) {
        ctx = c;
        return Scaffold(
          body: Column(
            children: [
              SizedBox(key: a, height: 120, width: 200),
              const SizedBox(height: 200),
              SizedBox(
                height: 40,
                child: Container(
                  key: const ValueKey('deep'),
                  child: SizedBox(key: b, width: 80),
                ),
              ),
            ],
          ),
        );
      }),
    ));
    return ctx;
  }

  List<TourStep> steps(BuildContext ctx) => [
        TourStep(target: () => a.currentContext, title: 'First', body: 'one'),
        TourStep(
            target: () => missing.currentContext, title: 'Gone', body: 'x'),
        TourStep(
          target: () => SpotlightTour.find(ctx, const ValueKey('deep')),
          title: 'Second',
          body: 'two',
        ),
      ];

  testWidgets('walks the stops, skipping missing targets, then closes',
      (tester) async {
    final ctx = await pumpPage(tester);
    var done = false;
    SpotlightTour.show(ctx, steps(ctx)).then((_) => done = true);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('First'), findsOneWidget);
    expect(find.text('Gone'), findsNothing);

    await tester.tap(find.byKey(const Key('tour_next')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Second'), findsOneWidget);
    // Last stop: no Skip, and the button finishes.
    expect(find.byKey(const Key('tour_skip')), findsNothing);

    await tester.tap(find.byKey(const Key('tour_next')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(done, isTrue);
    expect(find.text('Second'), findsNothing);
  });

  testWidgets('Skip closes the tour', (tester) async {
    final ctx = await pumpPage(tester);
    var done = false;
    SpotlightTour.show(ctx, steps(ctx)).then((_) => done = true);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.byKey(const Key('tour_skip')));
    await tester.pump(const Duration(seconds: 1));
    expect(done, isTrue);
  });

  testWidgets('no targets at all: closes on its own', (tester) async {
    final ctx = await pumpPage(tester);
    var done = false;
    SpotlightTour.show(ctx, [
      TourStep(target: () => missing.currentContext, title: 'x', body: 'y'),
    ]).then((_) => done = true);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(done, isTrue);
  });
}
