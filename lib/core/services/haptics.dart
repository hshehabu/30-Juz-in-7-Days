import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Taps that can be felt on every phone: a short real vibration from
/// Android. Some phones ignore Flutter's [HapticFeedback] entirely.
abstract final class Haptics {
  static const _channel = MethodChannel('khatmah/haptics');

  /// One short tap.
  static Future<void> tap() => _play(const [0, 40], strong: true);

  /// The lightest tick, for passing marks while sliding.
  static Future<void> tick() => _play(const [0, 12]);

  /// Two short taps, for a bigger moment.
  static Future<void> twice() => _play(const [0, 40, 120, 40], strong: true);

  static Future<void> _play(List<int> timings, {bool strong = false}) async {
    try {
      await _channel.invokeMethod('vibrate', {'timings': timings, 'strong': strong});
    } catch (e) {
      debugPrint('Haptics: $e');
      // No channel (tests, other platforms): fall back to the system's own.
      await HapticFeedback.mediumImpact();
    }
  }
}
