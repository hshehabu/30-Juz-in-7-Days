import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class AppDateUtils {
  AppDateUtils._();

  static String _resolveLocale(String? locale) {
    if (locale != null && locale.isNotEmpty) {
      return locale.startsWith('ar') ? 'ar' : locale;
    }
    final def = Intl.defaultLocale;
    if (def != null && def.isNotEmpty) {
      return def.startsWith('ar') ? 'ar' : def;
    }
    return 'en';
  }

  static String formatDate(DateTime date, [String? locale]) {
    final loc = _resolveLocale(locale);
    if (loc == 'ar') {
      return DateFormat('d MMMM', 'ar').format(date);
    }
    return DateFormat('MMMM d', loc).format(date);
  }

  static String formatDateWithYear(DateTime date, [String? locale]) {
    final loc = _resolveLocale(locale);
    if (loc == 'ar') {
      return DateFormat('d MMMM yyyy', 'ar').format(date);
    }
    return DateFormat('MMMM d, yyyy', loc).format(date);
  }

  static String formatShortDate(DateTime date, [String? locale]) {
    final loc = _resolveLocale(locale);
    if (loc == 'ar') {
      return DateFormat('d MMM', 'ar').format(date);
    }
    return DateFormat('MMM d', loc).format(date);
  }

  /// "Feb 8, 2027"
  static String formatShortDateWithYear(DateTime date, [String? locale]) {
    final loc = _resolveLocale(locale);
    if (loc == 'ar') {
      return DateFormat('d MMM yyyy', 'ar').format(date);
    }
    return DateFormat('MMM d, yyyy', loc).format(date);
  }

  static String formatWeekday(DateTime date, [String? locale]) {
    final loc = _resolveLocale(locale);
    return DateFormat('EEE', loc).format(date);
  }

  static String formatDayOfMonth(DateTime date, [String? locale]) {
    final loc = _resolveLocale(locale);
    return DateFormat('d', loc).format(date);
  }

  static String formatMonthYear(DateTime date, [String? locale]) {
    final loc = _resolveLocale(locale);
    return DateFormat('MMMM yyyy', loc).format(date);
  }

  /// 19:00 on a phone set to the 24-hour clock, 7:00 PM otherwise. Pass
  /// `MediaQuery.alwaysUse24HourFormatOf(context)` as [use24h], as the time
  /// picker does, so the time shown matches the time picked.
  static String formatTimeOfDay(TimeOfDay time, [String? locale, bool use24h = false]) {
    final loc = _resolveLocale(locale);
    final now = DateTime.now();
    final dt = DateTime(now.year, now.month, now.day, time.hour, time.minute);
    return DateFormat(use24h ? 'HH:mm' : 'h:mm a', loc).format(dt);
  }

  /// Normalizes a DateTime to start of day (midnight)
  static DateTime dateOnly(DateTime dt) {
    return DateTime(dt.year, dt.month, dt.day);
  }

  /// "2026-12-25", for saving a date.
  static String key(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Calculates which day of the challenge today is (1-indexed).
  /// If today is before startDate, returns 0.
  /// If today is startDate, returns 1.
  /// If 6 days after, returns 7.
  /// If beyond 7 days, returns > 7.
  static int calculateCurrentDayNumber(DateTime startDate, [DateTime? today]) {
    return calendarDaysBetween(startDate, today ?? DateTime.now()) + 1;
  }

  /// Whole calendar days from [from] to [to] (negative when [to] is earlier).
  /// Compared as UTC dates so a daylight-saving change between them (a 23- or
  /// 25-hour day) cannot shift the count by one.
  static int calendarDaysBetween(DateTime from, DateTime to) {
    final a = DateTime.utc(from.year, from.month, from.day);
    final b = DateTime.utc(to.year, to.month, to.day);
    return b.difference(a).inDays;
  }
}

/// Indexes (0-based) of at most [size] consecutive days to show in a strip,
/// centred on [currentDay] (1-based) and kept inside 0..[count]-1.
List<int> visibleDayWindow(int count, int currentDay, {int size = 7}) {
  if (count <= size) return [for (var i = 0; i < count; i++) i];
  final start = (currentDay - 1 - size ~/ 2).clamp(0, count - size);
  return [for (var i = 0; i < size; i++) start + i];
}
