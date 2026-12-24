import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thirty_juz_in_7_days/core/services/notification_service.dart';
import 'package:thirty_juz_in_7_days/core/services/storage_service.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/notifiers/challenge_providers.dart';
import 'package:thirty_juz_in_7_days/features/settings/presentation/pages/settings_page.dart';
import 'test_helper.dart';

class _Notifications extends NotificationService {
  _Notifications({required this.allowed});

  final bool allowed;

  @override
  Future<bool> canScheduleExact() async => true;

  @override
  Future<bool> areNotificationsEnabled() async => allowed;

  @override
  Future<void> cancelAll() async {}

  @override
  Future<void> cancelDayReminder(int dayNumber) async {}

  @override
  Future<void> syncTimeZone() async {}
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initTestLocalization();
  });

  late StorageService storage;

  Future<void> pumpSettings(WidgetTester tester, {bool allowed = true, Map<String, Object> saved = const {}}) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({...saved});
      storage = StorageService(await SharedPreferences.getInstance());
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          storageServiceProvider.overrideWithValue(storage),
          notificationServiceProvider.overrideWithValue(_Notifications(allowed: allowed)),
        ],
        child: wrapWithLocalization(SettingsPage(onStartNewKhatmah: () {}, onShowTour: () {})),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('one short page: each kind of setting is a row that leads to its own', (tester) async {
    await pumpSettings(tester);
    expect(find.byType(Switch), findsNothing);
    for (final (row, inside) in [
      ('settings_reminders', 'Daily Reminder Notification'),
      ('settings_reading', 'Reading plan'),
      ('settings_backup', 'Save backup file'),
    ]) {
      expect(find.text(inside), findsNothing);
      await tester.tap(find.byKey(Key(row)));
      // The countdown there never settles.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(inside), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('blocked notifications show on the row, and how to fix them inside', (tester) async {
    await pumpSettings(tester, allowed: false);
    expect(find.text('Notifications are blocked'), findsOneWidget);
    await tester.tap(find.byKey(const Key('settings_reminders')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('reminder_health_warning')), findsOneWidget);
    expect(find.text('Fix'), findsOneWidget);
  });

  testWidgets('Al-Kahf on Fridays is off until wanted, and is kept', (tester) async {
    await pumpSettings(tester);
    expect(storage.isKahfOnFridays, isFalse);
    await tester.tap(find.byKey(const Key('settings_reading')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings_kahf')));
    await tester.pumpAndSettle();
    expect(storage.isKahfOnFridays, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    // The row says so.
    expect(find.textContaining('Al-Kahf on Fridays'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
