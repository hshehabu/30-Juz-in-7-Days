import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/locale_keys.g.dart';
import '../../core/services/app_update_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/soft_ui.dart';

/// A new version from Play, offered softly at the top of Today: update,
/// watch it download, restart into it. Nothing shows when there is none.
class UpdateCard extends ConsumerWidget {
  const UpdateCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stage = ref.watch(appUpdateProvider);
    final notifier = ref.read(appUpdateProvider.notifier);
    final theme = Theme.of(context);

    Widget card() {
      final (String text, String? action, VoidCallback? onAction) = switch (stage) {
        UpdateStage.available => (
            LocaleKeys.update.available.tr(),
            LocaleKeys.update.update.tr(),
            notifier.download,
          ),
        UpdateStage.downloading => (LocaleKeys.update.downloading.tr(), null, null),
        UpdateStage.ready => (
            LocaleKeys.update.ready.tr(),
            LocaleKeys.update.restart.tr(),
            notifier.install,
          ),
        UpdateStage.none => ('', null, null),
      };
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: SoftCard(
          key: const ValueKey('update_card'),
          gradient: true,
          padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 8, 10),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(color: AppColors.paper, shape: BoxShape.circle),
                child: stage == UpdateStage.downloading
                    ? const Padding(
                        padding: EdgeInsets.all(10),
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.auto_awesome_rounded, size: 18, color: AppColors.dustyGreenDark),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  text,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColors.signalBlack,
                  ),
                ),
              ),
              if (action != null)
                ElevatedButton(
                  onPressed: onAction,
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    shape: const StadiumBorder(),
                  ),
                  child: Text(action),
                ),
              if (stage == UpdateStage.available)
                IconButton(
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: notifier.dismiss,
                  icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.textMuted),
                ),
            ],
          ),
        ),
      );
    }

    return AnimatedSize(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        child: stage == UpdateStage.none ? const SizedBox(width: double.infinity) : card(),
      ),
    );
  }
}
