import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../../mushaf/data/mushaf.dart';
import '../domain/scanned_page.dart';
import '../engine/letter_shapes.dart';
import '../engine/page_lines.dart';
import '../engine/page_matcher.dart' hide MushafWord;
import '../engine/page_matcher.dart' as engine show MushafWord;
import '../engine/page_regions.dart';
import '../engine/page_scanner.dart';

export '../engine/page_regions.dart' show PhotoRegion;

/// What the camera sees while the reader aims: the page, once it is certain,
/// and otherwise where something like a page seems to be.
class Glimpse {
  const Glimpse({this.page, this.outline});

  static const nothing = Glimpse();

  final ScannedPage? page;
  final PhotoRegion? outline;
}

/// Finds the mushaf page in a photo, on its own isolate so the screen never
/// stutters. It gets ready as soon as it is made, while the reader is still
/// aiming the camera.
abstract interface class PageScanner {
  /// Null when no page was recognised with certainty: it never guesses.
  /// [rgba] is the photo, [width] by [height] pixels. [near] is where the
  /// page was seen while aiming, to look first.
  Future<ScannedPage?> scan(Uint8List rgba, int width, int height, {PhotoRegion? near});

  /// A quicker look, at a small picture from the live camera.
  Future<Glimpse> look(Uint8List rgba, int width, int height);

  void close();
}

class ScanEngine implements PageScanner {
  /// [mushaf] is the text to look for, [shapes] the letter table and
  /// [otherLayout] the other Madani line layout, both made in Tafaaseer
  /// (its tool/scan), whose scanner this is.
  ScanEngine({required Mushaf mushaf, required Uint8List shapes, Uint8List? otherLayout}) {
    final port = ReceivePort();
    _port = port;
    port.listen((message) {
      switch (message) {
        case SendPort():
          _requests.complete(message);
        case (final int id, final Object? answer):
          _waiting.remove(id)?.complete(answer);
        // Anything else is an error the isolate stopped on.
        default:
          debugPrint('scan: the scanner stopped: $message');
          _fail();
      }
    });
    Isolate.spawn(_run, (port.sendPort, mushaf, shapes, otherLayout), onError: port.sendPort, debugName: 'scan').then((
      isolate,
    ) {
      _isolate = isolate;
      if (_closed) isolate.kill(priority: Isolate.immediate);
    }, onError: (_) => _fail());
  }

  late final ReceivePort _port;
  Isolate? _isolate;
  final _requests = Completer<SendPort?>();
  final _waiting = <int, Completer<Object?>>{};
  var _count = 0;
  var _closed = false;

  void _fail() {
    _closed = true;
    if (!_requests.isCompleted) _requests.complete(null);
    for (final w in _waiting.values) {
      w.complete(null);
    }
    _waiting.clear();
    _isolate?.kill(priority: Isolate.immediate);
    _port.close();
  }

  @override
  Future<ScannedPage?> scan(Uint8List rgba, int width, int height, {PhotoRegion? near}) async =>
      await _ask(rgba, width, height, near) as ScannedPage?;

  @override
  Future<Glimpse> look(Uint8List rgba, int width, int height) async =>
      await _ask(rgba, width, height, null, look: true) as Glimpse? ?? Glimpse.nothing;

  /// A page, or with [look] a [Glimpse].
  Future<Object?> _ask(Uint8List rgba, int width, int height, PhotoRegion? near, {bool look = false}) async {
    if (_closed) return null;
    final id = _count++;
    final answer = _waiting[id] = Completer<Object?>();
    final photo = TransferableTypedData.fromList([rgba]);
    (await _requests.future)?.send((id, photo, width, height, near, look));
    return answer.future;
  }

  @override
  void close() {
    if (!_closed) _fail();
  }

  static void _run((SendPort, Mushaf, Uint8List, Uint8List?) start) {
    final (out, mushaf, shapes, otherLayout) = start;
    final requests = ReceivePort();
    out.send(requests.sendPort);
    final (mine, words) = readMushafLines(mushaf);
    final matcher = PageMatcher(
      LetterShapes.parse(shapes),
      mine,
      other: otherLayout == null ? const [] : readOtherLayout(otherLayout, words),
    );
    // The page the last look or photo showed: likely still the one.
    int? seen;
    var sharp = false;
    requests.listen((message) {
      final (id, photo, width, height, near, look) =
          message as (int, TransferableTypedData, int, int, PhotoRegion?, bool);
      final pixels = photo.materialize().asUint8List();
      if (look) {
        // One try, to keep up with the reader's hand.
        var pages = const <PhotoRegion>[];
        final found = scanPhoto(
          matcher,
          pixels,
          width,
          height,
          parts: 1,
          quick: true,
          sharp: sharp,
          expect: seen,
          onPages: (p) => pages = p,
        );
        final page = found != null && found.isSure ? toScannedPage(found) : null;
        seen = page?.page ?? seen;
        // A page that stays unknown is looked at both ways in turn.
        if (page == null) sharp = !sharp;
        out.send((id, Glimpse(page: page, outline: pages.firstOrNull)));
        return;
      }
      final found = scanPhoto(matcher, pixels, width, height, near: near, expect: seen);
      final page = found != null && found.isSure ? toScannedPage(found) : null;
      out.send((id, page));
    });
  }
}

/// Every line of Quran text in the mushaf, and all its words in order.
(List<MushafLineText>, List<engine.MushafWord>) readMushafLines(Mushaf mushaf) {
  final lines = <MushafLineText>[], all = <engine.MushafWord>[];
  for (var n = 1; n <= Mushaf.pageCount; n++) {
    for (final (i, line) in mushaf.page(n).lines.indexed) {
      if (line.kind != MushafLineKind.ayah) continue;
      final words = [for (final w in line.words) (ayahId: w.ayah, word: (text: w.text, isEnd: w.isAyahEnd))];
      lines.add(mushafLine(n, i + 1, words));
      all.addAll(words);
    }
  }
  return (lines, all);
}

/// From half-size pixels of the part it was found in to shares of the photo.
ScannedPage toScannedPage(FoundPage found) {
  final FoundPage(:region, :width, :height) = found;
  List<ScanPoint> share(List<Point> line) => [
    for (final p in line)
      ScanPoint(region.left + p.x * 2 / width * region.width, region.top + p.y * 2 / height * region.height),
  ];
  return ScannedPage(
    page: found.match.page,
    lines: [
      for (final line in found.lines)
        ScannedLine(
          top: share(line.place.top),
          middle: share(line.place.middle),
          bottom: share(line.place.bottom),
          words: [
            for (final (i, (right, left)) in line.match.wordEdges.indexed)
              (ayahId: line.match.line.ayahIds[i], left: left, right: right),
          ],
        ),
    ],
  );
}
