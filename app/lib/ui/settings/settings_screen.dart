import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/security/input_validator.dart';
import '../../core/security/path_guard.dart';
import '../../core/theme/app_colors.dart';
import '../../core/time/date_formatters.dart';
import '../../core/time/date_key.dart';
import '../../l10n/app_strings.dart';
import '../../state/app_controller.dart';
import '../common/pill_badge.dart';
import '../onboarding/welcome_screen.dart';
import 'phone_setup_checklist.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final pColors = AppColors.of(context);
    final s = controller.settings;
    final l10n = controller.l10n;
    final v = controller.appVersion;
    final h = controller.health;
    final needsSetupAttention = !h.notificationsEnabled ||
        !h.exactAlarmAllowed ||
        !h.batteryUnrestricted ||
        (h.sdkInt >= 34 && !h.fullScreenIntentAllowed);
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
                  leading: Stack(
                    clipBehavior: Clip.none,
                    children: <Widget>[
                      _LeadingIcon(
                        icon: LucideIcons.shieldCheck,
                        color: needsSetupAttention
                            ? pColors.amber
                            : pColors.emerald,
                        bg: needsSetupAttention
                            ? pColors.amberSoft
                            : pColors.emeraldSoft,
                      ),
                      if (needsSetupAttention)
                        Positioned(
                          right: -2,
                          top: -2,
                          child: Container(
                            width: 11,
                            height: 11,
                            decoration: BoxDecoration(
                              color: pColors.red,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: pColors.surface,
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                    ],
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
                const Divider(indent: 68),
                SwitchListTile(
                  secondary: _LeadingIcon(
                    icon: LucideIcons.lock,
                    color: pColors.tealDark,
                    bg: pColors.tealSoft,
                  ),
                  title: Text(l10n.hideOnLockScreen),
                  subtitle: Text(l10n.hideOnLockScreenSub),
                  value: s.hideOnLockScreen,
                  onChanged: (val) => controller.updateSettings(
                    s.copyWith(hideOnLockScreen: val),
                  ),
                ),
                const Divider(indent: 68),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _StepperSettingRow(
                        label: l10n.defaultSnoozeLabel,
                        valueText: '${s.defaultSnoozeMinutes}m',
                        onMinus: s.defaultSnoozeMinutes > 5
                            ? () => controller.updateSettings(
                                  s.copyWith(
                                    defaultSnoozeMinutes:
                                        (s.defaultSnoozeMinutes - 5).clamp(5, 120),
                                  ),
                                )
                            : null,
                        onPlus: s.defaultSnoozeMinutes < 60
                            ? () => controller.updateSettings(
                                  s.copyWith(
                                    defaultSnoozeMinutes:
                                        (s.defaultSnoozeMinutes + 5).clamp(5, 120),
                                  ),
                                )
                            : null,
                      ),
                      const SizedBox(height: 8),
                      _StepperSettingRow(
                        label: l10n.defaultNagIntervalLabel,
                        valueText: '${s.defaultNagIntervalMinutes}m',
                        onMinus: s.defaultNagIntervalMinutes > 5
                            ? () => controller.updateSettings(
                                  s.copyWith(
                                    defaultNagIntervalMinutes:
                                        (s.defaultNagIntervalMinutes - 5)
                                            .clamp(5, 120),
                                  ),
                                )
                            : null,
                        onPlus: s.defaultNagIntervalMinutes < 60
                            ? () => controller.updateSettings(
                                  s.copyWith(
                                    defaultNagIntervalMinutes:
                                        (s.defaultNagIntervalMinutes + 5)
                                            .clamp(5, 120),
                                  ),
                                )
                            : null,
                      ),
                      const SizedBox(height: 8),
                      _StepperSettingRow(
                        label: l10n.defaultNagRepeatsLabel,
                        valueText: '${s.defaultNagMaxRepeats}x',
                        onMinus: s.defaultNagMaxRepeats > 0
                            ? () => controller.updateSettings(
                                  s.copyWith(
                                    defaultNagMaxRepeats:
                                        (s.defaultNagMaxRepeats - 1).clamp(0, 12),
                                  ),
                                )
                            : null,
                        onPlus: s.defaultNagMaxRepeats < 12
                            ? () => controller.updateSettings(
                                  s.copyWith(
                                    defaultNagMaxRepeats:
                                        (s.defaultNagMaxRepeats + 1).clamp(0, 12),
                                  ),
                                )
                            : null,
                      ),
                      const SizedBox(height: 8),
                      _StepperSettingRow(
                        label: l10n.overdueGraceLabel,
                        valueText: '${s.overdueGraceMinutes}m',
                        onMinus: s.overdueGraceMinutes > 15
                            ? () => controller.updateSettings(
                                  s.copyWith(
                                    overdueGraceMinutes:
                                        (s.overdueGraceMinutes - 15).clamp(15, 240),
                                  ),
                                )
                            : null,
                        onPlus: s.overdueGraceMinutes < 240
                            ? () => controller.updateSettings(
                                  s.copyWith(
                                    overdueGraceMinutes:
                                        (s.overdueGraceMinutes + 15).clamp(15, 240),
                                  ),
                                )
                            : null,
                      ),
                    ],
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
                    color: pColors.tealDark,
                    bg: pColors.tealSoft,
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
                                ? l10n.backupSavedTo(saved)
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
                    icon: LucideIcons.share2,
                    color: pColors.emerald,
                    bg: pColors.emeraldSoft,
                  ),
                  title: Text(l10n.shareBackup),
                  subtitle: Text(l10n.shareBackupSub),
                  onTap: () => _shareLatestBackup(context),
                ),
                const Divider(indent: 68),
                ListTile(
                  leading: _LeadingIcon(
                    icon: LucideIcons.hardDriveUpload,
                    color: pColors.indigo,
                    bg: pColors.indigoSoft,
                  ),
                  title: Text(l10n.restoreFromBackup),
                  subtitle: Text(l10n.restoreSubtitle),
                  onTap: () => _pickAndRestoreBackup(context),
                ),
                if (controller.hasRollbackFile) ...<Widget>[
                  const Divider(indent: 68),
                  ListTile(
                    leading: _LeadingIcon(
                      icon: LucideIcons.rotateCcw,
                      color: pColors.amber,
                      bg: pColors.amberSoft,
                    ),
                    title: Text(l10n.recoverRollback),
                    subtitle: Text(l10n.recoverRollbackSub),
                    onTap: () => _restoreRollback(context),
                  ),
                ],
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
                            color: pColors.toggleFg,
                            bg: pColors.toggleBg,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              l10n.themeLabel,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: pColors.ink,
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
                          color: pColors.ink,
                        ),
                      ),
                      const SizedBox(height: 10),
                      SegmentedButton<WeekStartDay>(
                        segments: <ButtonSegment<WeekStartDay>>[
                          ButtonSegment(
                            value: WeekStartDay.saturday,
                            label: Text(
                              l10n.weekStartOptionLabel(WeekStartDay.saturday),
                            ),
                          ),
                          ButtonSegment(
                            value: WeekStartDay.sunday,
                            label: Text(
                              l10n.weekStartOptionLabel(WeekStartDay.sunday),
                            ),
                          ),
                          ButtonSegment(
                            value: WeekStartDay.monday,
                            label: Text(
                              l10n.weekStartOptionLabel(WeekStartDay.monday),
                            ),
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
                            color: pColors.tealDark,
                            bg: pColors.tealSoft,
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
                                    color: pColors.ink,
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
                            ButtonSegment<String>(
                              value: 'en',
                              label: Text('English'),
                            ),
                            ButtonSegment<String>(
                              value: 'bn',
                              label: Text('বাংলা'),
                            ),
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
            const SizedBox(height: 14),
            _MenuGroup(
              title: l10n.aboutLegalGroup,
              children: <Widget>[
                ListTile(
                  leading: _LeadingIcon(
                    icon: LucideIcons.shieldCheck,
                    color: pColors.emerald,
                    bg: pColors.emeraldSoft,
                  ),
                  title: Text(l10n.privacyPolicyTitle),
                  subtitle: Text(l10n.privacyPolicySub),
                  trailing: const Icon(LucideIcons.externalLink, size: 18),
                  onTap: () => _openExternal(context, AppL10n.privacyPolicyUrl),
                ),
                const Divider(indent: 68),
                ListTile(
                  leading: _LeadingIcon(
                    icon: LucideIcons.info,
                    color: pColors.amber,
                    bg: pColors.amberSoft,
                  ),
                  title: Text(l10n.medicalDisclaimerTitle),
                  subtitle: Text(l10n.medicalDisclaimerSub),
                  trailing: const Icon(LucideIcons.chevronRight, size: 20),
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text(l10n.medicalDisclaimerTitle),
                      content: Text(l10n.medicalDisclaimerBody),
                      actions: <Widget>[
                        FilledButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          child: Text(l10n.okLabel),
                        ),
                      ],
                    ),
                  ),
                ),
                const Divider(indent: 68),
                ListTile(
                  leading: _LeadingIcon(
                    icon: LucideIcons.lifeBuoy,
                    color: pColors.tealDark,
                    bg: pColors.tealSoft,
                  ),
                  title: Text(l10n.supportHelpTitle),
                  subtitle: Text(l10n.supportHelpSub),
                  trailing: const Icon(LucideIcons.externalLink, size: 18),
                  onTap: () => _openExternal(context, AppL10n.supportPageUrl),
                ),
                const Divider(indent: 68),
                ListTile(
                  leading: _LeadingIcon(
                    icon: LucideIcons.fileText,
                    color: pColors.indigo,
                    bg: pColors.indigoSoft,
                  ),
                  title: Text(l10n.openSourceLicensesTitle),
                  subtitle: Text(l10n.openSourceLicensesSub),
                  trailing: const Icon(LucideIcons.chevronRight, size: 20),
                  onTap: () => showLicensePage(
                    context: context,
                    applicationName: 'Medicine Reminder',
                    applicationVersion: '${v.versionName} (${v.buildNumber})',
                    applicationLegalese: 'MIT License — Mondal Labs',
                  ),
                ),
                const Divider(indent: 68),
                ListTile(
                  leading: _LeadingIcon(
                    icon: LucideIcons.sparkles,
                    color: pColors.tealDark,
                    bg: pColors.tealSoft,
                  ),
                  title: Text(l10n.viewWelcomeTitle),
                  subtitle: Text(l10n.viewWelcomeSub),
                  trailing: const Icon(LucideIcons.chevronRight, size: 20),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => WelcomeScreen(
                        controller: controller,
                        isReplay: true,
                      ),
                    ),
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

  Future<void> _openExternal(BuildContext context, String url) async {
    final ok = await controller.nativeBridge.openExternalUrl(url);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 2),
            content: Text(controller.l10n.couldNotOpenBrowser),
          ),
        );
    }
  }

  Future<void> _shareLatestBackup(BuildContext context) async {
    final l10n = controller.l10n;
    try {
      final (filename, bytes) = await controller.buildBackupBytesForShare();
      final tmpDir = await getTemporaryDirectory();
      final tmpFile = File(p.join(tmpDir.path, filename));
      await tmpFile.writeAsBytes(bytes, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[
            XFile(tmpFile.path, mimeType: 'application/octet-stream'),
          ],
          subject: filename,
        ),
      );
    } on Object {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 2),
            content: Text(
              l10n.isBangla
                  ? 'ব্যাকআপ শেয়ার করা যায়নি।'
                  : 'Could not share backup right now.',
            ),
          ),
        );
    }
  }

  Future<void> _restoreRollback(BuildContext context) async {
    final l10n = controller.l10n;
    final ok = await showConfirmDialog(
      context,
      title: l10n.recoverRollback,
      message: l10n.recoverRollbackSub,
      confirmLabel: l10n.restore,
      cancelLabel: l10n.cancel,
    );
    if (!ok || !context.mounted) return;
    final res = await controller.restoreFromRollback();
    if (!context.mounted) return;
    res.when(
      ok: (_) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 2),
              content: Text(
                l10n.isBangla
                    ? 'আগের তথ্য সফলভাবে ফিরিয়ে আনা হয়েছে!'
                    : 'Previous snapshot restored safely!',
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
  }

  Future<void> _pickAndRestoreBackup(BuildContext context) async {
    final l10n = controller.l10n;
    try {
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
          // Single-pass restore: reuse already-verified BackupEnvelope!
          final applied = await controller.restoreFromEnvelope(env);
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

class _StepperSettingRow extends StatelessWidget {
  const _StepperSettingRow({
    required this.label,
    required this.valueText,
    required this.onMinus,
    required this.onPlus,
  });

  final String label;
  final String valueText;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: p.ink,
            ),
          ),
        ),
        IconButton.outlined(
          onPressed: onMinus,
          style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
          icon: const Icon(LucideIcons.minus, size: 16),
        ),
        SizedBox(
          width: 48,
          child: Text(
            valueText,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: p.tealDark,
            ),
          ),
        ),
        IconButton.outlined(
          onPressed: onPlus,
          style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
          icon: const Icon(LucideIcons.plus, size: 16),
        ),
      ],
    );
  }
}

class _MenuGroup extends StatelessWidget {
  const _MenuGroup({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    return Material(
      color: p.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: p.border),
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
