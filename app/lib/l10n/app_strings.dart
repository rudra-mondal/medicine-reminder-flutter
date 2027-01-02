import '../core/time/date_key.dart';
import '../domain/models/medicine.dart';

/// Complete English & natural Bangladeshi Bengali (`বাংলা`) localization layer.
///
/// Keeps English digits (`0-9`) for times and dates per user preference while using
/// warm, everyday Bangladeshi phrasing (never robotic literal translations).
class AppL10n {
  const AppL10n(this.localeCode);

  final String localeCode;

  bool get isBangla => localeCode == 'bn';

  static const AppL10n en = AppL10n('en');
  static const AppL10n bn = AppL10n('bn');

  static AppL10n ofCode(String? code) => code == 'bn' ? bn : en;

  // App identity (must stay constant across languages)
  String get appName => 'Medicine Reminder';

  // Bottom navigation
  String get navToday => isBangla ? 'আজ' : 'Today';
  String get navCalendar => isBangla ? 'ক্যালেন্ডার' : 'Calendar';
  String get navMedicines => isBangla ? 'ওষুধ' : 'Medicines';
  String get navSettings => isBangla ? 'সেটিংস' : 'Settings';

  // Hero status banners
  String get heroEmptyTitle =>
      isBangla ? 'এখনো কোনো ওষুধ নেই' : 'No medicines yet';
  String get heroEmptySubtitle => isBangla
      ? 'নিচে চাপ দিয়ে সহজেই প্রথম ওষুধ যোগ করুন। "একদিন পর পর" দিয়ে শুরু করতে পারেন।'
      : 'Tap below to add your first medicine in seconds. Try our Every Other Day template.';
  String get heroRestTitle => isBangla ? 'আজকে বিরতি' : 'REST DAY';
  String get heroRestSubtitle => isBangla
      ? 'আজ কোনো ওষুধ নেই। নিশ্চিন্তে বিশ্রাম নিন।'
      : 'No medicine scheduled today. Relax and enjoy your day.';
  String get heroAllDoneTitle => isBangla ? 'সব ওষুধ খাওয়া শেষ' : 'ALL DONE';
  String get heroAllDoneSubtitle => isBangla
      ? 'আজকের সব ওষুধ খাওয়া হয়ে গেছে। খুব ভালো!'
      : 'Every dose for today has been taken. Great job!';
  String get heroPausedTitle => isBangla ? 'ওষুধ বন্ধ আছে' : 'PAUSED';
  String get heroPausedSubtitle => isBangla
      ? 'সব ওষুধ এখন সাময়িকভাবে বন্ধ আছে।'
      : 'All scheduled medicines are currently paused.';
  String get heroTakeTodayTitle => isBangla ? 'আজ ওষুধ খেতে হবে' : 'TAKE TODAY';
  String get heroOverdueTitle => isBangla ? 'এখন খাওয়ার সময়' : 'DOSE DUE NOW';
  String get heroSkippedTitle =>
      isBangla ? 'আজ বাদ দেওয়া হয়েছে' : 'SKIPPED TODAY';
  String get heroAllSkippedSubtitle => isBangla
      ? 'আজকের ওষুধগুলো বাদ দেওয়া হয়েছে।'
      : 'All doses for today were skipped.';

  String remainingDoses(int pending, int total) {
    if (isBangla) {
      return 'আজ $totalটির মধ্যে $pendingটি বাকি আছে।';
    }
    return '$pending of $total dose${total == 1 ? '' : 's'} remaining today.';
  }

  String pendingWaiting(int pending) {
    if (isBangla) {
      return 'এখনো $pendingটি ওষুধ খাওয়া হয়নি।';
    }
    return '$pending dose${pending == 1 ? '' : 's'} waiting to be taken.';
  }

  String todaysDosesHeader(int taken, int total) =>
      isBangla ? 'আজকের ওষুধ ($taken/$total)' : "Today's Doses ($taken/$total)";

  String tomorrowPaused() =>
      isBangla ? 'কালকে ওষুধ বন্ধ আছে' : 'Tomorrow: Paused';

  String tomorrowRest() =>
      isBangla ? 'কালকে কোনো ওষুধ নেই' : 'Tomorrow: REST DAY (no medicine)';

  String tomorrowTake(int count) {
    if (isBangla) return 'কালকে $countটি ওষুধ খেতে হবে';
    return 'Tomorrow: TAKE $count dose${count == 1 ? '' : 's'}';
  }

  // Dose actions & states
  String get markTaken => isBangla ? 'খেয়েছি' : 'MARK TAKEN';
  String get notTaken => isBangla ? 'খাওয়া হয়নি' : 'Not taken';
  String get takenShort => isBangla ? 'খাওয়া হয়েছে' : 'Taken';
  String takenAt(String time12) =>
      isBangla ? '$time12 এ খাওয়া হয়েছে' : 'Taken $time12';
  String snoozeMinutes(int min) => isBangla ? '$min মি. পরে' : 'Snooze ${min}m';
  String snoozedUntil(String time12) =>
      isBangla ? '$time12 এ আবার মনে করানো হবে' : 'Snoozed until $time12';
  String get snoozed => isBangla ? 'একটু পরে' : 'Snoozed';
  String get holdToSkip => isBangla ? 'আজকে বাদ দিন' : 'Hold to skip';
  String get holdToSkipHint => isBangla
      ? 'বাদ দিতে বাটনটি চেপে ধরে রাখুন'
      : 'Press and hold the button to skip';
  String get skip => isBangla ? 'বাদ দিন' : 'Skip';
  String get skipped => isBangla ? 'বাদ দেওয়া' : 'Skipped';
  String get undo => isBangla ? 'আগের অবস্থায়' : 'Undo';
  String get restore => isBangla ? 'ফিরিয়ে আনুন' : 'Restore';
  String get dueNow => isBangla ? 'দেরি হয়ে গেছে' : 'Due now';
  String get timeNow => isBangla ? 'এখন সময়' : 'Time now';
  String get missed => isBangla ? 'মিস হয়েছে' : 'Missed';
  String get upcoming => isBangla ? 'এখনো সময় হয়নি' : 'Upcoming';
  String get scheduled => isBangla ? 'নির্ধারিত' : 'Scheduled';
  String get movedHere => isBangla ? 'এখানে আনা হয়েছে' : 'Moved here';
  String get oneTimeDose => isBangla ? 'একবারের ওষুধ' : 'One-time dose';

