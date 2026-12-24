import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data/mushaf.dart';
import '../../../core/theme/app_colors.dart';
import 'kashida.dart';

/// The mushaf's colours: warm paper, near-black ink, gold ornaments; at
/// night a deep page with soft warm ink.
abstract final class MushafColors {
  static Color get paper => Color(AppColors.isDark ? 0xFF121715 : 0xFFFCFAF4);
  static Color get ink => Color(AppColors.isDark ? 0xFFE3DFD2 : 0xFF1E2B25);
  static Color get gold => Color(AppColors.isDark ? 0xFFC9A75E : 0xFFA8823A);
  static Color get edge => Color(AppColors.isDark ? 0x8033413A : 0x80CDD9D3);

  /// A soft band behind a chosen ayah.
  static Color get band => Color(AppColors.isDark ? 0x334F8069 : 0x2E5B8171);

  /// Behind the marker of the ayah reading stopped at.
  static Color get stop => Color(AppColors.isDark ? 0xFF2F5A47 : 0xFFBFD6CB);
}

abstract final class MushafFonts {
  /// KFGQPC Uthmanic Script Hafs, declared in pubspec.yaml.
  static const hafs = 'UthmanicHafs';

  /// QUL's ornate surah frame ("header") and the calligraphic bismillah (U+FDFD).
  static const common = 'QuranCommon';

  /// QUL's surah names in calligraphy: "surah001".."surah114", and "surah-icon" for سورة.
  static const surahNames = 'SurahNames';
}

/// One Madani mushaf page: 15 lines that fill the width, like the print.
/// Laid out once per size and drawn by one [CustomPainter].
class MushafPageView extends StatefulWidget {
  const MushafPageView({
    super.key,
    required this.mushaf,
    required this.pageNumber,
    this.highlight,
    this.stop,
    this.room,
    this.onAyahPress,
    this.onAyahTap,
  });

  final Mushaf mushaf;
  final int pageNumber;

  /// An ayah ([AyahKey] value) shown on a soft band, if any.
  final int? highlight;

  /// The ayah reading stopped at: its marker is filled.
  final int? stop;

  /// Space to leave at the top and bottom, for the reader's bars: the lines
  /// draw closer together, so no bar ever covers one. Only repaints.
  final ValueListenable<EdgeInsets>? room;

  /// A long press on an ayah, with its [AyahKey] value.
  final ValueChanged<int>? onAyahPress;

  /// A tap on an ayah (when picking one), with its [AyahKey] value.
  final ValueChanged<int>? onAyahTap;

  /// Sizes the font for the whole mushaf from a few ordinary pages. Call once
  /// before the first page is drawn.
  static void measure(Mushaf mushaf) => _FontScale.measure([
    for (final n in const [50, 150, 300, 450, 580]) mushaf.page(n),
  ]);

  @override
  State<MushafPageView> createState() => _MushafPageViewState();
}

class _MushafPageViewState extends State<MushafPageView> with SingleTickerProviderStateMixin {
  Timer? _ahead;

