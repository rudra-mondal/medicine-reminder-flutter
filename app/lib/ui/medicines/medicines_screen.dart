import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_colors.dart';
import '../../domain/models/medicine.dart';
import '../../state/app_controller.dart';
import '../common/brand_mark.dart';
import '../common/pill_badge.dart';
import 'medicine_editor_screen.dart';

class MedicinesScreen extends StatefulWidget {
  const MedicinesScreen({
    super.key,
    required this.controller,
    required this.onAddMedicine,
    required this.onAddTemplate,
  });

  final AppController controller;
  final VoidCallback onAddMedicine;
  final VoidCallback onAddTemplate;

  @override
  State<MedicinesScreen> createState() => _MedicinesScreenState();
}

class _MedicinesScreenState extends State<MedicinesScreen> {
  bool _showArchived = false;

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ctrl = widget.controller;
    final l10n = ctrl.l10n;
    final active = ctrl.activeMedicines;
    final archived = ctrl.archivedMedicines;
    final items = _showArchived ? archived : active;

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: widget.onAddMedicine,
        backgroundColor: p.teal,
        foregroundColor: isDark ? BrandColors.navy : Colors.white,
        icon: const Icon(LucideIcons.plus),
        label: Text(l10n.addBtn),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    l10n.navMedicines,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                ),
                if (archived.isNotEmpty)
                  FilterChip(
                    label: Text('${l10n.archived} (${archived.length})'),
                    selected: _showArchived,
                    selectedColor: isDark ? p.border : p.slateSoft,
                    onSelected: (v) => setState(() => _showArchived = v),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              _showArchived ? l10n.archivedHint : l10n.medicinesHint,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 18),
            if (items.isEmpty)
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      _showArchived ? l10n.noArchivedMedicines : l10n.noMedicinesYet,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _showArchived ? l10n.archivedHint : l10n.quickStartDesc,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    if (!_showArchived) ...<Widget>[
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: widget.onAddTemplate,
                        icon: const Icon(LucideIcons.sparkles),
                        label: Text(l10n.addEveryOtherDay),
                      ),
                    ],
                  ],
                ),
              )
            else
              for (final med in items) ...<Widget>[
                _MedicineListCard(
                  medicine: med,
                  controller: ctrl,
                  isArchived: _showArchived,
                  onOpenEditor: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => MedicineEditorScreen(
                          controller: ctrl,
                          initialMedicine: med,
                          isNew: false,
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 12),
              ],
          ],
        ),
      ),
    );
  }
}

class _MedicineListCard extends StatelessWidget {
  const _MedicineListCard({
    required this.medicine,
    required this.controller,
    required this.isArchived,
    required this.onOpenEditor,
  });

  final Medicine medicine;
  final AppController controller;
  final bool isArchived;
  final VoidCallback onOpenEditor;

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    final l10n = controller.l10n;
    final belaSummary = medicine.effectiveSlots
        .map((s) => l10n.belaLabel(s.bela))
        .toSet()
        .join(', ');
    final timesLabel = medicine.effectiveSlots
        .where((s) => s.reminderEnabled)
        .map((s) => s.time.format12h())
        .join(', ');
    final qtyProj = controller.projectionForMedicine(medicine);
    final staticEnd = medicine.effectiveStaticEndDate;
    final phasesEnd = medicine.hasPhases
        ? medicine.startDate.addDays(
            medicine.phases!
                    .fold<int>(0, (sum, ph) => sum + ph.durationDays.clamp(1, 365)) -
                1,
          )
        : null;
    final isCompleted = (qtyProj?.isCompleted ?? false) ||
        (!medicine.isQuantityCourse &&
            staticEnd != null &&
            controller.today.isAfter(staticEnd)) ||
        (phasesEnd != null && controller.today.isAfter(phasesEnd));
    final firstUnits = medicine.effectiveSlots.isNotEmpty
        ? medicine.effectiveSlots.first.units
        : medicine.unitsPerDose;
    final localizedDosage =
        '${formatUnitAmount(firstUnits)} ${l10n.unitLabel(medicine.effectiveUnitType)}';

