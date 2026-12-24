import 'dart:math' as math;
import 'dart:typed_data';

import 'plane.dart';

/// What the scanner looks at in a photo: where there is ink, and where there
/// is the coloured pattern of a mushaf's frame.
class PhotoPlanes {
  PhotoPlanes._(this.ink, this.ink2, this.pattern);

  factory PhotoPlanes.of(Uint8List rgba, int width, int height) {
    final ink = inkOf(rgba, width, height);
    return PhotoPlanes._(ink, ink.halved(), _pattern(rgba, width, ink.width ~/ 2, ink.height ~/ 2));
  }

  /// Only where there is ink: 0 (paper) to 1.
  static Plane inkOf(Uint8List rgba, int width, int height) {
    final w = width & ~1, h = height & ~1;
    final dark = Plane(w, h);
    for (var y = 0; y < h; y++) {
      var i = y * width * 4;
      for (var o = y * w; o < (y + 1) * w; o++, i += 4) {
        // Without red, so words printed in red count as ink too.
        dark.values[o] = math.min(rgba[i + 1], rgba[i + 2]).toDouble();
      }
    }
    final paper = dark.halved().closed(5).blurred(4.5);
    final ink = Plane(w, h);
    final pw = paper.width;
    for (var y = 0; y < h; y++) {
      final row = (y >> 1) * pw;
      for (var x = 0, o = y * w; x < w; x++, o++) {
        final p = paper.values[row + (x >> 1)];
        if (p < 28) continue;
        final v = (1 - dark.values[o] / p) * 1.8 - 0.25;
        ink.values[o] = v < 0 ? 0 : (v > 1 ? 1 : v);
      }
    }
    return ink;
  }

  /// 0 (paper) to 1 (ink), at the photo's size.
  final Plane ink;

  /// The same at half size, for finding the lines.
  final Plane ink2;

  /// At half size: how far each place's colour strays from its surroundings.
  /// A shadow is one smooth step and leaves no mark; a printed frame does.
  final Plane pattern;

  static final _linear = Float32List.fromList([
    for (var i = 0; i < 256; i++)
      i / 255 <= 0.04045 ? i / 255 / 12.92 : math.pow((i / 255 + 0.055) / 1.055, 2.4).toDouble(),
  ]);

  /// Cube roots for 0..1, looked up: one per pixel is slow.
  static final _root = Float32List.fromList([
    for (var i = 0; i <= 1100; i++)
      i / 1000 > 0.008856 ? math.pow(i / 1000, 1 / 3).toDouble() : 7.787 * i / 1000 + 16 / 116,
  ]);

  static Plane _pattern(Uint8List rgba, int width, int w, int h) {
    // Red against green (the "a" of Lab colour).
    final a = Plane(w, h);
    for (var y = 0; y < h; y++) {
      var i = y * 2 * width * 4;
      for (var o = y * w; o < (y + 1) * w; o++, i += 8) {
        final r = _linear[(rgba[i] + rgba[i + 4]) >> 1];
        final g = _linear[(rgba[i + 1] + rgba[i + 5]) >> 1];
        final b = _linear[(rgba[i + 2] + rgba[i + 6]) >> 1];
        final x = (0.412453 * r + 0.357580 * g + 0.180423 * b) / 0.950456;
        final l = 0.212671 * r + 0.715160 * g + 0.072169 * b;
        a.values[o] = 500 * (_rootOf(x) - _rootOf(l));
      }
    }
    final soft = a.blurred(0.8);
    final around = _sparseMedian(soft);
    for (var i = 0; i < soft.values.length; i++) {
      soft.values[i] = (soft.values[i] - around.values[i]).abs() * 10;
    }
    return soft.blurred(2.5);
  }

  static double _rootOf(double v) {
    final t = v * 1000;
    final i = t.floor();
    return i >= 1099 ? _root[1099] : _root[i] + (_root[i + 1] - _root[i]) * (t - i);
  }

  /// The median of a 21-pixel window, worked out on every other pixel.
  static Plane _sparseMedian(Plane p) {
    const r = 5, step = 2, bins = 256;
    final w = p.width ~/ step, h = p.height ~/ step;
    final small = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        small[y * w + x] = (p.values[y * step * p.width + x * step] * 2 + 128).round().clamp(0, 255);
      }
    }
    final out = Plane(p.width, p.height);
    final med = Float32List(w * h);
    final hist = Int32List(bins);
    for (var y = 0; y < h; y++) {
      hist.fillRange(0, bins, 0);
      final y0 = math.max(0, y - r), y1 = math.min(h - 1, y + r);
      var count = 0, below = 0, m = 0;
      void shift(int x, int by) {
        for (var yy = y0; yy <= y1; yy++) {
          final v = small[yy * w + x];
          hist[v] += by;
          if (v < m) below += by;
        }
        count += by * (y1 - y0 + 1);
      }

      for (var x = 0; x < math.min(r, w); x++) {
        shift(x, 1);
      }
      for (var x = 0; x < w; x++) {
        if (x + r < w) shift(x + r, 1);
        if (x - r - 1 >= 0) shift(x - r - 1, -1);
        final half = count ~/ 2;
        while (below > half) {
          below -= hist[--m];
        }
        while (below + hist[m] <= half) {
          below += hist[m++];
        }
        med[y * w + x] = (m - 128) / 2;
      }
    }
    for (var y = 0; y < p.height; y++) {
      final sy = math.min(h - 1, y ~/ step) * w;
      for (var x = 0; x < p.width; x++) {
        out.values[y * p.width + x] = med[sy + math.min(w - 1, x ~/ step)];
      }
    }
    return out;
  }
}
