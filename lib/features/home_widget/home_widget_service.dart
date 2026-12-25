import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:home_widget/home_widget.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/khatmah_plan.dart';
import '../../core/constants/quran_data.dart';
import '../../core/localization/locale_keys.g.dart';
import '../../core/services/notification_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/utils/date_utils.dart';
import '../challenge/data/datasources/challenge_local_data_source.dart';
import '../challenge/data/models/challenge_model.dart';
import '../challenge/data/repositories/challenge_repository_impl.dart';
import '../challenge/domain/entities/challenge.dart';
import '../challenge/domain/entities/day_portion.dart';
import '../challenge/domain/entities/reading_activity.dart';
import '../challenge/domain/repositories/challenge_repository.dart';
import '../challenge/presentation/widgets/reading_plan.dart' show surahSpan;
import '../kahf/kahf_friday.dart';
import '../mushaf/data/mushaf.dart';
import '../mushaf/presentation/read_in_mushaf_tile.dart';

Future<void> _taps = Future.value();
int _waiting = 0;

/// Called for a tick on a home screen widget, which already shows it. Runs in
/// a background isolate, so it only uses storage. One tick at a time: each
/// reads what the one before it saved.
@pragma('vm:entry-point')
Future<void> homeWidgetInteractivityCallback(Uri? uri) {
  WidgetsFlutterBinding.ensureInitialized();
  _waiting++;
  return _taps = _taps.then((_) async {
    try {
      final storage = StorageService(await SharedPreferences.getInstance());
      await storage.reloadFromDisk();
      if (uri != null) await HomeWidgetService.act(uri, storage, NotificationService());
      // With another tick waiting, this would show it undone for a moment.
      if (_waiting == 1) await HomeWidgetService.update(storage);
    } catch (_) {
      // Best effort: the app shows what was saved.
    } finally {
      _waiting--;
    }
  });
}

/// Prepares what the home screen widgets show, and saves what is ticked on
/// them. They are drawn by Android without the app running, so the words for
/// every coming day, before and after a tick, are written ahead.
class HomeWidgetService {
  HomeWidgetService._();

  static const String dataKey = 'khatmah_widget';
  static const _providers = ['KhatmahWidgetProvider', 'SittingsWidgetProvider', 'MapWidgetProvider'];

  /// Days written ahead; the widgets ask for more when they run out.
  static const _daysAhead = 21;

  /// Days left written ahead once the last day has passed.
  static const _daysLeftShown = 7;

  /// Weeks on the widest reading map.
  static const _mapWeeks = 27;

  static bool get _supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void> registerCallback() async {
    if (!_supported) return;
    try {
      await HomeWidget.registerInteractivityCallback(homeWidgetInteractivityCallback);
    } catch (_) {}
  }

  /// Calls [open] with the day whose reading was tapped on a widget, now (the
  /// tap that opened the app) and later.
  static Future<VoidCallback?> onRead(ValueChanged<int> open) async {
    if (!_supported) return null;
    void handle(Uri? uri) {
      final day = uri?.host == 'read' ? int.tryParse(uri!.queryParameters['day'] ?? '') : null;
      if (day != null) open(day);
    }

    try {
      final taps = HomeWidget.widgetClicked.listen(handle, onError: (_) {});
      handle(await HomeWidget.initiallyLaunchedFromHomeWidget());
      return taps.cancel;
    } catch (_) {
      return null;
    }
  }

  /// Shows on the widgets what is in [storage].
  static Future<void> update(StorageService storage) async {
    if (!_supported) return;
    try {
      final active = storage.getActiveChallengeJson();
      final payload = await buildPayload(
        active == null ? null : _decode(active),
        storage.languageCode,
        mushaf: await Mushaf.load(),
        kahf: KahfFriday.from(storage),
        history: [for (final json in storage.getHistoryJsonList()) ?_decode(json)],
        sittings: storage.readingPlanParts > 0,
      );
      await HomeWidget.saveWidgetData<String>(dataKey, jsonEncode(payload));
      for (final name in _providers) {
        await HomeWidget.updateWidget(qualifiedAndroidName: 'com.hshehabu.thirtyjuz.$name');
      }
    } catch (_) {
      // Widgets are optional (none placed, or tests).
    }
  }

