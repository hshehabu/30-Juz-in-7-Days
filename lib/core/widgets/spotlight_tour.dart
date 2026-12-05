import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../localization/locale_keys.g.dart';
import '../theme/app_colors.dart';

/// One stop of the tour: what to light up and what to say about it.
class TourStep {
  /// Finds the widget to light up. A step whose target can't be found
  /// (not on screen in this state) is skipped.
  final BuildContext? Function() target;
  final String title;
  final String body;

  /// Corner radius of the lit area, and how far it reaches past the target.
  final double radius;
  final double padding;

  const TourStep({
    required this.target,
    required this.title,
    required this.body,
    this.radius = 22,
    this.padding = 6,
  });
}

/// A short guided tour: the screen dims softly, one thing at a time is lit,
/// and a small card says what it does. The light glides from one stop to
/// the next. Back or Skip ends it.
///
/// Drawn with one painter; no packages or images.
class SpotlightTour {
  static Future<void> show(BuildContext context, List<TourStep> steps) {
    return Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        opaque: false,
        transitionDuration: const Duration(milliseconds: 260),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (_, _, _) => _TourView(steps: steps),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  /// The first widget under [root] with [key], for targets that live deep
  /// inside another widget.
  static BuildContext? find(BuildContext? root, Key key) {
    if (root == null || !root.mounted) return null;
    Element? found;
    void visit(Element e) {
      if (found != null) return;
      if (e.widget.key == key) {
        found = e;
        return;
      }
      e.visitChildren(visit);
    }

    (root as Element).visitChildren(visit);
    return found;
  }
}

class _TourView extends StatefulWidget {
  final List<TourStep> steps;
  const _TourView({required this.steps});

  @override
  State<_TourView> createState() => _TourViewState();
}

class _TourViewState extends State<_TourView> with TickerProviderStateMixin {
  late final AnimationController _move = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );
  late final CurvedAnimation _curve =
      CurvedAnimation(parent: _move, curve: Curves.easeInOutCubic);

