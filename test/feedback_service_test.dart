import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:thirty_juz_in_7_days/core/services/feedback_service.dart';

void main() {
  test('the feedback page opens for this app, in its language and version', () {
    final page = FeedbackService.page('ar');
    expect(page.path, '/ar/feedback');
    expect(page.queryParameters,
        {'app': 'khatmah', 'v': FeedbackService.version});
    expect(File('pubspec.yaml').readAsStringSync(),
        contains('version: ${FeedbackService.version}+'));
  });
}