  /// How visible the band is: it comes and goes softly.
  late final _band = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
    reverseDuration: const Duration(milliseconds: 600),
    value: widget.highlight == null ? 0 : 1,
  );
  late int? _banded = widget.highlight;

  @override
  void didUpdateWidget(MushafPageView old) {
    super.didUpdateWidget(old);
    if (old.pageNumber != widget.pageNumber) {
      _banded = widget.highlight;
      _band.value = _banded == null ? 0 : 1;
    } else if (old.highlight != widget.highlight) {
      if (widget.highlight == null) {
        _band.reverse();
      } else {
        _banded = widget.highlight;
        _band.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _ahead?.cancel();
    _band.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        final page = widget.pageNumber;
        final layout =
            _LayoutCache.get(page, size) ?? _LayoutCache.put(page, size, _PageLayout(widget.mushaf.page(page), size));
        _prepareNeighbours(size);
        final press = widget.onAyahPress;
        final tap = widget.onAyahTap;
        Widget drawn = CustomPaint(
          size: size,
          painter: _PagePainter(layout, band: _band, banded: _banded, stop: widget.stop, room: widget.room),
        );
        if (press != null || tap != null) {
          int? at(Offset point) => _Fit(layout, widget.room?.value ?? EdgeInsets.zero).ayahAt(point);
          drawn = GestureDetector(
            onLongPressStart: press == null
                ? null
                : (d) {
                    if (at(d.localPosition) case final ayah?) press(ayah);
                  },
            onTapUp: tap == null
                ? null
                : (d) {
                    if (at(d.localPosition) case final ayah?) tap(ayah);
                  },
            child: drawn,
          );
        }
        return Semantics(label: layout.semanticsLabel, child: drawn);
      },
    );
  }

  /// Lays out the next and previous pages once the page rests, one at a time,
  /// so a swipe only draws pages that are already prepared.
  ///
  /// Not an idle task of the scheduler: those are retried without a pause for
  /// as long as anything animates, and the finish button's ring never stops.
  void _prepareNeighbours(Size size) {
    _ahead?.cancel();
    final next = [
      widget.pageNumber + 1,
      widget.pageNumber - 1,
    ].where((n) => n >= 1 && n <= Mushaf.pageCount && !_LayoutCache.contains(n, size)).firstOrNull;
    if (next == null) return;
    _ahead = Timer(const Duration(milliseconds: 60), () {
      if (!mounted) return;
      final moving = Scrollable.maybeOf(context)?.position.isScrollingNotifier.value ?? false;
      if (!moving && !_LayoutCache.contains(next, size)) {
        _LayoutCache.put(next, size, _PageLayout(widget.mushaf.page(next), size));
      }
      _prepareNeighbours(size);
    });
  }
}

/// Recently laid-out pages: the page on screen, its neighbours, a few visited.
abstract final class _LayoutCache {
  static const _capacity = 10;
  static final _entries = <String, _PageLayout>{};

  // Colors are baked into a layout, so light and dark keep their own.
  static String _key(int page, Size size) => '$page|${size.width}|${size.height}|${AppColors.isDark}';

  static bool contains(int page, Size size) => _entries.containsKey(_key(page, size));

  static _PageLayout? get(int page, Size size) {
    final key = _key(page, size);
    final layout = _entries.remove(key);
    if (layout != null) _entries[key] = layout;
    return layout;
  }

  static _PageLayout put(int page, Size size, _PageLayout layout) {
    _entries[_key(page, size)] = layout;
    while (_entries.length > _capacity) {
      _entries.remove(_entries.keys.first);
    }
    return layout;
  }
}

class _PageLayout {
  _PageLayout(this.page, this.size) {
    _build();
  }

  final MushafPage page;
  final Size size;

  late final double lineHeight;
  late final double fontSize;
  late final double top;
  final List<_PlacedWord> words = [];
  final List<_Decoration> decorations = [];
  late final String semanticsLabel;

  TextStyle _quranStyle(double size, [Color? color]) => TextStyle(
    fontFamily: MushafFonts.hafs,
    fontSize: size,
    height: 1,
    color: color ?? MushafColors.ink,
    // Thin upright strokes get a hair more ink, which keeps them clear when narrowed.
    shadows: [
      for (final side in const [-1, 1])
        Shadow(color: color ?? MushafColors.ink, offset: Offset(side * size * 0.007, 0)),
    ],
  );