  /// Steps that have a target right now, in order.
  late final List<TourStep> _steps;
  int _index = 0;
  Rect? _from;
  Rect? _to;
  Size? _lastSize;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _steps = [for (final s in widget.steps) if (_box(s) != null) s];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_steps.isEmpty) {
        Navigator.of(context).pop();
      } else {
        _goTo(0);
      }
    });
  }

  @override
  void dispose() {
    _curve.dispose();
    _move.dispose();
    _pulse.dispose();
    super.dispose();
  }

  bool get _reduceMotion => MediaQuery.disableAnimationsOf(context);

  RenderBox? _box(TourStep step) {
    final ctx = step.target();
    if (ctx == null || !ctx.mounted) return null;
    final box = ctx.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize ? box : null;
  }

  Rect? _measure(TourStep step) {
    final box = _box(step);
    if (box == null) return null;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    return rect.inflate(step.padding);
  }

  Rect? get _current => _from == null || _to == null
      ? _to
      : Rect.lerp(_from, _to, _curve.value);

  Future<void> _goTo(int index) async {
    if (_busy) return;
    if (index >= _steps.length) {
      Navigator.of(context).pop();
      return;
    }
    _busy = true;
    final step = _steps[index];
    final ctx = step.target();
    // Bring it into view first (Today's card may sit under the fold at a
    // large font). Targets outside a scroll view are left as they are.
    if (ctx != null && ctx.mounted) {
      await Scrollable.ensureVisible(
        ctx,
        alignment: 0.1,
        duration:
            _reduceMotion ? Duration.zero : const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
    if (!mounted) return;
    final rect = _measure(step);
    _busy = false;
    if (rect == null) {
      // Gone since the tour began: move on.
      setState(() => _index = index);
      return _goTo(index + 1);
    }
    setState(() {
      _index = index;
      // The first stop closes in from a little wider; later ones glide over.
      _from = _current ?? rect.inflate(36);
      _to = rect;
    });
    if (_reduceMotion) {
      _move.value = 1;
    } else {
      _move.forward(from: 0);
      _pulse.repeat();
    }
  }

  void _next() {
    HapticFeedback.selectionClick();
    _goTo(_index + 1);
  }

  void _skip() => Navigator.of(context).pop();

  /// Rotation or a new window size: light the same stop in its new place.
  void _remeasure() {
    if (_steps.isEmpty || _to == null) return;
    final rect = _measure(_steps[_index]);
    if (rect == null) return;
    setState(() {
      _from = rect;
      _to = rect;
    });
    _move.value = 1;
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    if (_lastSize != null && _lastSize != size) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _remeasure();
      });
    }
    _lastSize = size;
    final padding = MediaQuery.paddingOf(context);
    final last = _index >= _steps.length - 1;
    final step = _steps.isEmpty ? null : _steps[_index];

    return Material(
      type: MaterialType.transparency,
      child: AnimatedBuilder(
        animation: Listenable.merge([_move, _pulse]),
        builder: (context, _) {
          final hole = _current;
          return Stack(
            children: [
              // The dim layer; a tap anywhere moves on.
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: hole == null ? null : _next,
                  child: CustomPaint(
                    painter: _SpotlightPainter(
                      hole: hole,
                      radius: step?.radius ?? 22,
                      pulse: _move.isAnimating ? 0 : _pulse.value,
                    ),
                  ),
                ),
              ),
              if (hole != null && step != null)
                CustomSingleChildLayout(
                  delegate: _CardPlacement(hole: hole, safe: padding),
                  child: _card(step, last),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _card(TourStep step, bool last) {
    final theme = Theme.of(context);
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 18, 14, 14),
        decoration: BoxDecoration(
          color: AppColors.paper,
          borderRadius: BorderRadius.circular(AppColors.cardRadius),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.12),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: AnimatedSwitcher(
          duration: _reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 240),
          layoutBuilder: (current, previous) => Stack(
            alignment: AlignmentDirectional.topStart,
            children: [...previous, ?current],
          ),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, 0.06),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          child: Column(
            key: ValueKey(_index),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: Text(
                  step.title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppColors.signalBlack,
                    height: 1.3,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: Text(
                  step.body,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppColors.secondaryText,
                    height: 1.45,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  _Dots(count: _steps.length, index: _index),
                  const Spacer(),
                  if (!last)
                    TextButton(
                      key: const Key('tour_skip'),
                      onPressed: _skip,
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.textMuted,
                        minimumSize: const Size(48, 40),
                      ),
                      child: Text(LocaleKeys.tour.skip.tr()),
                    ),
                  const SizedBox(width: 4),
                  ElevatedButton(
                    key: const Key('tour_next'),
                    onPressed: _next,
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(0, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      shape: const StadiumBorder(),
                    ),
                    child: Text(
                      last
                          ? LocaleKeys.tour.done.tr()
                          : LocaleKeys.tour.next.tr(),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Where we are: a short bar for this stop, dots for the rest.
class _Dots extends StatelessWidget {
  final int count;
  final int index;
  const _Dots({required this.count, required this.index});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: LocaleKeys.tour.step.tr(args: ['${index + 1}', '$count']),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              margin: const EdgeInsetsDirectional.only(end: 5),
              width: i == index ? 18 : 6,
              height: 6,
              decoration: BoxDecoration(
                color: i == index
                    ? AppColors.dustyGreenDark
                    : AppColors.secondaryNeutral,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
        ],
      ),
    );
  }
}

/// A soft dark veil with a rounded window, a thin light edge, and a ring
/// that breathes outward to draw the eye.
class _SpotlightPainter extends CustomPainter {
  final Rect? hole;
  final double radius;
  final double pulse;

  _SpotlightPainter({
    required this.hole,
    required this.radius,
    required this.pulse,
  });

  static const _veil = Color(0xA6141B18);

  @override
  void paint(Canvas canvas, Size size) {
    final screen = Offset.zero & size;
    if (hole == null) {
      canvas.drawRect(screen, Paint()..color = _veil);
      return;
    }
    final r = math.min(radius, hole!.shortestSide / 2);
    final window = RRect.fromRectAndRadius(hole!, Radius.circular(r));
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(screen)
        ..addRRect(window),
      Paint()..color = _veil,
    );
    canvas.drawRRect(
      window,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Colors.white.withValues(alpha: 0.9),
    );
    if (pulse > 0) {
      final grow = 12 * Curves.easeOut.transform(pulse);
      canvas.drawRRect(
        window.inflate(grow),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white.withValues(alpha: 0.45 * (1 - pulse)),
      );
    }
  }

  @override
  bool shouldRepaint(_SpotlightPainter old) =>
      old.hole != hole || old.radius != radius || old.pulse != pulse;
}

/// Puts the card under the lit area if it fits, else above it, else at the
/// bottom of the screen.
class _CardPlacement extends SingleChildLayoutDelegate {
  final Rect hole;
  final EdgeInsets safe;

  _CardPlacement({required this.hole, required this.safe});

  static const _gap = 14.0;
  static const _margin = 16.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final width = math.min(constraints.maxWidth - _margin * 2, 420.0);
    return BoxConstraints(
      minWidth: width,
      maxWidth: width,
      maxHeight: constraints.maxHeight - safe.vertical - _margin * 2,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size child) {
    final x = (size.width - child.width) / 2;
    final minY = safe.top + _margin;
    final maxY = size.height - safe.bottom - _margin - child.height;
    final below = hole.bottom + _gap;
    final above = hole.top - _gap - child.height;
    final double y;
    if (below <= maxY) {
      y = below;
    } else if (above >= minY) {
      y = above;
    } else {
      y = maxY;
    }
    return Offset(x, y.clamp(minY, math.max(minY, maxY)));
  }

  @override
  bool shouldRelayout(_CardPlacement old) =>
      old.hole != hole || old.safe != safe;
}
