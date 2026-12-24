import 'dart:math' as math;
import 'dart:typed_data';

import 'numbers.dart';
import 'photo_planes.dart';
import 'plane.dart';

typedef Point = math.Point<double>;

/// One line of text in the photo, curved as the paper is: [middle] runs from
/// its left end to its right end, [top] and [bottom] follow it above and below.
/// In half-size pixels.
class TextLine {
  const TextLine(this.top, this.middle, this.bottom);

  static const samples = 60;

  final List<Point> top;
  final List<Point> middle;
  final List<Point> bottom;

  /// The line that would come after [this] if the page went on as it did from [before] to here.
  TextLine next(TextLine before) {
    List<Point> on(List<Point> a, List<Point> b) => [for (var i = 0; i < samples; i++) a[i] * 2 - b[i]];
    return TextLine(on(top, before.top), on(middle, before.middle), on(bottom, before.bottom));
  }

  TextLine lowered(double by) {
    List<Point> down(List<Point> a) => [for (final p in a) Point(p.x, p.y + by)];
    return TextLine(down(top), down(middle), down(bottom));
  }

  /// The line halfway between two.
  TextLine between(TextLine other) {
    List<Point> mid(List<Point> a, List<Point> b) => [for (var i = 0; i < samples; i++) (a[i] + b[i]) * 0.5];
    return TextLine(mid(top, other.top), mid(middle, other.middle), mid(bottom, other.bottom));
  }
}

class PageLines {
  const PageLines({
    required this.lines,
    required this.spacing,
    required this.cutLeft,
    required this.cutRight,
    required this.settle,
    required this.inPhoto,
  });

  /// Top to bottom. May include a line too many at either end.
  final List<TextLine> lines;

  /// From one line to the next, in half-size pixels.
  final double spacing;

  /// How wide the lines are, in line spacings.
  double get width => median([for (final l in lines) l.middle.last.x - l.middle.first.x]) / spacing;

  /// No frame was seen on that side: the photo may have cut the lines off.
  final bool cutLeft;
  final bool cutRight;

  /// Moves a guessed line onto the ink nearest to it; null if it is outside the photo.
  final TextLine? Function(TextLine guess) settle;

  /// Whether most of a line is inside the photo.
  final bool Function(TextLine line) inPhoto;
}

/// Finds the page's lines. Everything on a page bends together, so after the
/// visible strokes are traced, one smooth shape is fitted to all the lines;
/// that also places lines that were too faint to trace.
PageLines? findLines(PhotoPlanes photo) => _LineFinder(photo).run();

/// About how far apart the lines of text are in a photo, as a share of its
/// shorter side: the first strong vertical rhythm. [ink] can be a small copy.
/// Null where there is no rhythm.
double? roughSpacing(Plane ink) {
  final w = ink.width, h = ink.height, strip = math.max(6, w ~/ 24);
  const least = 8;
  final most = h ~/ 2.2;
  final total = Float64List(most + 1);
  for (var c = (w * 0.15).toInt(); c + strip < w * 0.85; c += strip) {
    final p = Float64List(h);
    for (var y = 0; y < h; y++) {
      for (var x = c; x < c + strip; x++) {
        p[y] += ink.values[y * w + x];
      }
    }
    final mean = p.fold(0.0, (a, b) => a + b) / h;
    for (var y = 0; y < h; y++) {
      p[y] -= mean;
    }
    double at(int k) {
      var s = 0.0;
      for (var y = 0; y + k < h; y++) {
        s += p[y] * p[y + k];
      }
      return s / (h - k);
    }

    final own = at(0);
    if (own < 1e-6) continue;
    for (var k = 1; k <= most; k++) {
      total[k] += at(k) / own;
    }
  }
  final peaks = [
    for (var k = least; k < most; k++)
      if (total[k] > 0 && total[k] >= total[k - 1] && total[k] > total[k + 1]) k,
  ];
  if (peaks.isEmpty) return null;
  // How far each stands out from the dips beside it: a page's frame lifts and
  // lowers whole stretches, which says nothing about lines.
  double dip(int from, int to) {
    var low = double.infinity;
    for (var k = math.max(1, from); k <= math.min(most, to); k++) {
      low = math.min(low, total[k]);
    }
    return low;
  }

  final stands = [for (final k in peaks) total[k] - math.max(dip((k * 0.55).round(), k), dip(k, (k * 1.45).round()))];
  final top = stands.reduce(math.max);
  return peaks[stands.indexWhere((v) => v >= top * 0.5)] / math.min(w, h);
}

