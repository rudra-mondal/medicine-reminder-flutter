import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_colors.dart';
import '../../core/time/date_formatters.dart';
import '../../core/time/date_key.dart';
import '../../core/time/time_of_day_key.dart';
import '../../domain/models/day_override.dart';
import '../../domain/models/dose_log.dart';
import '../../domain/models/dose_slot.dart';
import '../../domain/models/medicine.dart';
import '../../state/app_controller.dart';
import '../common/pill_badge.dart';

/// Interactive day sheet allowing retroactive logging, Undo, and one-day overrides.
Future<void> showDayDetailSheet(
  BuildContext context, {
  required AppController controller,
  required DateKey date,
  String? filterMedicineId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _DayDetailSheetBody(
      controller: controller,
      date: date,
      filterMedicineId: filterMedicineId,
    ),
  );
}

class _DayDetailSheetBody extends StatelessWidget {
  const _DayDetailSheetBody({
    required this.controller,
    required this.date,
    this.filterMedicineId,
  });

  final AppController controller;
  final DateKey date;
  final String? filterMedicineId;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final summary = controller.summaryForDate(
          date,
          filterMedicineId: filterMedicineId,
        );
        final isFuture = date.isAfter(controller.today);
        final dayOverrides = controller.overrides
            .where((o) =>
                o.overrideDate == date &&
                (filterMedicineId == null || o.medicineId == filterMedicineId))
            .toList();

