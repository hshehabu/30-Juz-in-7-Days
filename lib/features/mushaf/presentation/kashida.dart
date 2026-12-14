/// Kashida: how the printed mushaf fills a line that has few words. Instead of
/// wide gaps between the words, a joining stroke (tatweel, U+0640) inside some
/// words is drawn longer. No letter or mark of the text changes; only tatweels
/// are added, between two letters that already join.
library;

const tatweel = 'ـ';

/// Letters that join the letter after them (tatweel included).
const _joinsNext = 'بتثجحخسشصضطظعغفقكلمنهيئىـ';

/// The seen and sad families: the print stretches after these first.
const _seenSad = 'سشصض';

/// Alef forms: lam before one of these is the lam-alef ligature, never split.
const _alefs = 'اأإآٱ';

/// Letters that never join the letter before them.
const _standalone = 'ءۥۦ';

bool _isMark(int c) =>
    (c >= 0x0610 && c <= 0x061A) ||
    (c >= 0x064B && c <= 0x065F) ||
    c == 0x0670 ||
    (c >= 0x06D6 && c <= 0x06DC) ||
    (c >= 0x06DF && c <= 0x06E4) ||
    c == 0x06E7 ||
    c == 0x06E8 ||
    (c >= 0x06EA && c <= 0x06ED);

bool _isArabicLetter(int c) => (c >= 0x0620 && c <= 0x064A) || c == 0x0671 || c == 0x06E5 || c == 0x06E6;

/// The best place in [word] to stretch, as an index into the string (the
/// tatweels go just before it), with its rank: lower is better. Null when the
/// word has no place to stretch.
({int index, int rank})? bestKashida(String word) {
  final units = word.codeUnits;
  // The word's letters (not its marks), with where each starts.
  final letters = <({int char, int at})>[];
  for (var i = 0; i < units.length; i++) {
    final c = units[i];
    if (c == 0x0640 || _isArabicLetter(c)) letters.add((char: c, at: i));
  }
  final bare = String.fromCharCodes(letters.map((l) => l.char));
  // The name of Allah is one ligature (lam, lam, ha): it is never stretched.
  final allah = bare.contains('لله');

  ({int index, int rank})? best;
  for (var k = 0; k + 1 < letters.length; k++) {
    final left = String.fromCharCode(letters[k].char);
    final right = String.fromCharCode(letters[k + 1].char);
    if (!_joinsNext.contains(left) || _standalone.contains(right)) continue;
    if (left == 'ل' && _alefs.contains(right)) continue;
    if (allah && left == 'ل') continue;
    // Skip the marks that sit on the left letter: the stroke comes after them.
    var index = letters[k].at + 1;
    while (index < units.length && _isMark(units[index])) {
      index++;
    }
    // Only between two letters that touch: never across a space or a sign like ۞ or ۩.
    if (index != letters[k + 1].at) continue;
    final int rank;
    if (right == tatweel) {
      rank = 0; // the text already has a stroke here: lengthen it
    } else if (_seenSad.contains(left)) {
      rank = 1;
    } else if (k + 2 == letters.length) {
      rank = 2; // just before the last letter
    } else {
      rank = 3;
    }
    // Among equals, the later place: the print stretches towards the end of a word.
    if (best == null || rank <= best.rank) best = (index: index, rank: rank);
  }
  return best;
}

/// [word] with [count] tatweels at its [bestKashida] place.
String elongate(String word, int count) {
  final place = bestKashida(word);
  if (place == null || count <= 0) return word;
  return word.substring(0, place.index) + tatweel * count + word.substring(place.index);
}

/// Shares [total] tatweels among words that can take them, given each word's
/// [ranks] (null: it can't). The best-ranked words get one each first, then
/// the next, round after round, so the stretching is spread over the line.
List<int> shareKashidas(List<int?> ranks, int total) {
  final counts = List.filled(ranks.length, 0);
  final order = [for (var i = 0; i < ranks.length; i++) if (ranks[i] != null) i]
    ..sort((a, b) => ranks[a]!.compareTo(ranks[b]!));
  if (order.isEmpty) return counts;
  for (var n = 0; n < total; n++) {
    counts[order[n % order.length]]++;
  }
  return counts;
}