    return InkWell(
      onTap: () => _showReadOnlyDetails(context),
      borderRadius: BorderRadius.circular(22),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: medicine.isPaused ? p.borderStrong : p.border,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                PillBadge(
                  shape: medicine.pillShape,
                  colorHex: medicine.colorHex,
                  photoRelPath: medicine.photoRelPath,
                  photoStore: controller.photoStore,
                  size: 52,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        medicine.name,
                        style: Theme.of(context).textTheme.titleMedium,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        [
                          localizedDosage,
                          medicine.pillShape.isOral
                              ? l10n.mealLabel(
                                  medicine.mealTiming,
                                  custom: medicine.mealTimingCustom,
                                )
                              : l10n.pillShapeLabel(medicine.pillShape),
                        ].join(' • '),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: <Widget>[
                _InfoTag(
                  label: l10n.cadenceLabel(medicine),
                  bg: p.tealSoft,
                  fg: p.tealDark,
                ),
                _InfoTag(
                  label: timesLabel.isNotEmpty ? '$belaSummary • $timesLabel' : belaSummary,
                  bg: p.surfaceMuted,
                  fg: p.inkSecondary,
                ),
                if (medicine.effectiveEndMode == CourseEndMode.durationDays &&
                    staticEnd != null)
                  _InfoTag(
                    label: l10n.isBangla
                        ? '${medicine.durationDays} দিন • শেষ ${staticEnd.day} ${l10n.monthShort(staticEnd.month)}'
                        : '${medicine.durationDays}d • ends ${staticEnd.day} ${l10n.monthShort(staticEnd.month)}',
                    bg: p.indigoSoft,
                    fg: p.indigo,
                  ),
                if (medicine.hasStockTracker && medicine.isLowStock)
                  _InfoTag(
                    label: l10n.isBangla
                        ? '${l10n.refillSoon} (${formatUnitAmount(medicine.stockOnHand!)} ${l10n.unitLabel(medicine.effectiveUnitType)})'
                        : '${l10n.refillSoon} (${formatUnitAmount(medicine.stockOnHand!)} ${l10n.unitLabel(medicine.effectiveUnitType)})',
                    bg: p.amberSoft,
                    fg: p.amber,
                  ),
                if (medicine.isPaused && !isArchived)
                  _InfoTag(
                    label: l10n.paused,
                    bg: p.amberSoft,
                    fg: p.amber,
                  ),
                if (medicine.alertPolicy.notifyFullScreen)
                  _InfoTag(
                    label: l10n.alarmTag,
                    bg: p.redSoft,
                    fg: p.red,
                  ),
                if (qtyProj != null && !isCompleted)
                  _InfoTag(
                    label: l10n.isBangla
                        ? '${formatUnitAmount(qtyProj.totalUnits)}টির মধ্যে ${formatUnitAmount(qtyProj.remainingUnits)}টি বাকি${qtyProj.projectedEndDate != null ? ' • শেষ ${qtyProj.projectedEndDate!.day} ${l10n.monthShort(qtyProj.projectedEndDate!.month)}' : ''}'
                        : '${formatUnitAmount(qtyProj.remainingUnits)}/${formatUnitAmount(qtyProj.totalUnits)} left${qtyProj.projectedEndDate != null ? ' • ends ${qtyProj.projectedEndDate!.day} ${l10n.monthShort(qtyProj.projectedEndDate!.month)}' : ''}',
                    bg: p.indigoSoft,
                    fg: p.indigo,
                  ),
                if (isCompleted)
                  _InfoTag(
                    label: l10n.courseCompleted,
                    bg: p.emeraldSoft,
                    fg: p.emeraldDark,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 10),
            if (isArchived)
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  TextButton.icon(
                    onPressed: () async {
                      final ok = await showConfirmDialog(
                        context,
                        title: l10n.isBangla ? 'পুরোপুরি মুছে ফেলবেন?' : 'Delete permanently?',
                        message: l10n.isBangla
                            ? '"${medicine.name}" এবং এর সব হিসাব এই ফোন থেকে চিরতরে মুছে যাবে।'
                            : 'This will permanently remove "${medicine.name}" and its history from this phone.',
                        confirmLabel: l10n.isBangla ? 'চিরতরে মুছুন' : 'Delete forever',
                        cancelLabel: l10n.cancel,
                        destructive: true,
                      );
                      if (ok) await controller.hardDeleteMedicine(medicine.id);
                    },
                    icon: const Icon(LucideIcons.trash2, size: 18),
                    label: Text(l10n.delete),
                    style: TextButton.styleFrom(
                      foregroundColor: p.red,
                      minimumSize: const Size(0, 48),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: () => controller.restoreMedicine(medicine.id),
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                    icon: const Icon(LucideIcons.archiveRestore, size: 18),
                    label: Text(l10n.restore),
                  ),
                ],
              )
            else
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  if (isCompleted)
                    FilledButton.icon(
                      onPressed: () async {
                        final ok = await showConfirmDialog(
                          context,
                          title: l10n.isBangla
                              ? 'ওষুধটি আর্কাইভ করবেন?'
                              : 'Archive completed medicine?',
                          message: l10n.isBangla
                              ? '"${medicine.name}" শেষ হয়ে গেছে। আর্কাইভ করলে পুরনো ক্যালেন্ডার হিসাব নিরাপদ থাকবে।'
                              : '"${medicine.name}" is completed. Archiving stops future reminders while keeping history safe.',
                          confirmLabel: l10n.archiveAction,
                          cancelLabel: l10n.cancel,
                        );
                        if (ok) await controller.softDeleteMedicine(medicine.id);
                      },
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      icon: const Icon(LucideIcons.archive, size: 18),
                      label: Text(l10n.archiveAction),
                    )
                  else
                    OutlinedButton.icon(
                      onPressed: () => controller.togglePauseMedicine(medicine),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      icon: Icon(
                        medicine.isPaused
                            ? LucideIcons.play
                            : LucideIcons.pause,
                        size: 18,
                      ),
                      label: Text(medicine.isPaused ? l10n.resume : l10n.pause),
                    ),
                  if (medicine.hasStockTracker && !isCompleted)
                    OutlinedButton.icon(
                      onPressed: () => _showRestockDialog(context),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      icon: const Icon(LucideIcons.packagePlus, size: 17),
                      label: Text(l10n.restockAction),
                    ),
                  HoldToEditButton(
                    label: l10n.holdToEdit,
                    onUnlocked: onOpenEditor,
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showRestockDialog(BuildContext context) async {
    final l10n = controller.l10n;
    final unitText = l10n.unitLabel(medicine.effectiveUnitType);
    final defaultAdd = medicine.effectiveUnitType == UnitType.ml ? 100.0 : 30.0;
    final textCtrl = TextEditingController(text: formatUnitAmount(defaultAdd));
    try {
      final amount = await showDialog<double>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.of(ctx).surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: Text(l10n.restockTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                l10n.isBangla
                    ? 'বর্তমান স্টক: ${formatUnitAmount(medicine.stockOnHand ?? 0)} $unitText'
                    : 'Current stock: ${formatUnitAmount(medicine.stockOnHand ?? 0)} $unitText',
                style: Theme.of(ctx).textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: textCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: l10n.isBangla
                      ? 'কত $unitText যোগ করবেন?'
                      : 'Add amount ($unitText)',
                ),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () {
                final normalized = textCtrl.text
                    .trim()
                    .replaceAll('০', '0')
                    .replaceAll('১', '1')
                    .replaceAll('২', '2')
                    .replaceAll('৩', '3')
                    .replaceAll('৪', '4')
                    .replaceAll('৫', '5')
                    .replaceAll('৬', '6')
                    .replaceAll('৭', '7')
                    .replaceAll('৮', '8')
                    .replaceAll('৯', '9');
                final parsed = double.tryParse(normalized);
                if (parsed != null && parsed.isFinite && parsed > 0) {
                  Navigator.of(ctx).pop(parsed);
                }
              },
              child: Text(l10n.addBtn),
            ),
          ],
        ),
      );
      if (amount != null && amount > 0) {
        await controller.restockMedicine(medicine, amount);
      }
    } finally {
      textCtrl.dispose();
    }
  }

  void _showReadOnlyDetails(BuildContext context) {
    final l10n = controller.l10n;
    final unitText = l10n.unitLabel(medicine.effectiveUnitType);
    final slotLines = medicine.effectiveSlots.map((s) {
      final timePart = s.reminderEnabled
          ? s.time.format12h()
          : l10n.alarmOffLabel;
      final rulePart = medicine.pillShape.isOral
          ? l10n.mealLabel(s.mealTiming, custom: s.mealTimingCustom, bela: s.bela)
          : (s.instruction.isNotEmpty
              ? s.instruction
              : l10n.pillShapeLabel(medicine.pillShape));
      return '${l10n.belaLabel(s.bela)} ($timePart) • ${formatUnitAmount(s.units)} $unitText • $rulePart';
    }).join('\n');

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.of(ctx).surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(medicine.name),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              PillBadge(
                shape: medicine.pillShape,
                colorHex: medicine.colorHex,
                photoRelPath: medicine.photoRelPath,
                photoStore: controller.photoStore,
                size: 120,
              ),
              const SizedBox(height: 14),
              Text(
                l10n.cadenceLabel(medicine),
                textAlign: TextAlign.center,
                style: Theme.of(ctx).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Text(
                slotLines,
                textAlign: TextAlign.center,
                style: Theme.of(ctx).textTheme.bodyMedium,
              ),
              if (medicine.prescribedBy.isNotEmpty ||
                  medicine.conditionTag.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  [
                    if (medicine.conditionTag.isNotEmpty) medicine.conditionTag,
                    if (medicine.prescribedBy.isNotEmpty) medicine.prescribedBy,
                  ].join(' • '),
                  textAlign: TextAlign.center,
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
              ],
              if (medicine.notes.isNotEmpty) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  medicine.notes,
                  textAlign: TextAlign.center,
                  style: Theme.of(ctx).textTheme.bodyMedium,
                ),
              ],
            ],
          ),
        ),
        actions: <Widget>[
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.close),
          ),
        ],
      ),
    );
  }
}

class _InfoTag extends StatelessWidget {
  const _InfoTag({required this.label, required this.bg, required this.fg});

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg),
      ),
    );
  }
}
