import 'dart:convert';
import 'dart:ui' show DartPluginRegistrant;
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import '../constants/khatmah_constants.dart';
import '../constants/khatmah_plan.dart';
import '../../features/challenge/data/models/challenge_model.dart';
import '../../features/challenge/data/models/challenge_schema.dart';
import '../localization/notification_copy.dart';
import 'ramadan_messages.dart';
import 'reminder_planner.dart';
import 'storage_service.dart';

/// Runs without the app's UI: "Remind in an hour", and the "Mark as completed"
/// button of reminders posted by an older build.
@pragma('vm:entry-point')
void notificationTapBackground(NotificationResponse response) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  if (response.actionId == NotificationService.laterActionId) {
    final id = response.id;
    if (id != null) await NotificationService.remindLaterInBackground(id);
  } else if (response.actionId == NotificationService.markCompletedActionId) {
    final day = int.tryParse(response.payload ?? '');
    if (day != null) {
      await NotificationService.markDayCompletedInBackground(day);
    }
  }
}

/// Snapshot of what the OS currently allows for reminders.
class ReminderPermissionStatus {
  final bool notificationsEnabled;
  final bool exactAlarmsAllowed;

  const ReminderPermissionStatus({
    required this.notificationsEnabled,
    required this.exactAlarmsAllowed,
  });

  bool get isHealthy => notificationsEnabled && exactAlarmsAllowed;
}

class NotificationService {
  static const String markCompletedActionId = 'mark_completed';
  static const String readActionId = 'read_now';
  static const String laterActionId = 'remind_later';
  static const String _snoozedKey = 'snoozed_reminder';
  static const int completionNotificationId = 777;
  static const String _channelId = 'khatmah_reminders_v5';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  NotificationService();

  /// For work outside the app's UI: the plugin is already set up, and only
  /// this language is needed.
  NotificationService._background(this._languageCode) : _initialized = true;

  /// The day whose "Read now" was tapped, until the app opens its mushaf.
  final ValueNotifier<int?> readRequest = ValueNotifier(null);

  bool _initialized = false;
  void Function(int dayNumber)? _onMarkCompleted;

  /// Language used for notification text.
  String _languageCode = 'en';

  NotificationCopy get _copy => NotificationCopy.of(_languageCode);

  Future<void>? _initFuture;

  /// Sets up time zones, the plugin and the channel. Safe to call many times
  /// and concurrently: every caller awaits the same one-time setup, so the
  /// app can draw its first frame before this finishes.
  Future<void> initialize({
    void Function(int dayNumber)? onMarkCompleted,
    String? languageCode,
  }) {
    if (languageCode != null) _languageCode = languageCode;
    if (onMarkCompleted != null) _onMarkCompleted = onMarkCompleted;
    return _initFuture ??= _initializeOnce();
  }

  Future<void> _initializeOnce() async {
    tz.initializeTimeZones();
    await _syncTimeZone();

    const androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
    );

    await _plugin.initialize(
      initSettings,
      onDidReceiveNotificationResponse: _handleForegroundResponse,
      onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
    );

    try {
      final launchDetails = await _plugin.getNotificationAppLaunchDetails();
      if (launchDetails?.didNotificationLaunchApp ?? false) {
        final response = launchDetails?.notificationResponse;
        if (response != null) await _handleForegroundResponse(response);
      }
    } catch (_) {}