        final p = AppColors.of(context);
        final l10n = controller.l10n;
        final isToday = date == controller.today;
        final showRelativeLabel = controller.today.daysUntil(date).abs() <= 1;
        final statusBadge = switch (summary.status) {
          DayStatus.allTaken => (p.emeraldSoft, p.emeraldDark, l10n.heroAllDoneTitle),
          DayStatus.restDay => (
              p.slateSoft,
              p.slate,
              isToday ? l10n.heroRestTitle : l10n.legendRest,
            ),
          DayStatus.paused => (p.slateSoft, p.slate, l10n.heroPausedTitle),
          DayStatus.missed => (p.redSoft, p.red, l10n.missed),
          DayStatus.overdue => (p.amberSoft, p.amber, l10n.dueNow),
          DayStatus.partial => (p.amberSoft, p.amber, l10n.legendPartial),
          DayStatus.skipped => (p.slateSoft, p.slate, l10n.skipped),
          DayStatus.upcomingTake => (p.tealSoft, p.tealDark, l10n.legendTake),
          DayStatus.takeToday => (p.tealSoft, p.tealDark, l10n.heroTakeTodayTitle),
          DayStatus.empty => (p.surfaceMuted, p.inkMuted, '—'),
        };

        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.62,
          minChildSize: 0.4,
          maxChildSize: 0.92,
          builder: (context, scrollCtrl) => ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        if (showRelativeLabel)
                          Text(
                            l10n.relativeLabel(date, controller.today),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: p.tealDark,
                            ),
                          ),
                        Text(
                          l10n.fullDate(date),
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: statusBadge.$1,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      statusBadge.$3,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: statusBadge.$2,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (summary.doses.isEmpty)
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: p.canvas,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: p.border),
                  ),
                  child: Text(
                    summary.status == DayStatus.restDay
                        ? l10n.restDaySheetNote
                        : l10n.noDosesSheetNote,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                )
              else
                for (final dose in summary.doses) ...<Widget>[
                  _CalendarDoseRow(
                    dose: dose,
                    isFuture: isFuture,
                    controller: controller,
                    onMarkTaken: () => controller.logDoseAction(
                      medicine: dose.medicine,
                      date: date,
                      time: dose.time,
                      status: DoseLogStatus.taken,
                      source: DoseActionSource.calendar,
                    ),
                    onSkip: () => controller.logDoseAction(
                      medicine: dose.medicine,
                      date: date,
                      time: dose.time,
                      status: DoseLogStatus.skipped,
                      source: DoseActionSource.calendar,
                    ),
                    onUndo: () => controller.undoDose(
                      medicine: dose.medicine,
                      date: date,
                      time: dose.time,
                    ),
                    onShiftDose: () => _openShiftDialog(context, dose),
                    onSkipJustThisDay: () async {
                      final ok = await showConfirmDialog(
                        context,
                        title: l10n.isBangla
                            ? 'এই দিনটি বাদ দেবেন?'
                            : 'Skip just this day?',
                        message: l10n.isBangla
                            ? '${l10n.shortDateWithDay(date)} তারিখে ${dose.medicine.name} বাদ থাকবে। নিয়মিত নিয়ম আগের মতোই থাকবে।'
                            : '${dose.medicine.name} will be skipped on ${l10n.shortDateWithDay(date)}. Your repeating schedule stays unchanged.',
                        confirmLabel: l10n.skipThisDay,
                        cancelLabel: l10n.cancel,
                      );
                      if (!ok) return;
                      await controller.addSkipDayOverride(
                        medicineId: dose.medicine.id,
                        date: date,
                        time: dose.time,
                        note: l10n.isBangla
                            ? 'শুধু এই তারিখের জন্য বাদ'
                            : 'Skipped just for this date',
                      );
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          SnackBar(
                            duration: const Duration(seconds: 2),
                            content: Text(l10n.toastSkipped(dose.medicine.name)),
                          ),
                        );
                    },
                  ),
                  const SizedBox(height: 10),
                ],
              if (dayOverrides.isNotEmpty) ...<Widget>[
                const SizedBox(height: 14),
                Text(
                  l10n.isBangla
                      ? 'এই দিনের বিশেষ পরিবর্তন'
                      : 'One-Day Changes on This Date',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                for (final ov in dayOverrides)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: p.indigoSoft,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          LucideIcons.arrowLeftRight,
                          color: p.indigo,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _describeOverride(ov),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: p.indigo,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            final ok = await showConfirmDialog(
                              context,
                              title: l10n.isBangla
                                  ? 'এই পরিবর্তনটা সরাবেন?'
                                  : 'Remove one-day change?',
                              message: l10n.isBangla
                                  ? 'এটি সরালে এই দিনের স্বাভাবিক নিয়ম ফিরে আসবে।'
                                  : 'This restores the normal repeating schedule for this date.',
                              confirmLabel: l10n.isBangla ? 'সরান' : 'Remove',
                              cancelLabel: l10n.cancel,
                              destructive: true,
                            );
                            if (ok) await controller.removeOverride(ov.id);
                          },
                          child: Text(l10n.isBangla ? 'সরান' : 'Remove'),
                        ),
                      ],
                    ),
                  ),
              ],
              if (controller.activeMedicines.isNotEmpty) ...<Widget>[
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: () => _openAddExtraDose(context),
                  icon: const Icon(LucideIcons.circlePlus),
                  label: Text(l10n.addExtraDose),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  String _describeOverride(DayOverride ov) {
    final l10n = controller.l10n;
    final bn = l10n.isBangla;
    final med = controller.allMedicines
            .where((m) => m.id == ov.medicineId)
            .firstOrNull;
    final medName = med?.name ?? l10n.defaultMedName;
    final unitSuffix = ov.unitsAmount != null && med != null
        ? ' • ${formatUnitAmount(ov.unitsAmount!)} ${l10n.unitLabel(med.effectiveUnitType)}'
        : (ov.unitsAmount != null ? ' • ${formatUnitAmount(ov.unitsAmount!)}' : '');
    return switch (ov.overrideType) {
      DayOverrideType.skipDay => ov.timeKey == null
          ? (bn ? '$medName সারাদিন বাদ' : '$medName skipped all day')
          : (bn
              ? '$medName (${ov.timeKey!.format12h()}) বাদ'
              : '$medName (${ov.timeKey!.format12h()}) skipped'),
      DayOverrideType.extraDose => bn
          ? 'বাড়তি ওষুধ: $medName (${ov.timeKey?.format12h() ?? ''}$unitSuffix)'
          : 'Extra dose: $medName at ${ov.timeKey?.format12h() ?? ''}$unitSuffix',
      DayOverrideType.shiftOut => bn
          ? '${ov.linkedDate != null ? '${l10n.shortDateWithDay(ov.linkedDate!)} এ ' : ''}$medName সরানো হয়েছে'
          : 'Moved $medName out to ${ov.linkedDate != null ? l10n.shortDateWithDay(ov.linkedDate!) : 'another day'}',
      DayOverrideType.shiftIn => bn
          ? '${ov.linkedDate != null ? '${l10n.shortDateWithDay(ov.linkedDate!)} থেকে ' : ''}$medName এখানে আনা হয়েছে'
          : 'Moved $medName here from ${ov.linkedDate != null ? l10n.shortDateWithDay(ov.linkedDate!) : 'another day'}',
    };
  }

  Future<void> _openAddExtraDose(BuildContext context) async {
    final meds = controller.activeMedicines;
    Medicine selectedMed = filterMedicineId != null
        ? meds.firstWhere(
            (m) => m.id == filterMedicineId,
            orElse: () => meds.first,
          )
        : meds.first;
    var selectedTime = selectedMed.effectiveSlots.first.time;
    var selectedUnits = selectedMed.unitsPerDose;
    const step = 0.5;

    final l10n = controller.l10n;
    final bn = l10n.isBangla;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final currentStep = (selectedUnits * 2).round() % 2 == 1 ? 0.5 : step;
          return AlertDialog(
            backgroundColor: AppColors.of(ctx).surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            title: Text(bn ? 'একবারের বাড়তি ওষুধ' : 'Add one-time dose'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  bn
                      ? 'শুধু ${l10n.shortDateWithDay(date)} এর জন্য। আপনার নিয়মিত নিয়ম আগের মতোই থাকবে।'
                      : 'Only for ${l10n.shortDateWithDay(date)}. Your repeating schedule stays unchanged.',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<Medicine>(
                  initialValue: selectedMed,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: bn ? 'ওষুধ' : 'Medicine',
                  ),
                  items: meds
                      .map((m) => DropdownMenuItem<Medicine>(
                            value: m,
                            child: Text(
                              m.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setState(() {
                        selectedMed = v;
                        selectedTime = v.effectiveSlots.first.time;
                        selectedUnits = v.unitsPerDose;
                      });
                    }
                  },
                ),
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        bn ? 'পরিমাণ' : 'Amount',
                        style: Theme.of(ctx).textTheme.titleSmall,
                      ),
                    ),
                    IconButton.outlined(
                      onPressed: selectedUnits > 0.5
                          ? () => setState(() {
                                selectedUnits =
                                    ((selectedUnits - currentStep) * 1000).round() /
                                        1000.0;
                                if (selectedUnits < 0.5) selectedUnits = 0.5;
                              })
                          : null,
                      icon: const Icon(LucideIcons.minus),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        formatUnitAmount(selectedUnits),
                        style: Theme.of(ctx).textTheme.titleMedium,
                      ),
                    ),
                    IconButton.outlined(
                      onPressed: selectedUnits < 100
                          ? () => setState(() {
                                selectedUnits =
                                    ((selectedUnits + currentStep) * 1000).round() /
                                        1000.0;
                              })
                          : null,
                      icon: const Icon(LucideIcons.plus),
                    ),
                  ],
                ),
                if (selectedMed.isQuantityCourse) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    bn
                        ? 'এটি যোগ করলে মোট হিসাব থেকে কমে শেষের তারিখ এগিয়ে আসবে।'
                        : 'This counts against the total supply and pulls the end date earlier.',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.of(ctx).tealDark,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showTimePicker(
                      context: ctx,
                      initialTime: TimeOfDay(
                        hour: selectedTime.hour,
                        minute: selectedTime.minute,
                      ),
                    );
                    if (picked != null && ctx.mounted) {
                      setState(
                        () => selectedTime = TimeOfDayKey(picked.hour, picked.minute),
                      );
                    }
                  },
                  icon: const Icon(LucideIcons.clock),
                  label: Text(
                    bn
                        ? 'সময়: ${selectedTime.format12h()}'
                        : 'Time: ${selectedTime.format12h()}',
                  ),
                ),
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(l10n.addBtn),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed == true) {
      await controller.addExtraDoseOverride(
        medicineId: selectedMed.id,
        date: date,
        time: selectedTime,
        unitsAmount: selectedUnits,
      );
    }
  }

  Future<void> _openShiftDialog(
    BuildContext context,
    ScheduledDoseInstance dose,
  ) async {
    final l10n = controller.l10n;
    final targetDate = await showDatePicker(
      context: context,
      initialDate: date.addDays(1).toLocalDateTime(),
      firstDate: controller.today.addDays(-30).toLocalDateTime(),
      lastDate: controller.today.addDays(365).toLocalDateTime(),
      helpText: l10n.isBangla
          ? 'কোন তারিখে নিতে চান?'
          : 'Move this single dose to:',
    );
    if (targetDate == null) return;
    final toKey = DateKey.fromDateTime(targetDate);
    if (toKey == date) return;

    await controller.shiftSingleDose(
      medicineId: dose.medicine.id,
      fromDate: date,
      fromTime: dose.time,
      toDate: toKey,
      toTime: dose.time,
      unitsAmount: dose.effectiveUnits,
      note: l10n.isBangla
          ? '${l10n.shortDateWithDay(date)} থেকে সরানো হয়েছে'
          : 'Shifted from ${date.iso}',
    );
  }
}

