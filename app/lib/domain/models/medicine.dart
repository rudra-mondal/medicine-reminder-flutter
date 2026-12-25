import '../../core/security/input_validator.dart';
import '../../core/time/date_key.dart';
import '../../core/time/time_of_day_key.dart';
import '../../l10n/app_strings.dart';

enum RecurrenceType {
  daily,
  everyNDays,
  specificWeekdays;

  static RecurrenceType fromStorage(String? value) {
    return switch (value) {
      'daily' => RecurrenceType.daily,
      'specificWeekdays' => RecurrenceType.specificWeekdays,
      _ => RecurrenceType.everyNDays,
    };
  }
}

/// How a medicine course terminates: ongoing, fixed calendar date, or total unit supply.
enum CourseEndMode {
  never,
  date,
  quantity;

  static CourseEndMode fromStorage(String? value, {required bool hasEndDate}) {
    return switch (value) {
      'date' => CourseEndMode.date,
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

  static PillShape fromStorage(String? value) {
    return PillShape.values.firstWhere(
      (e) => e.name == value,
      orElse: () => PillShape.capsule,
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
        nagIntervalMinutes: (_int(json['nagIntervalMinutes'], 15))
            .clamp(InputValidator.minNagIntervalMinutes, InputValidator.maxNagIntervalMinutes),
        nagMaxRepeats: (_int(json['nagMaxRepeats'], 6))
            .clamp(InputValidator.minNagRepeats, InputValidator.maxNagRepeats),
        snoozeMinutes: (_int(json['snoozeMinutes'], 15))
            .clamp(InputValidator.minSnoozeMinutes, InputValidator.maxSnoozeMinutes),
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

/// Immutable medicine schedule definition.
class Medicine {
  const Medicine({
    required this.id,
    required this.name,
    this.dosageLabel = '',
    this.mealTiming = MealTiming.afterBreakfast,
    this.mealTimingCustom = '',
    this.notes = '',
    this.pillShape = PillShape.capsule,
    this.colorHex = 0xFF0D7C72,
    this.photoRelPath,
    required this.recurrenceType,
    this.intervalDays = 2,
    this.weekdaysMask = 0,
    required this.anchorDate,
    required this.startDate,
    this.endDate,
    this.endMode,
    this.totalQuantity,
    this.unitsPerDose = 1.0,
    this.isPaused = false,
    this.pausedFrom,
    required this.doseTimes,
    this.alertPolicy = const AlertPolicy(),
    this.sortOrder = 0,
    required this.createdAtMs,
    required this.updatedAtMs,
    this.deletedAtMs,
  });

  final String id;
  final String name;
  final String dosageLabel;
  final MealTiming mealTiming;
  final String mealTimingCustom;
  final String notes;
  final PillShape pillShape;
  final int colorHex;
  final String? photoRelPath;
  final RecurrenceType recurrenceType;
  final int intervalDays;
  final int weekdaysMask;
  final DateKey anchorDate;
  final DateKey startDate;
  final DateKey? endDate;
  final CourseEndMode? endMode;
  final double? totalQuantity;
  final double unitsPerDose;
  final bool isPaused;
  final DateKey? pausedFrom;
  final List<TimeOfDayKey> doseTimes;
  final AlertPolicy alertPolicy;
  final int sortOrder;
  final int createdAtMs;
  final int updatedAtMs;
  final int? deletedAtMs;

  /// Resolved course end mode (backward-compatible with medicines created before schema v2).
  CourseEndMode get effectiveEndMode {
    if (endMode != null) return endMode!;
    if (totalQuantity != null && totalQuantity! > 0) return CourseEndMode.quantity;
    if (endDate != null) return CourseEndMode.date;
    return CourseEndMode.never;
  }

  bool get isQuantityCourse =>
      effectiveEndMode == CourseEndMode.quantity &&
      totalQuantity != null &&
      totalQuantity! > 0;

  bool get isDeleted => deletedAtMs != null;

  /// Number of rest/skip days between scheduled take days (`intervalDays - 1`).
  /// e.g. `intervalDays == 2` (every other day) => `gapDays == 1` ("1 দিন পর পর").
  int get gapDays => intervalDays <= 1 ? 0 : intervalDays - 1;

  String get displayMealTiming {
    if (mealTiming == MealTiming.custom && mealTimingCustom.isNotEmpty) {
      return mealTimingCustom;
    }
    return mealTiming.label;
  }

  /// Friendly human badge describing the schedule cadence.
  String get cadenceLabel {
    return switch (recurrenceType) {
      RecurrenceType.daily => 'Every day',
      RecurrenceType.everyNDays when intervalDays == 1 => 'Every day',
      RecurrenceType.everyNDays when intervalDays == 2 => 'Every other day',
      RecurrenceType.everyNDays => 'Every $intervalDays days',
      RecurrenceType.specificWeekdays => WeekdayMask.describe(weekdaysMask),
    };
  }

  Medicine copyWith({
    String? name,
    String? dosageLabel,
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
    DateKey? anchorDate,
    DateKey? startDate,
    DateKey? endDate,
    bool clearEndDate = false,
    CourseEndMode? endMode,
    double? totalQuantity,
    bool clearTotalQuantity = false,
    double? unitsPerDose,
    bool? isPaused,
    DateKey? pausedFrom,
    bool clearPausedFrom = false,
    List<TimeOfDayKey>? doseTimes,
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
      mealTiming: mealTiming ?? this.mealTiming,
      mealTimingCustom: mealTimingCustom ?? this.mealTimingCustom,
      notes: notes ?? this.notes,
      pillShape: pillShape ?? this.pillShape,
      colorHex: colorHex ?? this.colorHex,
      photoRelPath: clearPhoto ? null : (photoRelPath ?? this.photoRelPath),
      recurrenceType: recurrenceType ?? this.recurrenceType,
      intervalDays: intervalDays ?? this.intervalDays,
      weekdaysMask: weekdaysMask ?? this.weekdaysMask,
      anchorDate: anchorDate ?? this.anchorDate,
      startDate: startDate ?? this.startDate,
      endDate: clearEndDate ? null : (endDate ?? this.endDate),
      endMode: endMode ?? this.endMode,
      totalQuantity:
          clearTotalQuantity ? null : (totalQuantity ?? this.totalQuantity),
      unitsPerDose: unitsPerDose ?? this.unitsPerDose,
      isPaused: isPaused ?? this.isPaused,
      pausedFrom: clearPausedFrom ? null : (pausedFrom ?? this.pausedFrom),
      doseTimes: doseTimes ?? this.doseTimes,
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
        'mealTiming': mealTiming.name,
        'mealTimingCustom': mealTimingCustom,
        'notes': notes,
        'pillShape': pillShape.name,
        'colorHex': colorHex,
        'photoRelPath': photoRelPath,
        'recurrenceType': recurrenceType.name,
        'intervalDays': intervalDays,
        'weekdaysMask': weekdaysMask,
        'anchorDate': anchorDate.iso,
        'startDate': startDate.iso,
        'endDate': endDate?.iso,
        'endMode': effectiveEndMode.name,
        'totalQuantity': totalQuantity,
        'unitsPerDose': unitsPerDose,
        'isPaused': isPaused,
        'pausedFrom': pausedFrom?.iso,
        'doseTimes': doseTimes.map((t) => t.iso).toList(),
        'alertPolicy': alertPolicy.toJson(),
        'sortOrder': sortOrder,
        'createdAtMs': createdAtMs,
        'updatedAtMs': updatedAtMs,
        'deletedAtMs': deletedAtMs,
      };

  factory Medicine.fromJson(Map<String, Object?> json) {
    final rawTimes = (json['doseTimes'] as List<Object?>?)
            ?.map((e) => TimeOfDayKey.tryParse(e?.toString()))
            .whereType<TimeOfDayKey>()
            .toList() ??
        <TimeOfDayKey>[];
    final normalizedTimes = InputValidator.normalizeDoseTimes(rawTimes);
    final rawAlert = json['alertPolicy'];
    final alert = rawAlert is Map<String, Object?>
        ? AlertPolicy.fromJson(rawAlert)
        : (rawAlert is Map
            ? AlertPolicy.fromJson(rawAlert.cast<String, Object?>())
            : const AlertPolicy());
    final anchor = DateKey.parse(json['anchorDate'].toString());
    final start = DateKey.tryParse(json['startDate']?.toString()) ?? anchor;
    final parsedEndDate = DateKey.tryParse(json['endDate']?.toString());
    final parsedTotal = _doubleOrNull(json['totalQuantity']);
    final validTotal =
        (parsedTotal != null && parsedTotal > 0) ? parsedTotal : null;
    final parsedUnits = _doubleOrNull(json['unitsPerDose']) ?? 1.0;
    final safeUnits = parsedUnits > 0 ? parsedUnits : 1.0;
    final parsedMode = CourseEndMode.fromStorage(
      json['endMode']?.toString(),
      hasEndDate: parsedEndDate != null,
    );
    return Medicine(
      id: json['id'].toString(),
      name: json['name'].toString(),
      dosageLabel: json['dosageLabel']?.toString() ?? '',
      mealTiming: MealTiming.fromStorage(json['mealTiming']?.toString()),
      mealTimingCustom: json['mealTimingCustom']?.toString() ?? '',
      notes: json['notes']?.toString() ?? '',
      pillShape: PillShape.fromStorage(json['pillShape']?.toString()),
      colorHex: _int(json['colorHex'], 0xFF0D7C72),
      photoRelPath: json['photoRelPath'] as String?,
      recurrenceType:
          RecurrenceType.fromStorage(json['recurrenceType']?.toString()),
      intervalDays: _int(json['intervalDays'], 2)
          .clamp(InputValidator.minIntervalDays, InputValidator.maxIntervalDays),
      weekdaysMask: _int(json['weekdaysMask'], 0) & 0x7F,
      anchorDate: anchor,
      startDate: start,
      endDate: parsedEndDate,
      endMode: parsedMode,
      totalQuantity: validTotal,
      unitsPerDose: safeUnits,
      isPaused: _bool(json['isPaused'], false),
      pausedFrom: DateKey.tryParse(json['pausedFrom']?.toString()),
      doseTimes: normalizedTimes.isEmpty
          ? <TimeOfDayKey>[TimeOfDayKey(8, 0)]
          : normalizedTimes,
      alertPolicy: alert,
      sortOrder: _int(json['sortOrder'], 0),
      createdAtMs: _int(json['createdAtMs'], 0),
      updatedAtMs: _int(json['updatedAtMs'], 0),
      deletedAtMs: json['deletedAtMs'] == null ? null : _int(json['deletedAtMs'], 0),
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
