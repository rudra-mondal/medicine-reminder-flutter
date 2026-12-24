import '../../core/ids/id_generator.dart';
import '../../core/theme/app_colors.dart';
import '../../core/time/date_key.dart';
import '../../core/time/time_of_day_key.dart';
import '../../domain/models/medicine.dart';

/// Quick-start templates shown on the empty state (zero pre-seeded junk data).
abstract final class MedicineTemplates {
  static Medicine everyOtherDayDraft({
    required DateKey today,
    required int nowMs,
    int defaultSnoozeMinutes = 15,
    int defaultNagIntervalMinutes = 15,
    int defaultNagMaxRepeats = 6,
  }) {
    return Medicine(
      id: IdGenerator.uuidV4(),
      name: '',
      dosageLabel: '1 tablet',
      mealTiming: MealTiming.afterBreakfast,
      pillShape: PillShape.capsule,
      colorHex: AppColors.medicinePalette.first,
      recurrenceType: RecurrenceType.everyNDays,
      intervalDays: 2,
      anchorDate: today,
      startDate: today,
      doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
      alertPolicy: AlertPolicy(
        notifyStandard: true,
        notifyFullScreen: true,
        notifyPersistent: true,
        notifyAutoNag: true,
        snoozeMinutes: defaultSnoozeMinutes,
        nagIntervalMinutes: defaultNagIntervalMinutes,
        nagMaxRepeats: defaultNagMaxRepeats,
      ),
      createdAtMs: nowMs,
      updatedAtMs: nowMs,
    );
  }
}
