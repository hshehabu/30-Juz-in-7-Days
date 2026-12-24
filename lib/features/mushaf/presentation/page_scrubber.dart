import 'dart:math' as math;
import 'dart:ui';

import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../core/constants/quran_data.dart';
import '../../../core/localization/app_language.dart';
import '../../../core/localization/locale_keys.g.dart';
import '../../../core/theme/app_colors.dart';
import '../data/mushaf.dart';
import 'mushaf_index_page.dart';

/// The page a held finger points at. It starts at [origin], where the finger
/// went down ([pressX]); sliding left goes forward, as the mushaf does, and the
/// screen's edges are the first and last page. It starts slowly, so nearby
/// pages are easy to hit, and a resting finger's tremble changes nothing.
int pageUnderHeldFinger({required int origin, required double pressX, required double x, required double width}) {
  const still = 10.0;
  const edge = 20.0;
  final moved = x - pressX;
  if (moved.abs() <= still) return origin;
  final forward = moved < 0;
  final room = math.max(1.0, (forward ? pressX : width - pressX) - edge - still);
  final share = math.pow(((moved.abs() - still) / room).clamp(0.0, 1.0), 1.6);
  return (origin + share * ((forward ? Mushaf.pageCount : 1) - origin)).round();
}

/// Wakes the page slider: hold, slide without lifting, let go.
class ScrubHandle extends StatelessWidget {
  const ScrubHandle({super.key, required this.onStart, required this.onMove, required this.onEnd, required this.child});

  final VoidCallback onStart;

  /// Where the finger went down and where it is now, across the screen.
  final void Function(double pressX, double x) onMove;
  final VoidCallback onEnd;
  final Widget child;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: HitTestBehavior.opaque,
    gestures: {
      LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
        () => LongPressGestureRecognizer(duration: const Duration(milliseconds: 300)),
        (recognizer) => recognizer
          ..onLongPressStart = ((_) => onStart())
          ..onLongPressMoveUpdate = ((d) => onMove(d.globalPosition.dx - d.offsetFromOrigin.dx, d.globalPosition.dx))
          ..onLongPressEnd = ((_) => onEnd()),
      ),
    },
    child: child,
  );
}

/// The whole mushaf as one line, first page on the right, with the surah and
/// page the reader would land on shown above it.
class PageScrubber extends StatelessWidget {
  const PageScrubber({
    super.key,
    required this.page,
    required this.origin,
    required this.onChanged,
    required this.onReleased,
  });

  final ValueListenable<int> page;

  /// The page being read: marked on the line, and easy to come back to.
  final int origin;
  final ValueChanged<int> onChanged;
  final VoidCallback onReleased;

  static const _last = Mushaf.pageCount;

  void _point(double x, double width) {
    final at = (1 - x / width).clamp(0.0, 1.0);
    // Close to the page being read counts as that page.
    final originX = (1 - (origin - 1) / (_last - 1)) * width;
    onChanged((x - originX).abs() < 5 ? origin : 1 + (at * (_last - 1)).round());
  }

  @override
  Widget build(BuildContext context) {
    final isAr = AppLanguage.isArabic(context);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 10),
      child: Center(
        heightFactor: 1,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 480),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: SoftGlass(
            radius: 30,
            opacity: 0.9,
            child: ValueListenableBuilder(
              valueListenable: page,
              builder: (context, page, _) => Padding(
                padding: const EdgeInsets.fromLTRB(26, 18, 26, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      QuranData.surahAtTopOf(page).name(isAr),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 22,
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                        color: AppColors.signalBlack,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${LocaleKeys.common.page_number.tr(args: ['$page'])} · '
                      '${LocaleKeys.mushaf.juz.tr(args: ['${juzAt(page)}'])}',
                      style: TextStyle(
                        fontSize: 14.5,
                        color: AppColors.textMuted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Semantics(
                      slider: true,
                      label: LocaleKeys.mushaf.slide_to_page.tr(),
                      value: LocaleKeys.common.page_number.tr(args: ['$page']),
                      increasedValue: LocaleKeys.common.page_number.tr(args: ['${math.min(page + 1, _last)}']),
                      decreasedValue: LocaleKeys.common.page_number.tr(args: ['${math.max(page - 1, 1)}']),
                      onIncrease: () => onChanged(math.min(page + 1, _last)),
                      onDecrease: () => onChanged(math.max(page - 1, 1)),
                      onTap: onReleased,
                      child: LayoutBuilder(
                        builder: (context, box) => GestureDetector(
                          key: const ValueKey('mushaf_scrubber'),
                          behavior: HitTestBehavior.opaque,
                          excludeFromSemantics: true,
                          dragStartBehavior: DragStartBehavior.down,
                          onTapUp: (d) {
                            _point(d.localPosition.dx, box.maxWidth);
                            onReleased();
                          },
                          onHorizontalDragStart: (d) => _point(d.localPosition.dx, box.maxWidth),
                          onHorizontalDragUpdate: (d) => _point(d.localPosition.dx, box.maxWidth),
                          onHorizontalDragEnd: (_) => onReleased(),
                          child: CustomPaint(
                            size: Size(box.maxWidth, 48),
                            painter: _LinePainter(
                              at: (page - 1) / (_last - 1),
                              origin: (origin - 1) / (_last - 1),
                              dark: AppColors.isDark,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter({required this.at, required this.origin, required this.dark});

  /// Shares of the mushaf, 0 to 1 from the right.
  final double at;
  final double origin;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final thumb = Offset((1 - at) * size.width, y);
    final line = Paint()
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round
      ..color = dark ? AppColors.secondaryBorder : AppColors.secondaryNeutral;
    canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    final green = Paint()..color = AppColors.dustyGreen;
    canvas.drawLine(Offset(size.width, y), thumb, line..color = AppColors.dustyGreen);
    canvas.drawCircle(Offset((1 - origin) * size.width, y - 17), 2.5, green);
    canvas.drawCircle(thumb, 12, green);
    canvas.drawCircle(thumb, 4.5, Paint()..color = AppColors.buttonText);
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.at != at || old.origin != origin || old.dark != dark;
}

/// "Back to page 350", for a few seconds after a jump with the slider.
class ReturnPill extends StatelessWidget {
  const ReturnPill({super.key, required this.page, required this.onTap});

  final int page;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SoftGlass(
      radius: 20,
      opacity: 0.94,
      child: InkWell(
        key: const ValueKey('mushaf_return'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.undo_rounded, size: 18, color: AppColors.dustyGreen),
              const SizedBox(width: 8),
              Text(
                LocaleKeys.mushaf.back_to_page.tr(args: ['$page']),
                style: TextStyle(
                  fontSize: 14,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                  color: AppColors.dustyGreenDark,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A frosted floating surface.
class SoftGlass extends StatelessWidget {
  const SoftGlass({super.key, required this.radius, required this.child, this.opacity = 0.72});

  final double radius;
  final double opacity;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = AppColors.isDark;
    final corners = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: corners,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.25 : 0.05),
            blurRadius: 18,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: corners,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: (dark ? AppColors.secondaryNeutral : AppColors.paper).withValues(alpha: opacity),
              borderRadius: corners,
              border: Border.all(color: AppColors.mistGray.withValues(alpha: 0.45)),
            ),
            // Its own Material, so a button's ripple shows on the glass.
            child: Material(type: MaterialType.transparency, child: child),
          ),
        ),
      ),
    );
  }
}
