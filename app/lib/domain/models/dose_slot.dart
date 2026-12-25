import '../../core/time/date_key.dart';
import '../../core/time/time_of_day_key.dart';
import 'dose_log.dart';
import 'medicine.dart';

/// Visual/semantic state of an individual scheduled dose instance.
enum DoseState {
  upcoming,
  due,
  snoozed,
  overdue,
  taken,
  skipped,
  missed,
}

/// Visual/semantic rollup state of a whole calendar date.
enum DayStatus {
  empty,
  restDay,
  paused,
  upcomingTake,
  takeToday,
  overdue,
  partial,
  allTaken,
  skipped,
  missed,
}

/// Resolved dose slot combining schedule rule, overrides, and latest dose log.
class ScheduledDoseInstance {
  const ScheduledDoseInstance({
    required this.medicine,
    required this.date,
    required this.time,
    required this.state,
    this.log,
    this.isOverrideExtra = false,
    this.isShiftedIn = false,
    this.linkedDate,
    this.hasOverrideNote = '',
    this.unitsAmount,
    this.bela,
    this.reminderEnabled = true,
    this.mealTiming,
    this.mealTimingCustom,
    this.mealOffsetMinutes = 0,
    this.instruction = '',
    this.phaseIndex,
    this.phaseCount,
  });

  final Medicine medicine;
  final DateKey date;
  final TimeOfDayKey time;
  final DoseState state;
  final DoseLog? log;
  final bool isOverrideExtra;
  final bool isShiftedIn;
  final DateKey? linkedDate;
  final String hasOverrideNote;

  /// Effective units for this slot (handles per-bela dosage, final partial dose, or extra-dose amount).
  final double? unitsAmount;
  final Bela? bela;
  final bool reminderEnabled;
  final MealTiming? mealTiming;
  final String? mealTimingCustom;
  final int mealOffsetMinutes;
  final String instruction;
  final int? phaseIndex;
  final int? phaseCount;

  Bela get effectiveBela => bela ?? Bela.inferFromTime(time);

  double get effectiveUnits => unitsAmount ?? medicine.unitsPerDose;

  MealTiming get effectiveMealTiming => mealTiming ?? medicine.mealTiming;

  String get effectiveMealTimingCustom =>
      mealTimingCustom ?? medicine.mealTimingCustom;

  String get instanceKey => '${medicine.id}|${date.iso}|${time.iso}';

  bool get isTaken => state == DoseState.taken;
  bool get isSkipped => state == DoseState.skipped;
  bool get isActionable =>
      state == DoseState.upcoming ||
      state == DoseState.due ||
      state == DoseState.snoozed ||
      state == DoseState.overdue ||
      state == DoseState.missed;

  DateTime get scheduledDateTime =>
      date.toLocalDateTime(hour: time.hour, minute: time.minute);
}

/// Resolved summary for a single date used by Today, Calendar, and Widgets.
class DaySummary {
  const DaySummary({
    required this.date,
    required this.status,
    required this.doses,
    this.hasOverride = false,
    this.hasPausedMedicine = false,
  });

  final DateKey date;
  final DayStatus status;
  final List<ScheduledDoseInstance> doses;
  final bool hasOverride;
  final bool hasPausedMedicine;

  int get totalCount => doses.length;
  int get takenCount => doses.where((d) => d.state == DoseState.taken).length;
  int get skippedCount => doses.where((d) => d.state == DoseState.skipped).length;
  int get missedCount => doses.where((d) => d.state == DoseState.missed).length;
  int get pendingCount => doses
      .where((d) =>
          d.state == DoseState.upcoming ||
          d.state == DoseState.due ||
          d.state == DoseState.snoozed ||
          d.state == DoseState.overdue)
      .length;
}
