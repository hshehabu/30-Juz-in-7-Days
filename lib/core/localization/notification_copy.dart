/// Localized notification text.
///
/// Notifications are scheduled outside the widget tree (and completion may be
/// recorded from a background isolate), so `easy_localization` lookups
/// are not available there. This small table mirrors the app languages.
class NotificationCopy {
  final String languageCode;
  final String portionTitle;
  final String portionBodyTemplate;
  final String followUpTitle;
  final String followUpBodyTemplate;
  final String followUpPagesTemplate;
  final String habitTitle;
  final String habitBody;
  final String completionTitle;
  final String completionBody;
  final String readAction;
  final String laterAction;
  final String channelName;
  final String channelDescription;

  const NotificationCopy._({
    required this.languageCode,
    required this.portionTitle,
    required this.portionBodyTemplate,
    required this.followUpTitle,
    required this.followUpBodyTemplate,
    required this.followUpPagesTemplate,
    required this.habitTitle,
    required this.habitBody,
    required this.completionTitle,
    required this.completionBody,
    required this.readAction,
    required this.laterAction,
    required this.channelName,
    required this.channelDescription,
  });

  bool get isArabic => languageCode == 'ar';

  static const NotificationCopy en = NotificationCopy._(
    languageCode: 'en',
    portionTitle: 'Today\'s Qur\'an Portion 📖',
    portionBodyTemplate: 'Day {day} · pages {from}–{to} · {range}',
    followUpTitle: 'Today\'s portion is still unread 🌙',
    followUpBodyTemplate: 'Day {day} · pages {from}–{to} · {range}',
    followUpPagesTemplate: '{pages} pages left · continue from page {next}',
    habitTitle: 'Your daily reading 📖',
    habitBody: '«The most beloved deeds to Allah are the most consistent, even if small.» (al-Bukhari 6464)',
    completionTitle: 'Alhamdulillah',
    completionBody: 'You have completed the whole Qur\'an. May Allah accept it from you.',
    readAction: 'Read now',
    laterAction: 'Remind in an hour',
    channelName: 'Khatmah reminders',
    channelDescription: 'A reminder with each day\'s portion',
  );

  static const NotificationCopy ar = NotificationCopy._(
    languageCode: 'ar',
    portionTitle: 'ورد اليوم من القرآن 📖',
    portionBodyTemplate: 'اليوم {day} · الصفحات \u2066{from}–{to}\u2069 · {range}',
    followUpTitle: 'لم يكتمل ورد اليوم 🌙',
    followUpBodyTemplate: 'اليوم {day} · الصفحات \u2066{from}–{to}\u2069 · {range}',
    followUpPagesTemplate: 'بقيت {pages} صفحة · تابع من الصفحة {next}',
    habitTitle: 'وردك اليومي 📖',
    habitBody: '«أحبّ الأعمال إلى الله أدومها وإن قلّ» (البخاري 6464)',
    completionTitle: 'الحمد لله',
    completionBody: 'أتممت ختم القرآن كاملًا، تقبّل الله منك.',
    readAction: 'اقرأ الآن',
    laterAction: 'ذكّرني بعد ساعة',
    channelName: 'تذكيرات الختمة',
    channelDescription: 'تذكير بورد كل يوم',
  );

  static NotificationCopy of(String? languageCode) =>
      languageCode == 'ar' ? ar : en;

  /// "Day 3 · pages 208–281 · Yunus → An-Nahl": the pages first, the surahs
  /// for context.
  String portionBody(
    int day,
    String range, {
    required int from,
    required int to,
  }) =>
      _fill(portionBodyTemplate, day: day, range: range, from: from, to: to);

  /// Follow-up text. Once the day is started it says how much is left and
  /// where to pick up; otherwise it repeats the day's pages.
  String followUpBody(
    int day,
    String range, {
    required int from,
    required int to,
    int? pagesLeft,
    int? nextPage,
  }) {
    if (pagesLeft != null && pagesLeft > 0 && nextPage != null) {
      return followUpPagesTemplate
          .replaceAll('{pages}', '$pagesLeft')
          .replaceAll('{next}', '$nextPage');
    }
    return _fill(followUpBodyTemplate,
        day: day, range: range, from: from, to: to);
  }

  static String _fill(
    String template, {
    required int day,
    required String range,
    required int from,
    required int to,
  }) =>
      template
          .replaceAll('{day}', '$day')
          .replaceAll('{from}', '$from')
          .replaceAll('{to}', '$to')
          .replaceAll('{range}', range);
}
