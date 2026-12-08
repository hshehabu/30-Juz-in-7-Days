import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:home_widget/home_widget.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/constants/quran_data.dart';
import '../../core/services/notification_service.dart';
import '../../core/services/storage_service.dart';
import '../challenge/data/models/challenge_model.dart';
import '../challenge/domain/entities/challenge.dart';
import '../challenge/domain/entities/day_portion.dart';

/// Called by the Android home-screen widget's "Mark done" button. Runs in a
/// background isolate, so it only uses storage and static helpers.
@pragma('vm:entry-point')
Future<void> homeWidgetInteractivityCallback(Uri? uri) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (uri?.host == 'markdone') {
    final day = int.tryParse(uri!.queryParameters['day'] ?? '');
    if (day != null) {
      await NotificationService.markDayCompletedInBackground(day);
    }
  }
  await HomeWidgetService.refreshFromStorage();
}

/// Localized widget text. The widget is rendered outside the Flutter UI (and
/// refreshed from a background isolate), so easy_localization is unavailable.
class _WidgetCopy {
  final String dayOf;
  final String pages;
  final String continueFrom;
  final String pagesLeft;
  final String readToday;
  final String next;
  final String markDone;
  final String page;
  final String beginsSoon;
  final String startsOn;
  final String completedTitle;
  final String completedBody;
  final String endedTitle;
  final String endedBody;
  final String noKhatmahTitle;
  final String noKhatmahBody;

  const _WidgetCopy({
    required this.dayOf,
    required this.pages,
    required this.continueFrom,
    required this.pagesLeft,
    required this.readToday,
    required this.next,
    required this.markDone,
    required this.page,
    required this.beginsSoon,
    required this.startsOn,
    required this.completedTitle,
    required this.completedBody,
    required this.endedTitle,
    required this.endedBody,
    required this.noKhatmahTitle,
    required this.noKhatmahBody,
  });

  static const en = _WidgetCopy(
    dayOf: 'Day {d} of {n}',
    pages: 'Pages {a}–{b}',
    continueFrom: 'Continue from page {p}',
    pagesLeft: '{p} pages left',
    readToday: 'Completed today',
    next: 'Next: pages {a}–{b}',
    markDone: 'Mark done',
    page: 'Page {p}',
    beginsSoon: 'Your khatmah begins soon',
    startsOn: 'Starts {date}',
    completedTitle: 'Khatmah completed',
    completedBody: 'Alhamdulillah. Open the app to begin the next one.',
    endedTitle: 'Khatmah period ended',
    endedBody: 'Open the app to start a new khatmah.',
    noKhatmahTitle: 'Khatmah',
    noKhatmahBody: 'Start a khatmah',
  );

  static const ar = _WidgetCopy(
    dayOf: 'اليوم {d} من {n}',
    pages: 'الصفحات \u2066{a}–{b}\u2069',
    continueFrom: 'تابع من الصفحة {p}',
    pagesLeft: 'بقيت {p} صفحة',
    readToday: 'اكتمل وِرد اليوم',
    next: 'التالي: الصفحات \u2066{a}–{b}\u2069',
    markDone: 'تمت القراءة',
    page: 'صفحة {p}',
    beginsSoon: 'ختمتك تبدأ قريباً',
    startsOn: 'تبدأ في {date}',
    completedTitle: 'اكتملت الختمة',
    completedBody: 'الحمد لله. افتح التطبيق لبدء ختمة جديدة.',
    endedTitle: 'انتهت مدة الختمة',
    endedBody: 'افتح التطبيق لبدء ختمة جديدة.',
    noKhatmahTitle: 'ختمة',
    noKhatmahBody: 'ابدأ ختمة',
  );

  static _WidgetCopy of(String code) => code == 'ar' ? ar : en;

  String pagesOf(DayPortion p) => pages
      .replaceAll('{a}', '${p.startPage}')
      .replaceAll('{b}', '${p.endPage}');
}

class HomeWidgetService {
  HomeWidgetService._();

  static const String dataKey = 'khatmah_widget';
  static const String qualifiedAndroidName =
      'com.hshehabu.thirtyjuz.KhatmahWidgetProvider';

  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Registers the background handler for the widget's "Mark done" button.
  static Future<void> registerCallback() async {
    if (!_supported) return;
    try {
      await HomeWidget.registerInteractivityCallback(
          homeWidgetInteractivityCallback);
    } catch (_) {}
  }

  /// Pushes the latest challenge state to the home-screen widget.
  static Future<void> update(Challenge? challenge, String languageCode) async {
    if (!_supported) return;
    try {
      final payload = await buildPayload(challenge, languageCode);
      await HomeWidget.saveWidgetData<String>(dataKey, jsonEncode(payload));
      await HomeWidget.updateWidget(qualifiedAndroidName: qualifiedAndroidName);
    } catch (_) {
      // Widget support is optional (e.g. no widget placed, or tests).
    }
  }

