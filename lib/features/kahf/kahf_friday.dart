import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/khatmah_plan.dart';
import '../../core/services/storage_service.dart';
import '../../core/utils/date_utils.dart';
import '../challenge/data/models/day_portion_model.dart';
import '../challenge/domain/entities/day_portion.dart';
import '../challenge/presentation/notifiers/challenge_providers.dart';

/// Surah Al-Kahf as a reading of its own on Fridays, when the reader wants it.
/// Its reading is kept like a day's portion, so the mushaf bookmarks it the
/// same way; it starts again every Friday.
class KahfFriday {
  const KahfFriday({this.enabled = false, this.day, this.saved, this.readOn = const {}});

  final bool enabled;

  /// The Friday [saved] was read on.
  final DateTime? day;
  final DayPortion? saved;

  /// Pages of it read, by date.
  final Map<DateTime, int> readOn;

  /// Not one of a khatmah's days, which count from 1.
  static const dayNumber = 0;

  /// Its first ayah: partway down its first page, after the end of Al-Isra.
  static const firstAyah = 18001;

  static DayPortion get _unread => DayPortion.forRange(
    dayNumber: dayNumber,
    range: KhatmahPlan.kahf,
    partsCount: 1,
  ).copyWith(startAyah: firstAyah);

  static bool isFriday(DateTime date) => date.weekday == DateTime.friday;

  /// Whether [now] is a Friday with Al-Kahf to read.
  bool isOn(DateTime now) => enabled && isFriday(now);

  /// What is read of it on the day of [now].
  DayPortion portionOn(DateTime now) =>
      day == AppDateUtils.dateOnly(now) ? (saved ?? _unread).copyWith(startAyah: firstAyah) : _unread;

  /// Read from storage, also outside the app's UI.
  factory KahfFriday.from(StorageService storage) {
    DateTime? day;
    DayPortion? saved;
    var readOn = const <DateTime, int>{};
    try {
      final json = jsonDecode(storage.kahfFridayJson!) as Map<String, dynamic>;
      day = DateTime.parse(json['day'] as String);
      saved = DayPortionModel.fromJson(json['portion'] as Map<String, dynamic>);
    } catch (_) {} // Nothing saved yet.
    try {
      readOn = pagesByDateFromJson(jsonDecode(storage.kahfReadJson!));
    } catch (_) {}
    // Read before its Fridays were kept (2.0.3).
    if (day != null && saved != null && saved.pagesReadHere > 0 && !readOn.containsKey(day)) {
      readOn = {...readOn, day: saved.pagesReadHere};
    }
    return KahfFriday(enabled: storage.isKahfOnFridays, day: day, saved: saved, readOn: readOn);
  }

  /// With [portion] as what is read of it on [now].
  KahfFriday reading(DayPortion portion, DateTime now) {
    final day = AppDateUtils.dateOnly(now);
    return KahfFriday(
      enabled: enabled,
      day: day,
      saved: portion,
      readOn: {
        for (final MapEntry(:key, :value) in readOn.entries)
          if (key != day) key: value,
        if (portion.pagesReadHere > 0) day: portion.pagesReadHere,
      },
    );
  }

  Future<void> store(StorageService storage) async {
    final day = this.day, saved = this.saved;
    if (day == null || saved == null) return;
    await storage.setKahfFridayJson(
      jsonEncode({'day': day.toIso8601String(), 'portion': DayPortionModel.fromEntity(saved).toJson()}),
    );
    await storage.setKahfReadJson(jsonEncode(pagesByDateToJson(readOn)));
  }

  /// [portion] marked read, or not after all.
  static DayPortion marked(DayPortion portion, {required bool read, required DateTime now}) => read
      ? portion.copyWith(isCompleted: true, completedAt: now)
      : portion.reopened().copyWith(clearBookmark: true, clearStop: true);
}

/// Today, so that a test can choose it.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

final kahfFridayProvider = StateNotifierProvider<KahfFridayNotifier, KahfFriday>((ref) {
  StorageService? storage;
  try {
    storage = ref.watch(storageServiceProvider);
  } catch (_) {} // No storage (tests): remember for this session only.
  return KahfFridayNotifier(storage, ref.watch(clockProvider));
});

class KahfFridayNotifier extends StateNotifier<KahfFriday> {
  KahfFridayNotifier(this._storage, this._now)
    : super(_storage == null ? const KahfFriday() : KahfFriday.from(_storage));

  final StorageService? _storage;
  final DateTime Function() _now;

  DayPortion get portion => state.portionOn(_now());

  Future<void> setEnabled(bool enabled) async {
    state = KahfFriday(enabled: enabled, day: state.day, saved: state.saved, readOn: state.readOn);
    await _storage?.setKahfOnFridays(enabled);
  }

  /// Picks up what the home screen widget marked, or a restored backup.
  void reload() {
    if (_storage case final storage?) state = KahfFriday.from(storage);
  }

  Future<void> save(DayPortion portion) async {
    state = state.reading(portion, _now());
    if (_storage case final storage?) await state.store(storage);
  }

  /// Read, or not after all.
  Future<void> setRead(bool read) => save(KahfFriday.marked(portion, read: read, now: _now()));
}
