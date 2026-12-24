import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/khatmah_plan.dart';
import '../../core/services/storage_service.dart';
import '../../core/utils/date_utils.dart';
import '../challenge/data/models/day_portion_model.dart';
import '../challenge/domain/entities/day_portion.dart';
import '../challenge/presentation/notifiers/challenge_providers.dart';

/// Surah Al-Kahf as a sitting of its own on Fridays, when the reader wants it.
/// Its reading is kept like a day's portion, so the mushaf bookmarks it the
/// same way; it starts again every Friday.
class KahfFriday {
  const KahfFriday({this.enabled = false, this.day, this.saved});

  final bool enabled;

  /// The Friday [saved] was read on.
  final DateTime? day;
  final DayPortion? saved;

  /// Not one of a khatmah's days, which count from 1.
  static const dayNumber = 0;

  static DayPortion get _unread => DayPortion.forRange(dayNumber: dayNumber, range: KhatmahPlan.kahf, partsCount: 1);

  static bool isFriday(DateTime date) => date.weekday == DateTime.friday;

  /// Whether [now] is a Friday with Al-Kahf to read.
  bool isOn(DateTime now) => enabled && isFriday(now);

  /// What is read of it on the day of [now].
  DayPortion portionOn(DateTime now) => day == AppDateUtils.dateOnly(now) ? saved ?? _unread : _unread;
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
  KahfFridayNotifier(this._storage, this._now) : super(_read(_storage));

  final StorageService? _storage;
  final DateTime Function() _now;

  static KahfFriday _read(StorageService? storage) {
    if (storage == null) return const KahfFriday();
    final enabled = storage.isKahfOnFridays;
    try {
      final json = jsonDecode(storage.kahfFridayJson!) as Map<String, dynamic>;
      return KahfFriday(
        enabled: enabled,
        day: DateTime.parse(json['day'] as String),
        saved: DayPortionModel.fromJson(json['portion'] as Map<String, dynamic>),
      );
    } catch (_) {
      // Nothing saved yet.
      return KahfFriday(enabled: enabled);
    }
  }

  DayPortion get portion => state.portionOn(_now());

  Future<void> setEnabled(bool enabled) async {
    state = KahfFriday(enabled: enabled, day: state.day, saved: state.saved);
    await _storage?.setKahfOnFridays(enabled);
  }

  Future<void> save(DayPortion portion) async {
    final day = AppDateUtils.dateOnly(_now());
    state = KahfFriday(enabled: state.enabled, day: day, saved: portion);
    await _storage?.setKahfFridayJson(
      jsonEncode({'day': day.toIso8601String(), 'portion': DayPortionModel.fromEntity(portion).toJson()}),
    );
  }

  /// Read, or not after all.
  Future<void> setRead(bool read) => save(
    read
        ? portion.copyWith(isCompleted: true, completedAt: _now())
        : portion.reopened().copyWith(clearBookmark: true, clearStop: true),
  );
}