  // Toasts
  String toastMarkedTaken(String name) =>
      isBangla ? '$name খাওয়া হয়েছে' : '$name marked Taken';
  String toastUnmarked(String name) =>
      isBangla ? '$name খাওয়া হয়নি' : '$name unmarked';
  String toastSnoozed(int min) =>
      isBangla ? '$min মিনিট পরে আবার মনে করাবো' : 'Snoozed for $min minutes';
  String toastSkipped(String name) =>
      isBangla ? '$name বাদ দেওয়া হয়েছে' : '$name skipped';

  // Quick start templates
  String get quickStartTitle => isBangla ? 'সহজে শুরু করুন' : 'Quick Start';
  String get quickStartDesc => isBangla
      ? 'একদিন খেয়ে পরদিন বাদ — এই নিয়মে আগে থেকেই সাজানো আছে। পরে নিজের মতো বদলাতে পারবেন।'
      : 'Pre-filled for alternating days (take one day, skip the next). You can customize everything freely.';
  String get addEveryOtherDay =>
      isBangla ? 'একদিন পর পর দিয়ে শুরু' : 'Start with Every Other Day';
  String get createCustomSchedule =>
      isBangla ? 'নিজের মতো নিয়ম বানান' : 'Create custom schedule';
  String get thisWeekPattern =>
      isBangla ? 'এই সপ্তাহের নিয়ম' : "This Week's Pattern";

  // Medicines & Editor
  String get addMedicine => isBangla ? 'ওষুধ যোগ করুন' : 'Add Medicine';
  String get editMedicine => isBangla ? 'এডিট করুন' : 'Edit Medicine';
  String get addBtn => isBangla ? 'যোগ করুন' : 'Add';
  String get archived => isBangla ? 'আর্কাইভ' : 'Archived';
  String get holdToEdit => isBangla ? 'চেপে ধরে বদলান' : 'Hold to edit';
  String get pause => isBangla ? 'বন্ধ রাখুন' : 'Pause';
  String get resume => isBangla ? 'চালু করুন' : 'Resume';
  String get paused => isBangla ? 'বন্ধ আছে' : 'Paused';
  String get alarmTag => isBangla ? 'অ্যালার্ম' : 'Alarm';
  String get saveMedicine => isBangla ? 'সেভ করুন' : 'Save Medicine';
  String get saveChanges => isBangla ? 'পরিবর্তন সেভ করুন' : 'Save Changes';
  String get cancel => isBangla ? 'বাতিল' : 'Cancel';
  String get retry => isBangla ? 'আবার চেষ্টা করুন' : 'Retry';
  String get loadFailedTitle =>
      isBangla ? 'তথ্য লোড করা যায়নি' : 'Could not load your data';
  String get discardTitle =>
      isBangla ? 'পরিবর্তন বাদ দেবেন?' : 'Discard changes?';
  String get discardMessage => isBangla
      ? 'সেভ না করে বের হলে আপনার লেখা তথ্য মুছে যাবে।'
      : 'Your unsaved changes will be lost if you go back.';
  String get keepEditing => isBangla ? 'এখানে থাকুন' : 'Keep editing';
  String get discard => isBangla ? 'বাদ দিন' : 'Discard';
  String get duplicateAlarmTime => isBangla
      ? 'দুই বেলার অ্যালার্মের সময় এক হতে পারে না। সময় বদলান।'
      : 'Two time slots cannot use the same alarm time. Pick different times.';
  String get restockTitle =>
      isBangla ? 'স্টকে যোগ করুন' : 'Add to stock';
  String get hideOnLockScreen =>
      isBangla ? 'লক স্ক্রিনে ওষুধের নাম লুকান' : 'Hide medicine names on lock screen';
  String get hideOnLockScreenSub => isBangla
      ? 'ফোন লক থাকলে শুধু সাধারণ রিমাইন্ডার দেখাবে'
      : 'Shows a private reminder on lock screen until unlocked';
  String get recoverRollback =>
      isBangla ? 'রিস্টোরের আগের অবস্থায় ফিরুন' : 'Restore previous snapshot';
  String get recoverRollbackSub => isBangla
      ? 'শেষ রিস্টোরের ঠিক আগের তথ্য ফিরিয়ে আনুন'
      : 'Reverts to the safety copy saved right before last restore';
  String get shareBackup =>
      isBangla ? 'ব্যাকআপ শেয়ার করুন' : 'Share latest backup';
  String get shareBackupSub => isBangla
      ? 'সর্বশেষ .medr ফাইল হোয়াটসঅ্যাপ বা ড্রাইভে পাঠান'
      : 'Send the latest .medr file to Drive, chat, or another phone';
  String get step5ReviewTitle =>
      isBangla ? 'সংক্ষিপ্ত রিভিউ' : 'Quick review';
  String yesterdayMissedBanner(int count) => isBangla
      ? 'গতকাল $countটি ওষুধ খাওয়া বাকি ছিল'
      : '$count dose${count == 1 ? '' : 's'} missed yesterday';
  String get noAlertWarning => isBangla
      ? 'সব রিমাইন্ডার বন্ধ থাকায় কোনো অ্যালার্ম বাজবে না।'
      : 'All alert options are off — no alarms will ring for this medicine.';
  String get alarmOffLabel =>
      isBangla ? 'অ্যালার্ম বন্ধ' : 'Alarm off';
  String get defaultMedName => isBangla ? 'ওষুধ' : 'Medicine';
  String get defaultSnoozeLabel =>
      isBangla ? 'ডিফল্ট স্নুজ সময়' : 'Default snooze duration';
  String get defaultNagIntervalLabel =>
      isBangla ? 'রিমাইন্ডার পুনরাবৃত্তি' : 'Follow-up reminder gap';
  String get defaultNagRepeatsLabel =>
      isBangla ? 'সর্বোচ্চ কতবার মনে করাবে' : 'Max follow-up reminders';
  String get overdueGraceLabel =>
      isBangla ? 'দেরি হিসেবে ধরবে' : 'Mark overdue after';
  String get testNotifBlocked => isBangla
      ? 'নোটিফিকেশন বন্ধ আছে। ফোন সেটআপ থেকে চালু করুন।'
      : 'Notifications are disabled. Enable them above first.';
  String backupSavedTo(String path) =>
      isBangla ? 'ব্যাকআপ সেভ হয়েছে: $path' : 'Backup saved: $path';

