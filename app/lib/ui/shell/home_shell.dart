import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_colors.dart';
import '../../data/seed/medicine_templates.dart';
import '../../state/app_controller.dart';
import '../calendar/calendar_screen.dart';
import '../common/brand_mark.dart';
import '../medicines/medicine_editor_screen.dart';
import '../medicines/medicines_screen.dart';
import '../settings/settings_screen.dart';
import '../today/today_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.controller});

  final AppController controller;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.controller.onAppResumed();
    }
  }

  Future<void> _openEveryOtherDayTemplate() async {
    final s = widget.controller.settings;
    final draft = MedicineTemplates.everyOtherDayDraft(
      today: widget.controller.today,
      nowMs: widget.controller.clock.nowMs(),
      defaultSnoozeMinutes: s.defaultSnoozeMinutes,
      defaultNagIntervalMinutes: s.defaultNagIntervalMinutes,
      defaultNagMaxRepeats: s.defaultNagMaxRepeats,
    );
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MedicineEditorScreen(
          controller: widget.controller,
          initialMedicine: draft,
          isNew: true,
        ),
      ),
    );
  }

  Future<void> _openNewMedicine() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MedicineEditorScreen(
          controller: widget.controller,
          isNew: true,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        if (!widget.controller.initialized) {
          return const Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  BrandAppIcon(size: 76, borderRadius: 22),
                  SizedBox(height: 22),
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.6,
                      color: BrandColors.navy,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        final l10n = widget.controller.l10n;
        final pages = <Widget>[
          TodayScreen(
            controller: widget.controller,
            onStartTemplate: _openEveryOtherDayTemplate,
            onAddMedicine: _openNewMedicine,
            onOpenCalendar: () {
              ScaffoldMessenger.of(context).hideCurrentSnackBar();
              setState(() => _tabIndex = 1);
            },
          ),
          CalendarScreen(controller: widget.controller),
          MedicinesScreen(
            controller: widget.controller,
            onAddMedicine: _openNewMedicine,
            onAddTemplate: _openEveryOtherDayTemplate,
          ),
          SettingsScreen(controller: widget.controller),
        ];

        return Scaffold(
          body: IndexedStack(index: _tabIndex, children: pages),
          bottomNavigationBar: Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.of(context).navBorder)),
            ),
            child: NavigationBar(
              selectedIndex: _tabIndex,
              onDestinationSelected: (idx) {
                if (idx != _tabIndex) {
                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                }
                setState(() => _tabIndex = idx);
              },
              destinations: <NavigationDestination>[
                NavigationDestination(
                  icon: const Icon(LucideIcons.calendarCheck, size: 21),
                  selectedIcon: const Icon(LucideIcons.calendarCheck, size: 22),
                  label: l10n.navToday,
                ),
                NavigationDestination(
                  icon: const Icon(LucideIcons.calendar, size: 21),
                  selectedIcon: const Icon(LucideIcons.calendarDays, size: 22),
                  label: l10n.navCalendar,
                ),
                NavigationDestination(
                  icon: const Icon(LucideIcons.pill, size: 21),
                  selectedIcon: const Icon(LucideIcons.pill, size: 22),
                  label: l10n.navMedicines,
                ),
                NavigationDestination(
                  icon: const Icon(LucideIcons.settings, size: 21),
                  selectedIcon: const Icon(LucideIcons.settings, size: 22),
                  label: l10n.navSettings,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
