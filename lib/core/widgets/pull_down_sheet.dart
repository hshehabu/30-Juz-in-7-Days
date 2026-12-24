import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// Shows a bottom sheet whose content may scroll. A sheet that scrolls
/// normally can't be swiped down, because the scroll view takes the drag.
/// Here, once the content is at the top, pulling further down moves the
/// sheet itself and closes it, as with a short sheet.
Future<T?> showPullDownSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  double radius = AppColors.sheetRadius,
  Color? color,
  bool useSafeArea = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: useSafeArea,
    // The sheet paints its own background so the whole of it moves.
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (sheetContext) => PullDownToClose(
      radius: radius,
      color: color ?? AppColors.paper,
      // The sheet's colour runs to the screen's edge, its content stays above
      // the phone's navigation bar (three buttons are far taller than the
      // gesture line).
      child: SafeArea(
        top: false,
        child: Builder(builder: builder),
      ),
    ),
  );
}

class PullDownToClose extends StatefulWidget {
  final Widget child;
  final double radius;
  final Color? color;

  const PullDownToClose({
    super.key,
    required this.child,
    this.radius = AppColors.sheetRadius,
    this.color,
  });

  @override
  State<PullDownToClose> createState() => _PullDownToCloseState();
}

class _PullDownToCloseState extends State<PullDownToClose>
    with SingleTickerProviderStateMixin {
  // Same feel as Flutter's own sheet drag.
  static const _flingVelocity = 700.0;
  static const _closeFraction = 0.3;

  late final AnimationController _settle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );
  double _offset = 0;
  double _settleFrom = 0;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _settle.addListener(
        () => setState(() => _offset = _settleFrom * (1 - _settle.value)));
  }

  @override
  void dispose() {
    _settle.dispose();
    super.dispose();
  }

  double get _height => context.size?.height ?? 400;

  void _drag(double dy) {
    if (_closing) return;
    _settle.stop();
    setState(() => _offset = (_offset + dy).clamp(0.0, _height));
  }

  void _release(double velocity) {
    if (_offset == 0 || _closing) return;
    if (velocity > _flingVelocity || _offset > _height * _closeFraction) {
      _closing = true;
      Navigator.of(context).maybePop();
    } else {
      _settleFrom = _offset;
      _settle.forward(from: 0);
    }
  }

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical || n.depth != 0) return false;
    if (n is OverscrollNotification && n.dragDetails != null && n.overscroll < 0) {
      // Pulling down past the top.
      _drag(-n.overscroll);
    } else if (n is ScrollUpdateNotification &&
        n.dragDetails != null &&
        _offset > 0 &&
        (n.scrollDelta ?? 0) > 0) {
      // Pushing back up while the sheet is lowered.
      _drag(-(n.scrollDelta ?? 0));
    } else if (n is ScrollEndNotification) {
      _release(n.dragDetails?.primaryVelocity ?? 0);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Transform.translate(
      offset: Offset(0, _offset),
      child: Material(
        color: widget.color ?? AppColors.paper,
        borderRadius: BorderRadius.vertical(top: Radius.circular(widget.radius)),
        clipBehavior: Clip.antiAlias,
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          // Clamping physics on every platform, so pulling at the top
          // reports an overscroll instead of bouncing.
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(
              physics: const ClampingScrollPhysics(),
              overscroll: false,
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
