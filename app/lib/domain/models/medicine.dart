import '../../core/security/input_validator.dart';
import '../../core/time/date_key.dart';
import '../../core/time/time_of_day_key.dart';
import '../../l10n/app_strings.dart';

/// Semantic daily slot ("বেলা") with default alarm times strictly for notifications/alarms.
///
/// NOTE: Only Morning (`সকাল`), Noon (`দুপুর`), and Night (`রাত`) — intentionally no `বিকাল`.
/// Clock times (`9:00 AM`, `3:00 PM`, `11:00 PM`) are alarm defaults, NOT mandatory eating times.
enum Bela {
  morning,
  noon,
  night,
  custom;

  TimeOfDayKey get defaultAlarmTime => switch (this) {
        Bela.morning => TimeOfDayKey(9, 0),
        Bela.noon => TimeOfDayKey(15, 0),
        Bela.night => TimeOfDayKey(23, 0),
        Bela.custom => TimeOfDayKey(12, 0),
      };

  static Bela fromStorage(String? value, {TimeOfDayKey? fallbackTime}) {
    switch (value) {
      case 'morning':
        return Bela.morning;
      case 'noon':
        return Bela.noon;
      case 'night':
        return Bela.night;
      case 'custom':
        return Bela.custom;
      default:
        if (fallbackTime == null) return Bela.morning;
        return inferFromTime(fallbackTime);
    }
  }

  static Bela inferFromTime(TimeOfDayKey t) {
    if (t.hour < 12) return Bela.morning;
    if (t.hour < 18) return Bela.noon;
    return Bela.night;
  }
}

/// Typed physical unit paired automatically with [PillShape] and overridable anytime.
enum UnitType {
  tablet,
  capsule,
  ml,
  drops,
  tsp,
  tbsp,
  puff,
  injection,
  sachet,
  iu,
  piece;

  static UnitType defaultForShape(PillShape shape) => switch (shape) {
        PillShape.tablet => UnitType.tablet,
        PillShape.capsule => UnitType.capsule,
        PillShape.round => UnitType.tablet,
        PillShape.drops => UnitType.drops,
        PillShape.syrup => UnitType.ml,
        PillShape.injection => UnitType.injection,
        PillShape.inhaler => UnitType.puff,
        PillShape.sachet => UnitType.sachet,
      };

  static UnitType fromStorage(String? value, {PillShape? fallbackShape}) {
    return UnitType.values.firstWhere(
      (e) => e.name == value,
      orElse: () => fallbackShape != null
          ? UnitType.defaultForShape(fallbackShape)
          : UnitType.tablet,
    );
  }
}

enum RecurrenceType {
  daily,
  everyNDays,
  specificWeekdays,
  cycleOnOff,
  monthlyDays;

  static RecurrenceType fromStorage(String? value) {
    return switch (value) {
      'daily' => RecurrenceType.daily,
      'specificWeekdays' => RecurrenceType.specificWeekdays,
      'cycleOnOff' => RecurrenceType.cycleOnOff,
      'monthlyDays' => RecurrenceType.monthlyDays,
      _ => RecurrenceType.everyNDays,
    };
  }
}

/// How a medicine course terminates (mutually exclusive — zero rule collision).
enum CourseEndMode {
  never,
  date,
  durationDays,
  quantity;

  static CourseEndMode fromStorage(String? value, {required bool hasEndDate}) {
    return switch (value) {
      'date' => CourseEndMode.date,
      'durationDays' => CourseEndMode.durationDays,
      'quantity' => CourseEndMode.quantity,
      'never' => CourseEndMode.never,
      _ => hasEndDate ? CourseEndMode.date : CourseEndMode.never,
    };
  }
}

/// Formats decimal unit quantities cleanly (`10.0` -> `"10"`, `0.5` -> `"0.5"`).
String formatUnitAmount(double value) {
  final rounded = (value * 1000).round() / 1000.0;
  if ((rounded - rounded.roundToDouble()).abs() < 1e-6) {
    return '${rounded.round()}';
  }
  var s = rounded.toStringAsFixed(2);
  while (s.endsWith('0')) {
    s = s.substring(0, s.length - 1);
  }
  if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  return s;
}

enum MealTiming {
  anytime(AppStrings.mealAnytime),
  emptyStomach(AppStrings.mealEmptyStomach),
  beforeMeal(AppStrings.mealBeforeMeal),
  afterMeal(AppStrings.mealAfterMeal),
  beforeBreakfast(AppStrings.mealBeforeBreakfast),
  afterBreakfast(AppStrings.mealAfterBreakfast),
  beforeLunch(AppStrings.mealBeforeLunch),
  afterLunch(AppStrings.mealAfterLunch),
  beforeDinner(AppStrings.mealBeforeDinner),
  afterDinner(AppStrings.mealAfterDinner),
  beforeBed(AppStrings.mealBeforeBed),
  custom(AppStrings.mealCustom);

  const MealTiming(this.label);
  final String label;

