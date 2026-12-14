import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../core/localization/app_language.dart';
import '../../core/localization/locale_keys.g.dart';
import '../../core/services/feedback_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/pull_down_sheet.dart';
import '../../core/widgets/soft_ui.dart';

/// What this version brings, shown once to those who updated to it. Someone
/// new to the app (still before its tour) has nothing to compare, so they
/// only have the version noted.
class WhatsNewSheet extends StatelessWidget {
  const WhatsNewSheet({super.key});

  /// Shows the sheet if this version is new to someone who used an earlier
  /// one. Returns whether it was shown.
  /// [established]: the khatmah began before today, so this isn't a first
  /// visit.
  static Future<bool> maybeShow(
    BuildContext context,
    StorageService storage, {
    required bool established,
  }) async {
    const current = FeedbackService.version;
    if (storage.lastSeenVersion == current) return false;
    final updated = established && !storage.isTourPending;
    await storage.setLastSeenVersion(current);
    if (!updated || !context.mounted) return false;
    await showPullDownSheet<void>(context, builder: (_) => const WhatsNewSheet());
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isAr = AppLanguage.isArabic(context);
    final items = [
      (Icons.auto_stories_rounded, LocaleKeys.whats_new.mushaf.tr(), LocaleKeys.whats_new.mushaf_sub.tr()),
      (Icons.search_rounded, LocaleKeys.whats_new.search.tr(), null),
      (Icons.flag_rounded, LocaleKeys.whats_new.juz.tr(), null),
      (Icons.waves_rounded, LocaleKeys.whats_new.smooth.tr(), null),
    ];

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 12, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHandle(),
            const SizedBox(height: 20),
            const Center(child: RoundMark(icon: Icons.auto_awesome_rounded, filled: true, size: 56)),
            const SizedBox(height: 14),
            Text(
              LocaleKeys.whats_new.title.tr(),
              textAlign: TextAlign.center,
              style: AppTypography.appBarTitle(AppColors.signalBlack, isAr),
            ),
            const SizedBox(height: 4),
            Text(
              FeedbackService.version,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                gradient: AppColors.softGradient,
                borderRadius: BorderRadius.circular(AppColors.listRadius),
              ),
              child: Column(
                children: [
                  for (final (i, (icon, title, sub)) in items.indexed) ...[
                    if (i > 0) const Divider(height: 1, color: AppColors.secondaryNeutral),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: const BoxDecoration(color: AppColors.paper, shape: BoxShape.circle),
                            child: Icon(icon, size: 18, color: AppColors.dustyGreenDark),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.signalBlack,
                                  ),
                                ),
                                if (sub != null)
                                  Text(sub, style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textMuted)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              key: const ValueKey('whats_new_ok'),
              onPressed: () => Navigator.of(context).pop(),
              style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              child: Text(LocaleKeys.whats_new.ok.tr()),
            ),
          ],
        ),
      ),
    );
  }
}
