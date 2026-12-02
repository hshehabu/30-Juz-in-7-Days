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
    required this.channelName,
    required this.channelDescription,
  });

  bool get isArabic => languageCode == 'ar';

  static const NotificationCopy en = NotificationCopy._(
    languageCode: 'en',
    portionTitle: 'Today\'s Qur\'an Portion 📖',
    portionBodyTemplate: 'Day {day}: {range}',
    followUpTitle: 'Today\'s portion is still unread 🌙',
    followUpBodyTemplate: 'Day {day}: {range}',
    followUpPagesTemplate: 'Pages left: {pages} · Day {day}: {range}',
    habitTitle: 'Your daily reading 📖',
    habitBody: '«The most beloved deeds to Allah are the most consistent, even if small.» (al-Bukhari 6464)',
    completionTitle: 'Alhamdulillah',
    completionBody: 'You have completed the whole Qur\'an. May Allah accept it from you.',
    channelName: 'Khatmah reminders',
    channelDescription: 'A reminder with each day\'s portion',
  );

  static const NotificationCopy ar = NotificationCopy._(
    languageCode: 'ar',
    portionTitle: 'ورد اليوم من القرآن 📖',
    portionBodyTemplate: 'اليوم {day}: {range}',
    followUpTitle: 'لم يكتمل ورد اليوم 🌙',
    followUpBodyTemplate: 'اليوم {day}: {range}',
    followUpPagesTemplate: 'الصفحات المتبقية: {pages} · اليوم {day}: {range}',
    habitTitle: 'وردك اليومي 📖',
    habitBody: '«أحبّ الأعمال إلى الله أدومها وإن قلّ» (البخاري 6464)',
    completionTitle: 'الحمد لله',
    completionBody: 'أتممت ختم القرآن كاملًا، تقبّل الله منك.',
    channelName: 'تذكيرات الختمة',
    channelDescription: 'تذكير بورد كل يوم',
  );

  static NotificationCopy of(String? languageCode) =>
      languageCode == 'ar' ? ar : en;

  String portionBody(int day, String range) =>
      portionBodyTemplate.replaceAll('{day}', '$day').replaceAll('{range}', range);

  /// Follow-up text; names the pages left when the day was started.
  String followUpBody(int day, String range, {int? pagesLeft}) =>
      (pagesLeft != null && pagesLeft > 0
              ? followUpPagesTemplate.replaceAll('{pages}', '$pagesLeft')
              : followUpBodyTemplate)
          .replaceAll('{day}', '$day')
          .replaceAll('{range}', range);
}
