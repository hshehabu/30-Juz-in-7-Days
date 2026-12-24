import 'dart:math' as math;
import 'dart:typed_data';

/// How a line is compared: its ink in [bands] height bands, column by column,
/// from its left end. No letter is ever read.
const bands = 5;

/// The bands, as shares of a strip that reaches 0.62 line spacings above and
/// below the middle of the letters.
const bandEdges = [(10, 55), (55, 85), (85, 110), (110, 130), (130, 170)];
const stripRows = 180;

/// A word of the mushaf as the matcher needs it.
typedef ShapeWord = ({String text, bool isEnd});

/// A printed line drawn from its text: ink per band, at the font's own widths.
class DrawnLine {
  const DrawnLine(this.columns, this.ink, this.wordEdges);

  final int columns;

  /// [bands] rows of [columns].
  final Float32List ink;

  /// For each word, right to left: its right and left side, 0 (left) to 1.
  final List<(double, double)> wordEdges;
}

/// What each letter of the mushaf's font looks like in the height bands, made
/// by tool/scan/make_letter_shapes.py from the font. With it, any line of
/// the Quran can be drawn from the text the app already has.
class LetterShapes {
  LetterShapes._(this._letters, this._marks);

  factory LetterShapes.parse(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    var at = 0;
    Map<String, _Glyph> read({required bool forms}) {
      final out = <String, _Glyph>{};
      final count = data.getUint16(at, Endian.little);
      at += 2;
      for (var i = 0; i < count; i++) {
        final length = data.getUint8(at), form = data.getUint8(at + 1);
        at += 2;
        final text = String.fromCharCodes([for (var k = 0; k < length; k++) data.getUint16(at + 2 * k, Endian.little)]);
        at += 2 * length;
        final advance = data.getUint16(at, Endian.little) / 4096;
        final from = data.getInt8(at + 2), columns = data.getUint8(at + 3);
        at += 4;
        out[forms ? '$text$form' : text] = _Glyph(
          advance * _perEm,
          from,
          columns,
          Float32List.fromList([for (var k = 0; k < bands * columns; k++) bytes[at + k] / 5]),
        );
        at += bands * columns;
      }
      return out;
    }

    return LetterShapes._(read(forms: true), read(forms: false));
  }

  final Map<String, _Glyph> _letters;
  final Map<String, _Glyph> _marks;

  static const _perEm = 16;
  static const _space = 0.2197265625 * 0.55;

  static bool _isMark(int c) =>
      (c >= 0x64b && c <= 0x65f) ||
      c == 0x670 ||
      (c >= 0x6d6 && c <= 0x6dc) ||
      (c >= 0x6df && c <= 0x6e4) ||
      c == 0x6e7 ||
      c == 0x6e8 ||
      (c >= 0x6ea && c <= 0x6ed);

  static bool _isLetter(int c) => (c >= 0x621 && c <= 0x64a) || c == 0x671;

  /// Letters that never join the one after them.
  static final _endsJoin = 'اأإآٱدذرزوؤةء'.codeUnits.toSet();

  final _words = <String, List<(_Glyph, _Glyph?)>>{};

  List<(_Glyph, _Glyph?)> _wordShapes(ShapeWord word) {
    if (word.isEnd) return [(_letters['۝0']!, null)];
    return _words.putIfAbsent(word.text, () {
      final t = word.text.codeUnits;
      final base = [
        for (var i = 0; i < t.length; i++)
          if (!_isMark(t[i])) i,
      ];
      bool joins(int k) =>
          k >= 0 &&
          k + 1 < base.length &&
          _isLetter(t[base[k]]) &&
          _isLetter(t[base[k + 1]]) &&
          !_endsJoin.contains(t[base[k]]) &&
          t[base[k + 1]] != 0x621;
      final out = <(_Glyph, _Glyph?)>[];
      for (var k = 0; k < base.length;) {
        var span = 1;
        _Glyph? glyph;
        for (final joined in const ['لله', 'لأ']) {
          final n = joined.length;
          if (k + n > base.length) continue;
          if (String.fromCharCodes([for (var j = 0; j < n; j++) t[base[k + j]]]) != joined) continue;
          glyph = _letters['$joined${(joins(k - 1) ? 1 : 0) + (joins(k + n - 1) ? 2 : 0)}'];
          if (glyph != null) span = n;
        }
        glyph ??= _letters['${String.fromCharCode(t[base[k]])}${(joins(k - 1) ? 1 : 0) + (joins(k) ? 2 : 0)}'];
        if (glyph != null) {
          _Glyph? marks;
          if (span == 1) {
            final end = k + 1 < base.length ? base[k + 1] : t.length;
            if (end > base[k] + 1) marks = _marks[String.fromCharCodes(t.sublist(base[k] + 1, end)..sort())];
          }
          out.add((glyph, marks));
        }
        k += span;
      }
      return out;
    });
  }