  String get tapToMarkHint => isBangla ? 'ওষুধের সারিতে চাপলে খাওয়া হবে' : 'Tap a dose to mark taken';
  String get close => isBangla ? 'বন্ধ করুন' : 'Close';
  String get delete => isBangla ? 'মুছে ফেলুন' : 'Delete';
  String get medicinesHint => isBangla
      ? 'বিস্তারিত দেখতে কার্ডে চাপুন। বদলাতে "চেপে ধরে বদলান"-এ ধরে রাখুন।'
      : 'Tap a card to view details. Press & hold "Hold to edit" to make changes safely.';
  String get archivedHint => isBangla
      ? 'আর্কাইভ করা ওষুধের পুরনো হিসাব নিরাপদ থাকে।'
      : 'Archived medicines keep their calendar history safely.';
  String get noMedicinesYet =>
      isBangla ? 'এখনো কোনো ওষুধ নেই' : 'No medicines added yet';
  String get noArchivedMedicines =>
      isBangla ? 'আর্কাইভে কোনো ওষুধ নেই' : 'No archived medicines';

  // Cadence descriptions (gapDays = intervalDays - 1 so "1 দিন পর পর" matches 1 rest day)
  String cadenceLabel(Medicine m) {
    if (m.hasPhases) {
      return isBangla
          ? '${m.phases!.length} ধাপের নিয়ম'
          : '${m.phases!.length}-step taper';
    }
    return switch (m.recurrenceType) {
      RecurrenceType.daily => isBangla ? 'প্রতিদিন' : 'Every day',
      RecurrenceType.everyNDays when m.intervalDays <= 1 =>
        isBangla ? 'প্রতিদিন' : 'Every day',
      RecurrenceType.everyNDays when m.intervalDays == 2 =>
        isBangla ? '1 দিন পর পর' : 'Every other day',
      RecurrenceType.everyNDays => isBangla
          ? '${m.intervalDays - 1} দিন পর পর'
          : 'Every ${m.intervalDays} days',
      RecurrenceType.specificWeekdays => _weekdaysLabel(m.weekdaysMask),
      RecurrenceType.cycleOnOff => isBangla
          ? '${m.cycleOnDays ?? 21} দিন খাবেন, ${m.cycleOffDays ?? 7} দিন বিরতি'
          : '${m.cycleOnDays ?? 21}d on / ${m.cycleOffDays ?? 7}d off',
      RecurrenceType.monthlyDays => (m.monthlyDays == null || m.monthlyDays!.isEmpty)
          ? (isBangla ? 'মাসে নির্ধারিত দিন' : 'Monthly')
          : (isBangla
              ? 'প্রতি মাসের ${(List<int>.of(m.monthlyDays!)..sort()).join(', ')} তারিখ'
              : 'Monthly on ${(List<int>.of(m.monthlyDays!)..sort()).join(', ')}'),
    };
  }

  /// Semantic daily slot labels ("বেলা"): ONLY Morning, Noon, Night (no বিকাল).
  String belaLabel(Bela b) => switch (b) {
        Bela.morning => isBangla ? 'সকাল' : 'Morning',
        Bela.noon => isBangla ? 'দুপুর' : 'Noon',
        Bela.night => isBangla ? 'রাত' : 'Night',
        Bela.custom => isBangla ? 'অন্য সময়' : 'Other',
      };

  /// Typed physical unit labels localized cleanly.
  String unitLabel(UnitType u) => switch (u) {
        UnitType.tablet => isBangla ? 'টা' : 'tablet',
        UnitType.capsule => isBangla ? 'ক্যাপসুল' : 'capsule',
        UnitType.ml => 'ml',
        UnitType.drops => isBangla ? 'ফোঁটা' : 'drops',
        UnitType.tsp => isBangla ? 'চা চামচ' : 'tsp',
        UnitType.tbsp => isBangla ? 'টেবিল চামচ' : 'tbsp',
        UnitType.puff => isBangla ? 'পাফ' : 'puff',
        UnitType.injection => isBangla ? 'ইনজেকশন' : 'injection',
        UnitType.sachet => isBangla ? 'প্যাকেট' : 'sachet',
        UnitType.iu => 'IU',
        UnitType.piece => isBangla ? 'টি' : 'pcs',
      };

