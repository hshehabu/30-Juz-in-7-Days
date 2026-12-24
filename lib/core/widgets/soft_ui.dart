import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// The app's shared look, taken from the Journey page: soft gradient cards
/// without borders, grouped lists with thin dividers, plain section titles
/// and round marks.

/// A soft card. [gradient] gives the green-to-sand wash used for the main
/// card of a page; otherwise it is a quiet sage surface.
class SoftCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool gradient;
  final Color? color;
  final VoidCallback? onTap;

  const SoftCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.gradient = false,
    this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppColors.cardRadius);
    final decoration = BoxDecoration(
      gradient: gradient ? AppColors.softGradient : null,
      color: gradient ? null : (color ?? AppColors.controlSurface),
      borderRadius: radius,
    );
    if (onTap == null) {
      return Container(
        width: double.infinity,
        padding: padding,
        decoration: decoration,
        child: child,
      );
    }
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Ink(
          width: double.infinity,
          padding: padding,
          decoration: decoration,
          child: child,
        ),
      ),
    );
  }
}

/// Rows in one rounded box with thin dividers between them.
class SoftGroup extends StatelessWidget {
  final List<Widget> children;

  /// Start inset of the dividers, to line up with the rows' text.
  final double dividerIndent;
  final Color? color;

  const SoftGroup({
    super.key,
    required this.children,
    this.dividerIndent = 0,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: color ?? AppColors.paper,
        borderRadius: BorderRadius.circular(AppColors.listRadius),
        border: Border.all(color: AppColors.secondaryNeutral),
      ),
      clipBehavior: Clip.antiAlias,
      // So that a touch shows on the rows, over the box's color.
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  thickness: 1,
                  indent: dividerIndent,
                  color: AppColors.secondaryNeutral,
                ),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// A plain section title, optionally with something at the end.
class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;

  const SectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.signalBlack,
                ),
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// A small muted label above a group, as in settings.
class GroupLabel extends StatelessWidget {
  final String text;
  const GroupLabel(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 4, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppColors.textMuted,
        ),
      ),
    );
  }
}

/// A round mark: a number, an icon, or a check once done.
class RoundMark extends StatelessWidget {
  final String? text;
  final IconData? icon;
  final bool filled;
  final bool muted;
  final double size;

  const RoundMark({
    super.key,
    this.text,
    this.icon,
    this.filled = false,
    this.muted = false,
    this.size = 34,
  });

  @override
  Widget build(BuildContext context) {
    final fg = filled
        ? Colors.white
        : muted
            ? AppColors.textMuted
            : AppColors.dustyGreenDark;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: filled ? AppColors.dustyGreenDark : AppColors.softMark,
      ),
      child: icon != null
          ? Icon(icon, size: size * 0.52, color: fg)
          : Text(
              text ?? '',
              style: TextStyle(
                fontSize: size * 0.38,
                fontWeight: FontWeight.w700,
                color: filled
                    ? Colors.white
                    : muted
                        ? AppColors.textMuted
                        : AppColors.signalBlack,
              ),
            ),
    );
  }
}

/// A small filled pill, for the one thing on a row that matters.
class SoftPill extends StatelessWidget {
  final String text;
  final bool strong;
  const SoftPill(this.text, {super.key, this.strong = true});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: strong ? AppColors.dustyGreenDark : AppColors.secondaryNeutral,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: strong ? Colors.white : AppColors.dustyGreenDark,
        ),
      ),
    );
  }
}

/// The top of every bottom sheet: a handle, then a title and an optional
/// subtitle. Sheets read the same everywhere.
class SheetHeader extends StatelessWidget {
  final String? title;
  final String? subtitle;
  final Widget? trailing;

  const SheetHeader({super.key, this.title, this.subtitle, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SheetHandle(),
        if (title != null) ...[
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  title!,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: AppColors.signalBlack,
                    height: 1.25,
                  ),
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 8), trailing!],
            ],
          ),
        ],
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          Text(
            subtitle!,
            style: TextStyle(
              fontSize: 13.5,
              color: AppColors.secondaryText,
              height: 1.4,
            ),
          ),
        ],
      ],
    );
  }
}

class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 36,
        height: 4,
        decoration: BoxDecoration(
          color: AppColors.mistGray,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}
