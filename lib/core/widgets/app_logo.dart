import 'package:flutter/material.dart';

/// The app's logo, "soft mushaf": two rounded white pages on the app's green,
/// with a sand bookmark for "where I stopped". Drawn rather than loaded, so
/// it is sharp at any size and adds nothing to the app.
///
/// The launcher icons are rendered from the same drawing
/// (tool/render_logo_test.dart), so the app and its icon always match.
class AppLogo extends StatelessWidget {
  final double size;

  /// The rounded green tile behind the pages. Off draws the pages alone
  /// (for the launcher icon's foreground layer).
  final bool tile;

  const AppLogo({super.key, this.size = 72, this.tile = true});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'ختمة',
      image: true,
      child: CustomPaint(
        size: Size.square(size),
        painter: AppLogoPainter(tile: tile),
      ),
    );
  }
}

class AppLogoPainter extends CustomPainter {
  /// Draw the green background. [cornerRadius] is a fraction of the side;
  /// 0 gives a full square (the icon file the system masks itself).
  final bool tile;
  final double cornerRadius;

  /// Only the green background, without the pages.
  final bool backgroundOnly;

  const AppLogoPainter({
    this.tile = true,
    this.cornerRadius = 0.24,
    this.backgroundOnly = false,
  });

  static const green = Color(0xFF5B8171);
  static const greenDark = Color(0xFF2E4B3E);
  static const sand = Color(0xFFE9DDBE);

  static const gradient = LinearGradient(
    begin: Alignment(-0.36, -1),
    end: Alignment(0.36, 1),
    colors: [green, greenDark],
  );

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (tile || backgroundOnly) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            rect, Radius.circular(size.shortestSide * cornerRadius)),
        Paint()..shader = gradient.createShader(rect),
      );
    }
    if (backgroundOnly) return;

    // The drawing is laid out on a 100 × 100 grid.
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);

    final left = Path()
      ..moveTo(50, 37)
      ..cubicTo(42, 32, 31, 32, 24, 35)
      ..lineTo(24, 66)
      ..cubicTo(31, 63, 42, 63, 50, 68)
      ..close();
    final right = Path()
      ..moveTo(50, 37)
      ..cubicTo(58, 32, 69, 32, 76, 35)
      ..lineTo(76, 66)
      ..cubicTo(69, 63, 58, 63, 50, 68)
      ..close();
    final ribbon = Path()
      ..moveTo(61, 63.4)
      ..lineTo(61, 77)
      ..lineTo(64.5, 74)
      ..lineTo(68, 77)
      ..lineTo(68, 63.6)
      ..cubicTo(65.6, 63.3, 63.3, 63.3, 61, 63.4)
      ..close();

    canvas.drawPath(left, Paint()..color = Colors.white);
    canvas.drawPath(
        right, Paint()..color = Colors.white.withValues(alpha: 0.82));
    canvas.drawPath(ribbon, Paint()..color = sand);
    canvas.restore();
  }

  @override
  bool shouldRepaint(AppLogoPainter old) =>
      old.tile != tile ||
      old.cornerRadius != cornerRadius ||
      old.backgroundOnly != backgroundOnly;
}
