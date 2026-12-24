import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/localization/locale_keys.g.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/date_utils.dart';
import '../../../../core/widgets/soft_ui.dart';
import '../../../backup/backup_actions.dart';
import '../../../challenge/presentation/notifiers/challenge_providers.dart';
import '../widgets/settings_rows.dart';

/// Saving the reader's progress to a file, and bringing it back.
class BackupSettingsPage extends ConsumerWidget {
  const BackupSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final last = ref.watch(
      challengeStateProvider.select((s) => s.lastBackupAt),
    );
    return SettingsSection(
      title: LocaleKeys.settings.backup.tr(),
      children: [
        SoftGroup(
          children: [
            Builder(
              builder: (rowContext) => SettingsRow(
                key: const Key('settings_save_backup_file'),
                icon: Icons.save_alt_rounded,
                title: LocaleKeys.settings.save_backup_file.tr(),
                subtitle: last != null
                    ? LocaleKeys.settings.last_backup.tr(
                        args: [
                          AppDateUtils.formatDateWithYear(
                            last,
                            context.locale.languageCode,
                          ),
                        ],
                      )
                    : LocaleKeys.settings.save_backup_file_desc.tr(),
                onTap: () => BackupActions.saveBackupFile(rowContext, ref),
              ),
            ),
            SettingsRow(
              icon: Icons.restore_rounded,
              title: LocaleKeys.settings.import_backup.tr(),
              subtitle: LocaleKeys.settings.import_backup_desc.tr(),
              onTap: () => BackupActions.showRestoreOptions(context, ref),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          LocaleKeys.settings.backup_auto_note.tr(),
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
        ),
      ],
    );
  }
}
