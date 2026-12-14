import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thirty_juz_in_7_days/core/services/feedback_service.dart';
import 'package:thirty_juz_in_7_days/core/services/storage_service.dart';
import 'package:thirty_juz_in_7_days/features/updates/whats_new_sheet.dart';
import 'test_helper.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initTestLocalization();
  });

  Future<(StorageService, bool?)> open(
    WidgetTester tester, {
    required bool established,
    Map<String, Object> prefs = const {},
  }) async {
    late StorageService storage;
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues(prefs);
      storage = StorageService(await SharedPreferences.getInstance());
    });
    bool? shown;
    await tester.pumpWidget(
      wrapWithLocalization(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                shown = await WhatsNewSheet.maybeShow(context, storage, established: established),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    return (storage, shown);
  }

  testWidgets('someone who updated sees it once, then never again', (tester) async {
    final (storage, _) = await open(tester, established: true);
    expect(find.text("What's new"), findsOneWidget);
    expect(find.text('Read your portion in the mushaf'), findsOneWidget);
    expect(storage.lastSeenVersion, FeedbackService.version);

    await tester.tap(find.byKey(const ValueKey('whats_new_ok')));
    await tester.pumpAndSettle();
    expect(find.text("What's new"), findsNothing);

    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text("What's new"), findsNothing);
  });

  testWidgets('a first visit skips it, and notes the version', (tester) async {
    final (storage, _) = await open(tester, established: false);
    expect(find.text("What's new"), findsNothing);
    expect(storage.lastSeenVersion, FeedbackService.version);
  });

  testWidgets('not during the welcome tour', (tester) async {
    await open(tester, established: true, prefs: {'tour_pending': true});
    expect(find.text("What's new"), findsNothing);
  });
}
