import 'dart:typed_data';

import 'letter_shapes.dart';
import 'page_lines.dart';
import 'photo_planes.dart';

/// Columns a photographed line is measured in.
const stripColumns = 480;

/// A photographed line straightened out: its ink per height band, by column.
Float32List straighten(PhotoPlanes photo, TextLine line) {
  final ink = photo.ink, w = ink.width, h = ink.height;
  final out = Float32List(bands * stripColumns);
  const across = 2, perBand = 7;
  for (var c = 0; c < stripColumns; c++) {
    for (var s = 0; s < across; s++) {
      final f = (c + (s + 0.5) / across) / stripColumns * (TextLine.samples - 1);
      final i = f.floor().clamp(0, TextLine.samples - 2), t = f - i;
      final top = line.top[i], top2 = line.top[i + 1], low = line.bottom[i], low2 = line.bottom[i + 1];
      // Half-size pixels to the photo's own.
      final ax = (top.x + (top2.x - top.x) * t) * 2, ay = (top.y + (top2.y - top.y) * t) * 2;
      final bx = (low.x + (low2.x - low.x) * t) * 2, by = (low.y + (low2.y - low.y) * t) * 2;
      for (var b = 0; b < bands; b++) {
        final (from, to) = bandEdges[b];
        var sum = 0.0;
        for (var k = 0; k < perBand; k++) {
          final v = (from + (to - from) * (k + 0.5) / perBand) / stripRows;
          final x = ax + (bx - ax) * v - 0.5, y = ay + (by - ay) * v - 0.5;
          final xi = x.floor(), yi = y.floor();
          if (xi < 0 || yi < 0 || xi >= w - 1 || yi >= h - 1) continue;
          final fx = x - xi, fy = y - yi, o = yi * w + xi;
          sum +=
              (ink.values[o] * (1 - fx) + ink.values[o + 1] * fx) * (1 - fy) +
              (ink.values[o + w] * (1 - fx) + ink.values[o + w + 1] * fx) * fy;
        }
        out[b * stripColumns + c] += sum / perBand / across * (to - from);
      }
    }
  }
  return out;
}