  TextPainter _painter(String text, TextStyle style) => TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.rtl,
    maxLines: 1,
  )..layout();

  void _build() {
    lineHeight = size.height / Mushaf.linesPerPage;
    final base = math.min(lineHeight / 1.75, size.width * _larger / _FontScale.typicalLinePerFontPx);
    final baseStyle = _quranStyle(base);
    final widths = [
      for (final line in page.lines.where((l) => l.kind == MushafLineKind.ayah))
        _measure(line.words.map((w) => w.text).join(' '), baseStyle),
    ];
    fontSize = _pageFontSize(base, widths);
    // The two opening pages have fewer lines; they sit in the middle.
    top = page.isOpening ? (size.height - page.lines.length * lineHeight) / 2 : 0;

    final labels = <String>[];
    for (var i = 0; i < page.lines.length; i++) {
      final line = page.lines[i];
      final y = top + i * lineHeight;
      switch (line.kind) {
        case MushafLineKind.ayah:
          _placeLine(line, y);
          labels.add(line.words.map((w) => w.text).join(' '));
        case MushafLineKind.surahTitle:
          decorations.add(_title(y, line.surah));
        case MushafLineKind.basmala:
          decorations.add(
            _Decoration(y, [
              _fitted('﷽', MushafFonts.common, maxWidth: size.width * 0.5, maxHeight: lineHeight * 0.72),
            ]),
          );
      }
    }
    semanticsLabel = labels.join('\n');
  }

  /// The ayah under [point]: the word there, or on that line the nearest one.
  int? ayahAt(Offset point) {
    _PlacedWord? best;
    var bestDx = double.infinity;
    for (final w in words) {
      if (point.dy < w.rect.top || point.dy > w.rect.bottom) continue;
      final dx = point.dx < w.rect.left
          ? w.rect.left - point.dx
          : point.dx > w.rect.right
          ? point.dx - w.rect.right
          : 0.0;
      if (dx < bestDx) {
        bestDx = dx;
        best = w;
      }
    }
    return best?.ayah;
  }

  /// Where [ayah] is: one rect for each line it is on.
  Iterable<Rect> linesOf(int ayah) {
    final lines = <double, Rect>{};
    for (final w in words) {
      if (w.ayah != ayah) continue;
      final r = w.rect;
      lines[r.top] = lines[r.top]?.expandToInclude(r) ?? r;
    }
    return lines.values;
  }

  /// The printed mushaf's surah header: a gold ornate frame, the name in ink.
  _Decoration _title(double y, int surah) {
    final frame = _fitted(
      'header',
      MushafFonts.common,
      maxWidth: size.width,
      maxHeight: lineHeight * 0.96,
      color: MushafColors.gold,
    );
    // Laid out left to right, the "surah-icon" (سورة) lands on the right, where Arabic starts.
    final name = _fitted(
      'surah${surah.toString().padLeft(3, '0')} surah-icon',
      MushafFonts.surahNames,
      maxWidth: frame.width * 0.42,
      maxHeight: frame.height * 0.62,
      direction: TextDirection.ltr,
    );
    return _Decoration(y, [frame, name]);
  }

  /// [text] in [family], as large as fits in [maxWidth] x [maxHeight].
  TextPainter _fitted(
    String text,
    String family, {
    required double maxWidth,
    required double maxHeight,
    TextDirection direction = TextDirection.rtl,
    Color? color,
  }) {
    TextPainter make(double fontSize) => TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontFamily: family, fontSize: fontSize, height: 1, color: color ?? MushafColors.ink),
      ),
      textDirection: direction,
      maxLines: 1,
    )..layout();
    final probe = make(100);
    final scale = math.min(maxWidth / probe.width, maxHeight / probe.height);
    probe.dispose();
    return make(100 * scale);
  }

  /// One base size for the whole mushaf, nudged per page (-6%..+8%) so a page
  /// of short lines doesn't look sparse, without a visible jump between pages.
  double _pageFontSize(double base, List<double> widths) {
    final heightLimit = lineHeight / 1.6;
    if (page.isOpening || widths.length < 4) return base;
    widths.sort();
    final typical = widths[(widths.length * _typicalQuantile).floor().clamp(0, widths.length - 1)];
    final fitted = base * size.width * _larger / typical;
    return math.min(fitted.clamp(base * 0.94, base * 1.08), heightLimit);
  }

  double _measure(String text, TextStyle style) {
    final p = _painter(text, style);
    final width = p.width;
    p.dispose();
    return width;
  }

  /// Fits a line as the print does: words close together, slightly narrower
  /// letters on a crowded line, and on a loose line longer joining strokes
  /// (kashida) instead of wide gaps.
  void _placeLine(MushafLine line, double y) {
    var size = fontSize;
    TextStyle styleFor(MushafWord w, double s) => w.isAyahEnd ? _quranStyle(s, MushafColors.gold) : _quranStyle(s);
    var painters = [for (final w in line.words) _painter(w.text, styleFor(w, size))];
    final gaps = painters.length - 1;
    double letters() => painters.fold(0, (sum, p) => sum + p.width);

    var narrow = (this.size.width - gaps * _tightGap * size) / letters();
    if (narrow < _narrowest) {
      for (final p in painters) {
        p.dispose();
      }
      size *= narrow / _narrowest;
      painters = [for (final w in line.words) _painter(w.text, styleFor(w, size))];
      narrow = _narrowest;
    }
    narrow = math.min(narrow, 1);
    var wordsWidth = letters() * narrow;
    final width = this.size.width;

    final natural = wordsWidth + gaps * _normalGap * size;
    final centred = page.isOpening && natural < width || gaps == 0 || natural < width * 0.6;
    if (!centred && width - wordsWidth > gaps * _loosestGap * size) {
      final stroke = _measure(tatweel, _quranStyle(size)) * narrow;
      final room = width - wordsWidth - gaps * _kashidaGap * size;
      final ranks = [for (final w in line.words) w.isAyahEnd ? null : bestKashida(w.text)?.rank];
      final counts = shareKashidas(ranks, stroke > 0 ? (room / stroke).floor() : 0);
      for (var i = 0; i < painters.length; i++) {
        if (counts[i] == 0) continue;
        painters[i].dispose();
        painters[i] = _painter(elongate(line.words[i].text, counts[i]), styleFor(line.words[i], size));
      }
      wordsWidth = letters() * narrow;
    }
    final gap = centred ? _normalGap * size : (width - wordsWidth) / gaps;
    var x = centred ? (width + natural) / 2 : width;
    for (var i = 0; i < painters.length; i++) {
      final w = painters[i].width * narrow;
      x -= w;
      words.add(
        _PlacedWord(
          painters[i],
          Rect.fromLTWH(x, y, w, lineHeight),
          narrow,
          line.words[i].ayah,
          line.words[i].isAyahEnd,
        ),
      );
      x -= gap;
    }
  }
}