class _CalendarDoseRow extends StatelessWidget {
  const _CalendarDoseRow({
    required this.dose,
    required this.isFuture,
    required this.controller,
    required this.onMarkTaken,
    required this.onSkip,
    required this.onUndo,
    required this.onShiftDose,
    required this.onSkipJustThisDay,
  });

  final ScheduledDoseInstance dose;
  final bool isFuture;
  final AppController controller;
  final VoidCallback onMarkTaken;
  final VoidCallback onSkip;
  final VoidCallback onUndo;
  final VoidCallback onShiftDose;
  final VoidCallback onSkipJustThisDay;

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final l10n = controller.l10n;
    final statusLabel = switch (dose.state) {
      DoseState.taken => dose.log != null
          ? l10n.takenAt(DateFormatters.timeFromMs(dose.log!.actionAtMs))
          : l10n.takenShort,
      DoseState.skipped => l10n.skipped,
      DoseState.missed => l10n.missed,
      DoseState.overdue => l10n.dueNow,
      DoseState.snoozed => l10n.snoozed,
      DoseState.due => l10n.timeNow,
      DoseState.upcoming => l10n.scheduled,
    };

    final (chipBg, chipFg) = switch (dose.state) {
      DoseState.taken => (p.emeraldSoft, p.emeraldDark),
      DoseState.missed => (p.redSoft, p.red),
      DoseState.overdue || DoseState.snoozed => (p.amberSoft, p.amber),
      DoseState.skipped => (p.slateSoft, p.slate),
      _ => (p.tealSoft, p.tealDark),
    };

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              PillBadge(
                shape: dose.medicine.pillShape,
                colorHex: dose.medicine.colorHex,
                photoRelPath: dose.medicine.photoRelPath,
                photoStore: controller.photoStore,
                size: 42,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      dose.medicine.name,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    Text(
                      '${l10n.belaLabel(dose.effectiveBela)}'
                      '${dose.reminderEnabled ? ' (${dose.time.format12h()})' : ''} • '
                      '${formatUnitAmount(dose.effectiveUnits)} ${l10n.unitLabel(dose.medicine.effectiveUnitType)} • '
                      '${dose.medicine.pillShape.isOral ? l10n.mealLabel(dose.effectiveMealTiming, custom: dose.effectiveMealTimingCustom, bela: dose.effectiveBela) : (dose.instruction.isNotEmpty ? dose.instruction : l10n.pillShapeLabel(dose.medicine.pillShape))}'
                      '${dose.phaseIndex != null && dose.phaseCount != null ? ' • ${l10n.isBangla ? 'ধাপ ${dose.phaseIndex! + 1}/${dose.phaseCount}' : 'Step ${dose.phaseIndex! + 1}/${dose.phaseCount}'}' : ''}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: chipBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: chipFg,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              if (!isFuture && !dose.isTaken)
                FilledButton.icon(
                  onPressed: onMarkTaken,
                  style: FilledButton.styleFrom(
                    backgroundColor:
                        isDark ? const Color(0xFF047857) : AppColors.emeraldDark,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  icon: const Icon(LucideIcons.check, size: 17),
                  label: Text(l10n.markTaken),
                ),
              if (!isFuture && dose.isTaken)
                OutlinedButton.icon(
                  onPressed: onUndo,
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                  icon: const Icon(LucideIcons.x, size: 16),
                  label: Text(l10n.notTaken),
                ),
              if (!isFuture && dose.isSkipped)
                OutlinedButton.icon(
                  onPressed: onUndo,
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                  icon: const Icon(LucideIcons.undo2, size: 16),
                  label: Text(l10n.undo),
                ),
              if (!isFuture && !dose.isSkipped && !dose.isTaken)
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 140, maxWidth: 220),
                  child: HoldToSkipButton(
                    label: l10n.holdToSkip,
                    shortTapHint: l10n.holdToSkipHint,
                    onCompleted: onSkip,
                  ),
                ),
              OutlinedButton.icon(
                onPressed: onShiftDose,
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                icon: const Icon(LucideIcons.arrowRightLeft, size: 16),
                label: Text(l10n.moveDay),
              ),
              if (isFuture)
                OutlinedButton(
                  onPressed: onSkipJustThisDay,
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                  child: Text(l10n.skipThisDay),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
