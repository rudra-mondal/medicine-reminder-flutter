import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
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
        final isDark = controller.settings.isDarkMode;
        final overlay = isDark
            ? const SystemUiOverlayStyle(
                statusBarColor: Color(0xFF091426),
                statusBarIconBrightness: Brightness.light,
                statusBarBrightness: Brightness.dark,
                systemNavigationBarColor: Color(0xFF0F213B),
                systemNavigationBarIconBrightness: Brightness.light,
              )
            : const SystemUiOverlayStyle(
                statusBarColor: Color(0xFFF4F7FA),
                statusBarIconBrightness: Brightness.dark,
                statusBarBrightness: Brightness.light,
                systemNavigationBarColor: Color(0xFFFFFFFF),
                systemNavigationBarIconBrightness: Brightness.dark,
              );

        return MaterialApp(
          title: l10n.appName,
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(localeCode: l10n.localeCode),
          darkTheme: AppTheme.dark(localeCode: l10n.localeCode),
          themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
          home: AnnotatedRegion<SystemUiOverlayStyle>(
            value: overlay,
            child: HomeShell(controller: controller),
          ),
        );
      },
    );
  }
}
