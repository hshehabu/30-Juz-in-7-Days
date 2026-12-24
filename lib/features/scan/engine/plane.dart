import 'dart:math' as math;
import 'dart:typed_data';

/// A picture with one number per pixel, and the few filters the scanner needs.
class Plane {
  Plane(this.width, this.height, [Float32List? values]) : values = values ?? Float32List(width * height);

  final int width;
  final int height;
  final Float32List values;

  /// Half the size: each pixel is the average of four.
  Plane halved() {
    final w = width ~/ 2, h = height ~/ 2;
    final out = Plane(w, h);
    for (var y = 0; y < h; y++) {
      var a = y * 2 * width, b = a + width;
      for (var o = y * w; o < (y + 1) * w; o++, a += 2, b += 2) {
        out.values[o] = (values[a] + values[a + 1] + values[b] + values[b + 1]) * 0.25;
      }
    }
    return out;
  }

  /// A Gaussian blur. Wide ones are three running averages, which cost the same at any width.
  Plane blurred(double sigma) {
    if (sigma < 2) {
      final r = (sigma * 3).ceil();
      final kernel = Float32List(2 * r + 1);
      var sum = 0.0;
      for (var i = -r; i <= r; i++) {
        sum += kernel[i + r] = math.exp(-i * i / (2 * sigma * sigma));
      }
      for (var i = 0; i < kernel.length; i++) {
        kernel[i] /= sum;
      }
      return _convolved(kernel)._turned()._convolved(kernel)._turned();
    }
    final r = math.max(1, ((math.sqrt(4 * sigma * sigma + 1) - 1) / 2).round());
    return _averaged(r)._averaged(r)._averaged(r)._turned()._averaged(r)._averaged(r)._averaged(r)._turned();
  }

  /// The paper without its ink: every dark mark narrower than 2·[r]+1 is filled in.
  Plane closed(int r) => _extreme(r, 1)._turned()._extreme(r, 1)._extreme(r, -1)._turned()._extreme(r, -1);

  Plane _turned() {
    final out = Plane(height, width);
    const block = 32;
    for (var y0 = 0; y0 < height; y0 += block) {
      final y1 = math.min(height, y0 + block);
      for (var x0 = 0; x0 < width; x0 += block) {
        final x1 = math.min(width, x0 + block);
        for (var y = y0; y < y1; y++) {
          for (var x = x0; x < x1; x++) {
            out.values[x * height + y] = values[y * width + x];
          }
        }
      }
    }
    return out;
  }

  /// [turned] for a caller that reads columns.
  Plane get turned => _turned();

  Plane _convolved(Float32List kernel) {
    final r = kernel.length ~/ 2;
    final out = Plane(width, height);
    for (var y = 0; y < height; y++) {
      final row = y * width;
      for (var x = 0; x < width; x++) {
        var s = 0.0;
        for (var k = -r; k <= r; k++) {
          final i = x + k;
          s += kernel[k + r] * values[row + (i < 0 ? 0 : (i >= width ? width - 1 : i))];
        }
        out.values[row + x] = s;
      }
    }
    return out;
  }

  Plane _averaged(int r) {
    final out = Plane(width, height);
    final scale = 1 / (2 * r + 1);
    for (var y = 0; y < height; y++) {
      final row = y * width, last = row + width - 1;
      var sum = values[row] * r;
      for (var i = 0; i <= r; i++) {
        sum += values[math.min(last, row + i)];
      }
      for (var x = 0; x < width; x++) {
        out.values[row + x] = sum * scale;
        sum += values[math.min(last, row + x + r + 1)] - values[math.max(row, row + x - r)];
      }
    }
    return out;
  }

  /// The largest ([sign] 1) or smallest (-1) value within [r] along each row.
  Plane _extreme(int r, int sign) {
    final out = Plane(width, height);
    final queue = Int32List(width);
    for (var y = 0; y < height; y++) {
      final row = y * width;
      var head = 0, tail = 0;
      for (var x = 0; x < width + r; x++) {
        if (x < width) {
          final v = values[row + x] * sign;
          while (tail > head && values[row + queue[tail - 1]] * sign <= v) {
            tail--;
          }
          queue[tail++] = x;
        }
        if (x >= r) {
          while (queue[head] < x - 2 * r) {
            head++;
          }
          out.values[row + x - r] = values[row + queue[head]];
        }
      }
    }
    return out;
  }
}
