import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import '../../../../core/localization/app_language.dart';
import '../../../../core/localization/locale_keys.g.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';

/// The celebration when a khatmah is finished, as a bottom sheet. Closing it
/// any other way than "Start another" counts as "View summary".
class ChallengeCompletedSheet extends StatelessWidget {
  final VoidCallback onStartAnother;
  final VoidCallback onDismiss;

  /// Opens the system share sheet; the Share button is hidden when null.
  final VoidCallback? onShare;

  /// Shown under the dua, e.g. when the next khatmah begins on its own.
  final String? nextNote;

  const ChallengeCompletedSheet({
    super.key,
    required this.onStartAnother,
    required this.onDismiss,
    this.onShare,
    this.nextNote,
  });

  static Future<void> show(
    BuildContext context, {
    required VoidCallback onStartAnother,
    required VoidCallback onDismiss,
    VoidCallback? onShare,
    String? nextNote,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.paper,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => ChallengeCompletedSheet(
        onStartAnother: onStartAnother,
        onDismiss: onDismiss,
        onShare: onShare,
        nextNote: nextNote,
      ),
    ).then((startAnother) {
      if (startAnother == true) {
        onStartAnother();
      } else {
        onDismiss();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isAr = AppLanguage.isArabic(context);

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 12, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.mistGray,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Column(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: AppColors.controlSurface,
                    borderRadius: BorderRadius.circular(
                      AppColors.standardRadius,
                    ),
                    border: Border.all(color: AppColors.mistGray, width: 1.0),
                  ),
                  child: const Icon(
                    Icons.check_rounded,
                    color: AppColors.ink,
                    size: 28,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  LocaleKeys.completion_dialog.title.tr(),
                  style: AppTypography.appBarTitle(AppColors.signalBlack, isAr),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  LocaleKeys.completion_dialog.subtitle.tr(),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColors.signalBlack,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.secondaryNeutral,
                    borderRadius: BorderRadius.circular(
                      AppColors.standardRadius,
                    ),
                    border: Border.all(color: AppColors.secondaryBorder),
                  ),
                  child: Text(
                    LocaleKeys.completion_dialog.badge.tr(),
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: AppColors.ink,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  LocaleKeys.completion_dialog.dua.tr(),
                  style: AppTypography.scholarlyQuote(
                    AppColors.bodyGray,
                    isAr,
                  ).copyWith(fontSize: 14),
                  textAlign: TextAlign.center,
                ),
                if (nextNote != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    nextNote!,
                    key: const Key('completion_next_note'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: AppColors.dustyGreenDark,
                      fontWeight: FontWeight.w600,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 18),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: ElevatedButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppColors.standardRadius),
                ),
              ),
              child: Text(LocaleKeys.completion_dialog.start_another.tr()),
            ),
            if (onShare != null) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: onShare,
                icon: const Icon(Icons.share_rounded, size: 18),
                label: Text(LocaleKeys.share.button.tr()),
              ),
            ],
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(LocaleKeys.completion_dialog.view_summary.tr()),
            ),
          ],
        ),
      ),
    );
  }
}
