import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/soft_ui.dart';

/// Settings of one kind, on a page of their own.
class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  static Future<void> open(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        title,
        style: AppTypography.appBarTitle(AppColors.signalBlack),
      ),
    ),
    body: ListView(
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        24 + MediaQuery.paddingOf(context).bottom,
      ),
      children: children,
    ),
  );
}

/// A soft mark, a title, what it is set to, and where it leads.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.warning = false,
    this.leads = true,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  /// The subtitle says that something needs attention.
  final bool warning;

  /// Opens something: shown by an arrow.
  final bool leads;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 3, 12, 3),
      leading: RoundMark(icon: icon, size: 36),
      title: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: warning ? AppColors.terracotta : AppColors.textMuted,
                fontWeight: warning ? FontWeight.w600 : null,
              ),
            ),
      trailing: leads
          ? Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: AppColors.textMuted,
            )
          : null,
      onTap: onTap,
    );
  }
}

class SettingsSwitch extends StatelessWidget {
  const SettingsSwitch({
    super.key,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SwitchListTile(
      value: value,
      activeThumbColor: AppColors.buttonText,
      activeTrackColor: AppColors.ink,
      title: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
      ),
      onChanged: onChanged,
    );
  }
}
