import 'dart:math' as math;
import 'dart:typed_data';

import 'letter_shapes.dart';
import 'line_strips.dart';

/// A printed line of Quran text: where it is in the mushaf, and its words.
class MushafLineText {
  const MushafLineText({required this.page, required this.line, required this.words, required this.ayahIds});

  final int page;

  /// 1..15
  final int line;
  final List<ShapeWord> words;

  /// The ayah of each word.
  final List<int> ayahIds;
}

/// A word of the mushaf, with its ayah.
typedef MushafWord = ({int ayahId, ShapeWord word});

MushafLineText mushafLine(int page, int line, List<MushafWord> words) => MushafLineText(
  page: page,
  line: line,
  words: [for (final w in words) w.word],
  ayahIds: [for (final w in words) w.ayahId],
);

/// The lines of the other Madani layout: [layout] says how many of the
/// mushaf's [words] each line holds, in order (see make_other_layout.py).
List<MushafLineText> readOtherLayout(Uint8List layout, List<MushafWord> words) {
  final data = ByteData.sublistView(layout);
  if (layout.length < 8 || String.fromCharCodes(layout.sublist(0, 3)) != 'ML2') return const [];
  final count = data.getUint32(4, Endian.little);
  final out = <MushafLineText>[];
  var page = 1, previous = 0, next = 0;
  for (var k = 0; k < count && 8 + 2 * k + 1 < layout.length; k++) {
    final line = layout[8 + 2 * k], n = layout[8 + 2 * k + 1];
    if (line < previous) page++;
    previous = line;
    if (next + n > words.length) return const [];
    out.add(mushafLine(page, line, words.sublist(next, next + n)));
    next += n;
  }
  // Only if it is for exactly these words.
  return next == words.length ? out : const [];
}

/// Where a photographed line was found, and where its words are on it.
class LineMatch {
  const LineMatch({required this.line, required this.score, required this.wordEdges, required this.ends});

  final MushafLineText line;

  /// 1 is a perfect likeness; a wrong line stays near 0.2.
  final double score;

  /// Each word's right and left side along the photographed line, 0 (its left end) to 1.
  final List<(double, double)> wordEdges;

  /// How far in the text starts and ends, from the left and from the right.
  /// Below zero: the photo cuts the line off there.
  final (double, double) ends;
}

class PageMatch {
  const PageMatch({
    required this.page,
    required this.score,
    required this.runnerUp,
    required this.lines,
    this.other = false,
  });

  final int page;

  /// The photo is of a print with the other line layout.
  final bool other;

  /// How much the page's lines look like the photo, added up, and the same for the next best page.
  final double score;
  final double runnerUp;

  /// By the photographed line's index; lines that are not Quran text are left out.
  final Map<int, LineMatch> lines;

  /// Clear enough to show. Anything less is a photo to take again, never a guess.
  bool get isSure => score >= 0.7 && score >= runnerUp * 1.8 && lines.length >= 3;
}

/// Every line of the mushaf, drawn small, to hold a photo's lines against.
/// [lines] are the app's own mushaf's; [other] the same pages in the other
/// Madani line layout, which breaks many lines a word or two elsewhere.
class PageMatcher {
  PageMatcher(this._shapes, List<MushafLineText> lines, {List<MushafLineText> other = const []})
    : _lines = [...lines, ...other],
      _mine = lines.length,
      _drawn = Float32List((lines.length + other.length) * _length),
      _small = Float32List(lines.length * _smallLength) {
    for (var i = 0; i < _lines.length; i++) {
      final line = _shapes.draw(_lines[i].words);
      final totals = inkTotals(line.ink, line.columns);
      compareForm(totals, line.columns, 0, 1, _size, _drawn, i * _length);
      if (i < _mine) compareForm(totals, line.columns, 0, 1, _smallSize, _small, i * _smallLength);
      ((i < _mine ? _byPage : _otherByPage)[_lines[i].page] ??= {})[_lines[i].line] = i;
    }
  }

  final LetterShapes _shapes;
  final List<MushafLineText> _lines;

