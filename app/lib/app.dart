import 'package:flutter/material.dart';
import 'core/theme/app_theme.dart';
import 'state/app_controller.dart';
import 'ui/shell/home_shell.dart';

class MedicineReminderApp extends StatelessWidget {
  const MedicineReminderApp({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final l10n = controller.l10n;
        return MaterialApp(
          title: l10n.appName,
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(localeCode: l10n.localeCode),
          themeMode: ThemeMode.light,
          home: HomeShell(controller: controller),
        );
      },
    );
  }
}
