import 'dart:math' as math;
import 'dart:typed_data';

import 'plane.dart';

/// A part of a photo, in shares of its width and height.
class PhotoRegion {
  const PhotoRegion(this.left, this.top, this.width, this.height);

  static const whole = PhotoRegion(0, 0, 1, 1);

  final double left;
  final double top;
  final double width;
  final double height;

  /// Larger by [share] of its size on every side, within the photo.
  PhotoRegion grown(double share) {
    final l = math.max(0.0, left - width * share), t = math.max(0.0, top - height * share);
    final r = math.min(1.0, left + width * (1 + share)), b = math.min(1.0, top + height * (1 + share));
    return PhotoRegion(l, t, r - l, b - t);
  }
}

/// The pixels of [region] of a photo, its shorter side [shortSide] pixels
/// long, or as near to that as at most [enlarge] times the photo's own size allows.
(Uint8List, int, int) cutOut(
  Uint8List rgba,
  int width,
  int height,
  PhotoRegion region, {
  required int shortSide,
  double enlarge = 1,
}) {
  final rw = region.width * width, rh = region.height * height;
  final scale = math.min(enlarge, shortSide / math.min(rw, rh));
  final w = math.max(1, (rw * scale).round()), h = math.max(1, (rh * scale).round());
  if (w == width && h == height) return (rgba, w, h);
  final out = Uint8List(w * h * 4);
  final sx = rw / w, sy = rh / h;
  // Between four pixels each time: exact for half the size, smooth for anything between.
  final at = Int32List(w), share = Int32List(w);
  for (var x = 0; x < w; x++) {
    final v = (region.left * width + (x + 0.5) * sx - 0.5).clamp(0.0, width - 1.001);
    at[x] = v.floor() * 4;
    share[x] = ((v - v.floor()) * 256).round();
  }
  final row = width * 4;
  for (var y = 0, o = 0; y < h; y++) {
    final v = (region.top * height + (y + 0.5) * sy - 0.5).clamp(0.0, height - 1.001);
    final from = v.floor() * row, down = ((v - v.floor()) * 256).round(), up = 256 - down;
    for (var x = 0; x < w; x++, o += 4) {
      final i = from + at[x], r = share[x], l = 256 - r;
      for (var c = 0; c < 3; c++) {
        out[o + c] =
            ((rgba[i + c] * l + rgba[i + c + 4] * r) * up +
                (rgba[i + c + row] * l + rgba[i + c + row + 4] * r) * down) >>
            16;
      }
      out[o + 3] = 255;
    }
  }
  return (out, w, h);
}

/// A much smaller copy of [region], its shorter side at least [shortSide] if
/// the photo has that: every pixel counts, so that the dots of a photographed
/// screen do not turn into lines that are not there.
(Uint8List, int, int) smallCopy(Uint8List rgba, int width, int height, PhotoRegion region, {required int shortSide}) {
  final x0 = (region.left * width).floor(), y0 = (region.top * height).floor();
  final rw = math.min(width - x0, (region.width * width).floor()),
      rh = math.min(height - y0, (region.height * height).floor());
  final n = math.min(rw, rh) ~/ shortSide;
  if (n < 2) return cutOut(rgba, width, height, region, shortSide: shortSide);
  final w = rw ~/ n, h = rh ~/ n, out = Uint8List(w * h * 4), all = n * n;
  for (var y = 0, o = 0; y < h; y++) {
    for (var x = 0; x < w; x++, o += 4) {
      var r = 0, g = 0, b = 0;
      for (var v = 0; v < n; v++) {
        var i = ((y0 + y * n + v) * width + x0 + x * n) * 4;
        for (var u = 0; u < n; u++, i += 4) {
          r += rgba[i];
          g += rgba[i + 1];
          b += rgba[i + 2];
        }
      }
      out[o] = r ~/ all;
      out[o + 1] = g ~/ all;
      out[o + 2] = b ~/ all;
      out[o + 3] = 255;
    }
  }
  return (out, w, h);
}