  /// Bela-neutral options shown when multiple belas share one rule ("সব বেলায় একই").
  static const List<MealTiming> sharedOptions = <MealTiming>[
    MealTiming.anytime,
    MealTiming.emptyStomach,
    MealTiming.beforeMeal,
    MealTiming.afterMeal,
    MealTiming.beforeBed,
    MealTiming.custom,
  ];

  /// Options filtered strictly to the given [bela] (no cross-bela meal labels).
  static List<MealTiming> optionsForBela(Bela bela) => switch (bela) {
        Bela.morning => const <MealTiming>[
            MealTiming.anytime,
            MealTiming.emptyStomach,
            MealTiming.beforeBreakfast,
            MealTiming.afterBreakfast,
            MealTiming.custom,
          ],
        Bela.noon => const <MealTiming>[
            MealTiming.anytime,
            MealTiming.emptyStomach,
            MealTiming.beforeLunch,
            MealTiming.afterLunch,
            MealTiming.custom,
          ],
        Bela.night => const <MealTiming>[
            MealTiming.anytime,
            MealTiming.emptyStomach,
            MealTiming.beforeDinner,
            MealTiming.afterDinner,
            MealTiming.beforeBed,
            MealTiming.custom,
          ],
        Bela.custom => sharedOptions,
      };

  /// Collapses bela-specific meal values into neutral beforeMeal / afterMeal.
  MealTiming neutralize() => switch (this) {
        MealTiming.beforeBreakfast ||
        MealTiming.beforeLunch ||
        MealTiming.beforeDinner =>
          MealTiming.beforeMeal,
        MealTiming.afterBreakfast ||
        MealTiming.afterLunch ||
        MealTiming.afterDinner =>
          MealTiming.afterMeal,
        _ => this,
      };

  /// Auto-adapts neutral beforeMeal / afterMeal to [bela] for display while
  /// preserving explicit timings (including [beforeBed]).
  MealTiming adaptForDisplay(Bela bela) => switch ((this, bela)) {
        (MealTiming.beforeMeal, Bela.morning) => MealTiming.beforeBreakfast,
        (MealTiming.beforeMeal, Bela.noon) => MealTiming.beforeLunch,
        (MealTiming.beforeMeal, Bela.night) => MealTiming.beforeDinner,
        (MealTiming.afterMeal, Bela.morning) => MealTiming.afterBreakfast,
        (MealTiming.afterMeal, Bela.noon) => MealTiming.afterLunch,
        (MealTiming.afterMeal, Bela.night) => MealTiming.afterDinner,
        _ => this,
      };

  /// Maps this timing into a valid option from [optionsForBela] so UI selectors
  /// never hold a hidden or mismatched selection.
  MealTiming coerceForBela(Bela bela) {
    final adapted = adaptForDisplay(bela);
    final allowed = optionsForBela(bela);
    if (allowed.contains(adapted)) return adapted;
    return switch (adapted) {
      MealTiming.beforeMeal ||
      MealTiming.beforeBreakfast ||
      MealTiming.beforeLunch ||
      MealTiming.beforeDinner =>
        MealTiming.beforeMeal.adaptForDisplay(bela),
      MealTiming.afterMeal ||
      MealTiming.afterBreakfast ||
      MealTiming.afterLunch ||
      MealTiming.afterDinner =>
        MealTiming.afterMeal.adaptForDisplay(bela),
      MealTiming.beforeBed => MealTiming.anytime,
      _ => MealTiming.anytime,
    };
  }

  static MealTiming fromStorage(String? value) {
    return MealTiming.values.firstWhere(
      (e) => e.name == value,
      orElse: () => MealTiming.anytime,
    );
  }
}

enum PillShape {
  tablet('Tablet'),
  capsule('Capsule'),
  round('Round Pill'),
  drops('Drops'),
  syrup('Syrup'),
  injection('Injection'),
  inhaler('Inhaler'),
  sachet('Sachet');

  const PillShape(this.label);
  final String label;

  /// Oral forms show meal-based guidance; drops/inhaler/injection tailor instructions accordingly.
  bool get isOral => switch (this) {
        PillShape.tablet ||
        PillShape.capsule ||
        PillShape.round ||
        PillShape.syrup ||
        PillShape.sachet =>
          true,
        PillShape.drops || PillShape.injection || PillShape.inhaler => false,
      };

  static PillShape fromStorage(String? value) {
    return PillShape.values.firstWhere(
      (e) => e.name == value,
      orElse: () => PillShape.capsule,
    );
  }
}

/// Per-bela configuration allowing independent amount, meal rule, instruction & optional alarm.
class DoseSlotConfig {
  const DoseSlotConfig({
    required this.bela,
    required this.time,
    this.reminderEnabled = true,
    this.units = 1.0,
    this.mealTiming = MealTiming.anytime,
    this.mealTimingCustom = '',
    this.mealOffsetMinutes = 0,
    this.instruction = '',
  });

  final Bela bela;

  /// Alarm/notification clock time (and stable DB instance key). Defaults: 9 AM / 3 PM / 11 PM.
  final TimeOfDayKey time;