  /// Context-aware non-oral instructions based on medicine type.
  List<String> instructionsForShape(PillShape s) => switch (s) {
        PillShape.drops => isBangla
            ? const <String>['ডান চোখে', 'বাম চোখে', 'দুই চোখে', 'কানে', 'নাকে']
            : const <String>['Right eye', 'Left eye', 'Both eyes', 'Ear', 'Nose'],
        PillShape.inhaler => isBangla
            ? const <String>['সাধারণ ব্যবহার', 'ব্যবহারের পর কুলি করুন', 'ঘুমানোর আগে']
            : const <String>['Regular use', 'Rinse mouth after', 'Before bed'],
        PillShape.injection => isBangla
            ? const <String>['খাবারের আগে', 'খাবারের পরে', 'ঘুমানোর আগে', 'যেকোনো সময়']
            : const <String>['Before meal', 'After meal', 'Before bed', 'Anytime'],
        _ => const <String>[],
      };

  String _weekdaysLabel(int mask) {
    if (mask == WeekdayMask.all) return isBangla ? 'প্রতিদিন' : 'Every day';
    final labels = <int>[
      DateTime.saturday,
      DateTime.sunday,
      DateTime.monday,
      DateTime.tuesday,
      DateTime.wednesday,
      DateTime.thursday,
      DateTime.friday,
    ];
    final out = <String>[];
    for (final wd in labels) {
      if (WeekdayMask.matches(mask, wd)) out.add(weekdayShort(wd));
    }
    if (out.isEmpty) return isBangla ? 'কোনো দিন নেই' : 'No days selected';
    return out.join(', ');
  }

  // Meal timings (auto-adapts neutral beforeMeal/afterMeal per bela when provided)
  String mealLabel(MealTiming t, {String custom = '', Bela? bela}) {
    if (t == MealTiming.custom && custom.isNotEmpty) return custom;
    final resolved = bela != null ? t.adaptForDisplay(bela) : t;
    if (!isBangla) return resolved.label;
    return switch (resolved) {
      MealTiming.anytime => 'যেকোনো সময়',
      MealTiming.emptyStomach => 'খালি পেটে',
      MealTiming.beforeMeal => 'খাবারের আগে',
      MealTiming.afterMeal => 'খাবারের পরে',
      MealTiming.beforeBreakfast => 'সকালের নাস্তার আগে',
      MealTiming.afterBreakfast => 'সকালের নাস্তার পরে',
      MealTiming.beforeLunch => 'দুপুরের খাবারের আগে',
      MealTiming.afterLunch => 'দুপুরের খাবারের পরে',
      MealTiming.beforeDinner => 'রাতের খাবারের আগে',
      MealTiming.afterDinner => 'রাতের খাবারের পরে',
      MealTiming.beforeBed => 'ঘুমানোর আগে',
      MealTiming.custom => 'নিজের মতো',
    };
  }

  String pillShapeLabel(PillShape s) {
    if (!isBangla) return s.label;
    return switch (s) {
      PillShape.tablet => 'ট্যাবলেট',
      PillShape.capsule => 'ক্যাপসুল',
      PillShape.round => 'গোল বড়ি',
      PillShape.drops => 'ড্রপ',
      PillShape.syrup => 'সিরাপ',
      PillShape.injection => 'ইনজেকশন',
      PillShape.inhaler => 'ইনহেলার',
      PillShape.sachet => 'স্যাশে / পাউডার',
    };
  }

  // Calendar
  String get viewMonth => isBangla ? 'মাস' : 'Month';
  String get viewWeek => isBangla ? 'সপ্তাহ' : 'Week';
  String get allMedicines => isBangla ? 'সব ওষুধ' : 'All Medicines';
  String get jumpToToday => isBangla ? 'আজ' : 'Today';
  String get adherenceTitle => isBangla ? 'মাসের হিসাব' : 'Monthly Adherence';
  String get reportBtn => isBangla ? 'রিপোর্ট' : 'Report';
  String get doctorReportTitle =>
      isBangla ? 'ডাক্তারের জন্য রিপোর্ট' : 'Doctor Visit Summary';
  String get statTaken => isBangla ? 'খাওয়া' : 'Taken';
  String get statMissed => isBangla ? 'মিস' : 'Missed';
  String get statSkipped => isBangla ? 'বাদ' : 'Skipped';
  String get statRestDays => isBangla ? 'বিরতির দিন' : 'Rest days';
  String get noDueLabel => isBangla ? 'ওষুধ নেই' : 'No due';
  String get currentStreak => isBangla ? 'টানা খাওয়া' : 'Current Streak';
  String get bestStreak => isBangla ? 'সেরা রেকর্ড' : 'Best Streak';
  String get byMedicine => isBangla ? 'ওষুধ অনুযায়ী' : 'By Medicine';
  String daysCount(int n) =>
      isBangla ? '$n দিন' : '$n day${n == 1 ? '' : 's'}';
  String get legendTaken => isBangla ? 'খাওয়া' : 'Taken';
  String get legendTake => isBangla ? 'ওষুধ আছে' : 'Take';
  String get legendPartial => isBangla ? 'কিছু বাকি' : 'Partial/Due';
  String get legendMissed => isBangla ? 'মিস' : 'Missed';
  String get legendRest => isBangla ? 'বিরতি' : 'Rest';
  String get legendMoved => isBangla ? 'দিন বদল' : 'Moved';
  String get courseCompleted => isBangla ? 'কোর্স শেষ' : 'Course completed';
  String get archiveAction => isBangla ? 'আর্কাইভ করুন' : 'Archive';
  String get endModeNever => isBangla ? 'চলবে' : 'Ongoing';
  String get endModeDurationDays => isBangla ? 'কয় দিন' : 'For N days';
  String get endModeDate => isBangla ? 'তারিখ' : 'End date';
  String get endModeQuantity => isBangla ? 'মোট সংখ্যা' : 'Total qty';
  String get refillSoon => isBangla ? 'ওষুধ শেষ হয়ে আসছে' : 'Refill soon';
  String get restockAction => isBangla ? 'আরও যোগ করুন' : 'Restock';
  String get moveDay => isBangla ? 'অন্য দিনে নিন' : 'Move day';
  String get skipThisDay => isBangla ? 'এই দিন বাদ' : 'Skip this day';
  String get addExtraDose =>
      isBangla ? 'এই দিনে একবারের ওষুধ যোগ করুন' : 'Add one-time extra dose on this day';
  String get restDaySheetNote => isBangla
      ? 'এই দিনে কোনো ওষুধ নেই। পরের নির্ধারিত দিনে আগের মতোই চলবে।'
      : 'No medicines scheduled on this day. Your repeating schedule continues normally on the next scheduled day.';
  String get noDosesSheetNote => isBangla
      ? 'এই তারিখে কোনো ওষুধ নেই।'
      : 'No doses scheduled on this date.';