  static Challenge? _decode(String json) {
    try {
      return ChallengeModel.fromJson(jsonDecode(json) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// Saves what [uri], a tap on a widget, marks as read or unread.
  @visibleForTesting
  static Future<void> act(Uri uri, StorageService storage, NotificationService notifications) async {
    int? number(String name) => int.tryParse(uri.queryParameters[name] ?? '');
    final read = number('read') == 1;
    if (uri.host == 'kahf') {
      final now = DateTime.now();
      final kahf = KahfFriday.from(storage);
      // A tap from a Friday that has passed.
      if (uri.queryParameters['date'] != AppDateUtils.key(now)) return;
      await kahf.reading(KahfFriday.marked(kahf.portionOn(now), read: read, now: now), now).store(storage);
      return;
    }
    final day = number('day');
    if (day == null) return;
    final repository = ChallengeRepositoryImpl(
      localDataSource: ChallengeLocalDataSourceImpl(storage),
      notificationService: notifications,
      storageService: storage,
    );
    try {
      await notifications.initialize(languageCode: storage.languageCode);
    } catch (_) {} // Reminders are best effort; the reading still counts.
    switch (uri.host) {
      // "markdone" is on widgets drawn by an older version.
      case 'mark' || 'markdone':
        await repository.markDayCompleted(day);
      case 'undo':
        await repository.undoDayCompletion(day);
      case 'sitting':
        final part = number('part');
        if (part != null) await _setSitting(repository, day, part, read: read);
    }
  }

  static Future<void> _setSitting(ChallengeRepository repository, int day, int part, {required bool read}) async {
    final challenge = await repository.getActiveChallenge();
    final portion = challenge?.portions.where((p) => p.dayNumber == day).firstOrNull;
    if (portion == null || part >= portion.parts.length) return;
    final done = {
      for (final p in portion.parts)
        if (p.index != part && (portion.isCompleted || portion.readPartIndexes.contains(p.index))) p.index,
      if (read) part,
    };
    if (done.length == portion.parts.length) {
      await repository.markDayCompleted(day);
      return;
    }
    if (portion.isCompleted) await repository.undoDayCompletion(day);
    // Pages up to the bookmark count as read: it goes back to before this
    // sitting, and those after it stay ticked.
    final bookmark = portion.isCompleted ? portion.endPage : portion.validBookmark;
    final start = portion.parts[part].startPage;
    if (!read && bookmark != null && bookmark >= start) {
      await repository.updateBookmark(day, start > portion.startPage ? start - 1 : null);
    }
    await repository.updateReadParts(day, done.toList());
  }

  /// All the widgets show, in the language of [languageCode].
  @visibleForTesting
  static Future<Map<String, dynamic>> buildPayload(
    Challenge? challenge,
    String languageCode, {
    Mushaf? mushaf,
    KahfFriday kahf = const KahfFriday(),
    List<Challenge> history = const [],
    bool sittings = true,
    DateTime? now,
  }) async {
    final words = await _Words.load(languageCode);
    final today = AppDateUtils.dateOnly(now ?? DateTime.now());
    final states = _States(words, mushaf, sittings: sittings);
    return {
      'v': 2,
      'rtl': languageCode == 'ar',
      'mark': words(LocaleKeys.day_detail.mark_completed),
      'undo': words(LocaleKeys.home.undo),
      ..._days(challenge, words, states, today, languageCode),
      'kahf': ?_kahf(kahf, challenge, words, today),
      'map': _map([?challenge, ...history], kahf, words, today),
    };
  }

  /// Each date has what it shows and what it shows once ticked (or the other
  /// way round), and "at" says which one it is.
  static Map<String, dynamic> _days(
    Challenge? challenge,
    _Words words,
    _States states,
    DateTime today,
    String languageCode,
  ) {
    Map<String, dynamic> only(Map<String, dynamic> state) => {
      'at': 0,
      'states': [state],
    };
    if (challenge == null || challenge.portions.isEmpty) {
      final none = only(states.message(words(LocaleKeys.widget.start), words(LocaleKeys.common.app_name)));
      return {'start': '', 'end': '', 'dates': <String, dynamic>{}, 'before': none, 'after': none};
    }

    final last = DateTime(today.year, today.month, today.day + _daysAhead);
    final dates = <String, dynamic>{
      for (final p in challenge.portions)
        if (challenge.dateForDay(p.dayNumber) case final date when !date.isBefore(today) && !date.isAfter(last))
          AppDateUtils.key(date): {
            'at': p.isCompleted ? 1 : 0,
            'states': [states.open(challenge, p), states.done(challenge, p)],
          },
    };

    // After the last day: each day left, one after the other as it is ticked.
    final after = <Map<String, dynamic>>[];
    var rest = challenge;
    final unfinished = challenge.unfinishedPortions;
    for (final p in unfinished.take(_daysLeftShown)) {
      after.add(states.open(rest, p, daysPassed: true));
      rest = _States.read(rest, p);
    }
    final first = challenge.portions.first;
    return {
      'start': AppDateUtils.key(challenge.startDate),
      'end': AppDateUtils.key(challenge.dateForDay(challenge.portions.length)),
      'dates': dates,
      'before': only(
        states.message(
          words.isArabic ? first.rangeDisplayAr : first.rangeDisplay,
          words(LocaleKeys.widget.starts_on, [AppDateUtils.formatDate(challenge.startDate, languageCode)]),
        ),
      ),
      'after': {
        'at': 0,
        'states': [...after, if (unfinished.length <= _daysLeftShown) states.completed()],
      },
    };
  }

  /// Friday's Al-Kahf as a reading of its own.
  static Map<String, dynamic>? _kahf(KahfFriday kahf, Challenge? challenge, _Words words, DateTime today) {
    if (!kahf.enabled) return null;
    final portion = kahf.portionOn(today);
    final done = portion.isCompleted || portion.pagesLeft == 0;
    final key = AppDateUtils.key(today);
    return {
      'label': words(LocaleKeys.kahf.surah),
      'detail': words(LocaleKeys.kahf.friday),
      'pages': words.pageSpan(portion.startPage, portion.endPage),
      if (done) 'doneOn': key,
      if (!done && portion.pagesReadHere > 0) 'left': {key: words.pagesLeft(portion.pagesLeft)},
      // Inside that day's portion already.
      'skip': [
        for (final p in challenge?.portions ?? const <DayPortion>[])
          if (p.pageRange.contains(KhatmahPlan.kahf)) AppDateUtils.key(challenge!.dateForDay(p.dayNumber)),
      ],
    };
  }

  /// Every day with reading, from 1 (a little) to 4, and a line for each month.
  static Map<String, dynamic> _map(List<Challenge> khatmahs, KahfFriday kahf, _Words words, DateTime today) {
    final activity = ReadingActivity.from(khatmahs, others: kahf.readOn);
    final from = DateTime(today.year, today.month, today.day - _mapWeeks * 7);
    final recent = {
      for (final MapEntry(key: day, value: pages) in activity.pagesByDay.entries)
        if (pages > 0 && !day.isBefore(from)) day: pages,
    };
    final most = recent.values.fold(1, (a, b) => a > b ? a : b);
    final month = activity.pagesInMonth(today.year, today.month);
    final name = words.month(today);
    return {
      'title': words(LocaleKeys.widget.map),
      'months': {AppDateUtils.key(today).substring(0, 7): month == 0 ? name : '$name · ${words.pages(month)}'},
      'days': {
        for (final MapEntry(key: day, value: pages) in recent.entries)
          AppDateUtils.key(day): (pages * 4 / most).ceil().clamp(1, 4),
      },
    };
  }
}

/// What a day shows on the widgets.
class _States {
  const _States(this.words, this.mushaf, {required this.sittings});

  final _Words words;
  final Mushaf? mushaf;

  /// Whether days are read in sittings; else a day is one row.
  final bool sittings;

  static Challenge read(Challenge challenge, DayPortion day) => challenge.copyWith(
    portions: [
      for (final p in challenge.portions)
        p.dayNumber == day.dayNumber ? p.copyWith(isCompleted: true, completedAt: p.completedAt ?? DateTime.now()) : p,
    ],
  );

  String _day(DayPortion p) => words(LocaleKeys.common.day_number, ['${p.dayNumber}']);

  /// The exact ayah reading goes on from, its page and its first words.
  ({String place, String page, String ayah}) _place(DayPortion p) {
    final (:page, :ayah) = readingPlace(mushaf, p);
    final first = ayah ?? mushaf?.ayahsOn(page).firstOrNull;
    return (
      place: first == null
          ? QuranData.surahAtTopOf(page).name(words.isArabic)
          : '${QuranData.surah(first ~/ 1000).name(words.isArabic)} ${first % 1000}',
      page: words(LocaleKeys.common.page_number, ['$page']),
      ayah: mushaf?.opening(page, from: ayah, words: 30) ?? '',
    );
  }

  Map<String, dynamic> message(String title, String detail, {int? percent}) => {
    'title': title,
    'detail': detail,
    'percent': ?percent,
  };

  /// "title" and "detail" are its two lines, over the place to read from; where
  /// there is only room for two lines, "row" and "rowDetail" have the place.
  Map<String, dynamic> open(Challenge challenge, DayPortion p, {bool daysPassed = false}) {
    final at = _place(p);
    final left = words.pagesLeft(p.pagesLeft);
    return {
      'day': p.dayNumber,
      'tick': 'mark',
      'title': daysPassed ? words.pagesLeft(challenge.unfinishedPortions.fold(0, (sum, p) => sum + p.pagesLeft)) : left,
      'detail': daysPassed ? _day(p) : words(LocaleKeys.widget.day_of, ['${p.dayNumber}', '${challenge.totalDays}']),
      'row': at.place,
      'rowDetail': '${at.page} · $left',
      'place': '${at.place} · ${at.page}',
      'ayah': at.ayah,
      'percent': challenge.percentRead,
      'rows': _rows(p),
    };
  }

  /// Once the day is ticked, with what comes next.
  Map<String, dynamic> done(Challenge challenge, DayPortion p) {
    final after = read(challenge, p);
    final undo = {'day': p.dayNumber, 'tick': 'done'};
    final day = words(LocaleKeys.widget.day_of, ['${p.dayNumber}', '${challenge.totalDays}']);
    if (after.isAllPortionsCompleted) return {...completed(), ...undo, 'rows': _rows(p, done: true)};
    final next = after.portions.where((q) => q.dayNumber > p.dayNumber && !q.isCompleted).firstOrNull;
    final at = next == null ? null : _place(next);
    return {
      ...message(words(LocaleKeys.widget.today_done), day, percent: after.percentRead),
      ...undo,
      if (at != null) ...{
        'place': words(LocaleKeys.widget.next, ['${at.place} · ${at.page}']),
        'ayah': at.ayah,
      },
      'rows': _rows(p, done: true),
    };
  }

  Map<String, dynamic> completed() =>
      message(words(LocaleKeys.widget.completed), words(LocaleKeys.common.alhamdulillah), percent: 100);

  List<Map<String, dynamic>> _rows(DayPortion p, {bool done = false}) {
    if (!sittings || p.parts.length < 2) {
      return [
        {
          'part': -1,
          'label': _day(p),
          'detail': words.isArabic ? p.rangeDisplayAr : p.rangeDisplay,
          'pages': words.pageSpan(p.startPage, p.endPage),
          'done': done,
        },
      ];
    }
    final read = p.readPartIndexes;
    return [
      for (final part in p.parts)
        {
          'part': part.index,
          'label': words.sitting(part.index, p.parts.length),
          'detail': surahSpan(part.startSurah, QuranData.surahAtPage(part.endPage), words.isArabic),
          'pages': words.pageSpan(part.startPage, part.endPage),
          'done': done || read.contains(part.index),
        },
    ];
  }
}

/// The app's own translations, read without its UI.
class _Words {
  _Words._(this._language, this._all);

  final String _language;
  final Map<String, dynamic> _all;

  bool get isArabic => _language == 'ar';

  static Future<_Words> load(String language) async {
    final code = language == 'ar' ? 'ar' : 'en';
    final json = await rootBundle.loadString('assets/translations/$code.json');
    await initializeDateFormatting(code);
    return _Words._(code, jsonDecode(json) as Map<String, dynamic>);
  }

  String call(String key, [List<String> args = const []]) {
    Object? found = _all;
    for (final part in key.split('.')) {
      found = found is Map ? found[part] : null;
    }
    return args.fold('${found ?? key}', (text, arg) => text.replaceFirst('{}', arg));
  }

  String month(DateTime date) => DateFormat('MMM', _language).format(date);

  String pages(int count) => switch (count) {
    1 => this(LocaleKeys.common.pages_one),
    2 => this(LocaleKeys.common.pages_two),
    >= 3 && <= 10 => this(LocaleKeys.common.pages_few, ['$count']),
    _ => this(LocaleKeys.common.pages_count, ['$count']),
  };

  String pagesLeft(int count) => this(LocaleKeys.mushaf.pages_left, [pages(count)]);

  String pageSpan(int first, int last) => first == last
      ? this(LocaleKeys.reading.page_short, ['$first'])
      : this(LocaleKeys.reading.pages_short, ['$first', '$last']);

  String sitting(int index, int count) => count == 5
      ? this(
          [
            LocaleKeys.day_detail.sitting_fajr,
            LocaleKeys.day_detail.sitting_dhuhr,
            LocaleKeys.day_detail.sitting_asr,
            LocaleKeys.day_detail.sitting_maghrib,
            LocaleKeys.day_detail.sitting_isha,
          ][index],
        )
      : this(LocaleKeys.reading.sitting_label, ['${index + 1}']);
}