  /// When `false`, slot still appears on Today/Calendar under its [bela] with zero alarm pings.
  final bool reminderEnabled;
  final double units;
  final MealTiming mealTiming;
  final String mealTimingCustom;
  final int mealOffsetMinutes;
  final String instruction;

  DoseSlotConfig copyWith({
    Bela? bela,
    TimeOfDayKey? time,
    bool? reminderEnabled,
    double? units,
    MealTiming? mealTiming,
    String? mealTimingCustom,
    int? mealOffsetMinutes,
    String? instruction,
  }) {
    return DoseSlotConfig(
      bela: bela ?? this.bela,
      time: time ?? this.time,
      reminderEnabled: reminderEnabled ?? this.reminderEnabled,
      units: units ?? this.units,
      mealTiming: mealTiming ?? this.mealTiming,
      mealTimingCustom: mealTimingCustom ?? this.mealTimingCustom,
      mealOffsetMinutes: mealOffsetMinutes ?? this.mealOffsetMinutes,
      instruction: instruction ?? this.instruction,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'bela': bela.name,
        'time': time.iso,
        'reminderEnabled': reminderEnabled,
        'units': units,
        'mealTiming': mealTiming.name,
        'mealTimingCustom': mealTimingCustom,
        'mealOffsetMinutes': mealOffsetMinutes,
        'instruction': instruction,
      };

  factory DoseSlotConfig.fromJson(Map<String, Object?> json) {
    final t = TimeOfDayKey.tryParse(json['time']?.toString()) ??
        TimeOfDayKey(9, 0);
    final rawUnits = _doubleOrNull(json['units']) ?? 1.0;
    return DoseSlotConfig(
      bela: Bela.fromStorage(json['bela']?.toString(), fallbackTime: t),
      time: t,
      reminderEnabled: _bool(json['reminderEnabled'], true),
      units: rawUnits > 0 ? rawUnits : 1.0,
      mealTiming: MealTiming.fromStorage(json['mealTiming']?.toString()),
      mealTimingCustom: json['mealTimingCustom']?.toString() ?? '',
      mealOffsetMinutes: _int(json['mealOffsetMinutes'], 0).clamp(0, 120),
      instruction: json['instruction']?.toString() ?? '',
    );
  }

  /// Deduplicates by [time] (keeping first) and sorts chronologically.
  static List<DoseSlotConfig> normalize(Iterable<DoseSlotConfig> input) {
    final byTime = <TimeOfDayKey, DoseSlotConfig>{};
    for (final s in input) {
      byTime.putIfAbsent(s.time, () => s);
    }
    final list = byTime.values.toList()
      ..sort((a, b) => a.time.compareTo(b.time));
    return list;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DoseSlotConfig &&
          other.bela == bela &&
          other.time == time &&
          other.reminderEnabled == reminderEnabled &&
          other.units == units &&
          other.mealTiming == mealTiming &&
          other.mealTimingCustom == mealTimingCustom &&
          other.mealOffsetMinutes == mealOffsetMinutes &&
          other.instruction == instruction);

  @override
  int get hashCode => Object.hash(
        bela,
        time,
        reminderEnabled,
        units,
        mealTiming,
        mealTimingCustom,
        mealOffsetMinutes,
        instruction,
      );
}

/// Optional sequential phase for multi-step tapers (e.g., 4x/day for 7d -> 2x/day for 7d).
class SchedulePhase {
  const SchedulePhase({
    required this.durationDays,
    this.recurrenceType = RecurrenceType.daily,
    this.intervalDays = 2,
    this.weekdaysMask = WeekdayMask.all,
    required this.slots,
  });

  final int durationDays;
  final RecurrenceType recurrenceType;
  final int intervalDays;
  final int weekdaysMask;
  final List<DoseSlotConfig> slots;

  Map<String, Object?> toJson() => <String, Object?>{
        'durationDays': durationDays,
        'recurrenceType': recurrenceType.name,
        'intervalDays': intervalDays,
        'weekdaysMask': weekdaysMask,
        'slots': slots.map((s) => s.toJson()).toList(),
      };

  factory SchedulePhase.fromJson(Map<String, Object?> json) {
    final rawSlots = (json['slots'] as List<Object?>?)
            ?.whereType<Map<Object?, Object?>>()
            .map((e) => DoseSlotConfig.fromJson(e.cast<String, Object?>()))
            .toList() ??
        <DoseSlotConfig>[];
    final days = _int(json['durationDays'], 1).clamp(1, 365);
    return SchedulePhase(
      durationDays: days,
      recurrenceType:
          RecurrenceType.fromStorage(json['recurrenceType']?.toString()),
      intervalDays: _int(json['intervalDays'], 2).clamp(1, 365),
      weekdaysMask: _int(json['weekdaysMask'], WeekdayMask.all) & 0x7F,
      slots: rawSlots.isEmpty
          ? <DoseSlotConfig>[
              DoseSlotConfig(bela: Bela.morning, time: TimeOfDayKey(9, 0)),
            ]
          : DoseSlotConfig.normalize(rawSlots),
    );
  }
}

/// Bitmask helpers for `specificWeekdays` (`DateTime.monday == 1` -> bit `0`).
abstract final class WeekdayMask {
  static const int mon = 1 << 0;
  static const int tue = 1 << 1;
  static const int wed = 1 << 2;
  static const int thu = 1 << 3;
  static const int fri = 1 << 4;
  static const int sat = 1 << 5;
  static const int sun = 1 << 6;
  static const int all = 0x7F;

