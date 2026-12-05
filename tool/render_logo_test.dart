// Renders the launcher icon files from the same drawing the app uses
// (AppLogoPainter), so the icon and the in-app logo always match.
//
//   flutter test tool/render_logo_test.dart
//   dart run flutter_launcher_icons
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thirty_juz_in_7_days/core/widgets/app_logo.dart';

Future<void> _render(String path, AppLogoPainter painter) async {
  const side = 1024.0;
  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), const Size(side, side));
  final image =
      await recorder.endRecording().toImage(side.toInt(), side.toInt());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path).writeAsBytesSync(bytes!.buffer.asUint8List());
}

void main() {
  testWidgets('render launcher icons', (tester) async {
    await tester.runAsync(() async {
      // iOS masks the corners itself: a full square.
      await _render('assets/icon/icon_ios.png',
          const AppLogoPainter(cornerRadius: 0));
      // Android before 8: the rounded tile as it appears in the app.
      await _render('assets/icon/icon_android.png', const AppLogoPainter());
      // Android 8+: separate layers the launcher shapes itself.
      await _render('assets/icon/icon_foreground.png',
          const AppLogoPainter(tile: false));
      await _render('assets/icon/icon_background.png',
          const AppLogoPainter(backgroundOnly: true, cornerRadius: 0));
    });
  });
}
