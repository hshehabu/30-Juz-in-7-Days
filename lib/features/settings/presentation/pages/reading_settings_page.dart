import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/localization/locale_keys.g.dart';
import '../../../../core/widgets/soft_ui.dart';
import '../../../challenge/presentation/notifiers/challenge_providers.dart';
import '../../../challenge/presentation/widgets/reading_plan_picker.dart';
import '../../../kahf/kahf_friday.dart';
import '../../../scan/presentation/scan_page.dart';
import '../widgets/settings_rows.dart';

/// How the day's reading goes: its sittings, Al-Kahf on Fridays, the camera
/// for a paper mushaf, and one khatmah after another.
class ReadingSettingsPage extends ConsumerStatefulWidget {
  const ReadingSettingsPage({super.key});

  @override
  ConsumerState<ReadingSettingsPage> createState() =>
      _ReadingSettingsPageState();
}

class _ReadingSettingsPageState extends ConsumerState<ReadingSettingsPage> {
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(challengeStateProvider);
    final storage = ref.watch(storageServiceProvider);
    return SettingsSection(
      title: LocaleKeys.settings.reading.tr(),
      children: [
        SoftGroup(
          children: [
            SettingsRow(
              key: const Key('settings_reading_plan'),
              icon: Icons.view_agenda_outlined,
              title: LocaleKeys.reading.picker_title.tr(),
              subtitle: ReadingPlanPicker.label(state.readingPlanParts),
              onTap: () => ReadingPlanPicker.show(context, ref),
            ),
          ],
        ),
        const SizedBox(height: 14),
        SoftGroup(
          children: [
            SettingsSwitch(
              key: const Key('settings_kahf'),
              title: LocaleKeys.kahf.title.tr(),
              subtitle: LocaleKeys.kahf.own.tr(),
              value: ref.watch(kahfFridayProvider.select((k) => k.enabled)),
              onChanged: ref.read(kahfFridayProvider.notifier).setEnabled,
            ),
            if (ScanPage.isSupported)
              SettingsSwitch(
                key: const Key('settings_scan'),
                title: LocaleKeys.scan.title.tr(),
                subtitle: LocaleKeys.scan.desc.tr(),
                value: storage.isScanEnabled,
                onChanged: (on) async {
                  await storage.setScanEnabled(on);
                  if (mounted) setState(() {});
                },
              ),
            SettingsSwitch(
              title: LocaleKeys.settings.auto_continue.tr(),
              subtitle: LocaleKeys.settings.auto_continue_desc.tr(),
              value: storage.isAutoContinueEnabled,
              onChanged: ref
                  .read(challengeStateProvider.notifier)
                  .setAutoContinue,
            ),
          ],
        ),
      ],
    );
  }
}