  /// The first [_mine] of [_lines] are the app's own layout's.
  final int _mine;
  final _otherByPage = <int, Map<int, int>>{};
  final Float32List _drawn;

  /// Smaller still, for the first look through the whole mushaf: the app's own layout only, which
  /// shares most lines with the other.
  final Float32List _small;
  final _byPage = <int, Map<int, int>>{};

  static const _size = 64;
  static const _length = _size * bands;
  static const _smallSize = 32;
  static const _smallLength = _smallSize * bands;
  static const _rows = 15;

  /// One page in so many is held against a photo that should show a certain page.
  static const _others = 12;

  /// Likeness below this is chance.
  static const _chance = 0.1;

  static const _ends = [0.01, 0.055];

  /// A full line is about this many line spacings wide, in any print of these pages.
  static const _lineWidth = 9.0;

  /// How much better than the app's own layout the other must fit a page to be taken.
  static const _otherBetter = 1.2;

  /// [strips] are the photo's lines, top to bottom, as [straighten] gives
  /// them. A side that was [cutLeft] or [cutRight] may be missing words; how
  /// many follows from [width], the photographed lines' width in line spacings.
  /// [expect] looks only for the page that was just seen, next to a few dozen
  /// others to tell whether it stands out; much quicker than the whole mushaf.
  PageMatch? find(
    List<Float32List> strips, {
    bool cutLeft = false,
    bool cutRight = false,
    double width = _lineWidth,
    int? expect,
  }) {
    if (strips.length < 3) return null;
    final totals = [for (final s in strips) inkTotals(s, stripColumns)];
    final found = _candidates(totals, _windows(cutLeft, cutRight, _lineWidth / width, fine: false), expect);
    if (found.isEmpty) return null;
    // Each place also in the other layout: the photo's print may be either.
    final candidates = [
      ...found,
      for (final c in found)
        if (_otherByPage.containsKey(c.page)) _Place(c.page, c.shift, other: true),
    ];
    final forms = [
      for (final (l, r) in _windows(cutLeft, cutRight, _lineWidth / width, fine: true)) (l, r, _forms(totals, l, r)),
    ];
    final likely = [for (final c in candidates) (_endsOf(totals.length, c, forms), c)]
      ..sort((a, b) => b.$1.score.compareTo(a.$1.score));
    final judged = [for (final (ends, place) in likely.take(10)) (_judge(totals, place, ends), place)]
      ..sort((a, b) => b.$1.score.compareTo(a.$1.score));
    var best = judged.first;
    // The other layout only where it fits clearly better: on a photo that cuts lines off, both can look alike.
    if (best.$2.other) {
      final mine = judged.where((j) => j.$2.page == best.$2.page && !j.$2.other).firstOrNull;
      if (mine != null && best.$1.score < mine.$1.score * _otherBetter) best = mine;
    }
    final other = judged.where((j) => j.$2.page != best.$2.page).firstOrNull;
    if (expect != null && best.$2.page != expect) return null;
    return PageMatch(
      page: best.$2.page,
      score: best.$1.score,
      runnerUp: other?.$1.score ?? 0,
      lines: _place(totals, best.$2, best.$1),
      other: best.$2.other,
    );
  }

  /// The photo's lines if they start [l] and end [r] of the way in.
  static Float32List _forms(List<Float32List> totals, double l, double r) {
    final out = Float32List(totals.length * _length);
    for (var k = 0; k < totals.length; k++) {
      compareForm(totals[k], stripColumns, l, 1 - r, _size, out, k * _length);
    }
    return out;
  }