  // Settings
  String get settingsReliabilityGroup =>
      isBangla ? 'রিমাইন্ডার ঠিক রাখা' : 'RELIABILITY';
  String get phoneChecklistTitle =>
      isBangla ? 'ফোন সেটআপ চেকলিস্ট' : 'Phone Setup Checklist';
  String get phoneChecklistSubtitle => isBangla
      ? 'যেকোনো ফোনে ঠিক সময়ে রিমাইন্ডার পেতে দেখে নিন'
      : 'Keep reminders reliable on your phone brand';
  String get backupAndRestore =>
      isBangla ? 'ব্যাকআপ ও রিস্টোর' : 'BACKUP & RESTORE';
  String get saveBackupNow =>
      isBangla ? 'এখনই ব্যাকআপ রাখুন' : 'Save Backup Now';
  String get saveBackupSubtitle => isBangla
      ? 'সব তথ্য ও ছবি কমপ্রেসড .medr ফাইলে সেভ থাকে'
      : 'Saves schedules, history & photos in a compressed .medr file';
  String get restoreFromBackup =>
      isBangla ? 'ব্যাকআপ থেকে ফিরিয়ে আনুন' : 'Restore from Backup';
  String get restoreSubtitle => isBangla
      ? 'অ্যাপ নতুন করে ইনস্টল করলে .medr ফাইল বেছে নিন'
      : 'Pick a saved .medr file after reinstalling';
  String get autoBackupHint => isBangla
      ? 'প্রতিবার পরিবর্তনের পর Documents/MedicineReminder/backups/ ফোল্ডারে সেভ হয়।'
      : 'Auto-saved to Documents/MedicineReminder/backups/ after every change.';
  String lastSavedLabel(String formatted) =>
      isBangla ? 'শেষ সেভ: $formatted' : 'Last saved: $formatted';
  String get preferencesGroup => isBangla ? 'সাধারণ সেটিংস' : 'PREFERENCES';
  String get weekStartsOn =>
      isBangla ? 'সপ্তাহ শুরু হবে' : 'Calendar week starts on';
  String get languageLabel => isBangla ? 'ভাষা / Language' : 'Language';
  String get languageSubtitle => isBangla
      ? 'অ্যাপ, নোটিফিকেশন ও উইজেট সব বাংলায় চলবে'
      : 'Applies to app, reminders & home widgets';
  String get themeLabel => isBangla ? 'থিম' : 'Theme';
  String get themeLight => isBangla ? 'লাইট' : 'Light';
  String get themeDark => isBangla ? 'ডার্ক' : 'Dark';
  String get switchToDark => isBangla ? 'ডার্ক থিমে যান' : 'Switch to dark theme';
  String get switchToLight => isBangla ? 'লাইট থিমে যান' : 'Switch to light theme';
  String appVersionFooter(String version, String build) =>
      isBangla ? 'অ্যাপ ভার্সন $version ($build)' : 'App Version $version ($build)';

  // Legal, About, Onboarding & Battery Guide (Play Store public release)
  static const String privacyPolicyUrl =
      'https://rudra-mondal.github.io/medicine-reminder-flutter/privacy-policy.html';
  static const String supportPageUrl =
      'https://rudra-mondal.github.io/medicine-reminder-flutter/support.html';
  static const String supportEmail = 'support@mondallabs.com';

