import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thirty_juz_in_7_days/core/constants/khatmah_plan.dart';
import 'package:thirty_juz_in_7_days/core/services/storage_service.dart';
import 'package:thirty_juz_in_7_days/features/challenge/domain/entities/day_portion.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/notifiers/challenge_providers.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/widgets/portion_actions.dart';
import 'package:thirty_juz_in_7_days/features/mushaf/data/mushaf.dart';
import 'package:thirty_juz_in_7_days/features/mushaf/presentation/mushaf_reader_page.dart';
import 'package:thirty_juz_in_7_days/features/scan/data/page_camera.dart';
import 'package:thirty_juz_in_7_days/features/scan/data/scan_engine.dart';
import 'package:thirty_juz_in_7_days/features/scan/domain/scanned_page.dart';
import 'package:thirty_juz_in_7_days/features/scan/presentation/scan_page.dart';
import 'test_helper.dart';

class _Camera extends PageCamera {
  @override
  Future<CameraPicture> open({required bool ask}) async =>
      const CameraPicture(texture: 1, aspect: 0.75, turns: 0, hasLight: false, hasFrames: true);
  @override
  Future<(Uint8List, int, int)> frame() async => (Uint8List(4), 1, 1);
  @override
  Future<File> take() async => throw UnimplementedError();
  @override
  Future<void> resume() async {}
  @override
  Future<void> close() async {}
}

/// Always sees [page].
class _Scanner implements PageScanner {
  int page = 0;

  ScannedPage get _found {
    const edge = [ScanPoint(0.2, 0.2), ScanPoint(0.8, 0.2)];
    const low = [ScanPoint(0.2, 0.8), ScanPoint(0.8, 0.8)];
    return ScannedPage(
      page: page,
      lines: const [ScannedLine(top: edge, middle: edge, bottom: low, words: [])],
    );
  }

  @override
  Future<Glimpse> look(Uint8List rgba, int width, int height) async => Glimpse(page: _found);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initTestLocalization();
  });

  testWidgets('a page outside the portion is asked about; one inside opens by itself', (tester) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final scanner = _Scanner()..page = 300;
    int? opened;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pageCameraProvider.overrideWithValue(_Camera()),
          pageScannerProvider.overrideWith((ref) async => scanner),
        ],
        child: wrapWithLocalization(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async => opened = await ScanPage.open(context, within: const PageRange(22, 41)),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    Future<void> wait([int steps = 12]) async {
      for (var i = 0; i < steps; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await wait();
    expect(find.text('Page 300 is not in your portion'), findsOneWidget);
    expect(find.text('Your portion is pages 22–41'), findsOneWidget);
    await wait();
    expect(find.byType(ScanPage), findsOneWidget, reason: 'waits for the reader');

    await tester.tap(find.byKey(const ValueKey('scan_again')));
    await wait();
    expect(find.byKey(const ValueKey('scan_outside')), findsNothing, reason: 'the same page is not brought up again');
    expect(find.text('Point at a page from 22 to 41'), findsOneWidget);

    scanner.page = 30;
    await wait(20);
    expect(opened, 30);
    expect(find.byType(ScanPage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('from Today: closing the camera comes back to Today, a page found opens the mushaf there', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final scanner = _Scanner();
    final day = DayPortion.forRange(dayNumber: 1, range: const PageRange(22, 41));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pageCameraProvider.overrideWithValue(_Camera()),
          pageScannerProvider.overrideWith((ref) async => scanner),
          storageServiceProvider.overrideWithValue(StorageService(await SharedPreferences.getInstance())),
          mushafProvider.overrideWith((ref) => Completer<Mushaf>().future),
        ],
        child: wrapWithLocalization(
          Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => PortionActions.markStop(context, ref, day, scan: true),
              child: const Text('scan'),
            ),
          ),
        ),
      ),
    );
    Future<void> wait(int steps) async {
      for (var i = 0; i < steps; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.pumpAndSettle();
    scanner.page = 300;
    await tester.tap(find.text('scan'));
    await wait(8);
    expect(find.byType(ScanPage), findsOneWidget);
    expect(find.byType(MushafReaderPage, skipOffstage: false), findsNothing);
    await tester.tap(find.byKey(const ValueKey('scan_close')));
    await wait(8);
    expect(find.byType(ScanPage), findsNothing);
    expect(find.byType(MushafReaderPage, skipOffstage: false), findsNothing);
    expect(find.text('scan'), findsOneWidget);

    scanner.page = 30;
    await tester.tap(find.text('scan'));
    await wait(20);
    expect(tester.widget<MushafReaderPage>(find.byType(MushafReaderPage)).page, 30);
    expect(tester.takeException(), isNull);
  });
}