  /// Rebuilds the widget from persisted storage (background isolate safe).
  static Future<void> refreshFromStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final storage = StorageService(prefs);
      await storage.reloadFromDisk();
      final raw = storage.getActiveChallengeJson();
      Challenge? challenge;
      if (raw != null) {
        challenge =
            ChallengeModel.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      }
      await update(challenge, storage.languageCode);
    } catch (_) {}
  }

  static String _dateKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// The two ends of what is left to read (of the whole day once it is done).
  static Map<String, dynamic> _route(
      DayPortion portion, _WidgetCopy copy, bool isAr) {
    final from = portion.continueFromPage ?? portion.startPage;
    String page(int p) => copy.page.replaceAll('{p}', '$p');
    return {
      'fromName': QuranData.surahAtTopOf(from).name(isAr),
      'fromPage': page(from),
      'toName': QuranData.surahAtPage(portion.endPage).name(isAr),
      'toPage': page(portion.endPage),
    };
  }

  /// Widget content for every date of the challenge, plus "before" and
  /// "after" states. The native widget picks the entry for the current date,
  /// so the day rolls over at midnight even when the app is not running.
  @visibleForTesting
  static Future<Map<String, dynamic>> buildPayload(
    Challenge? challenge,
    String languageCode,
  ) async {
    final copy = _WidgetCopy.of(languageCode);
    final isAr = languageCode == 'ar';

    /// [range] is the big line (what to read) and [detail] the small one
    /// under it in the one-row widget. The taller widget shows [header] on
    /// its own line, so it uses [sub]: the detail without the day. With a
    /// [portion] it shows where the reading starts and ends instead, as on
    /// the app's Today card.
    Map<String, dynamic> entry({
      required String header,
      required String range,
      required String detail,
      String? sub,
      int progress = 0,
      bool showProgress = false,
      bool canMark = false,
      int day = 0,
      DayPortion? portion,
    }) =>
        {
          'rtl': isAr,
          'header': header,
          'range': range,
          'detail': detail,
          'sub': sub ?? detail,
          'progress': progress,
          'showProgress': showProgress,
          'canMark': canMark,
          'day': day,
          'markLabel': copy.markDone,
          'done': portion != null && portion.isCompleted,
          if (portion != null) ..._route(portion, copy, isAr),
        };

    if (challenge == null) {
      final empty = entry(
        header: copy.noKhatmahTitle,
        range: copy.noKhatmahBody,
        detail: '',
      );
      return {
        'start': '',
        'end': '',
        'dates': <String, dynamic>{},
        'before': empty,
        'after': empty,
      };
    }

    final total = challenge.totalDays;
    final read = challenge.pagesRead;
    final percent =
        challenge.totalPages == 0 ? 0 : (read * 100 / challenge.totalPages).floor();

    final completedEntry = entry(
      header: copy.completedTitle,
      range: copy.completedTitle,
      detail: copy.completedBody,
      progress: 100,
      showProgress: true,
    );

    DayPortion? nextOpenAfter(int dayNumber) {
      for (final q in challenge.portions) {
        if (q.dayNumber > dayNumber && !q.isCompleted) return q;
      }
      return null;
    }

    final dates = <String, dynamic>{};
    for (final p in challenge.portions) {
      final date = challenge.dateForDay(p.dayNumber);
      if (challenge.isAllPortionsCompleted) {
        dates[_dateKey(date)] = completedEntry;
        continue;
      }
      final header = copy.dayOf
          .replaceAll('{d}', '${p.dayNumber}')
          .replaceAll('{n}', '$total');
      final surahs = isAr ? p.rangeDisplayAr : p.rangeDisplay;
      final String range;
      final String detail;
      final String sub;
      if (p.isCompleted) {
        // Done for today: show what comes next instead of a dead end.
        final next = nextOpenAfter(p.dayNumber);
        range = copy.readToday;
        detail = next == null
            ? header
            : copy.next
                .replaceAll('{a}', '${next.startPage}')
                .replaceAll('{b}', '${next.endPage}');
        sub = detail == header ? surahs : detail;
      } else if (p.continueFromPage case final from?) {
        range = copy.continueFrom.replaceAll('{p}', '$from');
        sub = copy.pagesLeft.replaceAll('{p}', '${p.pagesLeft}');
        detail = '$header · $sub';
      } else {
        range = copy.pagesOf(p);
        sub = surahs;
        detail = '$header · $sub';
      }
      dates[_dateKey(date)] = entry(
        header: header,
        range: range,
        detail: detail,
        sub: sub,
        progress: percent,
        showProgress: true,
        canMark: !p.isCompleted,
        day: p.dayNumber,
        portion: p,
      );
    }

    String startLabel;
    try {
      await initializeDateFormatting(languageCode);
      startLabel = DateFormat(isAr ? 'd MMMM' : 'MMMM d', languageCode)
          .format(challenge.startDate);
    } catch (_) {
      startLabel = _dateKey(challenge.startDate);
    }
    final first = challenge.portions.first;

    return {
      'start': _dateKey(challenge.startDate),
      'end': _dateKey(challenge.dateForDay(challenge.portions.length)),
      'dates': dates,
      'before': entry(
        header: copy.beginsSoon,
        range: copy.pagesOf(first),
        detail: copy.startsOn.replaceAll('{date}', startLabel),
        portion: first,
      ),
      'after': challenge.isAllPortionsCompleted
          ? completedEntry
          : entry(
              header: copy.endedTitle,
              range: copy.endedTitle,
              detail: copy.endedBody,
              progress: percent,
              showProgress: true,
            ),
    };
  }
}