class _PlacedWord {
  _PlacedWord(this.painter, this.rect, this.narrow, this.ayah, this.isAyahEnd);

  final TextPainter painter;
  final Rect rect;
  final double narrow;

  /// The [AyahKey] value of the ayah it belongs to.
  final int ayah;
  final bool isAyahEnd;
}

class _Decoration {
  _Decoration(this.y, this.layers);

  final double y;
  final List<TextPainter> layers;
}

/// How a laid-out page sits in the room it is given: the same letters on lines
/// closer together, and a little smaller only when the lines would touch.
class _Fit {
  _Fit(this.layout, this.room)
    : _closer = layout.size.height <= 0
          ? 1
          : math.max(0.0, layout.size.height - room.top - room.bottom) / layout.size.height {
    scale = math.min(1, lineHeight / (layout.fontSize * _closestLines));
  }

  final _PageLayout layout;
  final EdgeInsets room;
  final double _closer;
  late final double scale;

  double get lineHeight => layout.lineHeight * _closer;

  double x(double x) => layout.size.width / 2 + (x - layout.size.width / 2) * scale;

  /// The middle of the line whose top is laid out at [top].
  double middle(double top) => room.top + (top + layout.lineHeight / 2) * _closer;

  int? ayahAt(Offset point) => _closer <= 0
      ? null
      : layout.ayahAt(
          Offset(layout.size.width / 2 + (point.dx - layout.size.width / 2) / scale, (point.dy - room.top) / _closer),
        );
}

class _PagePainter extends CustomPainter {
  _PagePainter(this.layout, {this.band, this.banded, this.stop, this.room})
    : super(repaint: Listenable.merge([band, room]));

  final _PageLayout layout;
  final Animation<double>? band;
  final int? banded;
  final int? stop;
  final ValueListenable<EdgeInsets>? room;

