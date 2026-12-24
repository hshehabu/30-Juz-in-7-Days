import 'dart:math' as math;

typedef ScanPoint = math.Point<double>;

/// A word of the Quran on the photo: its ayah, and its left and right side
/// along its line, 0 (the line's left end) to 1.
typedef ScannedWord = ({int ayahId, double left, double right});

/// A line of text in the photo, curved as the paper is. Every position is a
/// share of the photo's width and height, so it fits the photo at any size.
class ScannedLine {
  const ScannedLine({required this.top, required this.middle, required this.bottom, required this.words});

  /// Evenly spaced from the line's left end to its right end.
  final List<ScanPoint> top;
  final List<ScanPoint> middle;
  final List<ScanPoint> bottom;

  /// Right to left, as read.
  final List<ScannedWord> words;

  static ScanPoint along(List<ScanPoint> line, double f) {
    final x = f.clamp(0.0, 1.0) * (line.length - 1), i = math.min(line.length - 2, x.floor());
    return line[i] + (line[i + 1] - line[i]) * (x - i);
  }
}

/// A page of the mushaf recognised in a photo. Only positions come from the
/// photo; the text and its tafsir always come from the app's own database.
class ScannedPage {
  const ScannedPage({required this.page, required this.lines});

  /// 1..604
  final int page;
  final List<ScannedLine> lines;

  int get firstAyahId => lines.first.words.first.ayahId;

  bool contains(int ayahId) => lines.any((l) => l.words.any((w) => w.ayahId == ayahId));

  /// The ayah at a point of the photo, or null away from the text.
  int? ayahAt(ScanPoint at) {
    ScannedLine? nearest;
    var best = double.infinity, place = 0.0;
    for (final line in lines) {
      final left = line.middle.first.x, right = line.middle.last.x;
      final f = (at.x - left) / (right - left);
      // A finger is wide: a little outside the page's edge still counts.
      if (f < -0.06 || f > 1.06) continue;
      final top = ScannedLine.along(line.top, f).y, bottom = ScannedLine.along(line.bottom, f).y;
      final off = (at.y - ScannedLine.along(line.middle, f).y).abs() / (bottom - top);
      if (off < best) {
        best = off;
        nearest = line;
        place = f;
      }
    }
    if (nearest == null || best > 0.75) return null;
    ScannedWord? word;
    var away = double.infinity;
    for (final w in nearest.words) {
      final d = place < w.left ? w.left - place : (place > w.right ? place - w.right : 0.0);
      if (d < away) {
        away = d;
        word = w;
      }
    }
    return word?.ayahId;
  }

  /// The outline of each stretch of [ayahId], one per line it is on.
  List<List<ScanPoint>> areasOf(int ayahId) {
    final out = <List<ScanPoint>>[];
    for (final line in lines) {
      double? from, to;
      for (final w in line.words) {
        if (w.ayahId != ayahId) continue;
        from = math.min(from ?? w.left, w.left);
        to = math.max(to ?? w.right, w.right);
      }
      if (from == null || to == null) continue;
      // Only what the photo shows.
      from = math.max(0.0, from);
      to = math.min(1.0, to);
      if (to - from < 0.005) continue;
      const steps = 16;
      ScanPoint at(int i, double down) {
        final f = from! + (to! - from) * i / steps;
        final top = ScannedLine.along(line.top, f), bottom = ScannedLine.along(line.bottom, f);
        return top + (bottom - top) * down;
      }

      out.add([for (var i = 0; i <= steps; i++) at(i, 0.12), for (var i = steps; i >= 0; i--) at(i, 0.9)]);
    }
    return out;
  }

  /// The ayahs on the photo, in order.
  List<int> get ayahIds => {for (final l in lines) ...l.words.map((w) => w.ayahId)}.toList()..sort();

  /// The part of the photo the text is in.
  math.Rectangle<double> get bounds {
    var left = 1.0, top = 1.0, right = 0.0, bottom = 0.0;
    for (final line in lines) {
      for (final p in [...line.top, ...line.bottom]) {
        left = math.min(left, p.x);
        right = math.max(right, p.x);
        top = math.min(top, p.y);
        bottom = math.max(bottom, p.y);
      }
    }
    left = math.max(0, left);
    top = math.max(0, top);
    return math.Rectangle(left, top, math.min(1, right) - left, math.min(1, bottom) - top);
  }
}