    await _createChannel();
    _initialized = true;
  }

  Future<void> _createChannel() async {
    final androidChannel = AndroidNotificationChannel(
      _channelId,
      _copy.channelName,
      description: _copy.channelDescription,
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
    );

    await _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(androidChannel);
  }

  /// A tap that opens the app. Only "Read now" goes further than that.
  ///
  /// "Mark as completed" is on notifications posted by an older build that
  /// are still in the shade. Exactly one writer persists it: the app's
  /// notifier when it is registered, otherwise the standalone storage path.
  Future<void> _handleForegroundResponse(NotificationResponse response) async {
    if (response.actionId == readActionId) {
      readRequest.value = int.tryParse(response.payload ?? '');
      return;
    }
    if (response.actionId != markCompletedActionId) return;
    final day = int.tryParse(response.payload ?? '');
    if (day == null) return;
    final handler = _onMarkCompleted;
    if (handler != null) {
      handler(day);
    } else {
      await NotificationService.markDayCompletedInBackground(day);
    }
  }

  /// Aligns `tz.local` with the device's current time zone. Safe to call
  /// repeatedly (e.g. on every app resume) to pick up travel / DST changes.
  Future<void> syncTimeZone() async {
    if (!_initialized) return initialize();
    await _syncTimeZone();
  }

  Future<void> _syncTimeZone() async {
    try {
      final timezoneInfo = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(timezoneInfo.identifier));
    } catch (_) {
      _setLocationByOffset(fallback: tz.UTC);
    }

    // Safety check: ensure tz.local's offset matches the device's actual offset
    if (tz.local.currentTimeZone.offset !=
        DateTime.now().timeZoneOffset.inMilliseconds) {
      _setLocationByOffset(fallback: tz.local);
    }
  }

  void _setLocationByOffset({required tz.Location fallback}) {
    try {
      final currentOffset = DateTime.now().timeZoneOffset;
      final match = tz.timeZoneDatabase.locations.values.firstWhere(
        (loc) => loc.currentTimeZone.offset == currentOffset.inMilliseconds,
        orElse: () => fallback,
      );
      tz.setLocalLocation(match);
    } catch (_) {
      tz.setLocalLocation(fallback);
    }
  }

  /// Updates the language used for notification text.
  Future<void> setLanguage(String languageCode) async {
    _languageCode = languageCode;
    if (_initialized) {
      try {
        await _createChannel();
      } catch (_) {}
    }
  }

  void setMarkCompletedHandler(void Function(int dayNumber) handler) {
    _onMarkCompleted = handler;
  }

  /// Checks if the device allows scheduling exact alarms (Android 12+)
  Future<bool> canScheduleExact() async {
    if (!_initialized) await initialize();
    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidImpl == null) return true;
    return await androidImpl.canScheduleExactNotifications() ?? false;
  }

  /// Whether the user currently allows this app to post notifications.
  Future<bool> areNotificationsEnabled() async {
    if (!_initialized) await initialize();
    try {
      final androidImpl = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (androidImpl != null) {
        return await androidImpl.areNotificationsEnabled() ?? true;
      }
      final iosImpl = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      if (iosImpl != null) {
        final options = await iosImpl.checkPermissions();
        return options?.isEnabled ?? true;
      }
    } catch (_) {}
    return true;
  }

  Future<ReminderPermissionStatus> getPermissionStatus() async {
    final enabled = await areNotificationsEnabled();
    final exact = await canScheduleExact();
    return ReminderPermissionStatus(
      notificationsEnabled: enabled,
      exactAlarmsAllowed: exact,
    );
  }

  /// Opens the system "Alarms & reminders" page (Android 12+).
  Future<bool> requestExactAlarmsPermission() async {
    if (!_initialized) await initialize();
    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidImpl == null) return true;
    final granted = await androidImpl.requestExactAlarmsPermission();
    return granted ?? false;
  }

  /// Requests permission to post notifications (Android 13+ / iOS).
  /// Exact-alarm access is requested separately, after explaining why.
  Future<bool> requestPermissions() async {
    if (!_initialized) await initialize();

    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final androidGranted =
        await androidImpl?.requestNotificationsPermission() ?? false;

    final iosImpl = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    final iosGranted = await iosImpl?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        ) ??
        false;

    return androidGranted || iosGranted;
  }

  /// Schedules every planned reminder (see [ReminderPlanner]) for the
  /// challenge, replacing anything scheduled before.
  Future<void> scheduleChallengeReminders({
    required DateTime startDate,
    TimeOfDay reminderTime = const TimeOfDay(hour: 19, minute: 0),
    required List<DefaultPortionData> schedule,
    Set<int> completedDays = const {},
    TimeOfDay? followUpTime,
    String? languageCode,
  }) async {
    if (languageCode != null) _languageCode = languageCode;
    if (!_initialized) await initialize();

    await _plugin.cancelAll();

    final now = tz.TZDateTime.now(tz.local);
    final plan = ReminderPlanner.plan(
      now: DateTime(now.year, now.month, now.day, now.hour, now.minute,
          now.second),
      startDate: startDate,
      reminderTime: reminderTime,
      totalDays: schedule.length,
      completedDays: completedDays,
      followUpTime: followUpTime,
    );

    final copy = _copy;
    for (final reminder in plan) {
      final scheduledDate = tz.TZDateTime(
        tz.local,
        reminder.when.year,
        reminder.when.month,
        reminder.when.day,
        reminder.when.hour,
        reminder.when.minute,
        reminder.when.second,
      );

      switch (reminder.kind) {
        case ReminderKind.portion:
        case ReminderKind.followUp:
          final day = reminder.dayNumber!;
          final portion = schedule.firstWhere(
            (p) => p.dayNumber == day,
            orElse: () => schedule[(day - 1).clamp(0, schedule.length - 1)],
          );
          await _scheduleDayReminder(
            id: reminder.id,
            portion: portion,
            isFollowUp: reminder.kind == ReminderKind.followUp,
            when: scheduledDate,
          );
        case ReminderKind.habit:
          await _scheduleZonedNotification(
            id: reminder.id,
            title: copy.habitTitle,
            body: copy.habitBody,
            scheduledDate: scheduledDate,
            payload: 'daily',
          );
      }
    }

    await _restoreSnoozed(
      now: now,
      startDate: startDate,
      schedule: schedule,
      completedDays: completedDays,
      plan: plan,
    );
  }

  /// Puts back the reminder asked for with "Remind in an hour", with the day
  /// as it is now, or forgets it once it has no use.
  Future<void> _restoreSnoozed({
    required DateTime now,
    required DateTime startDate,
    required List<DefaultPortionData> schedule,
    required Set<int> completedDays,
    required List<PlannedReminder> plan,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    // It is written from the background, which this copy doesn't see.
    await prefs.reload();
    final raw = prefs.getString(_snoozedKey);
    if (raw == null) return;
    final snoozed = SnoozedReminder.decode(raw);
    final portion = schedule
        .where((p) => p.dayNumber == snoozed?.dayNumber)
        .firstOrNull;
    if (snoozed == null ||
        portion == null ||
        !snoozed.stillNeeded(
          now: now,
          startDate: startDate,
          completedDays: completedDays,
          plan: plan,
        )) {
      await prefs.remove(_snoozedKey);
      return;
    }
    await _scheduleDayReminder(
      id: snoozed.id,
      portion: portion,
      isFollowUp: snoozed.isFollowUp,
      when: tz.TZDateTime.from(snoozed.when, tz.UTC),
    );
  }

  Future<void> _scheduleDayReminder({
    required int id,
    required DefaultPortionData portion,
    required bool isFollowUp,
    required tz.TZDateTime when,
  }) {
    final copy = _copy;
    final day = portion.dayNumber;
    final range = copy.isArabic ? portion.rangeDisplayAr : portion.rangeDisplay;
    return _scheduleZonedNotification(
      id: id,
      title: isFollowUp ? copy.followUpTitle : copy.portionTitle,
      body: isFollowUp
          ? copy.followUpBody(
              day,
              range,
              from: portion.startPage,
              to: portion.endPage,
              pagesLeft: portion.pagesLeft,
              nextPage: portion.nextPage,
            )
          : copy.portionBody(day, range,
              from: portion.startPage, to: portion.endPage),
      scheduledDate: when,
      payload: day.toString(),
      withActions: true,
    );
  }

  /// Schedules the short Ramadan messages (see [RamadanMessage]). Call it after
  /// the reminders are scheduled or cancelled: both clear everything first.
  Future<void> scheduleRamadanMessages({
    DateTime? readingFrom,
    DateTime? readingTo,
    String? languageCode,
  }) async {
    if (languageCode != null) _languageCode = languageCode;
    if (!_initialized) await initialize();
    final messages = RamadanMessage.plan(
      now: DateTime.now(),
      from: readingFrom,
      to: readingTo,
    );
    for (final message in messages) {
      final text = message.text(isArabic: _copy.isArabic);
      final when = message.when;
      await _scheduleZonedNotification(
        id: message.id,
        title: text.title,
        body: text.body,
        scheduledDate: tz.TZDateTime(
            tz.local, when.year, when.month, when.day, when.hour),
        payload: 'ramadan',
      );
    }
  }

  /// Dispatches zoned schedule with exactAlarm mode, gracefully falling back to inexact while idle
  Future<void> _scheduleZonedNotification({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime scheduledDate,
    String? payload,
    bool withActions = false,
  }) async {
    final details = _buildNotificationDetails(withActions: withActions);
    final canExact = await canScheduleExact();
    final scheduleMode = canExact
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;

    try {
      await _plugin.zonedSchedule(
        id,
        title,
        body,
        scheduledDate,
        details,
        payload: payload,
        androidScheduleMode: scheduleMode,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    } catch (_) {
      try {
        await _plugin.zonedSchedule(
          id,
          title,
          body,
          scheduledDate,
          details,
          payload: payload,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
        );
      } catch (_) {}
    }
  }

  /// Cancels the reminder and follow-up for a given day (e.g. when completed).
  Future<void> cancelDayReminder(int dayNumber) async {
    if (!_initialized) await initialize();
    await _plugin.cancel(dayNumber);
    await _plugin.cancel(ReminderPlanner.followUpId(dayNumber));
  }

  /// Sends immediate celebration notification
  Future<void> showCompletionNotification() async {
    if (!_initialized) await initialize();
    final copy = _copy;
    await _plugin.show(
      completionNotificationId,
      copy.completionTitle,
      copy.completionBody,
      NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          copy.channelName,
          channelDescription: copy.channelDescription,
          importance: Importance.high,
          priority: Priority.high,
          icon: '@mipmap/ic_launcher',
        ),
        iOS: const DarwinNotificationDetails(sound: 'default'),
      ),
    );
  }

  Future<void> cancelAll() async {
    if (!_initialized) await initialize();
    await _plugin.cancelAll();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_snoozedKey);
  }

  /// "Remind in an hour": posts the reminder [id] again later, without opening
  /// the app. Nothing to do once its day is finished.
  static Future<void> remindLaterInBackground(int id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final storage = StorageService(prefs);
      await storage.reloadFromDisk();
      final raw = storage.getActiveChallengeJson();
      if (raw == null || raw.isEmpty) return;
      final challenge = ChallengeModel.fromJson(
          jsonDecode(raw) as Map<String, dynamic>);

      final snoozed = SnoozedReminder(
        id: id,
        when: DateTime.now().add(SnoozedReminder.delay),
        startDate: challenge.startDate,
      );
      final portion = challenge.portions
          .where((p) => p.dayNumber == snoozed.dayNumber)
          .firstOrNull;
      if (portion == null || portion.isCompleted) return;

      final service = NotificationService._background(storage.languageCode);
      // One at a time: putting off a second reminder replaces the first.
      final before = SnoozedReminder.decode(prefs.getString(_snoozedKey));
      await prefs.setString(_snoozedKey, snoozed.encode());
      if (before != null &&
          before.id != id &&
          before.when.isAfter(DateTime.now())) {
        await service._plugin.cancel(before.id);
      }
      await service._scheduleDayReminder(
        id: id,
        portion: portion.reminderData,
        isFollowUp: snoozed.isFollowUp,
        when: tz.TZDateTime.from(snoozed.when, tz.UTC),
      );
    } catch (_) {
      // Best-effort, like every reminder.
    }
  }

  /// Marks a day completed directly in storage. Used when the notification
  /// action fires in a background isolate (or before the app UI exists).
  /// Also cancels the day's reminders (kill switch).
  static Future<void> markDayCompletedInBackground(int dayNumber) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final storage = StorageService(prefs);
      await storage.reloadFromDisk();
      final jsonStr = storage.getActiveChallengeJson();
      if (jsonStr == null || jsonStr.isEmpty) return;

      // Upgrade first so older data has page ranges and a length.
      final Map<String, dynamic> data = ChallengeSchema.upgrade(
          jsonDecode(jsonStr) as Map<String, dynamic>);
      final portions = (data['portions'] as List<dynamic>?) ?? [];
      bool anyModified = false;
      for (final p in portions) {
        if (p is Map<String, dynamic> &&
            p['dayNumber'] == dayNumber &&
            p['isCompleted'] != true) {
          p['isCompleted'] = true;
          p['completedAt'] = DateTime.now().toIso8601String();
          anyModified = true;
        }
      }

      final allDone = KhatmahPlan.isComplete(
        data['totalDays'] as int? ?? KhatmahConstants.totalDays,
        [
          for (final p in portions.whereType<Map<String, dynamic>>())
            if (p['isCompleted'] == true &&
                p['startPage'] is int &&
                p['endPage'] is int)
              PageRange(p['startPage'] as int, p['endPage'] as int),
        ],
        fromJuz: data['startJuz'] as int? ?? 1,
        kahfDay: data['kahfDay'] as int?,
      );

      if (anyModified) {
        data['isCompleted'] = allDone;
        await storage.saveActiveChallengeJson(jsonEncode(data));
      }

      try {
        final plugin = FlutterLocalNotificationsPlugin();
        const androidSettings =
            AndroidInitializationSettings('@mipmap/ic_launcher');
        await plugin.initialize(
          const InitializationSettings(android: androidSettings),
        );
        await plugin.cancel(dayNumber);
        await plugin.cancel(ReminderPlanner.followUpId(dayNumber));

        if (anyModified && allDone) {
          final copy = NotificationCopy.of(storage.languageCode);
          await plugin.show(
            completionNotificationId,
            copy.completionTitle,
            copy.completionBody,
            NotificationDetails(
              android: AndroidNotificationDetails(
                _channelId,
                copy.channelName,
                channelDescription: copy.channelDescription,
                icon: '@mipmap/ic_launcher',
              ),
            ),
          );
        }
      } catch (_) {
        // Background notification handling is best-effort
      }
    } catch (_) {
      // Background execution error suppressed
    }
  }

  // ── Private helpers ─────────────────────────────────────────────────────────

  /// Tapping a reminder opens the app. A day's reminder also has two buttons:
  /// read it now in the mushaf, or be reminded in an hour. Reading is marked
  /// done in the app (or from the home-screen widget), never from here.
  NotificationDetails _buildNotificationDetails({bool withActions = false}) {
    final copy = _copy;
    return NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        copy.channelName,
        channelDescription: copy.channelDescription,
        importance: Importance.max,
        priority: Priority.max,
        icon: '@mipmap/ic_launcher',
        playSound: true,
        enableVibration: true,
        visibility: NotificationVisibility.public,
        category: AndroidNotificationCategory.reminder,
        actions: withActions
            ? [
                AndroidNotificationAction(
                  readActionId,
                  copy.readAction,
                  showsUserInterface: true,
                ),
                AndroidNotificationAction(laterActionId, copy.laterAction),
              ]
            : null,
      ),
      iOS: const DarwinNotificationDetails(sound: 'default'),
    );
  }
}