  /// Where the text may start and end, from the photographed lines' left and
  /// right. [full] is how wide a whole line is, as a share of what the photo shows.
  static List<(double, double)> _windows(bool cutLeft, bool cutRight, double full, {required bool fine}) {
    final seen = fine ? [for (var e = -0.04; e < 0.125; e += 0.02) e] : _ends;
    if (!cutLeft && !cutRight) {
      return [
        for (final l in seen)
          for (final r in seen) (l, r),
      ];
    }
    final out = <(double, double)>[];
    // Prints and angles differ a little.
    final widths = [for (var k = fine ? 0.88 : 0.91; k < 1.13; k += fine ? 0.03 : 0.09) full * k];
    for (final width in widths) {
      if (cutLeft != cutRight) {
        for (final e in fine ? const [-0.03, 0.0, 0.03, 0.06, 0.09] : _ends) {
          final far = 1 - width - e;
          out.add(cutLeft ? (far, e) : (e, far));
        }
      } else {
        // Anywhere along the line.
        final room = 1 - width, steps = (room.abs() / (width * (fine ? 0.02 : 0.035))).ceil();
        for (var i = 0; i <= steps; i++) {
          final l = steps == 0 ? 0.0 : room * i / steps;
          out.add((l, room - l));
        }
      }
    }
    return out;
  }

  /// The likeliest places: a page, and which of its lines the photo's first line is.
  List<_Place> _candidates(List<Float32List> totals, List<(double, double)> windows, int? expect) {
    final pages = _byPage.keys.reduce(math.max) + 1;
    final shifts = totals.length + _rows;
    final best = Float32List(pages * shifts);
    final looked = [
      for (var i = 0; i < _mine; i++)
        if (expect == null || _lines[i].page == expect || _lines[i].page % _others == 0) i,
    ];
    final likeness = Float32List(totals.length * _mine);
    final form = Float32List(_smallLength);
    final form4 = form.buffer.asFloat32x4List(), drawn4 = _small.buffer.asFloat32x4List();
    const quads = _smallLength ~/ 4;
    for (final (l, r) in windows) {
      for (var k = 0; k < totals.length; k++) {
        compareForm(totals[k], stripColumns, l, 1 - r, _smallSize, form, 0);
        for (final i in looked) {
          final at = i * quads;
          var s = Float32x4.zero();
          for (var j = 0; j < quads; j++) {
            s += form4[j] * drawn4[at + j];
          }
          likeness[k * _mine + i] = math.max(0, s.x + s.y + s.z + s.w - _chance);
        }
      }
      final sum = Float32List(pages * shifts);
      for (final i in looked) {
        final line = _lines[i];
        for (var k = 0; k < totals.length; k++) {
          sum[line.page * shifts + line.line - k + totals.length - 1] += likeness[k * _mine + i];
        }
      }
      for (var i = 0; i < sum.length; i++) {
        if (sum[i] > best[i]) best[i] = sum[i];
      }
    }
    final order = [
      for (var i = 0; i < best.length; i++)
        if (best[i] > 0) i,
    ]..sort((a, b) => best[b].compareTo(best[a]));
    return [for (final i in order.take(expect == null ? 24 : 8)) _Place(i ~/ shifts, i % shifts - totals.length + 1)];
  }

  /// The photo's lines at [place], each with its line of the mushaf.
  Iterable<(int, int)> _pairs(int lines, _Place place) sync* {
    final rows = _rowsAt(place);
    for (var k = 0; k < lines; k++) {
      if (rows[k + place.shift] case final i?) yield (k, i);
    }
  }

  /// Where the lines start and end in the photo if it shows this place, and how well that fits.
  _Ends _endsOf(int lines, _Place place, List<(double, double, Float32List)> forms) {
    final pairs = _pairs(lines, place).toList();
    final drawn4 = _drawn.buffer.asFloat32x4List();
    const quads = _length ~/ 4;
    var best = (score: -1.0, left: 0.0, right: 0.0);
    for (final (l, r, form) in forms) {
      final form4 = form.buffer.asFloat32x4List();
      var score = 0.0;
      for (final (k, i) in pairs) {
        var s = Float32x4.zero();
        for (var j = 0; j < quads; j++) {
          s += form4[k * quads + j] * drawn4[i * quads + j];
        }
        score += math.max(0, s.x + s.y + s.z + s.w - _chance);
      }
      if (score > best.score) best = (score: score, left: l, right: r);
    }
    return best;
  }

