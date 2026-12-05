import '../../../../core/constants/khatmah_plan.dart';

/// Several khatmahs read back to back within fixed dates, e.g. three in
/// Ramadan. Only the current khatmah exists as a challenge; the series
/// remembers how many there are, which one this is, and the last day.
///
/// When one khatmah is finished (or its days run out), the next starts the
/// following day and shares out the days left between the khatmahs left,
/// so finishing early gives the rest more time.
class KhatmahSeries {
  /// How many khatmahs in all.
  final int total;

  /// Which one is being read now, from 1.
  final int index;

  /// The last day of the whole period.
  final DateTime end;

  const KhatmahSeries({
    required this.total,
    required this.index,
    required this.end,
  });

  bool get hasNext => index < total;

  KhatmahSeries next() =>
      KhatmahSeries(total: total, index: index + 1, end: end);

  /// Calendar days from [from] to [to], both included. Counted on dates, so
  /// a daylight-saving change can't lose a day.
  static int daysInclusive(DateTime from, DateTime to) {
    final a = DateTime.utc(from.year, from.month, from.day);
    final b = DateTime.utc(to.year, to.month, to.day);
    return b.difference(a).inDays + 1;
  }

  /// Length of a khatmah that starts on [start] when [count] khatmahs, this
  /// one included, must fit by [end]. Earlier ones take the extra day when
  /// the days don't share out evenly.
  static int lengthFor(DateTime start, DateTime end, int count) {
    final days = daysInclusive(start, end);
    if (count < 1) return KhatmahPlan.clampDays(days);
    return KhatmahPlan.clampDays((days / count).ceil());
  }

  Map<String, dynamic> toJson() => {
        'total': total,
        'index': index,
        'end': '${end.year.toString().padLeft(4, '0')}-'
            '${end.month.toString().padLeft(2, '0')}-'
            '${end.day.toString().padLeft(2, '0')}',
      };

  static KhatmahSeries? fromJson(Object? json) {
    if (json is! Map) return null;
    final total = json['total'];
    final index = json['index'];
    final end = DateTime.tryParse('${json['end']}');
    if (total is! int || index is! int || end == null) return null;
    if (total < 2 || index < 1 || index > total) return null;
    return KhatmahSeries(
      total: total,
      index: index,
      end: DateTime(end.year, end.month, end.day),
    );
  }
}
