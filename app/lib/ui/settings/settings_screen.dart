import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../core/time/date_formatters.dart';
import '../../core/time/date_key.dart';
import '../../l10n/app_strings.dart';
import '../../state/app_controller.dart';
import '../common/pill_badge.dart';
import 'phone_setup_checklist.dart';
import 'widget_guide_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final s = controller.settings;
    final backupLabel = s.lastBackupAtMs == null
        ? 'Auto-saved to Documents/MedicineReminder/ after every change.'
        : 'Last saved: ${DateFormatters.dateTimeFromMs(s.lastBackupAtMs!)}';

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: <Widget>[
            Text(
              AppStrings.navSettings,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 16),
            _MenuGroup(
              title: 'Reliability & Widgets',
              children: <Widget>[
                ListTile(
                  leading: const _LeadingIcon(
                    icon: Icons.verified_user_rounded,
                    color: AppColors.emerald,
                    bg: AppColors.emeraldSoft,
                  ),
                  title: const Text(AppStrings.phoneChecklistTitle),
                  subtitle: const Text(AppStrings.phoneChecklistSubtitle),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          PhoneSetupChecklistScreen(controller: controller),
                    ),
                  ),
                ),
                const Divider(indent: 68),
                ListTile(
                  leading: const _LeadingIcon(
                    icon: Icons.widgets_rounded,
                    color: AppColors.teal,
                    bg: AppColors.tealSoft,
                  ),
                  title: const Text(AppStrings.widgetGuideTitle),
                  subtitle: const Text(AppStrings.widgetGuideSubtitle),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const WidgetGuideScreen(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _MenuGroup(
              title: AppStrings.backupAndRestore,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(
                    backupLabel,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                ListTile(
                  leading: const _LeadingIcon(
                    icon: Icons.save_alt_rounded,
                    color: AppColors.teal,
                    bg: AppColors.tealSoft,
                  ),
                  title: const Text('Save Backup Now'),
                  subtitle: const Text('Saves schedules, history & photos offline'),
                  onTap: () async {
                    final saved =
                        await controller.exportBackupNow(manualTimestamp: true);
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          saved != null
                              ? 'Saved offline to $saved'
                              : 'Could not save backup right now.',
                        ),
                      ),
                    );
                  },
                ),
                const Divider(indent: 68),
                ListTile(
                  leading: const _LeadingIcon(
                    icon: Icons.upload_file_rounded,
                    color: AppColors.indigo,
                    bg: AppColors.indigoSoft,
                  ),
                  title: const Text('Restore from Backup'),
                  subtitle: const Text('Pick a saved .json file after reinstalling'),
                  onTap: () => _pickAndRestoreBackup(context),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _MenuGroup(
              title: 'Preferences',
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Text(
                        'Calendar week starts on',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 10),
                      SegmentedButton<WeekStartDay>(
                        segments: const <ButtonSegment<WeekStartDay>>[
                          ButtonSegment(value: WeekStartDay.saturday, label: Text('Sat')),
                          ButtonSegment(value: WeekStartDay.sunday, label: Text('Sun')),
                          ButtonSegment(value: WeekStartDay.monday, label: Text('Mon')),
                        ],
                        selected: <WeekStartDay>{s.weekStartDay},
                        onSelectionChanged: (sel) => controller.updateSettings(
                          s.copyWith(weekStartDay: sel.first),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(),
                const ListTile(
                  leading: _LeadingIcon(
                    icon: Icons.translate_rounded,
                    color: AppColors.slate,
                    bg: AppColors.slateSoft,
                  ),
                  title: Text('Language'),
                  subtitle: Text('English (Bengali support ready for future toggle)'),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Center(
              child: Text(
                'Medicine Reminder v1.0.0\n100% Offline • Mondal Labs\ncom.mondallabs.medicinereminder',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickAndRestoreBackup(BuildContext context) async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: <String>['json'],
      );
      final path = result.isEmpty ? null : result.first.path;
      if (path == null) return;
      final raw = await File(path).readAsString();
      final verified = controller.backupService.parseAndVerify(raw);
      if (!context.mounted) return;

      await verified.when(
        err: (err) async {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(err.message)),
          );
        },
        ok: (env) async {
          final p = env.payload;
          final ok = await showConfirmDialog(
            context,
            title: 'Restore backup?',
            message:
                'Found ${p.medicines.length} medicine(s), ${p.doseLogs.length} log(s), '
                '${p.overrides.length} one-day change(s), and ${p.photosBase64.length} photo(s).\n\n'
                'A safety copy of your current data will be saved before restoring.',
            confirmLabel: 'Restore',
          );
          if (!ok || !context.mounted) return;
          final applied = await controller.restoreFromJson(raw);
          if (!context.mounted) return;
          applied.when(
            ok: (_) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Backup restored safely!')),
              );
            },
            err: (e) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(e.message)),
              );
            },
          );
        },
      );
    } on Object {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not read the selected file.')),
        );
      }
    }
  }
}

class _MenuGroup extends StatelessWidget {
  const _MenuGroup({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
            child: Text(
              title.toUpperCase(),
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.7,
                color: AppColors.inkMuted,
              ),
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}

class _LeadingIcon extends StatelessWidget {
  const _LeadingIcon({
    required this.icon,
    required this.color,
    required this.bg,
  });

  final IconData icon;
  final Color color;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: color, size: 22),
    );
  }
}
