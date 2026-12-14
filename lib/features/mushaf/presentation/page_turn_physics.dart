import 'package:flutter/gestures.dart' show DeviceGestureSettings;
import 'package:flutter/widgets.dart';

/// The page turn in progress. Kept by the reader, since physics are rebuilt.
class PageTurn {
  /// The page the last turn went to, until the next drag.
  double? _target;

  /// The drag under way: the page it started from, where, and its furthest point.
  double? _from;
  double _start = 0;
  double _furthest = 0;
}

/// Page turns that follow the finger: a small slide turns the page in its
/// direction, however slowly it is made and even if the finger rests before
/// lifting. Pulling back before letting go stays on the page. A new slide
/// counts at once, also while the last page is still settling.
///
/// Needs `pageSnapping: false`, or PageView puts its own physics on top.
class PageTurnPhysics extends ScrollPhysics {
  const PageTurnPhysics(this.turn, {super.parent});

  final PageTurn turn;

  /// Slower than this (logical px/s), only the distance counts.
  static const _flick = 80.0;

  /// How far the page must have moved for a slow slide to turn it.
  static const _enough = 10.0;

  /// Coming back this far from the furthest point means "no, stay".
  static const _back = 24.0;

  /// Slides are noticed a little sooner than the usual 8 px, so a slow one
  /// moves the page before it is taken for a long press.
  static const gestures = DeviceGestureSettings(touchSlop: 6);

  @override
  PageTurnPhysics applyTo(ScrollPhysics? ancestor) => PageTurnPhysics(turn, parent: buildParent(ancestor));

  @override
  double get minFlingVelocity => _flick;

  /// Quick to arrive, with no bounce.
  @override
  SpringDescription get spring => SpringDescription.withDampingRatio(mass: 0.5, stiffness: 140, ratio: 1.05);

  /// The page being read: where an unfinished turn is heading, else the nearest.
  double _current(ScrollMetrics position) {
    final page = position.pixels / position.viewportDimension;
    final nearest = page.roundToDouble();
    final target = turn._target;
    final settled = (page - nearest).abs() * position.viewportDimension < 1;
    return settled || target == null || (target - page).abs() >= 1.5 ? nearest : target;
  }

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    if (turn._from == null) {
      turn
        .._from = _current(position)
        .._start = position.pixels
        .._furthest = 0;
    }
    final moved = position.pixels - offset - turn._start;
    if (moved.sign != turn._furthest.sign || moved.abs() > turn._furthest.abs()) turn._furthest = moved;
    return super.applyPhysicsToUserOffset(position, offset);
  }

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) {
    final from = turn._from ?? _current(position);
    final moved = turn._from == null ? 0.0 : position.pixels - turn._start;
    final pulledBack = turn._furthest.abs() - moved.abs() > _back;
    turn._from = null;

    var step = 0.0;
    if (velocity.abs() > _flick) {
      // Thrown back towards where it came from: stay.
      if (moved == 0 || velocity.sign == moved.sign) step = velocity.sign;
    } else if (moved.abs() > _enough && !pulledBack) {
      step = moved.sign;
    }
    final width = position.viewportDimension;
    final pixels = ((from + step) * width).clamp(position.minScrollExtent, position.maxScrollExtent);
    turn._target = pixels / width;
    final tolerance = toleranceFor(position);
    if ((pixels - position.pixels).abs() < tolerance.distance) return null;
    // Past the first or last page the platform's own edge takes over.
    if (position.outOfRange) return super.createBallisticSimulation(position, velocity);
    return ScrollSpringSimulation(spring, position.pixels, pixels, velocity, tolerance: tolerance);
  }

  @override
  bool get allowImplicitScrolling => false;
}