  static int bitFor(int dartWeekday) => 1 << (dartWeekday - 1);

  static bool matches(int mask, int dartWeekday) =>
      (mask & bitFor(dartWeekday)) != 0;

  static int toggle(int mask, int dartWeekday) => mask ^ bitFor(dartWeekday);

  static String describe(int mask) {
    if (mask == all) return 'Every day';
    const labels = <int, String>{
      DateTime.saturday: 'Sat',
      DateTime.sunday: 'Sun',
      DateTime.monday: 'Mon',
      DateTime.tuesday: 'Tue',
      DateTime.wednesday: 'Wed',
      DateTime.thursday: 'Thu',
      DateTime.friday: 'Fri',
    };
    final active = <String>[];
    for (final entry in labels.entries) {
      if (matches(mask, entry.key)) active.add(entry.value);
    }
    return active.isEmpty ? 'No days selected' : active.join(', ');
  }
}

/// Per-medicine notification and attention-getting reminder settings.
class AlertPolicy {
  const AlertPolicy({
    this.notifyStandard = true,
    this.notifyFullScreen = false,
    this.notifyPersistent = false,
    this.notifyAutoNag = true,
    this.nagIntervalMinutes = 15,
    this.nagMaxRepeats = 6,
    this.snoozeMinutes = 15,
  });

  final bool notifyStandard;
  final bool notifyFullScreen;
  final bool notifyPersistent;
  final bool notifyAutoNag;
  final int nagIntervalMinutes;
  final int nagMaxRepeats;
  final int snoozeMinutes;

  bool get hasAnyAlert =>
      notifyStandard || notifyFullScreen || notifyPersistent || notifyAutoNag;

  AlertPolicy copyWith({
    bool? notifyStandard,
    bool? notifyFullScreen,
    bool? notifyPersistent,
    bool? notifyAutoNag,
    int? nagIntervalMinutes,
    int? nagMaxRepeats,
    int? snoozeMinutes,
  }) {
    return AlertPolicy(
      notifyStandard: notifyStandard ?? this.notifyStandard,
      notifyFullScreen: notifyFullScreen ?? this.notifyFullScreen,
      notifyPersistent: notifyPersistent ?? this.notifyPersistent,
      notifyAutoNag: notifyAutoNag ?? this.notifyAutoNag,
      nagIntervalMinutes: nagIntervalMinutes ?? this.nagIntervalMinutes,
      nagMaxRepeats: nagMaxRepeats ?? this.nagMaxRepeats,
      snoozeMinutes: snoozeMinutes ?? this.snoozeMinutes,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'notifyStandard': notifyStandard,
        'notifyFullScreen': notifyFullScreen,
        'notifyPersistent': notifyPersistent,
        'notifyAutoNag': notifyAutoNag,
        'nagIntervalMinutes': nagIntervalMinutes,
        'nagMaxRepeats': nagMaxRepeats,
        'snoozeMinutes': snoozeMinutes,
      };

  factory AlertPolicy.fromJson(Map<String, Object?> json) => AlertPolicy(
        notifyStandard: _bool(json['notifyStandard'], true),
        notifyFullScreen: _bool(json['notifyFullScreen'], false),
        notifyPersistent: _bool(json['notifyPersistent'], false),
        notifyAutoNag: _bool(json['notifyAutoNag'], true),
        nagIntervalMinutes: (_int(json['nagIntervalMinutes'], 15)).clamp(
            InputValidator.minNagIntervalMinutes,
            InputValidator.maxNagIntervalMinutes),
        nagMaxRepeats: (_int(json['nagMaxRepeats'], 6)).clamp(
            InputValidator.minNagRepeats, InputValidator.maxNagRepeats),
        snoozeMinutes: (_int(json['snoozeMinutes'], 15)).clamp(
            InputValidator.minSnoozeMinutes, InputValidator.maxSnoozeMinutes),
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AlertPolicy &&
          other.notifyStandard == notifyStandard &&
          other.notifyFullScreen == notifyFullScreen &&
          other.notifyPersistent == notifyPersistent &&
          other.notifyAutoNag == notifyAutoNag &&
          other.nagIntervalMinutes == nagIntervalMinutes &&
          other.nagMaxRepeats == nagMaxRepeats &&
          other.snoozeMinutes == snoozeMinutes);

  @override
  int get hashCode => Object.hash(
        notifyStandard,
        notifyFullScreen,
        notifyPersistent,
        notifyAutoNag,
        nagIntervalMinutes,
        nagMaxRepeats,
        snoozeMinutes,
      );
}

/// Immutable medicine schedule definition supporting single & multi-phase flexible courses.
class Medicine {
  const Medicine({
    required this.id,
    required this.name,
    this.dosageLabel = '',
    this.unitType,
    this.mealTiming = MealTiming.afterBreakfast,
    this.mealTimingCustom = '',
    this.notes = '',
    this.pillShape = PillShape.capsule,
    this.colorHex = 0xFF1F3F6B,
    this.photoRelPath,
    required this.recurrenceType,
    this.intervalDays = 2,
    this.weekdaysMask = 0,
    this.cycleOnDays,
    this.cycleOffDays,
    this.monthlyDays,
    this.clampMonthEnd = true,
    required this.anchorDate,
    required this.startDate,
    this.endDate,
    this.endMode,
    this.durationDays,
    this.totalQuantity,
    this.unitsPerDose = 1.0,
    this.isPaused = false,
    this.pausedFrom,
    required this.doseTimes,
    this.doseSlots,
    this.phases,
    this.stockOnHand,
    this.stockLowThreshold,
    this.prescribedBy = '',
    this.conditionTag = '',
    this.alertPolicy = const AlertPolicy(),
    this.sortOrder = 0,
    required this.createdAtMs,
    required this.updatedAtMs,
    this.deletedAtMs,
  });

