/// Centralized UI strings (English now; structured cleanly for future Bengali `bn` toggle).
abstract final class AppStrings {
  static const appName = 'Medicine Reminder';
  static const appSubtitle = 'Simple daily & alternating schedule';

  // Navigation
  static const navToday = 'Today';
  static const navCalendar = 'Calendar';
  static const navMedicines = 'Medicines';
  static const navSettings = 'Settings';

  // Hero status banners
  static const heroEmptyTitle = 'No medicines yet';
  static const heroEmptySubtitle =
      'Tap below to add your first medicine in seconds. Try our Every Other Day template.';
  static const heroRestTitle = 'REST DAY';
  static const heroRestSubtitle = 'No medicine scheduled today. Relax and enjoy your day.';
  static const heroAllDoneTitle = 'ALL DONE';
  static const heroAllDoneSubtitle = 'Every dose for today has been taken. Great job!';
  static const heroPausedTitle = 'PAUSED';
  static const heroPausedSubtitle = 'All scheduled medicines are currently paused.';
  static const heroTakeTodayTitle = 'TAKE TODAY';
  static const heroOverdueTitle = 'DOSE DUE NOW';
  static const heroSkippedTitle = 'SKIPPED TODAY';

  // Dose actions
  static const markTaken = 'MARK TAKEN';
  static const takenShort = 'Taken';
  static const snooze = 'Snooze';
  static const skip = 'Skip';
  static const undo = 'Undo';
  static const restore = 'Restore';

  // Quick templates
  static const addEveryOtherDay = 'Start with Every Other Day';
  static const addMedicine = 'Add Medicine';
  static const editMedicine = 'Edit Medicine';

  // Meal timings
  static const mealAnytime = 'Anytime';
  static const mealEmptyStomach = 'Empty stomach';
  static const mealBeforeBreakfast = 'Before breakfast';
  static const mealAfterBreakfast = 'After breakfast';
  static const mealBeforeLunch = 'Before lunch';
  static const mealAfterLunch = 'After lunch';
  static const mealBeforeDinner = 'Before dinner';
  static const mealAfterDinner = 'After dinner';
  static const mealBeforeBed = 'Before bed';
  static const mealCustom = 'Custom';

  // Calendar
  static const viewMonth = 'Month';
  static const viewWeek = 'Week';
  static const allMedicines = 'All Medicines';
  static const jumpToToday = 'Today';
  static const adherenceTitle = 'Monthly Adherence';
  static const doctorReportTitle = 'Doctor Visit Summary';

  // Settings
  static const backupAndRestore = 'Backup & Restore';
  static const phoneChecklistTitle = 'Phone Setup Checklist';
  static const phoneChecklistSubtitle = 'Keep reminders reliable on Tecno / Android 12';
  static const widgetGuideTitle = 'Home Screen Widgets';
  static const widgetGuideSubtitle = 'Add status & quick check-off cards to home screen';
}
