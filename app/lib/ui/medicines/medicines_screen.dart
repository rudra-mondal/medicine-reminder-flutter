import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../domain/models/medicine.dart';
import '../../l10n/app_strings.dart';
import '../../state/app_controller.dart';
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
    final ctrl = widget.controller;
    final active = ctrl.activeMedicines;
    final archived = ctrl.archivedMedicines;
    final items = _showArchived ? archived : active;

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: widget.onAddMedicine,
        backgroundColor: AppColors.teal,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    AppStrings.navMedicines,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                ),
                if (archived.isNotEmpty)
                  FilterChip(
                    label: Text('Archived (${archived.length})'),
                    selected: _showArchived,
                    selectedColor: AppColors.slateSoft,
                    onSelected: (v) => setState(() => _showArchived = v),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              _showArchived
                  ? 'Archived medicines keep their calendar history safely.'
                  : 'Tap a card to view details. Press & hold "Hold to edit" to make changes safely.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 18),
            if (items.isEmpty)
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      _showArchived
                          ? 'No archived medicines'
                          : 'No medicines added yet',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _showArchived
                          ? 'Removed medicines will appear here so you can restore them anytime.'
                          : 'Start quickly with an alternating Every Other Day template.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    if (!_showArchived) ...<Widget>[
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: widget.onAddTemplate,
                        icon: const Icon(Icons.auto_awesome_rounded),
                        label: const Text(AppStrings.addEveryOtherDay),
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
    final timesLabel =
        medicine.doseTimes.map((t) => t.format12h()).join(', ');

    return InkWell(
      onTap: () => _showReadOnlyDetails(context),
      borderRadius: BorderRadius.circular(22),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: medicine.isPaused ? AppColors.borderStrong : AppColors.border,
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
                          if (medicine.dosageLabel.isNotEmpty)
                            medicine.dosageLabel,
                          medicine.displayMealTiming,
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
                  label: medicine.cadenceLabel,
                  bg: AppColors.tealSoft,
                  fg: AppColors.tealDark,
                ),
                _InfoTag(
                  label: timesLabel,
                  bg: AppColors.surfaceMuted,
                  fg: AppColors.inkSecondary,
                ),
                if (medicine.isPaused && !isArchived)
                  const _InfoTag(
                    label: 'Paused',
                    bg: AppColors.amberSoft,
                    fg: AppColors.amber,
                  ),
                if (medicine.alertPolicy.notifyFullScreen)
                  const _InfoTag(
                    label: 'Alarm',
                    bg: AppColors.redSoft,
                    fg: AppColors.red,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 10),
            if (isArchived)
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  TextButton.icon(
                    onPressed: () async {
                      final ok = await showConfirmDialog(
                        context,
                        title: 'Delete permanently?',
                        message:
                            'This will permanently remove "${medicine.name}" and its history from this phone.',
                        confirmLabel: 'Delete forever',
                        destructive: true,
                      );
                      if (ok) await controller.hardDeleteMedicine(medicine.id);
                    },
                    icon: const Icon(Icons.delete_forever_rounded, size: 18),
                    label: const Text('Delete'),
                    style: TextButton.styleFrom(foregroundColor: AppColors.red),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: () => controller.restoreMedicine(medicine.id),
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
                    icon: const Icon(Icons.restore_rounded, size: 18),
                    label: const Text(AppStrings.restore),
                  ),
                ],
              )
            else
              Row(
                children: <Widget>[
                  OutlinedButton.icon(
                    onPressed: () => controller.togglePauseMedicine(medicine),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    icon: Icon(
                      medicine.isPaused
                          ? Icons.play_arrow_rounded
                          : Icons.pause_rounded,
                      size: 18,
                    ),
                    label: Text(medicine.isPaused ? 'Resume' : 'Pause'),
                  ),
                  const Spacer(),
                  HoldToEditButton(onUnlocked: onOpenEditor),
                ],
              ),
          ],
        ),
      ),
    );
  }

  void _showReadOnlyDetails(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(medicine.name),
        content: Column(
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
              '${medicine.cadenceLabel}\n'
              '${medicine.doseTimes.map((t) => t.format12h()).join(', ')}\n'
              '${medicine.displayMealTiming}',
              textAlign: TextAlign.center,
              style: Theme.of(ctx).textTheme.bodyLarge,
            ),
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
        actions: <Widget>[
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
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