  final String id;
  final String name;
  final String dosageLabel;
  final UnitType? unitType;
  final MealTiming mealTiming;
  final String mealTimingCustom;
  final String notes;
  final PillShape pillShape;
  final int colorHex;
  final String? photoRelPath;
  final RecurrenceType recurrenceType;
  final int intervalDays;
  final int weekdaysMask;
  final int? cycleOnDays;
  final int? cycleOffDays;
  final List<int>? monthlyDays;
  final bool clampMonthEnd;
  final DateKey anchorDate;
  final DateKey startDate;
  final DateKey? endDate;
  final CourseEndMode? endMode;
  final int? durationDays;
  final double? totalQuantity;
  final double unitsPerDose;
  final bool isPaused;
  final DateKey? pausedFrom;
  final List<TimeOfDayKey> doseTimes;
  final List<DoseSlotConfig>? doseSlots;
  final List<SchedulePhase>? phases;
  final double? stockOnHand;
  final double? stockLowThreshold;
  final String prescribedBy;
  final String conditionTag;
  final AlertPolicy alertPolicy;
  final int sortOrder;
  final int createdAtMs;
  final int updatedAtMs;
  final int? deletedAtMs;

  bool get isDeleted => deletedAtMs != null;

  bool get hasPhases => phases != null && phases!.isNotEmpty;

  UnitType get effectiveUnitType =>
      unitType ?? UnitType.defaultForShape(pillShape);

  /// Always returns non-empty chronologically ordered [DoseSlotConfig]s,
  /// seamlessly synthesizing legacy `doseTimes` when `doseSlots` is absent.
  List<DoseSlotConfig> get effectiveSlots {
    if (doseSlots != null && doseSlots!.isNotEmpty) {
      return DoseSlotConfig.normalize(doseSlots!);
    }
    final fallbackTimes = doseTimes.isEmpty
        ? <TimeOfDayKey>[TimeOfDayKey(9, 0)]
        : InputValidator.normalizeDoseTimes(doseTimes);
    return fallbackTimes
        .map(
          (t) => DoseSlotConfig(
            bela: Bela.inferFromTime(t),
            time: t,
            reminderEnabled: alertPolicy.hasAnyAlert,
            units: unitsPerDose > 0 ? unitsPerDose : 1.0,
            mealTiming: mealTiming,
            mealTimingCustom: mealTimingCustom,
          ),
        )
        .toList();
  }

  /// Resolved course end mode (backward-compatible with medicines created before schema v2/v3).
  CourseEndMode get effectiveEndMode {
    if (endMode != null) return endMode!;
    if (totalQuantity != null && totalQuantity! > 0) {
      return CourseEndMode.quantity;
    }
    if (durationDays != null && durationDays! > 0) {
      return CourseEndMode.durationDays;
    }
    if (endDate != null) return CourseEndMode.date;
    return CourseEndMode.never;
  }

  bool get isQuantityCourse =>
      !hasPhases &&
      effectiveEndMode == CourseEndMode.quantity &&
      totalQuantity != null &&
      totalQuantity! > 0;

  /// Inclusive calendar end date for `date`, `durationDays`, or multi-phase taper courses.
  DateKey? get effectiveStaticEndDate {
    if (hasPhases) {
      final totalDays =
          phases!.fold<int>(0, (sum, p) => sum + p.durationDays.clamp(1, 365));
      return totalDays <= 0 ? startDate : startDate.addDays(totalDays - 1);
    }
    if (effectiveEndMode == CourseEndMode.durationDays &&
        durationDays != null &&
        durationDays! > 0) {
      return startDate.addDays(durationDays! - 1);
    }
    if (effectiveEndMode == CourseEndMode.date) {
      return endDate;
    }
    return null;
  }

  bool get hasStockTracker => stockOnHand != null;

  bool get isLowStock =>
      stockOnHand != null &&
      stockLowThreshold != null &&
      stockOnHand! <= stockLowThreshold!;