  String get aboutLegalGroup => isBangla ? 'তথ্য ও নীতিমালা' : 'ABOUT & LEGAL';
  String get privacyPolicyTitle => isBangla ? 'প্রাইভেসি পলিসি' : 'Privacy Policy';
  String get privacyPolicySub => isBangla
      ? '১০০% অফলাইন — কোনো সার্ভার বা বিজ্ঞাপন নেই'
      : '100% offline — zero servers, trackers, or ads';
  String get medicalDisclaimerTitle =>
      isBangla ? 'মেডিকেল ডিসক্লেইমার' : 'Medical Disclaimer';
  String get medicalDisclaimerSub => isBangla
      ? 'শুধু মনে করিয়ে দেওয়ার সহায়ক টুল'
      : 'Reminder tool only — not medical advice';
  String get medicalDisclaimerBody => isBangla
      ? 'Medicine Reminder শুধুমাত্র ওষুধ খাওয়ার সময় মনে করিয়ে দেওয়ার একটি ব্যক্তিগত টুল। '
          'এটি কোনো চিকিৎসা পরামর্শ, রোগ নির্ণয় বা ডাক্তার/ফার্মাসিস্টের বিকল্প নয়।\n\n'
          'ডোজ বা নিয়ম সবসময় আপনার ডাক্তার বা ফার্মাসিস্টের সাথে যাচাই করুন। '
          'জীবন রক্ষাকারী জরুরি ওষুধের জন্য শুধুমাত্র ফোনের অ্যালার্মের ওপর নির্ভর করবেন না — '
          'ব্যাটারি শেষ হলে বা ফোনের সেটিংসের কারণে অ্যালার্ম দেরি হতে পারে।'
      : 'Medicine Reminder is a personal scheduling and reminder tool only. '
          'It does not provide medical advice, diagnosis, or treatment, and is not a substitute for a qualified doctor or pharmacist.\n\n'
          'Always verify dosages and schedules with your healthcare provider. '
          'Do not rely solely on phone alarms for life-critical medication, as battery drain or system settings can delay alerts.';
  String get openSourceLicensesTitle =>
      isBangla ? 'ওপেন-সোর্স লাইসেন্স' : 'Open-Source Licenses';
  String get openSourceLicensesSub =>
      isBangla ? 'MIT লাইসেন্স ও ব্যবহৃত লাইব্রেরি' : 'MIT License & third-party notices';
  String get supportHelpTitle => isBangla ? 'সাহায্য ও যোগাযোগ' : 'Help & Support';
  String get supportHelpSub => supportEmail;
  String get viewWelcomeTitle =>
      isBangla ? 'শুরুর গাইড আবার দেখুন' : 'Welcome & Safety Guide';
  String get viewWelcomeSub =>
      isBangla ? 'অফলাইন গোপনীয়তা ও অ্যালার্ম সেটআপ' : 'Offline privacy & reminder overview';
  String get couldNotOpenBrowser =>
      isBangla ? 'ব্রাউজার খোলা যায়নি।' : 'Could not open browser.';
  String get okLabel => isBangla ? 'ঠিক আছে' : 'OK';

  // Battery guide (plain-language optional explanation inside Phone Setup Checklist)
  String get batteryGuideTitle =>
      isBangla ? 'কেন ব্যাটারি অপ্টিমাইজেশন ঐচ্ছিক?' : 'Why Battery Exemption Is Optional';
  String get batteryGuideBody => isBangla
      ? 'Android অনেক সময় ব্যাটারি বাঁচাতে ব্যাকগ্রাউন্ড অ্যাপ ঘুমিয়ে রাখে, ফলে ওষুধের অ্যালার্ম দেরিতে বাজতে পারে। '
          'আপনি চাইলে নিচের "Battery -> Unrestricted" চালু করতে পারেন — এটি সম্পূর্ণ ঐচ্ছিক। '
          'চালু না করলেও অ্যাপ চলবে, তবে কিছু ফোনে অ্যালার্ম দেরি হতে পারে।'
      : 'Android may pause background apps to save battery, which can delay scheduled medicine alarms. '
          'Allowing Unrestricted battery below is completely optional — the app still works without it, '
          'though some phones may delay alerts while sleeping.';

  // Calm 3-step Welcome / Onboarding
  String get welcomeStep1Title =>
      isBangla ? 'আপনার ওষুধের সহজ হিসাব' : 'Simple, Calm Medicine Tracking';
  String get welcomeStep1Body => isBangla
      ? 'দিন পর পর, প্রতিদিন বা ধাপে ধাপে — সব ধরনের ওষুধের হিসাব এক জায়গায়। '
          'আপনার সব তথ্য ফোনেই নিরাপদ থাকে: কোনো অ্যাকাউন্ট, বিজ্ঞাপন বা সার্ভার নেই।'
      : 'Track daily, every-other-day, or multi-step schedules effortlessly. '
          'All data stays on your device — no account, no ads, and no tracking.';
  String get welcomeOfflineBadge =>
      isBangla ? '100% অফলাইন ও প্রাইভেট' : '100% Offline & Private';
  String get welcomeStep2Title =>
      isBangla ? 'ভাষা ও থিম বেছে নিন' : 'Choose Language & Theme';
  String get welcomeStep2Body => isBangla
      ? 'পরে যেকোনো সময় Settings থেকে বদলাতে পারবেন।'
      : 'You can change these anytime in Settings.';
  String get welcomeStep3Title =>
      isBangla ? 'সময়মতো অ্যালার্ম পেতে' : 'Stay On Time With Reminders';
  String get welcomeStep3Body => isBangla
      ? 'অ্যালার্ম, লক-স্ক্রিন রিমাইন্ডার এবং হোম উইজেট ব্যবহার করতে চাইলে নোটিফিকেশন অনুমতি দিন। '
          'সব অনুমতি ঐচ্ছিক — চাইলে পরেও Settings থেকে চালু করতে পারবেন।'
      : 'Allow notifications to receive alerts and quick actions. '
          'Exact alarms and battery settings are optional and can be adjusted anytime inside Settings → Phone Setup Checklist.';
  String get welcomeAllowNotifications =>
      isBangla ? 'নোটিফিকেশন চালু করুন' : 'Allow Notifications';
  String get welcomeNotificationsOn =>
      isBangla ? 'নোটিফিকেশন চালু আছে ✓' : 'Notifications Allowed ✓';
  String get welcomeNext => isBangla ? 'পরবর্তী' : 'Next';
  String get welcomeBack => isBangla ? 'পিছনে' : 'Back';
  String get welcomeSkip => isBangla ? 'এড়িয়ে যান' : 'Skip';
  String get welcomeGetStarted => isBangla ? 'শুরু করুন' : 'Get Started';

