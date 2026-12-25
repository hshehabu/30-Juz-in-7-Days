import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thirty_juz_in_7_days/core/theme/theme_controller.dart';

void main() {
  testWidgets('a new look floods over the old one, then leaves nothing behind', (tester) async {
    var color = Colors.white;
    late StateSetter set;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(),
        child: ThemeWave(
          child: StatefulBuilder(
            builder: (context, setState) {
              set = setState;
              return ColoredBox(color: color);
            },
          ),
        ),
      ),
    );
    final waves = find.descendant(of: find.byType(ThemeWave), matching: find.byType(CustomPaint));
    expect(waves, findsNothing);
    await tester.runAsync(() async {
      final done = ThemeWave.over(() => set(() => color = Colors.black), from: const Offset(700, 40));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await tester.pump();
      await done;
    });
    expect(color, Colors.black);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(waves, findsOneWidget);
    await tester.pumpAndSettle();
    expect(waves, findsNothing);
    expect(tester.takeException(), isNull);
  });
}