class _Fit {
  const _Fit(this.shape, this.rows, this.center);

  final List<double> shape;

  /// The numbers of the lines that were seen, in order.
  final List<int> rows;
  final double center;
}

class _Side {
  const _Side(this.slope, this.at, {this.cut = false});

  final double slope;
  final double at;
  final bool cut;

  double operator [](num row) => slope * row + at;
}

class _LineFinder {
  _LineFinder(this.photo) : ink = photo.ink2, w = photo.ink2.width, h = photo.ink2.height;

  final PhotoPlanes photo;
  final Plane ink;
  final int w;
  final int h;
  late final double sp;

  /// Ink at a line's height minus the ink around it, column after column.
  late final Float32List _band;

  /// How strongly a line of text stands out in [_band].
  late final double _typical;

  static const _terms = 9;

  /// Fewer lines than this are not looked at.
  static const _fewest = 3;

  /// Taken in beyond the text's sides: a slanted frame can hide a word's edge.
  static const _margin = 0.4;

  PageLines? run() {
    if (w < 80 || h < 80) return null;
    // The frame and other solid areas are far denser than text.
    final dense = ink.blurred(4.5);
    final text = Plane(w, h);
    final solid = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = y * w + x;
        if (dense.values[i] <= 0.43) continue;
        for (var yy = math.max(0, y - 1); yy <= math.min(h - 1, y + 1); yy++) {
          solid.fillRange(yy * w + math.max(0, x - 1), yy * w + math.min(w, x + 2), 1);
        }
      }
    }
    for (var i = 0; i < text.values.length; i++) {
      if (solid[i] == 0) text.values[i] = ink.values[i];
    }
    sp = _spacing(text);
    final traces = _trace(text, solid);
    if (traces.length < _fewest) return null;

    ({double score, _Fit fit, _Side left, _Side right})? best;
    for (final start in [w * 0.5, w * 0.35, w * 0.65]) {
      var fit = _fit(traces, start, start - w * 0.2, start + w * 0.2);
      if (fit == null) continue;
      var (left, right) = _sides(fit);
      for (var i = 0; i < 2; i++) {
        final l = math.max(0.0, fit!.rows.map((r) => left[r]).reduce(math.min));
        final r = math.min(w.toDouble(), fit.rows.map((r) => right[r]).reduce(math.max));
        if (r - l < w * 0.3) break;
        final next = _fit(traces, (l + r) / 2, l, r);
        if (next == null) break;
        fit = next;
        (left, right) = _sides(fit);
      }
      final widths = [for (final r in fit!.rows) math.min(w.toDouble(), right[r]) - math.max(0.0, left[r])];
      final wide = widths.reduce((a, b) => a + b) / widths.length;
      final score = wide - (fit.center - w / 2).abs() * 0.6;
      if (wide > w * 0.3 && (best == null || score > best.score)) {
        best = (score: score, fit: fit, left: left, right: right);
      }
      // The page fills the photo: starting elsewhere would find the same one.
      if (wide > w * 0.7) break;
    }
    if (best == null) return null;
    final (:fit, :left, :right, score: _) = best;

    final settled = _settle(fit, left, right);
    final lines = <TextLine>[];
    for (var row = fit.rows.first - 2; row <= fit.rows.last + 2; row++) {
      final l = left[row] > 1 ? math.max(0.0, left[row] - sp * _margin) : 0.0;
      final r = right[row] < w - 1 ? math.min(w.toDouble(), right[row] + sp * _margin) : w.toDouble();
      if (r - l < w * 0.2) continue;
      final moves = settled[row]!;
      final l0 = math.max(0.0, left[row]), r0 = math.min(w.toDouble(), right[row]);
      double move(double x) {
        final f = ((x - l0) / (r0 - l0)).clamp(0.0, 1.0) * (_knots - 1), k = math.min(_knots - 2, f.floor());
        return moves[k] + (moves[k + 1] - moves[k]) * (f - k);
      }

      List<Point> at(double d) => [
        for (var i = 0; i < TextLine.samples; i++)
          () {
            final x = l + (r - l) * i / (TextLine.samples - 1);
            return Point(x, _y(fit.shape, fit.center, x, row + d + move(x)));
          }(),
      ];
      final line = TextLine(at(-0.62), at(0), at(0.62));
      if (_inPhoto(line)) lines.add(line);
    }
    return PageLines(
      lines: lines,
      spacing: sp,
      cutLeft: left.cut,
      cutRight: right.cut,
      settle: _settleGuess,
      inPhoto: _inPhoto,
    );
  }

  /// The page's shape puts every line about right; its own ink says exactly
  /// where it is. Under a surah's heading lines can sit half a line off, and
  /// paper near the spine bends more sharply than the shape allows.
  ///
  /// Works outwards from the middle of the page, each line expecting to move
  /// about as far as the one before it, so no line can slip onto its
  /// neighbour. Gives each row's moves in line spacings, at [_knots] places.
  Map<int, List<double>> _settle(_Fit fit, _Side left, _Side right) {
    final first = fit.rows.first - 2, last = fit.rows.last + 2, middle = fit.rows[fit.rows.length ~/ 2];
    final out = <int, List<double>>{};
    for (final step in const [1, -1]) {
      var near = out[middle] ?? List.filled(_knots, 0.0);
      for (var row = middle; row >= first && row <= last; row += step) {
        near = out[row] ??= _settleRow(fit, row, math.max(0, left[row]), math.min(w.toDouble(), right[row]), near);
      }
    }
    return out;
  }

  static const _knots = 9;

  List<double> _settleRow(_Fit fit, int row, double l, double r, List<double> near) => _settleAlong((f, move) {
    final x = l + (r - l) * f;
    return (x, _y(fit.shape, fit.center, x, row + move));
  }, near);

  bool _inPhoto(TextLine line) =>
      line.middle.where((p) => p.y > sp * 0.25 && p.y < h - sp * 0.25).length > 0.6 * TextLine.samples;

  TextLine? _settleGuess(TextLine guess) {
    if (!_inPhoto(guess)) return null;
    const last = TextLine.samples - 1;
    final moves = _settleAlong((f, move) {
      final i = math.min(last - 1, (f * last).floor()), t = f * last - i;
      final p = guess.middle[i] * (1 - t) + guess.middle[i + 1] * t;
      return (p.x, p.y + move * sp);
    }, List.filled(_knots, 0.0));
    List<Point> moved(List<Point> line) => [
      for (var i = 0; i < line.length; i++)
        () {
          final f = i / last * (_knots - 1), k = math.min(_knots - 2, f.floor());
          return Point(line[i].x, line[i].y + (moves[k] + (moves[k + 1] - moves[k]) * (f - k)) * sp);
        }(),
    ];
    return TextLine(moved(guess.top), moved(guess.middle), moved(guess.bottom));
  }

  /// How far each of [_knots] places along a line has to move to sit on the
  /// ink, about as far as [near]. [at] gives the pixel at a share of the line
  /// once moved by so many line spacings.
  List<double> _settleAlong((double, double) Function(double f, double move) at, List<double> near) {
    const reach = 16, unit = 0.05, inner = 12;
    var value = Float64List(2 * reach + 1);
    final from = List.generate(_knots, (_) => Uint8List(2 * reach + 1));
    for (var k = 0; k < _knots; k++) {
      final next = Float64List(2 * reach + 1);
      for (var o = 0; o <= 2 * reach; o++) {
        var s = 0.0;
        for (var i = 0; i < inner; i++) {
          final (px, py) = at(((k + (i + 0.5) / inner - 0.5) / (_knots - 1)).clamp(0.0, 1.0), (o - reach) * unit);
          final x = px.toInt(), y = py.round();
          if (x >= 0 && x < w && y >= 0 && y < h) s += _band[x * h + y];
        }
        final move = o - reach - near[k] / unit;
        var before = 0.0;
        if (k > 0) {
          before = -1e9;
          for (var q = math.max(0, o - 3); q <= math.min(2 * reach, o + 3); q++) {
            final v = value[q] - 0.04 * (q - o) * (q - o);
            if (v > before) {
              before = v;
              from[k][o] = q;
            }
          }
        }
        // A frame's dark edge pulls no harder than a line of text does.
        next[o] = before + math.min(1, s / inner / _typical) - 0.008 * move * move;
      }
      value = next;
    }
    var o = 0;
    for (var q = 0; q <= 2 * reach; q++) {
      if (value[q] > value[o]) o = q;
    }
    final moves = List.filled(_knots, 0.0);
    for (var k = _knots - 1; k >= 0; k--) {
      moves[k] = (o - reach) * unit;
      o = from[k][o];
    }
    return moves;
  }

  /// The distance between lines: the strongest vertical rhythm, over many strips.
  double _spacing(Plane text) {
    const strip = 22, lags = 72;
    final total = List.filled(lags, 0.0);
    for (var c = (w * 0.2).toInt(); c < w * 0.8; c += 15) {
      final p = Float64List(h);
      for (var y = 0; y < h; y++) {
        var s = 0.0;
        for (var x = c; x < math.min(w, c + strip); x++) {
          s += text.values[y * w + x];
        }
        p[y] = s;
      }
      final fine = _runningMean(p, 2), wide = _runningMean(fine, 20);
      for (var y = 0; y < h; y++) {
        fine[y] -= wide[y];
      }
      final f = [
        for (var k = 0; k < lags; k++)
          () {
            var s = 0.0;
            for (var y = 0; y + k < h; y++) {
              s += fine[y] * fine[y + k];
            }
            return s;
          }(),
      ];
      for (var k = 0; k < lags; k++) {
        total[k] += f[k] / (f[0] + 1e-6);
      }
    }
    const lo = 16, hi = 64;
    int peak(int a, int b) {
      var k = a;
      for (var i = a; i < b; i++) {
        if (total[i] > total[k]) k = i;
      }
      return k;
    }

    var k = peak(lo, hi);
    // Not twice the true distance.
    final j = (k / 2).round();
    if (j >= lo) {
      final q = peak(math.max(lo, j - 2), j + 3);
      if (total[q] > 0.75 * total[k]) k = q;
    }
    final a = total[k - 1], b = total[k], c = total[k + 1], d = a - 2 * b + c;
    return k + (d.abs() < 1e-9 ? 0.0 : (0.5 * (a - c) / d).clamp(-0.5, 0.5));
  }

  static Float64List _runningMean(Float64List v, int r) {
    final out = Float64List(v.length);
    var s = 0.0;
    for (var i = 0; i < math.min(r, v.length); i++) {
      s += v[i];
    }
    for (var i = 0; i < v.length; i++) {
      if (i + r < v.length) s += v[i + r];
      if (i - r - 1 >= 0) s -= v[i - r - 1];
      out[i] = s / (2 * r + 1);
    }
    return out;
  }

  /// Follows every line of text from left to right, at a few columns.
  List<List<Point>> _trace(Plane text, Uint8List solid) {
    const step = 6;
    final s = sp * 0.2, r = (s * 2.3 * 2.5).ceil();
    final kernel = Float32List(2 * r + 1);
    var weight = 0.0;
    for (var i = -r; i <= r; i++) {
      kernel[i + r] = math.exp(-i * i / (2 * s * s)) / s - math.exp(-i * i / (2 * 5.29 * s * s)) / (2.3 * s);
      weight += kernel[i + r].abs();
    }
    final turned = text.turned; // a column is now a run of h values
    final band = _band = Float32List(w * h);
    for (var x = 0; x < w; x++) {
      final from = x * h;
      for (var k = -r; k <= r; k++) {
        final f = kernel[k + r] / weight;
        final y0 = math.max(0, -k), y1 = math.min(h, h - k);
        for (var y = y0; y < y1; y++) {
          band[from + y] += f * turned.values[from + y + k];
        }
      }
    }
    final reach = (sp * 2.4).round(), sigma = sp * 0.825;
    const every = 3;
    final columns = [for (var x = step ~/ 2; x < w; x += step) x];
    final slopes = [for (var a = -25; a <= 25; a += 5) math.tan(a * math.pi / 180)];
    final peaks = <List<({double y, double slope})>>[];
    final strengths = <double>[];
    final sum = Float32List(h), best = Float32List(h), angle = Float32List(h);
    var along = 0.0;
    for (var u = -reach; u <= reach; u += every) {
      along += math.exp(-u * u / (2 * sigma * sigma));
    }
    for (final c in columns) {
      best.fillRange(0, h, -9);
      for (final slope in slopes) {
        sum.fillRange(0, h, 0);
        for (var u = -reach; u <= reach; u += every) {
          final x = c + u;
          if (x < 0 || x >= w) continue;
          final f = math.exp(-u * u / (2 * sigma * sigma)) / along;
          final dy = (u * slope).round(), from = x * h + dy;
          final y0 = math.max(0, -dy), y1 = math.min(h, h - dy);
          for (var y = y0; y < y1; y++) {
            sum[y] += f * band[from + y];
          }
        }
        for (var y = 0; y < h; y++) {
          if (sum[y] > best[y]) {
            best[y] = sum[y];
            angle[y] = slope;
          }
        }
      }
      final sorted = Float32List.fromList(best)..sort();
      final floor = math.max(0.02, 0.38 * sorted[(h * 0.97).toInt()]);
      final near = (sp * 0.35).toInt();
      final found = <({double y, double slope})>[];
      for (var y = 2; y < h - 2; y++) {
        final v = best[y];
        if (v <= floor || solid[y * w + c] != 0) continue;
        var top = true;
        for (var k = math.max(0, y - near); k <= math.min(h - 1, y + near) && top; k++) {
          if (best[k] > v || (best[k] == v && k < y)) top = false;
        }
        if (top) {
          found.add((y: y.toDouble(), slope: angle[y]));
          strengths.add(v);
        }
      }
      peaks.add(found);
    }

    _typical = math.max(1e-3, median(strengths));
    final done = <List<({int i, double y, double slope})>>[];
    var live = <List<({int i, double y, double slope})>>[];
    for (var i = 0; i < columns.length; i++) {
      final used = <int>{};
      final next = <List<({int i, double y, double slope})>>[];
      for (final chain in live) {
        final last = chain.last;
        final expected = last.y + last.slope * step * (i - last.i);
        var pick = -1;
        var off = sp * 0.22;
        for (var k = 0; k < peaks[i].length; k++) {
          final d = (peaks[i][k].y - expected).abs();
          if (d < off && !used.contains(k)) {
            off = d;
            pick = k;
          }
        }
        if (pick >= 0) {
          used.add(pick);
          chain.add((i: i, y: peaks[i][pick].y, slope: peaks[i][pick].slope));
          next.add(chain);
        } else if (i - last.i <= 5) {
          next.add(chain);
        } else {
          done.add(chain);
        }
      }
      for (var k = 0; k < peaks[i].length; k++) {
        if (!used.contains(k)) next.add([(i: i, y: peaks[i][k].y, slope: peaks[i][k].slope)]);
      }
      live = next;
    }
    return [
      for (final chain in [...done, ...live])
        if (chain.length >= 6) [for (final p in chain) Point(columns[p.i].toDouble(), p.y)],
    ];
  }

  void _features(double x, double row, double center, List<double> f) {
    final u = (x - center) / (w / 2);
    f[0] = 1;
    f[1] = u;
    f[2] = u * u;
    f[3] = u * u * u;
    f[4] = row;
    f[5] = row * u;
    f[6] = row * u * u;
    f[7] = row * row;
    f[8] = row * row * u;
  }

  double _y(List<double> p, double center, double x, double row) {
    final u = (x - center) / (w / 2);
    return p[0] + u * (p[1] + u * (p[2] + u * p[3])) + row * (p[4] + u * (p[5] + u * p[6]) + row * (p[7] + u * p[8]));
  }

  /// Numbers the traced lines, then fits the page's shape to all of them, ignoring strays.
  _Fit? _fit(List<List<Point>> traces, double center, double l, double r) {
    var lines = [
      for (final t in traces)
        if ([
              for (final p in t)
                if (p.x > l && p.x < r) p,
            ]
            case final cut when cut.length >= 5)
          cut,
    ];
    if (lines.length < _fewest) return null;
    final long = lines.reduce((a, b) => b.length > a.length ? b : a);
    final curve = fitCurve(long, math.min(3, 1 + long.length ~/ 8));
    final lo = long.first.x, hi = long.last.x;
    final placed = [
      for (final t in lines) (line: t, off: median([for (final p in t) p.y - curve(p.x.clamp(lo, hi))])),
    ]..sort((a, b) => a.off.compareTo(b.off));
    lines = [for (final p in placed) p.line];
    final off = [for (final p in placed) p.off];
    var zero = 0;
    for (var k = 0; k < off.length; k++) {
      if (off[k].abs() < off[zero].abs()) zero = k;
    }
    final rows = List.filled(lines.length, 0);
    for (var k = zero + 1; k < rows.length; k++) {
      rows[k] = rows[k - 1] + ((off[k] - off[k - 1]) / sp).round();
    }
    for (var k = zero - 1; k >= 0; k--) {
      rows[k] = rows[k + 1] - ((off[k + 1] - off[k]) / sp).round();
    }
    final points = [for (final t in lines) ...t];
    final owner = [for (var k = 0; k < lines.length; k++) ...List.filled(lines[k].length, k)];
    final ridge = [
      for (final v in const [0, 0, .02, .3, 0, .05, 1, 2, 8]) v * points.length * 0.02 + 1e-9,
    ];
    double miss(List<double> p, List<Point> t, int row) =>
        median([for (final q in t) (q.y - _y(p, center, q.x, row.toDouble())).abs()]);
    List<double>? p;
    for (var round = 0; round < 8; round++) {
      final old = p;
      p = leastSquares(
        _terms,
        points.length,
        (i, f) => _features(points[i].x, rows[owner[i]].toDouble(), center, f),
        (i) => points[i].y,
        weight: old == null
            ? null
            : (i) {
                final e = (points[i].y - _y(old, center, points[i].x, rows[owner[i]].toDouble())) / (sp * 0.1);
                return 1 / (1 + e * e);
              },
        ridge: ridge,
      );
      for (var k = 0; k < lines.length; k++) {
        final here = miss(p, lines[k], rows[k]);
        if (miss(p, lines[k], rows[k] - 1) < here) {
          rows[k]--;
        } else if (miss(p, lines[k], rows[k] + 1) < here) {
          rows[k]++;
        }
      }
    }
    final seen = {
      for (var k = 0; k < lines.length; k++)
        if (miss(p!, lines[k], rows[k]) < sp * 0.2) rows[k],
    }.toList()..sort();
    return seen.length < _fewest ? null : _Fit(p!, seen, center);
  }

  static const _columnStep = 1.5;

  /// [plane] along each of [rows], at a few heights [around] them: one value every [_columnStep].
  List<Float32List> _along(Plane plane, _Fit fit, Iterable<double> rows, List<double> around, int smooth) {
    final n = (w / _columnStep).ceil();
    return [
      for (final row in rows)
        () {
          final v = Float64List(n);
          for (final d in around) {
            for (var i = 0; i < n; i++) {
              final y = _y(fit.shape, fit.center, i * _columnStep, row + d);
              if (y > 0 && y < h - 1) v[i] += plane.values[y.toInt() * w + (i * _columnStep).toInt()] / around.length;
            }
          }
          return Float32List.fromList(_runningMean(v, smooth));
        }(),
    ];
  }

  /// The text's left and right sides: from the middle outwards until the
  /// frame starts, or in a page without one, until the words end.
  (_Side, _Side) _sides(_Fit fit) {
    // Between the lines text is nearly empty but a frame is not.
    final gaps = [for (var r = fit.rows.first + 0.5; r < fit.rows.last; r++) r];
    const thin = [-.16, -.08, 0.0, .08, .16];
    final smooth = math.max(1, (sp * 0.15).toInt());
    final inks = _along(ink, fit, gaps, thin, smooth), patterns = _along(photo.pattern, fit, gaps, thin, smooth);
    final columns = inks.first.length, c = (fit.center / _columnStep).round().clamp(0, columns - 1);
    final lag = sp * 1.3 / _columnStep;
    Float32List middleOf(List<Float32List> rows, int from) {
      final part = rows.sublist(from, math.min(rows.length, from + 5));
      return Float32List.fromList([
        for (var i = 0; i < columns; i++) median([for (final r in part) r[i]]),
      ]);
    }

    final bands = [
      for (var a = 0; a < math.max(1, inks.length - 3); a += inks.length > 6 ? 2 : 1)
        (
          row: fit.rows.first + 0.5 + a + (math.min(inks.length, a + 5) - a - 1) / 2,
          ink: middleOf(inks, a),
          pattern: middleOf(patterns, a),
        ),
    ];
    final first = fit.rows.first, last = fit.rows.last;
    final words = _along(
      ink,
      fit,
      [for (var r = first; r <= last; r++) r.toDouble()],
      const [-.2, -.1, 0, .1],
      math.max(1, (sp * 0.25 / _columnStep).round()),
    );

    /// Where the words end, seen over a few lines together.
    _Side? wordsEnd(int direction) {
      final found = <Point>[];
      final empty = (sp * 0.5 / _columnStep).ceil();
      for (var a = 0; a + 3 <= words.length; a += words.length > 6 ? 2 : 1) {
        final rows = words.sublist(a, math.min(words.length, a + 5));
        double at(int j) => rows.fold(0.0, (s, r) => s + r[j]) / rows.length;
        final usual = median([for (var j = math.max(0, c - 50); j < math.min(columns, c + 50); j++) at(j)]);
        var run = 0;
        for (var j = c; j >= 0 && j < columns; j += direction) {
          run = at(j) < usual * 0.15 ? run + 1 : 0;
          if (run < empty) continue;
          found.add(Point(first + a + (rows.length - 1) / 2, (j - direction * (empty - 1)) * _columnStep));
          break;
        }
      }
      return _straight(found, words.length < 4 ? 1 : math.max(2, 0.45 * words.length / 2));
    }

    _Side side(int direction) {
      final found = <Point>[]; // (row, x)
      for (final band in bands) {
        final from = math.max(0, c - 50), to = math.min(columns, c + 50);
        final plain = median(band.pattern.sublist(from, to)), light = median(band.ink.sublist(from, to));
        for (var j = c; j >= 0 && j < columns; j += direction) {
          if ((band.pattern[j] > math.max(14, plain * 1.9) && (j - c).abs() > lag) || band.ink[j] > light + 0.14) {
            found.add(Point(band.row, j * _columnStep - direction * sp * 0.05));
            break;
          }
        }
      }
      final frame = _straight(found, bands.length < 3 ? 1 : math.max(2, 0.45 * bands.length)),
          end = wordsEnd(direction);
      if (end != null) {
        // A frame stands close to the words; further out it is only the paper's edge.
        final middle = (first + last) / 2;
        if (frame == null || (frame[middle] - end[middle]) * direction > sp * 0.8) return end;
      }
      return frame ?? _Side(0, direction < 0 ? 0 : w.toDouble(), cut: true);
    }

    return (side(-1), side(1));
  }

  /// The straight line most of [points] (row, x) agree on; null if fewer than [least] were found.
  _Side? _straight(List<Point> points, double least) {
    if (points.length < least) return null;
    if (points.length == 1) return _Side(0, points.first.y);
    (double, double, double)? best;
    for (var u = 0; u < points.length; u++) {
      for (var v = u + 1; v < points.length; v++) {
        final m = (points[v].y - points[u].y) / (points[v].x - points[u].x + 1e-9);
        if (m.abs() >= sp * 0.4) continue;
        final k = points[u].y - m * points[u].x;
        final agree = points.where((p) => (p.y - m * p.x - k).abs() < sp * 0.25).length;
        final score = agree - m.abs() / sp * 0.5;
        if (best == null || score > best.$1) best = (score, m, k);
      }
    }
    if (best == null) return null;
    final (_, m, k) = best;
    final good = [
      for (final p in points)
        if ((p.y - m * p.x - k).abs() < sp * 0.25) p,
    ];
    if (good.length <= 2) return _Side(m, k);
    final q = leastSquares(2, good.length, (i, f) {
      f[0] = 1;
      f[1] = good[i].x;
    }, (i) => good[i].y);
    return _Side(q[1], q[0]);
  }
}