  // Notification & Widget native localization strings (sent inside snapshot/alarms)
  Map<String, String> nativeWidgetStrings() => <String, String>{
        'takeToday': isBangla ? 'আজ ওষুধ আছে' : 'TAKE TODAY',
        'allDone': isBangla ? 'সব শেষ ✓' : 'ALL DONE ✓',
        'restDay': isBangla ? 'আজ বিরতি' : 'REST DAY',
        'paused': isBangla ? 'বন্ধ আছে' : 'PAUSED',
        'doseDue': isBangla ? 'এখন সময়!' : 'DOSE DUE',
        'skipped': isBangla ? 'বাদ দেওয়া' : 'SKIPPED',
        'setUp': isBangla ? 'শুরু করুন' : 'SET UP',
        'newDay': isBangla ? 'নতুন দিন' : 'NEW DAY',
        'markTaken': isBangla ? 'খেয়েছি' : 'MARK TAKEN',
        'noMedicineToday': isBangla
            ? 'আজ কোনো ওষুধ নেই'
            : 'No medicine scheduled today',
        'allDoneSubtitle': isBangla
            ? 'আজকের সব ওষুধ খাওয়া শেষ'
            : 'All doses completed today',
        'thisWeek': isBangla ? 'এই সপ্তাহ' : 'THIS WEEK',
        'badgeTake': isBangla ? 'ওষুধ' : 'TAKE',
        'badgeDone': isBangla ? 'শেষ' : 'DONE',
        'badgeRest': isBangla ? 'বিরতি' : 'REST',
        'badgeDue': isBangla ? 'সময়!' : 'DUE!',
        'badgeSkip': isBangla ? 'বাদ' : 'SKIP',
        'badgePause': isBangla ? 'বন্ধ' : 'PAUSE',
        'badgeOpen': isBangla ? 'খুলুন' : 'OPEN',
        'tapRefresh': isBangla ? 'ট্যাপ করে আপডেট করুন' : "Tap to refresh today's schedule",
        'tapToMarkHint': isBangla ? 'ওষুধের সারিতে চাপলে খাওয়া হবে' : 'Tap a dose to mark taken',
        'alarmSubtitle': isBangla ? 'ওষুধ খাওয়ার সময় হয়েছে' : 'Time for your medicine',
        'alarmPhotoDesc': isBangla ? 'ওষুধের ছবি' : 'Medicine photo',
        'privacySubtitle': isBangla ? 'ওষুধের রিমাইন্ডার রয়েছে' : 'You have a medicine reminder',
        'defaultMedName': isBangla ? 'ওষুধ' : 'Medicine',
        'moreDosesFmt': isBangla ? 'আরও {n}টি ওষুধ আছে' : '+{n} more in app',
        'notifTakenBtn': isBangla ? 'খেয়েছি' : 'MARK TAKEN',
        'notifSnoozeFmt': isBangla ? '{min} মি. পরে' : 'Snooze {min}m',
        'snoozedTitleFmt': isBangla ? 'আবার মনে করাচ্ছি: {name}' : 'Snoozed: {name}',
        'alarmHeader': isBangla ? 'ওষুধ খাওয়ার সময় হয়েছে' : 'TIME FOR YOUR MEDICINE',
        'alarmPreviewHeader': isBangla ? 'অ্যালার্ম প্রিভিউ' : 'PREVIEW ALARM',
        'alarmTakenBtn': isBangla ? 'খেয়েছি  ✓' : 'MARK TAKEN  ✓',
        'alarmSnoozeFmt': isBangla ? '{min} মিনিট পরে মনে করাও' : 'Snooze {min} min',
        'alarmGroupCountFmt': isBangla ? '{n}টি ওষুধ একসাথে' : '{n} medicines due',
        'alarmMarkAllBtn': isBangla ? 'সবগুলো খেয়েছি  ✓' : 'MARK ALL TAKEN  ✓',
        'alarmSnoozeAllFmt': isBangla ? 'সবগুলো {min} মিনিট পরে মনে করাও' : 'Snooze ALL {min} min',
        'notifMarkAllBtn': isBangla ? 'সবগুলো খেয়েছি' : 'MARK ALL TAKEN',
        'notifSnoozeAllFmt': isBangla ? 'সবগুলো {min} মি. পরে' : 'Snooze ALL {min}m',
        'groupTitleFmt': isBangla ? '{n}টি ওষুধ খাওয়ার সময় হয়েছে' : 'Time for {n} medicines',
        'emptySchedule': isBangla ? 'ওষুধ যোগ করতে ট্যাপ করুন' : 'Tap to add your first medicine',
        'restDayRow': isBangla ? 'আজ কোনো ওষুধ নেই' : 'REST DAY — No medicine today',
      };

