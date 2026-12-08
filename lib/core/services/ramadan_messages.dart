import '../constants/ramadan.dart';

/// A moment of Ramadan worth a short message.
enum RamadanMoment { month, week, eve, lastTen, ending, after }

/// A short notification as Ramadan comes near, and as it goes. The dates are
/// only expected ones, so no message depends on the exact day.
class RamadanMessage {
  final int id;
  final DateTime when;
  final RamadanMoment moment;

  /// A khatmah is being read that day, so the message doesn't suggest
  /// starting one.
  final bool reading;

  const RamadanMessage({
    required this.id,
    required this.when,
    required this.moment,
    required this.reading,
  });

  static const int _idOffset = 300;

  /// The messages of the Ramadan going on or coming next, and of the one
  /// after it, so they keep arriving when the app isn't opened for months.
  /// [from] and [to] are the first and last day of the khatmah being read.
  static List<RamadanMessage> plan({
    required DateTime now,
    DateTime? from,
    DateTime? to,
  }) {
    final result = <RamadanMessage>[];
    // Looked up from last week, for the message just after Ramadan.
    var ramadan = Ramadan.around(DateTime(now.year, now.month, now.day - 7));
    for (var i = 0; i < 2 && ramadan != null; i++) {
      final r = ramadan;
      DateTime at(DateTime day, int offset, [int hour = 10]) =>
          DateTime(day.year, day.month, day.day + offset, hour);
      final times = {
        RamadanMoment.month: at(r.start, -30),
        RamadanMoment.week: at(r.start, -7),
        RamadanMoment.eve: at(r.start, -1),
        // The night of the 21st begins at sunset on the 20th day.
        RamadanMoment.lastTen: at(r.start, 19, 17),
        RamadanMoment.ending: at(r.start, 25),
        // Past Eid, whichever day it falls on.
        RamadanMoment.after: at(r.last, 4),
      };
      for (final MapEntry(key: moment, value: time) in times.entries) {
        if (!time.isAfter(now)) continue;
        final day = DateTime(time.year, time.month, time.day);
        result.add(
          RamadanMessage(
            id: _idOffset + i * 10 + moment.index,
            when: time,
            moment: moment,
            reading:
                from != null &&
                to != null &&
                !day.isBefore(from) &&
                !day.isAfter(to),
          ),
        );
      }
      ramadan = Ramadan.around(
        DateTime(r.last.year, r.last.month, r.last.day + 1),
      );
    }
    return result;
  }

  ({String title, String body}) text({required bool isArabic}) =>
      isArabic ? _ar : _en;

  ({String title, String body}) get _en => switch (moment) {
    RamadanMoment.month => (
      title: 'Ramadan is about a month away 🌙',
      body: reading
          ? 'Your khatmah is a beautiful way to prepare.'
          : 'Start a khatmah now and enter it with the Qur\'an.',
    ),
    RamadanMoment.week => (
      title: 'Ramadan is about a week away 🌙',
      body: reading
          ? 'Keep going, and welcome it with a ready heart.'
          : 'A few pages a day will get your heart ready.',
    ),
    RamadanMoment.eve => (
      title: 'Ramadan is almost here 🌙',
      body: reading
          ? 'The month of the Qur\'an, and your khatmah goes with you.'
          : 'The month of the Qur\'an. Plan your khatmah.',
    ),
    RamadanMoment.lastTen => (
      title: 'The last ten nights are here ✨',
      body: 'Seek Laylat al-Qadr, and give the Qur\'an part of your night.',
    ),
    RamadanMoment.ending => (
      title: 'Ramadan is almost over',
      body: reading
          ? 'A few days left for your khatmah. Make them count.'
          : 'A few days left. Spend them with the Qur\'an.',
    ),
    RamadanMoment.after => (
      title: 'Ramadan has passed, the Qur\'an stays',
      body: reading
          ? 'Keep your daily portion going.'
          : 'Start a new khatmah, even with a few pages a day.',
    ),
  };

  ({String title, String body}) get _ar => switch (moment) {
    RamadanMoment.month => (
      title: 'بقي على رمضان نحو شهر 🌙',
      body: reading
          ? 'ختمتك هذه خير استعداد له.'
          : 'ابدأ ختمة الآن، وادخله والقرآن معك.',
    ),
    RamadanMoment.week => (
      title: 'بقي على رمضان نحو أسبوع 🌙',
      body: reading
          ? 'واصل وِردك، واستقبله بقلب مستعد.'
          : 'صفحات قليلة كل يوم تهيّئ قلبك له.',
    ),
    RamadanMoment.eve => (
      title: 'رمضان على الأبواب 🌙',
      body: reading
          ? 'أقبل شهر القرآن، وختمتك معك.'
          : 'أقبل شهر القرآن. جهّز ختمتك.',
    ),
    RamadanMoment.lastTen => (
      title: 'أقبلت العشر الأواخر ✨',
      body: 'تحرَّ ليلة القدر، واجعل للقرآن نصيبًا من ليلك.',
    ),
    RamadanMoment.ending => (
      title: 'أوشك رمضان أن ينقضي',
      body: reading
          ? 'بقيت أيام قليلة لختمتك، فاغتنمها.'
          : 'بقيت أيام قليلة، فاغتنمها مع القرآن.',
    ),
    RamadanMoment.after => (
      title: 'انقضى رمضان، والقرآن باقٍ معك',
      body: reading
          ? 'واصل وِردك كل يوم.'
          : 'ابدأ ختمة جديدة، ولو بصفحات قليلة كل يوم.',
    ),
  };
}
