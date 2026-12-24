/// Per-medicine adherence breakdown metrics.
class MedicineAdherenceStats {
  const MedicineAdherenceStats({
    required this.medicineId,
    required this.medicineName,
    required this.colorHex,
    required this.takenCount,
    required this.missedCount,
    required this.skippedCount,
    required this.pendingCount,
    required this.currentStreak,
    required this.bestStreak,
  });

  final String medicineId;
  final String medicineName;
  final int colorHex;
  final int takenCount;
  final int missedCount;
  final int skippedCount;
  final int pendingCount;
  final int currentStreak;
  final int bestStreak;

  /// Denominator excludes `skipped` and future `pending` doses for honest stats.
  int get denominator => takenCount + missedCount;

  /// `null` when there are zero eligible doses (never NaN).
  double? get adherenceRate =>
      denominator == 0 ? null : takenCount / denominator;

  int? get adherencePercent =>
      adherenceRate == null ? null : (adherenceRate! * 100).round();
}

/// Overall adherence summary for a calendar month or custom date range.
class AdherenceSummary {
  const AdherenceSummary({
    required this.takenCount,
    required this.missedCount,
    required this.skippedCount,
    required this.pendingCount,
    required this.restDayCount,
    required this.currentStreak,
    required this.bestStreak,
    required this.perMedicine,
  });

  final int takenCount;
  final int missedCount;
  final int skippedCount;
  final int pendingCount;
  final int restDayCount;
  final int currentStreak;
  final int bestStreak;
  final List<MedicineAdherenceStats> perMedicine;

  int get denominator => takenCount + missedCount;

  double? get adherenceRate =>
      denominator == 0 ? null : takenCount / denominator;

  int? get adherencePercent =>
      adherenceRate == null ? null : (adherenceRate! * 100).round();
}
