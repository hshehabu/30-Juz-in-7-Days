import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme/app_colors.dart';

class FloatingNavItem {
  final IconData icon;
  final String label;

  /// Optional key on the button, e.g. for the quick tour to find it.
  final Key? key;

  const FloatingNavItem({required this.icon, required this.label, this.key});
}

/// A floating capsule navigation bar with a highlight that slides to the
/// selected tab. Direction-aware, so it mirrors correctly in Arabic.
///
/// [compact] (landscape): the buttons sit close together in a shorter pill
/// centred at the bottom, instead of spreading across a wide screen.
class FloatingNavBar extends StatelessWidget {
  final List<FloatingNavItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;

  const FloatingNavBar({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onTap,
    this.compact = false,
  });

  final bool compact;

  static const double _height = 64;
  static const double _compactHeight = 56;

  /// Width each button gets in the compact pill.
  static const double _compactItemWidth = 108;
  static const double _inset = 5;
  static const Duration _duration = Duration(milliseconds: 280);

  /// Space above the pill; the blur starts below it, level with the pill.
  static const double _barTop = 4;

  @override
  Widget build(BuildContext context) {
    final count = items.length;
    final x = count <= 1 ? 0.0 : -1.0 + 2.0 * currentIndex / (count - 1);
    final height = compact ? _compactHeight : _height;

    // Glass: the page shows through, blurred, under a light white veil.
    final pillInner = Container(
      height: height,
      width: compact ? _compactItemWidth * count + _inset * 2 : null,
      decoration: BoxDecoration(
        color: AppColors.paper.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(height / 2),
        border: Border.all(color: AppColors.mistGray.withValues(alpha: 0.8)),
      ),
      padding: const EdgeInsets.all(_inset),
      child: Stack(
        children: [
          // Sliding highlight behind the selected item.
          AnimatedAlign(
            alignment: AlignmentDirectional(x, 0),
            duration: _duration,
            curve: Curves.easeOutCubic,
            child: FractionallySizedBox(
              widthFactor: 1 / count,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.secondaryNeutral,
                  borderRadius: BorderRadius.circular(
                    (height - _inset * 2) / 2,
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (var i = 0; i < count; i++)
                Expanded(
                  child: _NavButton(
                    key: items[i].key,
                    item: items[i],
                    selected: i == currentIndex,
                    onTap: () {
                      if (i != currentIndex) {
                        HapticFeedback.selectionClick();
                      }
                      onTap(i);
                    },
                  ),
                ),
            ],
          ),
        ],
      ),
    );
    final pill = ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: pillInner,
      ),
    );

    final bar = SafeArea(
      top: false,
      minimum: EdgeInsets.only(bottom: compact ? 8 : 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, _barTop, 20, 0),
        child: compact ? Center(heightFactor: 1, child: pill) : pill,
      ),
    );

    // Content scrolling under the bar is softly blurred down to the screen
    // edge, never above the pill. In portrait it starts at the pill's top;
    // in landscape, where height is scarce, only from the last quarter of
    // the pill, so it stays a thin band at the very bottom.
    return Stack(
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: compact ? _barTop + _compactHeight * 0.75 : _barTop,
          bottom: 0,
          child: const IgnorePointer(child: _FrostedFade()),
        ),
        bar,
      ],
    );
  }
}

/// A light, see-through blur: no colour on top and only a little softening,
/// so what is behind stays readable and just loses its sharp edges.
class _FrostedFade extends StatelessWidget {
  const _FrostedFade();

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 2.5, sigmaY: 2.5),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  final FloatingNavItem item;
  final bool selected;
  final VoidCallback onTap;

  const _NavButton({
    super.key,
    required this.item,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.dustyGreenDark : AppColors.secondaryText;

    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: color),
                duration: FloatingNavBar._duration,
                builder: (_, c, _) => Icon(item.icon, size: 22, color: c),
              ),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: AnimatedDefaultTextStyle(
                  duration: FloatingNavBar._duration,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.1,
                    color: color,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    fontFamily: DefaultTextStyle.of(context).style.fontFamily,
                  ),
                  child: Text(item.label, maxLines: 1),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
