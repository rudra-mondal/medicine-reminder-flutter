import 'package:flutter/material.dart';
import 'core/theme/app_theme.dart';
import 'l10n/app_strings.dart';
import 'state/app_controller.dart';
import 'ui/shell/home_shell.dart';

class MedicineReminderApp extends StatelessWidget {
  const MedicineReminderApp({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppStrings.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      themeMode: ThemeMode.light,
      home: HomeShell(controller: controller),
    );
  }
}