  /// Looks closer at a place, letting words sit a little left or right of where the font puts them.
  _Ends _judge(List<Float32List> totals, _Place place, _Ends ends) {
    var score = 0.0;
    for (final (k, i) in _pairs(totals.length, place)) {
      score += math.max(0, _Warp(totals[k], _draw(i).$1, ends.left, ends.right).score - _warpChance);
    }
    return (score: score, left: ends.left, right: ends.right);
  }

  /// Letting words move makes wrong lines look a little more alike too.
  static const _warpChance = 0.25;

  (Float32List, DrawnLine) _draw(int i) {
    final line = _shapes.draw(_lines[i].words);
    final form = Float32List(bands * _Warp.size);
    compareForm(inkTotals(line.ink, line.columns), line.columns, 0, 1, _Warp.size, form, 0);
    return (form, line);
  }

  /// Gives every photographed line its line of the page, in order. A surah's
  /// heading can take more or less room than in the text's own layout, so
  /// each line is looked for a step or two around its place.
  Map<int, LineMatch> _place(List<Float32List> totals, _Place place, _Ends ends) {
    const slack = 2;
    final rows = _rowsAt(place);
    final drawn = {for (final MapEntry(key: row, value: i) in rows.entries) row: _draw(i)};
    final n = totals.length;
    final warps = <(int, int), _Warp>{};
    for (var k = 0; k < n; k++) {
      for (var row = k + place.shift - slack; row <= k + place.shift + slack; row++) {
        if (drawn[row] case (final form, _)) warps[(k, row)] = _Warp(totals[k], form, ends.left, ends.right);
      }
    }
    // The best way to pair them, top to bottom; keeping in step counts for a little.
    final value = List.generate(n + 1, (_) => Float64List(_rows + 2));
    final move = List.generate(n + 1, (_) => Uint8List(_rows + 2));
    for (var k = 1; k <= n; k++) {
      for (var row = 1; row <= _rows; row++) {
        final warp = warps[(k - 1, row)];
        final pair =
            value[k - 1][row - 1] +
            (warp == null ? 0 : math.max(0, warp.score - _warpChance)) +
            (row == k - 1 + place.shift ? 0.02 : 0);
        final up = value[k - 1][row], left = value[k][row - 1];
        value[k][row] = math.max(pair, math.max(up, left));
        move[k][row] = pair >= up && pair >= left ? 0 : (up >= left ? 1 : 2);
      }
    }
    final out = <int, LineMatch>{};
    for (var k = n, row = _rows; k > 0 && row > 0;) {
      switch (move[k][row]) {
        case 0:
          if (warps[(k - 1, row)] case final warp?) {
            out[k - 1] = _closest(totals[k - 1], rows[row]!, drawn[row]!, (ends.left, ends.right), warp);
          }
          k--;
          row--;
        case 1:
          k--;
        default:
          row--;
      }
    }
    return out;
  }

  /// The page's line [row] (1..15) held against one more photographed line;
  /// null where the page has no Quran text. [ends] are those of a line near it.
  LineMatch? compare(Float32List strip, int page, int row, (double, double) ends, {bool other = false}) {
    final i = (other ? _otherByPage : _byPage)[page]?[row];
    if (i == null) return null;
    final totals = inkTotals(strip, stripColumns);
    final drawn = _draw(i);
    return _closest(totals, i, drawn, ends, _Warp(totals, drawn.$1, ends.$1, ends.$2));
  }

  /// The rows of a page that hold Quran text.
  Iterable<int> rowsOf(int page, {bool other = false}) => (other ? _otherByPage : _byPage)[page]?.keys ?? const [];

  Map<int, int> _rowsAt(_Place place) => (place.other ? _otherByPage : _byPage)[place.page]!;