  /// Number of rest/skip days between scheduled take days (`intervalDays - 1`).
  int get gapDays => intervalDays <= 1 ? 0 : intervalDays - 1;

  String get displayMealTiming {
    if (mealTiming == MealTiming.custom && mealTimingCustom.isNotEmpty) {
      return mealTimingCustom;
    }
    return mealTiming.label;
  }

  String get cadenceLabel {
    if (hasPhases) {
      return '${phases!.length}-step taper';
    }
    return switch (recurrenceType) {
      RecurrenceType.daily => 'Every day',
      RecurrenceType.everyNDays when intervalDays <= 1 => 'Every day',
      RecurrenceType.everyNDays when intervalDays == 2 => 'Every other day',
      RecurrenceType.everyNDays => 'Every $intervalDays days',
      RecurrenceType.specificWeekdays => WeekdayMask.describe(weekdaysMask),
      RecurrenceType.cycleOnOff =>
        '${cycleOnDays ?? 21}d on / ${cycleOffDays ?? 7}d off',
      RecurrenceType.monthlyDays => (monthlyDays == null || monthlyDays!.isEmpty)
          ? 'Monthly'
          : 'Day ${(List<int>.of(monthlyDays!)..sort()).join(', ')}',
    };
  }

  Medicine copyWith({
    String? name,
    String? dosageLabel,
    UnitType? unitType,
    MealTiming? mealTiming,
    String? mealTimingCustom,
    String? notes,
    PillShape? pillShape,
    int? colorHex,
    String? photoRelPath,
    bool clearPhoto = false,
    RecurrenceType? recurrenceType,
    int? intervalDays,
    int? weekdaysMask,
    int? cycleOnDays,
    bool clearCycle = false,
    int? cycleOffDays,
    List<int>? monthlyDays,
    bool clearMonthlyDays = false,
    bool? clampMonthEnd,
    DateKey? anchorDate,
    DateKey? startDate,
    DateKey? endDate,
    bool clearEndDate = false,
    CourseEndMode? endMode,
    int? durationDays,
    bool clearDurationDays = false,
    double? totalQuantity,
    bool clearTotalQuantity = false,
    double? unitsPerDose,
    bool? isPaused,
    DateKey? pausedFrom,
    bool clearPausedFrom = false,
    List<TimeOfDayKey>? doseTimes,
    List<DoseSlotConfig>? doseSlots,
    bool clearDoseSlots = false,
    List<SchedulePhase>? phases,
    bool clearPhases = false,
    double? stockOnHand,
    bool clearStock = false,
    double? stockLowThreshold,
    String? prescribedBy,
    String? conditionTag,
    AlertPolicy? alertPolicy,
    int? sortOrder,
    int? updatedAtMs,
    int? deletedAtMs,
    bool clearDeletedAt = false,
  }) {
    return Medicine(
      id: id,
      name: name ?? this.name,
      dosageLabel: dosageLabel ?? this.dosageLabel,
      unitType: unitType ?? this.unitType,
      mealTiming: mealTiming ?? this.mealTiming,
      mealTimingCustom: mealTimingCustom ?? this.mealTimingCustom,
      notes: notes ?? this.notes,
      pillShape: pillShape ?? this.pillShape,
      colorHex: colorHex ?? this.colorHex,
      photoRelPath: clearPhoto ? null : (photoRelPath ?? this.photoRelPath),
      recurrenceType: recurrenceType ?? this.recurrenceType,
      intervalDays: intervalDays ?? this.intervalDays,
      weekdaysMask: weekdaysMask ?? this.weekdaysMask,
      cycleOnDays: clearCycle ? null : (cycleOnDays ?? this.cycleOnDays),
      cycleOffDays: clearCycle ? null : (cycleOffDays ?? this.cycleOffDays),
      monthlyDays:
          clearMonthlyDays ? null : (monthlyDays ?? this.monthlyDays),
      clampMonthEnd: clampMonthEnd ?? this.clampMonthEnd,
      anchorDate: anchorDate ?? this.anchorDate,
      startDate: startDate ?? this.startDate,
      endDate: clearEndDate ? null : (endDate ?? this.endDate),
      endMode: endMode ?? this.endMode,
      durationDays:
          clearDurationDays ? null : (durationDays ?? this.durationDays),
      totalQuantity:
          clearTotalQuantity ? null : (totalQuantity ?? this.totalQuantity),
      unitsPerDose: unitsPerDose ?? this.unitsPerDose,
      isPaused: isPaused ?? this.isPaused,
      pausedFrom: clearPausedFrom ? null : (pausedFrom ?? this.pausedFrom),
      doseTimes: doseTimes ?? this.doseTimes,
      doseSlots: clearDoseSlots ? null : (doseSlots ?? this.doseSlots),
      phases: clearPhases ? null : (phases ?? this.phases),
      stockOnHand: clearStock ? null : (stockOnHand ?? this.stockOnHand),
      stockLowThreshold:
          clearStock ? null : (stockLowThreshold ?? this.stockLowThreshold),
      prescribedBy: prescribedBy ?? this.prescribedBy,
      conditionTag: conditionTag ?? this.conditionTag,
      alertPolicy: alertPolicy ?? this.alertPolicy,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      deletedAtMs: clearDeletedAt ? null : (deletedAtMs ?? this.deletedAtMs),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'dosageLabel': dosageLabel,
        'unitType': effectiveUnitType.name,
        'mealTiming': mealTiming.name,
        'mealTimingCustom': mealTimingCustom,
        'notes': notes,
        'pillShape': pillShape.name,
        'colorHex': colorHex,
        'photoRelPath': photoRelPath,
        'recurrenceType': recurrenceType.name,
        'intervalDays': intervalDays,
        'weekdaysMask': weekdaysMask,
        'cycleOnDays': cycleOnDays,
        'cycleOffDays': cycleOffDays,
        'monthlyDays': monthlyDays,
        'clampMonthEnd': clampMonthEnd,
        'anchorDate': anchorDate.iso,
        'startDate': startDate.iso,
        'endDate': endDate?.iso,
        'endMode': effectiveEndMode.name,
        'durationDays': durationDays,
        'totalQuantity': totalQuantity,
        'unitsPerDose': unitsPerDose,
        'isPaused': isPaused,
        'pausedFrom': pausedFrom?.iso,
        'doseTimes': doseTimes.map((t) => t.iso).toList(),
        'doseSlots': doseSlots?.map((s) => s.toJson()).toList(),
        'phases': phases?.map((p) => p.toJson()).toList(),
        'stockOnHand': stockOnHand,
        'stockLowThreshold': stockLowThreshold,
        'prescribedBy': prescribedBy,
        'conditionTag': conditionTag,
        'alertPolicy': alertPolicy.toJson(),
        'sortOrder': sortOrder,
        'createdAtMs': createdAtMs,
        'updatedAtMs': updatedAtMs,
        'deletedAtMs': deletedAtMs,
      };

  factory Medicine.fromJson(Map<String, Object?> json) {
    final rawId = json['id'];
    final rawName = json['name'];
    if (rawId is! String || rawId.trim().isEmpty) {
      throw const FormatException('Invalid medicine id.');
    }
    if (rawName is! String || rawName.trim().isEmpty) {
      throw const FormatException('Invalid medicine name.');
    }
    final rawAnchor = json['anchorDate'];
    if (rawAnchor is! String || rawAnchor.trim().isEmpty) {
      throw const FormatException('Invalid medicine anchorDate.');
    }

    final pillShape = PillShape.fromStorage(json['pillShape']?.toString());
    final rawTimesList = json['doseTimes'];
    final rawTimes = (rawTimesList is List
            ? rawTimesList
                .map((e) => TimeOfDayKey.tryParse(e?.toString()))
                .whereType<TimeOfDayKey>()
                .toList()
            : <TimeOfDayKey>[]);
    final normalizedTimes = InputValidator.normalizeDoseTimes(rawTimes);

    final rawSlotsList = json['doseSlots'];
    final rawSlots = rawSlotsList is List
        ? rawSlotsList
            .whereType<Map<Object?, Object?>>()
            .take(InputValidator.maxDoseTimesPerDay)
            .map((e) => DoseSlotConfig.fromJson(e.cast<String, Object?>()))
            .toList()
        : null;
    final parsedSlots = (rawSlots != null && rawSlots.isNotEmpty)
        ? DoseSlotConfig.normalize(rawSlots)
        : null;

    final rawPhasesList = json['phases'];
    final rawPhases = rawPhasesList is List
        ? rawPhasesList
            .whereType<Map<Object?, Object?>>()
            .take(12)
            .map((e) => SchedulePhase.fromJson(e.cast<String, Object?>()))
            .toList()
        : null;
    final parsedPhases =
        (rawPhases != null && rawPhases.isNotEmpty) ? rawPhases : null;

    final rawMonthlyList = json['monthlyDays'];
    final rawMonthly = rawMonthlyList is List
        ? (rawMonthlyList
            .map((e) => _int(e, 0))
            .where((d) => d >= 1 && d <= 31)
            .toSet()
            .toList()
          ..sort())
        : null;

    final rawAlert = json['alertPolicy'];
    final alert = rawAlert is Map<String, Object?>
        ? AlertPolicy.fromJson(rawAlert)
        : (rawAlert is Map
            ? AlertPolicy.fromJson(rawAlert.cast<String, Object?>())
            : const AlertPolicy());
    final anchor = DateKey.parse(rawAnchor);
    final start = DateKey.tryParse(json['startDate']?.toString()) ?? anchor;
    var parsedEndDate = DateKey.tryParse(json['endDate']?.toString());
    if (parsedEndDate != null && parsedEndDate.isBefore(start)) {
      parsedEndDate = start;
    }
    final parsedDuration = _intOrNull(json['durationDays']);
    final validDuration = (parsedDuration != null && parsedDuration >= 1)
        ? parsedDuration.clamp(1, 3650)
        : null;
    final parsedTotal = _doubleOrNull(json['totalQuantity']);
    final validTotal =
        (parsedTotal != null && parsedTotal > 0 && parsedTotal <= 100000)
            ? parsedTotal
            : null;
    final parsedUnits = _doubleOrNull(json['unitsPerDose']) ?? 1.0;
    final safeUnits = (parsedUnits > 0 && parsedUnits <= 10000)
        ? parsedUnits
        : 1.0;
    final parsedMode = CourseEndMode.fromStorage(
      json['endMode']?.toString(),
      hasEndDate: parsedEndDate != null,
    );
    final parsedStock = _doubleOrNull(json['stockOnHand']);
    final parsedThreshold = _doubleOrNull(json['stockLowThreshold']);
    final parsedCycleOn = _intOrNull(json['cycleOnDays']);
    final parsedCycleOff = _intOrNull(json['cycleOffDays']);
    final rawPhoto = json['photoRelPath'];

    return Medicine(
      id: InputValidator.sanitizeText(rawId, maxLength: 64),
      name: InputValidator.sanitizeText(
        rawName,
        maxLength: InputValidator.maxNameLength,
      ),
      dosageLabel: InputValidator.sanitizeText(
        json['dosageLabel']?.toString() ?? '',
        maxLength: InputValidator.maxDosageLength,
      ),
      unitType: UnitType.fromStorage(
        json['unitType']?.toString(),
        fallbackShape: pillShape,
      ),
      mealTiming: MealTiming.fromStorage(json['mealTiming']?.toString()),
      mealTimingCustom: InputValidator.sanitizeText(
        json['mealTimingCustom']?.toString() ?? '',
        maxLength: InputValidator.maxMealCustomLength,
      ),
      notes: InputValidator.sanitizeText(
        json['notes']?.toString() ?? '',
        maxLength: InputValidator.maxNotesLength,
        allowNewlines: true,
      ),
      pillShape: pillShape,
      colorHex: _int(json['colorHex'], 0xFF1F3F6B),
      photoRelPath: rawPhoto is String ? rawPhoto : null,
      recurrenceType:
          RecurrenceType.fromStorage(json['recurrenceType']?.toString()),
      intervalDays: _int(json['intervalDays'], 2).clamp(
          InputValidator.minIntervalDays, InputValidator.maxIntervalDays),
      weekdaysMask: _int(json['weekdaysMask'], 0) & 0x7F,
      cycleOnDays: (parsedCycleOn != null && parsedCycleOn >= 1)
          ? parsedCycleOn.clamp(1, 365)
          : null,
      cycleOffDays: (parsedCycleOff != null && parsedCycleOff >= 1)
          ? parsedCycleOff.clamp(1, 365)
          : null,
      monthlyDays:
          (rawMonthly != null && rawMonthly.isNotEmpty) ? rawMonthly : null,
      clampMonthEnd: _bool(json['clampMonthEnd'], true),
      anchorDate: anchor,
      startDate: start,
      endDate: parsedEndDate,
      endMode: parsedMode,
      durationDays: validDuration,
      totalQuantity: validTotal,
      unitsPerDose: safeUnits,
      isPaused: _bool(json['isPaused'], false),
      pausedFrom: DateKey.tryParse(json['pausedFrom']?.toString()),
      doseTimes: parsedSlots != null
          ? parsedSlots.map((s) => s.time).toList()
          : (normalizedTimes.isEmpty
              ? <TimeOfDayKey>[TimeOfDayKey(9, 0)]
              : normalizedTimes),
      doseSlots: parsedSlots,
      phases: parsedPhases,
      stockOnHand: (parsedStock != null && parsedStock >= 0 && parsedStock <= 100000)
          ? parsedStock
          : null,
      stockLowThreshold: (parsedThreshold != null &&
              parsedThreshold >= 0 &&
              parsedThreshold <= 100000)
          ? parsedThreshold
          : null,
      prescribedBy: InputValidator.sanitizeText(
        json['prescribedBy']?.toString() ?? '',
        maxLength: InputValidator.maxNameLength,
      ),
      conditionTag: InputValidator.sanitizeText(
        json['conditionTag']?.toString() ?? '',
        maxLength: InputValidator.maxDosageLength,
      ),
      alertPolicy: alert,
      sortOrder: _int(json['sortOrder'], 0),
      createdAtMs: _int(json['createdAtMs'], 0),
      updatedAtMs: _int(json['updatedAtMs'], 0),
      deletedAtMs:
          json['deletedAtMs'] == null ? null : _int(json['deletedAtMs'], 0),
    );
  }
}

bool _bool(Object? v, bool fallback) {
  if (v is bool) return v;
  if (v is int) return v != 0;
  return fallback;
}

int _int(Object? v, int fallback) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? fallback;
  return fallback;
}

int? _intOrNull(Object? v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v);
  return null;
}

double? _doubleOrNull(Object? v) {
  if (v == null) return null;
  if (v is double) return v.isFinite ? v : null;
  if (v is num) return v.toDouble();
  if (v is String) {
    final parsed = double.tryParse(v);
    return (parsed != null && parsed.isFinite) ? parsed : null;
  }
  return null;
}
