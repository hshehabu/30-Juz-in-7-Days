import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/quran_data.dart';
import 'mushaf.dart';

/// Arabic made comparable for search: marks dropped, letter forms merged, so
/// the Uthmani spelling is found by the usual one (ٱلصَّلَوٰةَ by الصلاة,
/// ٱلرَّحۡمَٰنِ by الرحمن). Alefs are dropped on both sides, as the two
/// spellings differ most there.
String normalizeArabic(String input) {
  final s = input
      // وٰ and ىٰ are written ا and ى today.
      .replaceAll('وٰ', 'ا')
      .replaceAll('ىٰ', 'ى');
  final out = StringBuffer();
  var space = false;
  for (final c in s.runes) {
    if (c == 0x20 || c == 0x0A || c == 0x09) {
      space = out.isNotEmpty;
      continue;
    }
    // Harakat, Quranic marks, tatweel.
    if ((c >= 0x0610 && c <= 0x061A) ||
        (c >= 0x064B && c <= 0x0653) ||
        (c >= 0x0656 && c <= 0x065F) ||
        c == 0x0670 ||
        c == 0x0655 ||
        (c >= 0x06D6 && c <= 0x06ED) ||
        (c >= 0x08D3 && c <= 0x08FF) ||
        c == 0x0640) {
      continue;
    }
    final int letter;
    switch (c) {
      case 0x0627 || 0x0671 || 0x0623 || 0x0625 || 0x0622:
        continue; // alefs
      case 0x0649 || 0x06CC || 0x0626 || 0x0654:
        letter = 0x064A; // ى ی ئ and a lone hamza seat → ي
      case 0x0629:
        letter = 0x0647; // ة → ه
      case 0x0624:
        letter = 0x0648; // ؤ → و
      case >= 0x0660 && <= 0x0669:
        letter = c - 0x0660 + 0x30; // Arabic-Indic digits
      default:
        letter = c;
    }
    if (space) out.write(' ');
    space = false;
    out.writeCharCode(letter);
  }
  return out.toString().toLowerCase();
}

List<String> _normalizeAll(List<String> texts) => [for (final t in texts) normalizeArabic(t)];

/// What a search found: surahs by name or number, an ayah by "2:255", and
/// ayahs by their words.
class MushafResults {
  const MushafResults({this.surahs = const [], this.ayahs = const [], this.more = false});

  final List<SurahInfo> surahs;
  final List<MushafAyah> ayahs;

  /// More ayahs matched than are listed.
  final bool more;

  bool get isEmpty => surahs.isEmpty && ayahs.isEmpty;
}

class MushafSearch {
  MushafSearch._(this._ayahs, this._normalized);

  final List<MushafAyah> _ayahs;
  final List<String> _normalized;

  /// Prepares the ayahs off the main thread.
  static Future<MushafSearch> build(Mushaf mushaf) async {
    final ayahs = mushaf.ayahs;
    final normalized = await compute(_normalizeAll, [for (final a in ayahs) a.text]);
    return MushafSearch._(ayahs, normalized);
  }

  static final _reference = RegExp(r'^(\d{1,3})\s*[:.,/\s]\s*(\d{1,3})$');

  MushafResults find(String query, {int limit = 150}) {
    final q = normalizeArabic(query.trim());
    if (q.isEmpty) return const MushafResults();

    // "2:255" or "2 255": that ayah, and its surah.
    final ref = _reference.firstMatch(q);
    if (ref != null) {
      final surah = int.parse(ref.group(1)!);
      final number = int.parse(ref.group(2)!);
      final hit = _ayahs.where((a) => a.surah == surah && a.number == number);
      return MushafResults(
        surahs: [if (surah >= 1 && surah <= 114) QuranData.surah(surah)],
        ayahs: hit.toList(),
      );
    }

    final number = int.tryParse(q);
    final latin = query.trim().toLowerCase().replaceAll('-', ' ');
    final surahs = [
      for (final s in QuranData.surahs)
        if (s.number == number ||
            (number == null &&
                (normalizeArabic(s.nameAr).contains(q) ||
                    (latin.length >= 2 && s.nameEn.toLowerCase().replaceAll('-', ' ').contains(latin)))))
          s,
    ];

    final ayahs = <MushafAyah>[];
    var more = false;
    // One letter finds too much to be useful.
    if (number == null && q.replaceAll(' ', '').length >= 2) {
      for (var i = 0; i < _ayahs.length; i++) {
        if (!_normalized[i].contains(q)) continue;
        if (ayahs.length == limit) {
          more = true;
          break;
        }
        ayahs.add(_ayahs[i]);
      }
    }
    return MushafResults(surahs: surahs, ayahs: ayahs, more: more);
  }
}

final mushafSearchProvider = FutureProvider<MushafSearch>((ref) async {
  return MushafSearch.build(await ref.watch(mushafProvider.future));
});
