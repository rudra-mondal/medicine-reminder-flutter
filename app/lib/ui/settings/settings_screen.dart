import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path/path.dart' as p;
import '../../core/security/input_validator.dart';
import '../../core/security/path_guard.dart';
import '../../core/theme/app_colors.dart';
import '../../core/time/date_formatters.dart';
import '../../core/time/date_key.dart';
import '../../state/app_controller.dart';
import '../common/pill_badge.dart';
import 'phone_setup_checklist.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    final s = controller.settings;
    final l10n = controller.l10n;
    final v = controller.appVersion;
    final backupLabel = s.lastBackupAtMs == null
        ? l10n.autoBackupHint
        : l10n.lastSavedLabel(DateFormatters.dateTimeFromMs(s.lastBackupAtMs!));

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: <Widget>[
            Text(
              l10n.navSettings,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 16),
            _MenuGroup(
              title: l10n.settingsReliabilityGroup,
              children: <Widget>[
                ListTile(
                  leading: _LeadingIcon(
                    icon: LucideIcons.shieldCheck,
                    color: p.emerald,
                    bg: p.emeraldSoft,
                  ),
                  title: Text(l10n.phoneChecklistTitle),
                  subtitle: Text(l10n.phoneChecklistSubtitle),
                  trailing: const Icon(LucideIcons.chevronRight, size: 20),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          PhoneSetupChecklistScreen(controller: controller),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _MenuGroup(
              title: l10n.backupAndRestore,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(
                    backupLabel,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                ListTile(
                  leading: _LeadingIcon(
                    icon: LucideIcons.hardDriveDownload,
                    color: p.tealDark,
                    bg: p.tealSoft,
                  ),
                  title: Text(l10n.saveBackupNow),
                  subtitle: Text(l10n.saveBackupSubtitle),
                  onTap: () async {
                    final saved =
                        await controller.exportBackupNow(manualTimestamp: true);
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          duration: const Duration(seconds: 2),
                          content: Text(
                            saved != null
                                ? (l10n.isBangla
                                    ? 'অফলাইনে সেভ হয়েছে'
                                    : 'Saved offline to $saved')
                                : (l10n.isBangla
                                    ? 'এখন ব্যাকআপ রাখা যায়নি'
                                    : 'Could not save backup right now.'),
                          ),
                        ),
                      );
                  },
                ),
                const Divider(indent: 68),
                ListTile(
                  leading: _LeadingIcon(
                    icon: LucideIcons.hardDriveUpload,
                    color: p.indigo,
                    bg: p.indigoSoft,
                  ),
                  title: Text(l10n.restoreFromBackup),
                  subtitle: Text(l10n.restoreSubtitle),
                  onTap: () => _pickAndRestoreBackup(context),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _MenuGroup(
              title: l10n.preferencesGroup,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          _LeadingIcon(
                            icon: s.isDarkMode
                                ? LucideIcons.moon
                                : LucideIcons.sun,
                            color: p.toggleFg,
                            bg: p.toggleBg,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              l10n.themeLabel,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: p.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<String>(
                          segments: <ButtonSegment<String>>[
                            ButtonSegment<String>(
                              value: 'light',
                              icon: const Icon(LucideIcons.sun, size: 17),
                              label: Text(l10n.themeLight),
                            ),
                            ButtonSegment<String>(
                              value: 'dark',
                              icon: const Icon(LucideIcons.moon, size: 17),
                              label: Text(l10n.themeDark),
                            ),
                          ],
                          selected: <String>{s.isDarkMode ? 'dark' : 'light'},
                          onSelectionChanged: (sel) {
                            ScaffoldMessenger.of(context).hideCurrentSnackBar();
                            controller.updateSettings(
                              s.copyWith(themeMode: sel.first),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        l10n.weekStartsOn,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: p.ink,
                        ),
                      ),
                      const SizedBox(height: 10),
                      SegmentedButton<WeekStartDay>(
                        segments: <ButtonSegment<WeekStartDay>>[
                          ButtonSegment(
                            value: WeekStartDay.saturday,
                            label: Text(l10n.weekStartOptionLabel(WeekStartDay.saturday)),
                          ),
                          ButtonSegment(
                            value: WeekStartDay.sunday,
                            label: Text(l10n.weekStartOptionLabel(WeekStartDay.sunday)),
                          ),
                          ButtonSegment(
                            value: WeekStartDay.monday,
                            label: Text(l10n.weekStartOptionLabel(WeekStartDay.monday)),
                          ),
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
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          _LeadingIcon(
                            icon: LucideIcons.languages,
                            color: p.tealDark,
                            bg: p.tealSoft,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  l10n.languageLabel,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: p.ink,
                                  ),
                                ),
                                Text(
                                  l10n.languageSubtitle,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<String>(
                          segments: const <ButtonSegment<String>>[
                            ButtonSegment<String>(value: 'en', label: Text('English')),
                            ButtonSegment<String>(value: 'bn', label: Text('বাংলা')),
                          ],
                          selected: <String>{s.localeCode},
                          onSelectionChanged: (sel) {
                            ScaffoldMessenger.of(context).hideCurrentSnackBar();
                            controller.updateSettings(
                              s.copyWith(localeCode: sel.first),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Center(
              child: Text(
                l10n.appVersionFooter(v.versionName, v.buildNumber),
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
    final l10n = controller.l10n;
    try {
      // Use FileType.any because Android 12+ SAF pickers often grey out unknown custom extensions like .medr.
      // Strict `.medr` extension + ZIP magic + manifest + per-file SHA-256 verification runs immediately below.
      final result = await FilePicker.pickFiles(type: FileType.any);
      if (result.isEmpty) return;
      final picked = result.first;
      final path = picked.path;
      if (path == null) return;

      final displayName =
          picked.name.isNotEmpty ? picked.name : p.basename(path);
      if (!PathGuard.isMedrFilename(displayName)) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 2),
              content: Text(
                l10n.isBangla
                    ? 'শুধু বৈধ .medr ব্যাকআপ ফাইল বেছে নিন।'
                    : 'Only valid .medr backup files are supported.',
              ),
            ),
          );
        return;
      }

      final file = File(path);
      final fileLen = await file.length();
      if (fileLen > InputValidator.maxMedrCompressedBytes) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 2),
              content: Text(
                l10n.isBangla
                    ? 'ব্যাকআপ ফাইলটি 15 MB সীমার চেয়ে বড়।'
                    : 'Backup file exceeds the 15 MB safety limit.',
              ),
            ),
          );
        return;
      }

      final archiveBytes = await file.readAsBytes();
      final verified = controller.backupService.parseAndVerifyMedr(
        filename: displayName,
        archiveBytes: archiveBytes,
        isBangla: l10n.isBangla,
      );
      if (!context.mounted) return;

      await verified.when(
        err: (err) async {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                duration: const Duration(seconds: 2),
                content: Text(err.message),
              ),
            );
        },
        ok: (env) async {
          final payload = env.payload;
          final ok = await showConfirmDialog(
            context,
            title: l10n.isBangla ? 'ব্যাকআপ ফিরিয়ে আনবেন?' : 'Restore backup?',
            message: l10n.isBangla
                ? 'পাওয়া গেছে: ${payload.medicines.length}টি ওষুধ, ${payload.doseLogs.length}টি হিসাব, ${payload.photosBytes.length}টি ছবি। আগে বর্তমান ডেটার একটি নিরাপদ কপি রাখা হবে।'
                : 'Found ${payload.medicines.length} medicine(s), ${payload.doseLogs.length} log(s), '
                    '${payload.overrides.length} one-day change(s), and ${payload.photosBytes.length} photo(s).\n\n'
                    'A safety copy of your current data will be saved before restoring.',
            confirmLabel: l10n.restore,
            cancelLabel: l10n.cancel,
          );
          if (!ok || !context.mounted) return;
          final applied = await controller.restoreFromMedr(
            filename: displayName,
            archiveBytes: archiveBytes,
          );
          if (!context.mounted) return;
          applied.when(
            ok: (_) {
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    duration: const Duration(seconds: 2),
                    content: Text(
                      l10n.isBangla
                          ? 'ব্যাকআপ সফলভাবে ফিরিয়ে আনা হয়েছে!'
                          : 'Backup restored safely!',
                    ),
                  ),
                );
            },
            err: (e) {
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    duration: const Duration(seconds: 2),
                    content: Text(e.message),
                  ),
                );
            },
          );
        },
      );
    } on Object {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 2),
              content: Text(
                l10n.isBangla
                    ? 'ফাইলটি পড়া যায়নি।'
                    : 'Could not read the selected file.',
              ),
            ),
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
    final p = AppColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.7,
                color: p.inkMuted,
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
