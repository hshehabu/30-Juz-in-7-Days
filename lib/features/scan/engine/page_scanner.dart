import 'dart:math' as math;
import 'dart:typed_data';

import 'line_strips.dart';
import 'numbers.dart';
import 'page_lines.dart';
import 'page_matcher.dart';
import 'page_regions.dart';
import 'photo_planes.dart';

/// A line of the mushaf found in a photo.
class FoundLine {
  const FoundLine(this.place, this.match);

  /// In half-size pixels.
  final TextLine place;
  final LineMatch match;
}

class FoundPage {
  const FoundPage(this.match, this.lines, {this.region = PhotoRegion.whole, this.width = 0, this.height = 0});

  final PageMatch match;

  /// Top to bottom.
  final List<FoundLine> lines;

  /// The part of the photo it was found in, and that part's size in pixels when it was read.
  final PhotoRegion region;
  final int width;
  final int height;

  bool get isSure => match.isSure;
}

/// The largest a page is read at.
const _readingSide = 1080;

/// Lines this far apart, in pixels, are sharp enough for the letters. Larger
/// only takes longer, and much larger is more than the line finder looks for.
const _readingSpacing = 64;

/// How long the shorter side of [region] is best read at.
int _sideFor(Uint8List rgba, int width, int height, PhotoRegion region) {
  final (pixels, w, h) = smallCopy(rgba, width, height, region, shortSide: 360);
  final spacing = roughSpacing(PhotoPlanes.inkOf(pixels, w, h));
  return spacing == null ? _readingSide : math.min(_readingSide, (_readingSpacing / spacing).round());
}

/// Finds which mushaf page a photo shows, however small it is in the photo.
/// The whole photo is tried, and each part of it that looks like a page, from
/// [rgba]'s own sharper pixels. The first certain answer is taken; if there is
/// none, the last one is given, which is not. Each of the [parts] takes about
/// as long as the whole photo does. [near] is where a page was just seen, and
/// [expect] which one, to look there and for that first; neither is trusted.
/// [onPages] is told where the photo seems to have pages, unless the whole
/// photo already shows [expect]. A [quick] look does not try again
/// at full size; a [sharp] one reads at full size from the start.
FoundPage? scanPhoto(
  PageMatcher matcher,
  Uint8List rgba,
  int width,
  int height, {
  int parts = 2,
  PhotoRegion? near,
  int? expect,
  bool quick = false,
  bool sharp = false,
  void Function(List<PhotoRegion> pages)? onPages,
}) {
  FoundPage? scan(PhotoRegion region, {int? side}) {
    final (pixels, w, h) = cutOut(
      rgba,
      width,
      height,
      region,
      shortSide: side ?? (sharp ? _readingSide : _sideFor(rgba, width, height, region)),
      enlarge: identical(region, PhotoRegion.whole) ? 1 : 1.6,
    );
    return _scanPlanes(matcher, PhotoPlanes.of(pixels, w, h), region, w, h, expect: expect);
  }

  // The lines may go on in the photo, beyond the part that was read.
  FoundPage whole(FoundPage found) {
    final wider = quick ? null : _withWholeLines(found);
    final full = wider == null ? null : scan(wider);
    return full != null && full.isSure && full.match.page == found.match.page ? full : found;
  }

  FoundPage? last;
  if (near != null) {
    // The hand moves a little between seeing the page and the photo.
    final found = scan(near.width < 0.85 ? near.grown(0.1) : PhotoRegion.whole);
    if (found != null && found.isSure) return whole(found);
    last = found;
  }
  final side = sharp ? _readingSide : _sideFor(rgba, width, height, PhotoRegion.whole);
  final (pixels, w, h) = cutOut(rgba, width, height, PhotoRegion.whole, shortSide: side);
  final planes = PhotoPlanes.of(pixels, w, h);
  var triedWhole = near != null && near.width >= 0.85;
  if (expect != null && !triedWhole) {
    triedWhole = true;
    final found = _scanPlanes(matcher, planes, PhotoRegion.whole, w, h, expect: expect);
    if (found != null && found.isSure) return found;
    last = found ?? last;
  }
  final pages = findPages(planes.ink2).take(parts).toList();
  onPages?.call(pages);
  // A page that fills the photo is read as it is; a small one is better read up close.
  final small = pages.isNotEmpty && pages.first.width < 0.7;
  for (final region in [if (!small) null, ...pages, if (small) null]) {
    if (region == null && triedWhole) continue;
    final found = region == null ? _scanPlanes(matcher, planes, PhotoRegion.whole, w, h) : scan(region);
    if (found != null && found.isSure) return region == null ? found : whole(found);
    last = found ?? last;
  }
  // The lines may be closer together than they seemed.
  if (!quick) {
    for (final region in [if (side < _readingSide * 0.9) PhotoRegion.whole, ...pages.take(1)]) {
      final found = scan(region, side: _readingSide);
      if (found != null && found.isSure) return whole(found);
    }
  }
  return last;
}

