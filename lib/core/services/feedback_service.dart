import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens Basmah's feedback page in the browser. The app itself sends nothing
/// and needs no internet permission.
abstract final class FeedbackService {
  /// Told to the page with a report. A test keeps it equal to pubspec.yaml.
  static const version = '2.0.1';

  static Uri page(String languageCode) => Uri.https(
        'basmah-org.vercel.app',
        '/$languageCode/feedback',
        {'app': 'khatmah', 'v': version},
      );

  /// False when the phone has nothing to open it with.
  static Future<bool> open(String languageCode) async {
    try {
      return await launchUrl(
        page(languageCode),
        mode: LaunchMode.externalApplication,
      );
    } catch (e) {
      debugPrint('Could not open the feedback page: $e');
      return false;
    }
  }
}