  /// The line may start and end a little away from where the page as a whole
  /// does, as a page photographed at an angle narrows towards the top or the bottom.
  LineMatch _closest(Float32List totals, int i, (Float32List, DrawnLine) drawn, (double, double) ends, _Warp onPage) {
    var best = onPage, top = -9.0;
    var own = ends, used = ends;
    final form = Float32List(_length);
    for (var dl = -3; dl <= 3; dl++) {
      for (var dr = -3; dr <= 3; dr++) {
        final l = ends.$1 + dl * 0.025, r = ends.$2 + dr * 0.025;
        compareForm(totals, stripColumns, l, 1 - r, _size, form, 0);
        var s = -0.0125 * (dl.abs() + dr.abs());
        for (var j = 0; j < _length; j++) {
          s += form[j] * _drawn[i * _length + j];
        }
        if (s > top) {
          top = s;
          own = (l, r);
        }
      }
    }
    if (own != ends) {
      final closer = _Warp(totals, drawn.$1, own.$1, own.$2);
      if (closer.score > best.score) {
        best = closer;
        used = own;
      }
    }
    return LineMatch(
      line: _lines[i],
      score: best.score,
      wordEdges: [for (final (r, l) in drawn.$2.wordEdges) (best.inPhoto(r), best.inPhoto(l))],
      ends: used,
    );
  }
}

typedef _Ends = ({double score, double left, double right});

class _Place {
  const _Place(this.page, this.shift, {this.other = false});

  /// In the other line layout.
  final bool other;

  final int page;

  /// The page line of the photo's first line.
  final int shift;
}

/// Lays a photographed line over a drawn one, column by column, stretching
/// either where the print spaces its words differently.
class _Warp {
  _Warp(Float32List totals, Float32List drawn, this._left, this._right) {
    final photo = Float32List(bands * size);
    compareForm(totals, stripColumns, _left, 1 - _right, size, photo, 0);
    const width = 2 * _reach + 1;
    final value = Float32List(size * width);
    final from = Uint8List(size * width);
    var best = -1.0, end = 0;
    for (var i = 0; i < size; i++) {
      for (var o = 0; o < width; o++) {
        final j = i + o - _reach, at = i * width + o;
        if (j < 0 || j >= size) {
          value[at] = -9;
          continue;
        }
        var s = 0.0;
        for (var b = 0; b < bands; b++) {
          s += photo[b * size + i] * drawn[b * size + j];
        }
        // Along together; or the photo a column further; or the drawing.
        var v = i == 0 || j == 0 ? 0.0 : value[at - width];
        var step = 0;
        v += s;
        if (i >= 2 && j >= 1 && o + 1 < width) {
          final w = value[at - 2 * width + 1] + 1.5 * s - _cost;
          if (w > v) {
            v = w;
            step = 1;
          }
        }
        if (i >= 1 && j >= 2 && o >= 1) {
          final w = value[at - width - 1] + 1.5 * s - _cost;
          if (w > v) {
            v = w;
            step = 2;
          }
        }
        value[at] = v;
        from[at] = step;
        if ((i == size - 1 || j == size - 1) && v > best) {
          best = v;
          end = at;
        }
      }
    }
    score = best;
    var i = end ~/ width, j = i + end % width - _reach;
    _place.fillRange(0, size, -1);
    for (var k = j; k < size; k++) {
      _place[k] = (i + k - j).toDouble();
    }
    while (i >= 0 && j >= 0) {
      _place[j] = i.toDouble();
      final step = from[i * width + j - i + _reach];
      if (step == 2) _place[j - 1] = i - 0.5;
      i -= step == 1 ? 2 : 1;
      j -= step == 2 ? 2 : 1;
    }
    for (var k = j; k >= 0; k--) {
      _place[k] = (i + k - j).toDouble();
    }
  }

  static const size = 240;
  static const _reach = 16;
  static const _cost = 0.0015;

  final double _left;
  final double _right;
  final _place = Float32List(size);
  late final double score;

  /// A place on the drawn line (0 left, 1 right) as a place on the photographed one.
  double inPhoto(double x) {
    final c = (x * size - 0.5).clamp(0.0, size - 1.0), k = math.min(size - 2, c.floor());
    var i = _place[k] + (_place[k + 1] - _place[k]) * (c - k);
    if (x <= 0) i -= 0.5;
    if (x >= 1) i += 0.5;
    return _left + (1 - _right - _left) * (i + 0.5) / size;
  }
}