  @override
  void paint(Canvas canvas, Size size) {
    final fit = _Fit(layout, room?.value ?? EdgeInsets.zero);
    final s = fit.scale, lh = fit.lineHeight;
    final shown = band?.value ?? 0;
    final ayah = banded;
    if (ayah != null && shown > 0) {
      final color = MushafColors.band;
      final paint = Paint()..color = color.withValues(alpha: color.a * shown);
      for (final r in layout.linesOf(ayah)) {
        final y = fit.middle(r.top);
        canvas.drawRRect(
          RRect.fromLTRBR(
            fit.x(r.left) - 3,
            y - lh * 0.43,
            fit.x(r.right) + 3,
            y + lh * 0.43,
            Radius.circular(lh * 0.22),
          ),
          paint,
        );
      }
    }
    for (final w in layout.words) {
      final p = w.painter;
      final y = fit.middle(w.rect.top);
      if (w.isAyahEnd && w.ayah == stop) {
        canvas.drawCircle(
          Offset(fit.x(w.rect.center.dx), y),
          math.max(w.rect.width * s * 0.56, layout.fontSize * s * 0.5),
          Paint()..color = MushafColors.stop,
        );
      }
      canvas
        ..save()
        ..translate(fit.x(w.rect.left), y - p.height * s / 2)
        ..scale(w.narrow * s, s);
      p.paint(canvas, Offset.zero);
      canvas.restore();
    }
    // Titles fill their line, so they follow it more closely than the letters.
    final title = math.min(1.0, lh / layout.lineHeight);
    for (final d in layout.decorations) {
      final y = fit.middle(d.y);
      for (final p in d.layers) {
        canvas
          ..save()
          ..translate(size.width / 2 - p.width * s / 2, y - p.height * title / 2)
          ..scale(s, title);
        p.paint(canvas, Offset.zero);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_PagePainter old) => old.layout != layout || old.banded != banded || old.stop != stop;
}

/// A few lines of a page as the mushaf prints them, for a quick look at where
/// a portion starts ([from] a line) or ends ([from] null: the page's last lines).
class MushafLines extends StatelessWidget {
  const MushafLines({super.key, required this.mushaf, required this.pageNumber, this.from, this.count = 3, this.stop});

  final Mushaf mushaf;
  final int pageNumber;
  final int? from;
  final int count;
  final int? stop;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        // The lines of a page this wide, comfortably apart.
        final size = Size(
          box.maxWidth,
          box.maxWidth * _larger / _FontScale.typicalLinePerFontPx * 1.95 * Mushaf.linesPerPage,
        );
        final layout =
            _LayoutCache.get(pageNumber, size) ??
            _LayoutCache.put(pageNumber, size, _PageLayout(mushaf.page(pageNumber), size));
        final lines = layout.page.lines.length;
        final shown = math.min(count, lines);
        final first = (from ?? lines - shown).clamp(0, lines - shown);
        return SizedBox(
          width: size.width,
          height: shown * layout.lineHeight,
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.topCenter,
              minHeight: size.height,
              maxHeight: size.height,
              child: Transform.translate(
                offset: Offset(0, -layout.top - first * layout.lineHeight),
                child: CustomPaint(
                  size: size,
                  painter: _PagePainter(layout, stop: stop),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Lines closer than this many letter sizes would touch.
const _closestLines = 1.5;
const _typicalQuantile = 0.75;
const _larger = 1.10;
const _tightGap = 0.13;
const _normalGap = 0.17;
const _loosestGap = 0.3;
const _kashidaGap = 0.2;
const _narrowest = 0.92;

/// How wide a typical line is per pixel of font size, measured once with the
/// real font, so every page starts from the same font size.
abstract final class _FontScale {
  static double? _perFontPx;

  static double get typicalLinePerFontPx => _perFontPx ?? 17.3;

  static void measure(Iterable<MushafPage> samples) {
    if (_perFontPx != null) return;
    const probe = 100.0;
    const style = TextStyle(fontFamily: MushafFonts.hafs, fontSize: probe, height: 1);
    final widths = <double>[];
    for (final page in samples) {
      for (final line in page.lines.where((l) => l.kind == MushafLineKind.ayah)) {
        final painter = TextPainter(
          text: TextSpan(text: line.words.map((w) => w.text).join(' '), style: style),
          textDirection: TextDirection.rtl,
          maxLines: 1,
        )..layout();
        widths.add(painter.width);
        painter.dispose();
      }
    }
    if (widths.isEmpty) return;
    widths.sort();
    _perFontPx = widths[(widths.length * _typicalQuantile).floor().clamp(0, widths.length - 1)] / probe;
  }
}
