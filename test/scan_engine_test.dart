// The camera's page finder on Khatmah's own mushaf text, with real photos of
// printed mushafs.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:thirty_juz_in_7_days/features/mushaf/data/mushaf.dart';
import 'package:thirty_juz_in_7_days/features/scan/data/scan_engine.dart';
import 'package:thirty_juz_in_7_days/features/scan/engine/page_matcher.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const width = 1080, height = 1440;
  late Mushaf mushaf;
  late ScanEngine engine;

  setUpAll(() {
    mushaf = Mushaf.fromJson(jsonDecode(File(mushafAsset).readAsStringSync()) as Map<String, dynamic>);
    engine = ScanEngine(
      mushaf: mushaf,
      shapes: File('assets/scan/letter_shapes.bin').readAsBytesSync(),
      otherLayout: File('assets/scan/other_layout.bin').readAsBytesSync(),
    );
  });
  tearDownAll(() => engine.close());

  Future<Uint8List> photoOf(int page) async {
    final codec = await ui.instantiateImageCodec(File('test/fixtures/mushaf_page_$page.jpg').readAsBytesSync());
    return (await (await codec.getNextFrame()).image.toByteData())!.buffer.asUint8List();
  }

  test('the other Madani layout fits these words', () {
    final (lines, words) = readMushafLines(mushaf);
    expect(lines.map((l) => l.page).toSet(), hasLength(Mushaf.pageCount));
    expect(readOtherLayout(File('assets/scan/other_layout.bin').readAsBytesSync(), words), isNotEmpty);
  });

  for (final page in [396, 105]) {
    test('page $page of a printed mushaf is found', () async {
      final photo = await photoOf(page);
      final found = await engine.scan(photo, width, height);
      expect(found?.page, page);
      expect(found!.ayahIds, everyElement(isIn(mushaf.ayahsOn(page))));
    });
  }

  test('a page that is not there is not guessed', () async {
    final grey = Uint8List(4 * width * height)..fillRange(0, 4 * width * height, 0xB0);
    expect(await engine.scan(grey, width, height), isNull);
  });
}
