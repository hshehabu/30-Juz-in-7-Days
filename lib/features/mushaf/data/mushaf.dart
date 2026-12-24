import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The 604-page Madani mushaf: the KFGQPC Hafs text, laid out line by line as
/// printed. Built by `tool/build_mushaf.py` into one asset.
const mushafAsset = 'assets/mushaf/mushaf.json';

enum MushafLineKind { ayah, surahTitle, basmala }

/// One word on a page, or the end-of-ayah number after an ayah's last word.
@immutable
class MushafWord {
  const MushafWord(this.text, {this.isAyahEnd = false, this.ayah = 0});

  /// KFGQPC Hafs text, exactly as stored.
  final String text;

  /// The ayah number, which the Hafs font draws as the end-of-ayah ornament.
  final bool isAyahEnd;

  /// The ayah this word belongs to, as an [AyahKey] (0 when unknown).
  final int ayah;
}

/// An ayah as one number: surah * 1000 + ayah, e.g. 40045 for Ghafir 45.
extension type const AyahKey(int value) {
  AyahKey.of(int surah, int ayah) : value = surah * 1000 + ayah;

  int get surah => value ~/ 1000;
  int get ayah => value % 1000;
}

@immutable
class MushafLine {
  const MushafLine({required this.kind, required this.surah, required this.words});

  final MushafLineKind kind;

  /// The surah a title or bismillah line belongs to; 0 on ayah lines.
  final int surah;

  /// Empty on title and bismillah lines.
  final List<MushafWord> words;
}

@immutable
class MushafPage {
  const MushafPage({required this.number, required this.lines});

  final int number;
  final List<MushafLine> lines;

  /// Pages 1 and 2 have fewer lines, centred, as in the printed mushaf.
  bool get isOpening => number <= 2;
}

/// One ayah, for search: where it starts and its words, without the number.
@immutable
class MushafAyah {
  const MushafAyah(this.surah, this.number, this.page, this.text);

  final int surah;
  final int number;

  /// The page its first word is on.
  final int page;
  final String text;
}

class Mushaf {
  Mushaf._(this._words, this._ends, this._pages);

  static const pageCount = 604;
  static const linesPerPage = 15;

  final List<String> _words;
  final Set<int> _ends;
  final List<List<List<int>>> _pages;
  final _built = <int, MushafPage>{};

  static Future<Mushaf>? _loading;

  /// Loads once; later calls share the same mushaf.
  static Future<Mushaf> load({AssetBundle? bundle}) => _loading ??= (bundle ?? rootBundle)
      .loadString(mushafAsset, cache: false)
      .then((raw) => compute(_decode, raw))
      .then(Mushaf.fromJson);

  static Map<String, dynamic> _decode(String raw) => jsonDecode(raw) as Map<String, dynamic>;

  factory Mushaf.fromJson(Map<String, dynamic> json) =>
      Mushaf._((json['w'] as List).cast<String>(), (json['e'] as List).cast<int>().toSet(), [
        for (final page in json['p'] as List) [for (final line in page as List) (line as List).cast<int>()],
      ]);

  MushafPage page(int number) => _built.putIfAbsent(number, () {
    final lines = _pages[(number.clamp(1, pageCount)) - 1];
    return MushafPage(
      number: number,
      lines: [
        for (final [kind, surah, first, last] in lines)
          MushafLine(
            kind: MushafLineKind.values[kind],
            surah: surah,
            words: kind == 0
                ? [
                    for (var id = first; id <= last; id++)
                      MushafWord(_words[id - 1], isAyahEnd: _ends.contains(id), ayah: _wordAyah[id - 1]),
                  ]
                : const [],
          ),
      ],
    );
  });

  /// The ayah ([AyahKey]) of every word, in word order, built on first use.
  late final List<int> _wordAyah = _buildWordAyahs();

  List<int> _buildWordAyahs() {
    final out = List<int>.filled(_words.length, 0);
    var surah = 0;
    var number = 1;
    for (final page in _pages) {
      for (final [kind, s, first, last] in page) {
        if (kind == MushafLineKind.surahTitle.index) {
          surah = s;
          number = 1;
        }
        if (kind != MushafLineKind.ayah.index) continue;
        for (var id = first; id <= last; id++) {
          out[id - 1] = AyahKey.of(surah, number).value;
          if (_ends.contains(id)) number++;
        }
      }
    }
    return out;
  }

  /// The ayahs on page [number], in reading order, as [AyahKey] values.
  List<int> ayahsOn(int number) {
    final out = <int>[];
    for (final line in page(number).lines) {
      for (final w in line.words) {
        if (out.isEmpty || out.last != w.ayah) out.add(w.ayah);
      }
    }
    return out;
  }

  /// Every ayah in order, built on first use.
  late final List<MushafAyah> ayahs = _buildAyahs();

  List<MushafAyah> _buildAyahs() {
    final out = <MushafAyah>[];
    final words = <String>[];
    var surah = 0;
    var number = 0;
    var startPage = 1;
    for (var p = 0; p < _pages.length; p++) {
      for (final [kind, s, first, last] in _pages[p]) {
        if (kind == MushafLineKind.surahTitle.index) {
          surah = s;
          number = 0;
        }
        if (kind != MushafLineKind.ayah.index) continue;
        for (var id = first; id <= last; id++) {
          if (_ends.contains(id)) {
            out.add(MushafAyah(surah, ++number, startPage, words.join(' ')));
            words.clear();
          } else {
            if (words.isEmpty) startPage = p + 1;
            words.add(_words[id - 1]);
          }
        }
      }
    }
    return out;
  }

  /// The ayah after [ayah] on [page], or null when [ayah] ends the page.
  int? ayahAfter(int page, int ayah) {
    final ayahs = ayahsOn(page);
    final i = ayahs.indexOf(ayah);
    return i < 0 || i == ayahs.length - 1 ? null : ayahs[i + 1];
  }

  /// The first words of [ayah] on [page], for a small preview.
  String ayahOpening(int page, int ayah, {int words = 5}) => [
    for (final line in this.page(page).lines)
      if (line.kind == MushafLineKind.ayah)
        for (final w in line.words)
          if (w.ayah == ayah && !w.isAyahEnd) w.text,
  ].take(words).join(' ');

  /// The first words of [number]'s first ayah line, for a small preview.
  String opening(int number, {int words = 5}) {
    final line = page(number).lines.firstWhere(
      (l) => l.kind == MushafLineKind.ayah,
      orElse: () => const MushafLine(kind: MushafLineKind.ayah, surah: 0, words: []),
    );
    return line.words.where((w) => !w.isAyahEnd).take(words).map((w) => w.text).join(' ');
  }
}

final mushafProvider = FutureProvider<Mushaf>((ref) => Mushaf.load());
