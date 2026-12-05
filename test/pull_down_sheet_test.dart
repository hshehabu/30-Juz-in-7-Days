import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thirty_juz_in_7_days/core/widgets/pull_down_sheet.dart';

Future<void> _open(WidgetTester tester) async {
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () => showPullDownSheet<void>(
              context,
              // Taller than the screen, so it scrolls.
              builder: (_) => SingleChildScrollView(
                child: Column(children: [
                  for (var i = 0; i < 40; i++)
                    SizedBox(height: 60, child: Text('Row $i')),
                ]),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a long sheet closes when pulled down from the top',
      (tester) async {
    await _open(tester);
    expect(find.text('Row 0'), findsOneWidget);

    await tester.drag(find.text('Row 2'), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(find.text('Row 0'), findsNothing);
  });

  testWidgets('a short pull springs back; scrolled content scrolls first',
      (tester) async {
    await _open(tester);

    await tester.drag(find.text('Row 2'), const Offset(0, 60));
    await tester.pumpAndSettle();
    expect(find.text('Row 0'), findsOneWidget);

    // Scroll down, then pull down: the content comes back to the top
    // instead of closing the sheet.
    await tester.drag(find.text('Row 5'), const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Row 8'), const Offset(0, 200));
    await tester.pumpAndSettle();
    expect(find.text('Row 5'), findsOneWidget);
  });
}