  DrawnLine draw(List<ShapeWord> words) {
    final shapes = [for (final w in words) _wordShapes(w)];
    final widths = [for (final s in shapes) s.fold(0.0, (a, g) => a + g.$1.advance)];
    final total = widths.fold(0.0, (a, b) => a + b) + _space * _perEm * (words.length - 1);
    final columns = math.max(1, total.ceil());
    final ink = Float32List(bands * columns);
    void put(_Glyph g, double x) {
      final at = x + g.from, i = at.floor(), part = at - i;
      for (var b = 0; b < bands; b++) {
        for (var k = 0; k < g.columns; k++) {
          final v = g.ink[b * g.columns + k], c = i + k;
          if (c >= 0 && c < columns) ink[b * columns + c] += v * (1 - part);
          if (c + 1 >= 0 && c + 1 < columns) ink[b * columns + c + 1] += v * part;
        }
      }
    }

    final edges = <(double, double)>[];
    var x = total;
    for (var i = 0; i < words.length; i++) {
      edges.add((x / total, (x - widths[i]) / total));
      for (final (glyph, marks) in shapes[i]) {
        x -= glyph.advance;
        put(glyph, x);
        if (marks != null) put(marks, x + glyph.advance / 2);
      }
      x -= _space * _perEm;
    }
    return DrawnLine(columns, ink, edges);
  }
}

class _Glyph {
  const _Glyph(this.advance, this.from, this.columns, this.ink);

  /// In columns.
  final double advance;
  final int from;
  final int columns;
  final Float32List ink;
}

/// Running totals of a line's ink, so any stretch of it can be averaged at once.
Float32List inkTotals(Float32List ink, int columns) {
  final out = Float32List(bands * (columns + 1));
  for (var b = 0; b < bands; b++) {
    var s = 0.0;
    for (var i = 0; i < columns; i++) {
      out[b * (columns + 1) + i] = s;
      s += ink[b * columns + i];
    }
    out[b * (columns + 1) + columns] = s;
  }
  return out;
}

/// The part of a line from [from] to [to] (0 is its left end, 1 its right) as
/// [size] columns, ready to be compared: smoothed, evened out, centred on zero
/// and scaled to length 1. Parts outside the line count for nothing: nobody
/// knows what is there.
void compareForm(Float32List totals, int columns, double from, double to, int size, Float32List out, int at) {
  final scale = size / columns / (to - from);
  final row = Float64List(size);
  var length = 0.0;
  // The columns that are inside the line.
  final first = (-from / (to - from) * size).round().clamp(0, size - 1);
  final end = ((1 - from) / (to - from) * size).round().clamp(first + 1, size);
  for (var b = 0; b < bands; b++) {
    final base = b * (columns + 1);
    double total(int i) {
      final x = ((from + (to - from) * i / size) * columns).clamp(0.0, columns.toDouble());
      final k = math.min(columns - 1, x.floor());
      return totals[base + k] + (totals[base + k + 1] - totals[base + k]) * (x - k);
    }

    var last = total(0);
    for (var i = 0; i < size; i++) {
      final next = total(i + 1);
      row[i] = (next - last) * scale;
      last = next;
    }
    var mean = 0.0;
    out.fillRange(at + b * size, at + (b + 1) * size, 0);
    for (var i = first; i < end; i++) {
      final a = row[i == first ? i : i - 1], c = row[i == end - 1 ? i : i + 1];
      final v = math.sqrt(math.max(0, row[i] * 0.5 + (a + c) * 0.25));
      out[at + b * size + i] = v;
      mean += v;
    }
    mean /= end - first;
    for (var i = first; i < end; i++) {
      final v = out[at + b * size + i] -= mean;
      length += v * v;
    }
  }
  final f = 1 / (math.sqrt(length) + 1e-6);
  for (var i = at; i < at + bands * size; i++) {
    out[i] *= f;
  }
}