  // Dates & Weekdays (keeps English digits 0-9!)
  String weekdayShort(int dartWeekday) {
    if (!isBangla) {
      const enDays = <String>['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      return enDays[dartWeekday - 1];
    }
    const bnDays = <String>['সোম', 'মঙ্গল', 'বুধ', 'বৃহঃ', 'শুক্র', 'শনি', 'রবি'];
    return bnDays[dartWeekday - 1];
  }

  String weekdayCompact2(int dartWeekday) {
    if (!isBangla) return weekdayShort(dartWeekday).substring(0, 2);
    const bn2 = <String>['সোম', 'মঙ্গ', 'বুধ', 'বৃহ', 'শুক্র', 'শনি', 'রবি'];
    return bn2[dartWeekday - 1];
  }

  String weekdayFull(int dartWeekday) {
    if (!isBangla) {
      const enDays = <String>[
        'Monday',
        'Tuesday',
        'Wednesday',
        'Thursday',
        'Friday',
        'Saturday',
        'Sunday',
      ];
      return enDays[dartWeekday - 1];
    }
    const bnDays = <String>[
      'সোমবার',
      'মঙ্গলবার',
      'বুধবার',
      'বৃহস্পতিবার',
      'শুক্রবার',
      'শনিবার',
      'রবিবার',
    ];
    return bnDays[dartWeekday - 1];
  }

  String monthFull(int month) {
    if (!isBangla) {
      const m = <String>[
        'January', 'February', 'March', 'April', 'May', 'June',
        'July', 'August', 'September', 'October', 'November', 'December',
      ];
      return m[month - 1];
    }
    const m = <String>[
      'জানুয়ারি', 'ফেব্রুয়ারি', 'মার্চ', 'এপ্রিল', 'মে', 'জুন',
      'জুলাই', 'আগস্ট', 'সেপ্টেম্বর', 'অক্টোবর', 'নভেম্বর', 'ডিসেম্বর',
    ];
    return m[month - 1];
  }

  String monthShort(int month) {
    if (!isBangla) {
      const m = <String>[
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
      ];
      return m[month - 1];
    }
    const m = <String>[
      'জানু', 'ফেব্রু', 'মার্চ', 'এপ্রি', 'মে', 'জুন',
      'জুলা', 'আগ', 'সেপ্টে', 'অক্টো', 'নভে', 'ডিসে',
    ];
    return m[month - 1];
  }

  String monthYear(int year, int month) => '${monthFull(month)} $year';

  String fullDate(DateKey d) =>
      '${weekdayFull(d.weekday)}, ${d.day} ${monthFull(d.month)} ${d.year}';

  String shortDateWithDay(DateKey d) =>
      '${weekdayShort(d.weekday)}, ${d.day} ${monthShort(d.month)}';

  String relativeLabel(DateKey date, DateKey today) {
    final diff = today.daysUntil(date);
    if (isBangla) {
      return switch (diff) {
        0 => 'আজ',
        -1 => 'গতকাল',
        1 => 'আগামীকাল',
        _ => shortDateWithDay(date),
      };
    }
    return switch (diff) {
      0 => 'Today',
      -1 => 'Yesterday',
      1 => 'Tomorrow',
      _ => shortDateWithDay(date),
    };
  }

  List<String> weekHeaders(WeekStartDay start) {
    return List<String>.generate(7, (i) {
      final wd = ((start.dartWeekday - 1 + i) % 7) + 1;
      return weekdayShort(wd);
    });
  }

  String weekStartOptionLabel(WeekStartDay d) {
    if (!isBangla) {
      return switch (d) {
        WeekStartDay.saturday => 'Sat',
        WeekStartDay.sunday => 'Sun',
        WeekStartDay.monday => 'Mon',
      };
    }
    return switch (d) {
      WeekStartDay.saturday => 'শনি',
      WeekStartDay.sunday => 'রবি',
      WeekStartDay.monday => 'সোম',
    };
  }
}

/// Backward-compatible constant aliases for static labels/fallbacks.
abstract final class AppStrings {
  static const appName = 'Medicine Reminder';
  static const appSubtitle = 'Simple daily & alternating schedule';
  static const navToday = 'Today';
  static const navCalendar = 'Calendar';
  static const navMedicines = 'Medicines';
  static const navSettings = 'Settings';
  static const heroEmptyTitle = 'No medicines yet';
  static const heroEmptySubtitle =
      'Tap below to add your first medicine in seconds. Try our Every Other Day template.';
  static const heroRestTitle = 'REST DAY';
  static const heroRestSubtitle =
      'No medicine scheduled today. Relax and enjoy your day.';
  static const heroAllDoneTitle = 'ALL DONE';
  static const heroAllDoneSubtitle =
      'Every dose for today has been taken. Great job!';
  static const heroPausedTitle = 'PAUSED';
  static const heroPausedSubtitle =
      'All scheduled medicines are currently paused.';
  static const heroTakeTodayTitle = 'TAKE TODAY';
  static const heroOverdueTitle = 'DOSE DUE NOW';
  static const heroSkippedTitle = 'SKIPPED TODAY';
  static const markTaken = 'MARK TAKEN';
  static const takenShort = 'Taken';
  static const snooze = 'Snooze';
  static const skip = 'Skip';
  static const undo = 'Undo';
  static const restore = 'Restore';
  static const addEveryOtherDay = 'Start with Every Other Day';
  static const addMedicine = 'Add Medicine';
  static const editMedicine = 'Edit Medicine';
  static const mealAnytime = 'Anytime';
  static const mealEmptyStomach = 'Empty stomach';
  static const mealBeforeMeal = 'Before meal';
  static const mealAfterMeal = 'After meal';
  static const mealBeforeBreakfast = 'Before breakfast';
  static const mealAfterBreakfast = 'After breakfast';
  static const mealBeforeLunch = 'Before lunch';
  static const mealAfterLunch = 'After lunch';
  static const mealBeforeDinner = 'Before dinner';
  static const mealAfterDinner = 'After dinner';
  static const mealBeforeBed = 'Before bed';
  static const mealCustom = 'Custom';
  static const viewMonth = 'Month';
  static const viewWeek = 'Week';
  static const allMedicines = 'All Medicines';
  static const jumpToToday = 'Today';
  static const adherenceTitle = 'Monthly Adherence';
  static const doctorReportTitle = 'Doctor Visit Summary';
  static const backupAndRestore = 'Backup & Restore';
  static const phoneChecklistTitle = 'Phone Setup Checklist';
  static const phoneChecklistSubtitle =
      'Keep reminders reliable on your phone brand';
}