/// The part [found] was read in, as wide as its lines are; null if it already
/// is, or as wide as the photo lets it be.
PhotoRegion? _withWholeLines(FoundPage found) {
  final region = found.region, ends = [for (final line in found.lines) line.match.ends];
  double hidden(Iterable<double> ends) => math.max(0, -median(ends.toList())) * region.width;
  // A little more on both sides, for the page's frame.
  final room = region.width * 0.08;
  final l = hidden(ends.map((e) => e.$1)), r = hidden(ends.map((e) => e.$2));
  final left = l > room ? math.max(0.0, region.left - l - room) : region.left;
  final right = region.left + region.width;
  final end = r > room ? math.min(1.0, right + r + room) : right;
  final wider = PhotoRegion(left, region.top, end - left, region.height);
  return wider.width > region.width * 1.08 ? wider : null;
}

/// The page in one part of a photo, and every line of it.
FoundPage? _scanPlanes(
  PageMatcher matcher,
  PhotoPlanes photo,
  PhotoRegion region,
  int width,
  int height, {
  int? expect,
}) {
  final seen = findLines(photo);
  if (seen == null) return null;
  final strips = [for (final line in seen.lines) straighten(photo, line)];
  PageMatch? find(int? expect) =>
      matcher.find(strips, cutLeft: seen.cutLeft, cutRight: seen.cutRight, width: seen.width, expect: expect);
  var page = expect == null ? null : find(expect);
  if (page == null || !page.isSure) page = find(null);
  if (page == null) return null;
  final found = {
    for (final MapEntry(key: k, value: match) in page.lines.entries) match.line.line: FoundLine(seen.lines[k], match),
  };
  if (page.isSure) _complete(found, page, matcher, photo, seen);
  final rows = found.keys.toList()..sort();
  final lines = [for (final row in rows) found[row]!];
  return FoundPage(page, lines, region: region, width: width, height: height);
}

/// A line exactly where the page should have one may be this faint, not fainter.
const _plausible = 0.15;

/// Now that the page is known, so is what should be on every line: looks for
/// each missing or doubtful one next to the lines already found. First from
/// lines that are certain, then from those that are only likely.
void _complete(Map<int, FoundLine> found, PageMatch page, PageMatcher matcher, PhotoPlanes photo, PageLines seen) {
  final rows = matcher.rowsOf(page.page, other: page.other).toList()..sort();
  final inPlace = <int>{};
  double score(int row) => found[row]?.match.score ?? 0;
  double height(int row) => median([for (final p in found[row]!.place.middle) p.y]);
  void tryAt(int row, int beside, TextLine guess) {
    final ends = found[beside]!.match.ends;
    // The ink nearby can be the page's frame, so the guess itself is tried too, and just around it.
    final places = [
      seen.settle(guess),
      for (final d in const [-0.3, -0.15, 0.0, 0.15, 0.3]) seen.inPhoto(guess) ? guess.lowered(d * seen.spacing) : null,
    ];
    for (final place in places.nonNulls) {
      final match = matcher.compare(straighten(photo, place), page.page, row, ends, other: page.other);
      if (match == null || match.score < math.max(_plausible, score(row))) continue;
      found[row] = FoundLine(place, match);
      inPlace.add(row);
    }
  }

  for (final sure in const [0.45, 0.3]) {
    bool good(int row) => score(row) >= sure || inPlace.contains(row);
    for (final order in [rows, rows.reversed.toList()]) {
      for (final row in order) {
        if (score(row) >= 0.45 || inPlace.contains(row)) continue;
        // Not where a line can be, given its neighbour: it slipped onto something else.
        for (final beside in [row - 1, row + 1]) {
          if (!good(beside) || found[row] == null) continue;
          final gap = (height(row) - height(beside)) * (row - beside) / seen.spacing;
          if (gap < 0.6 || gap > 1.45) found.remove(row);
        }
        if (good(row - 1) && good(row + 1)) tryAt(row, row - 1, found[row - 1]!.place.between(found[row + 1]!.place));
        if (good(row - 1) && good(row - 2)) tryAt(row, row - 1, found[row - 1]!.place.next(found[row - 2]!.place));
        if (good(row + 1) && good(row + 2)) tryAt(row, row + 1, found[row + 1]!.place.next(found[row + 2]!.place));
      }
    }
  }
  // A weak line at either end that nothing placed there is more likely the page's frame.
  for (final order in [rows, rows.reversed.toList()]) {
    for (final row in order) {
      if (inPlace.contains(row) || score(row) >= 0.3) break;
      found.remove(row);
    }
  }
}
