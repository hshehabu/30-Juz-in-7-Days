import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../localization/locale_keys.g.dart';
import '../theme/app_colors.dart';
import '../theme/theme_controller.dart';

/// A soft round sun / moon in the top corner: one tap turns the app light or
/// dark (whatever it shows now, it switches to the other).
class ThemeToggleButton extends ConsumerWidget {
  const ThemeToggleButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = AppColors.isDark;
    final label = dark
        ? LocaleKeys.settings.theme_light.tr()
        : LocaleKeys.settings.theme_dark.tr();
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 12),
      child: Semantics(
        button: true,
        label: label,
        child: Tooltip(
          message: label,
          child: Material(
            color: AppColors.softMark,
            shape: const CircleBorder(),
            child: InkWell(
              key: const Key('theme_toggle'),
              customBorder: const CircleBorder(),
              onTap: () {
                HapticFeedback.selectionClick();
                final button = context.findRenderObject()! as RenderBox;
                ref
                    .read(themeModeProvider.notifier)
                    .set(
                      dark ? AppThemeMode.light : AppThemeMode.dark,
                      from: button.localToGlobal(
                        button.size.center(Offset.zero),
                      ),
                    );
              },
              child: SizedBox(
                width: 40,
                height: 40,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 320),
                  transitionBuilder: (child, anim) => RotationTransition(
                    turns: Tween(begin: -0.25, end: 0.0).animate(anim),
                    child: FadeTransition(opacity: anim, child: child),
                  ),
                  child: Icon(
                    dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                    key: ValueKey(dark),
                    size: 20,
                    color: AppColors.dustyGreenDark,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