/// Where in a photo there may be a page of text, the likeliest first: places
/// full of fine strokes. For pages that are small in the photo, such as both
/// pages of an open mushaf. [ink] is the photo's, at any size.
List<PhotoRegion> findPages(Plane ink) {
  final w = ink.width, h = ink.height;
  final soft = ink.blurred(3);
  final strokes = Plane(w, h);
  for (var i = 0; i < strokes.values.length; i++) {
    strokes.values[i] = (ink.values[i] - soft.values[i]).abs();
  }
  final busy = strokes.blurred(math.min(w, h) / 90);
  // Looked at every few pixels: a page is large.
  const step = 4;
  final cw = w ~/ step, ch = h ~/ step;
  final cells = Float32List(cw * ch);
  for (var y = 0; y < ch; y++) {
    for (var x = 0; x < cw; x++) {
      cells[y * cw + x] = busy.values[y * step * w + x * step];
    }
  }
  final sorted = Float32List.fromList(cells)..sort();
  final found = <({double score, PhotoRegion region})>[];
  // A frame is busier than the text in it, so one limit does not suit every page.
  for (final share in const [0.3, 0.5]) {
    final least = math.max(0.02, share * sorted[(sorted.length * 0.95).toInt()]);
    final seen = Uint8List(cw * ch);
    for (var start = 0; start < cells.length; start++) {
      if (seen[start] != 0 || cells[start] < least) continue;
      final columns = Int32List(cw), rows = Int32List(ch), queue = [start];
      var count = 0;
      seen[start] = 1;
      while (queue.isNotEmpty) {
        final i = queue.removeLast(), x = i % cw, y = i ~/ cw;
        columns[x]++;
        rows[y]++;
        count++;
        void next(int j) {
          if (seen[j] != 0 || cells[j] < least) return;
          seen[j] = 1;
          queue.add(j);
        }

        if (x > 0) next(i - 1);
        if (x < cw - 1) next(i + 1);
        if (y > 0) next(i - cw);
        if (y < ch - 1) next(i + cw);
      }
      if (count < cells.length * 0.025) continue;
      // Without thin arms, such as a page's edge running out of the photo.
      final (x0, x1) = _body(columns);
      final (y0, y1) = _body(rows);
      final bw = (x1 - x0) / cw * w, bh = (y1 - y0) / ch * h;
      if (bw < w * 0.15 || bh < h * 0.12) continue;
      // Wider than a page is: two of them, side by side.
      final parts = bw > bh * 1.05
          ? [(x0 + (x1 - x0) * 0.47, x1.toDouble()), (x0.toDouble(), x0 + (x1 - x0) * 0.53)]
          : [(x0.toDouble(), x1.toDouble())];
      for (final (a, b) in parts) {
        final room = (b - a) * 0.07;
        final l = math.max(0.0, (a - room) / cw), r = math.min(1.0, (b + room) / cw);
        final t = math.max(0.0, (y0 - room) / ch), d = math.min(1.0, (y1 + room) / ch);
        final region = PhotoRegion(l, t, r - l, d - t);
        if (found.any((f) => _same(f.region, region))) continue;
        // Large and near the middle: what the reader pointed at.
        final away = ((l + r) / 2 - 0.5).abs() + ((t + d) / 2 - 0.5).abs();
        found.add((score: math.sqrt(region.width * region.height) * (1 - 0.5 * away), region: region));
      }
    }
  }
  found.sort((a, b) => b.score.compareTo(a.score));
  return [for (final f in found) f.region];
}

/// From where to where [counts] is more than a small part of its usual height.
(int, int) _body(Int32List counts) {
  final least = math.max(1, (([...counts]..sort())[(counts.length * 0.95).toInt()] * 0.2).round());
  var a = 0, b = counts.length;
  while (a < b && counts[a] < least) {
    a++;
  }
  while (b > a && counts[b - 1] < least) {
    b--;
  }
  return (a, b);
}

/// Whether two regions overlap almost entirely.
bool _same(PhotoRegion a, PhotoRegion b) {
  final w = math.min(a.left + a.width, b.left + b.width) - math.max(a.left, b.left);
  final h = math.min(a.top + a.height, b.top + b.height) - math.max(a.top, b.top);
  if (w <= 0 || h <= 0) return false;
  final both = w * h;
  return both > 0.8 * (a.width * a.height + b.width * b.height - both);
}
