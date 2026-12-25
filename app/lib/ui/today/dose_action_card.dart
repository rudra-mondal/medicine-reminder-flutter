import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../core/time/date_formatters.dart';
import '../../domain/models/dose_slot.dart';
import '../../state/app_controller.dart';
import '../common/pill_badge.dart';

/// Clean single-dose card: single-tap Taken -> toggles to "Not taken" (no Undo on Taken),
/// Hold-to-skip (1.2s + haptic), and keeps Undo on Skipped cards.
class DoseActionCard extends StatelessWidget {
  const DoseActionCard({
    super.key,
    required this.dose,
    required this.controller,
    required this.onMarkTaken,
    required this.onUnmark,
    required this.onSnooze,
    required this.onSkip,
    required this.onUndo,
  });

  final ScheduledDoseInstance dose;
  final AppController controller;
  final VoidCallback onMarkTaken;
  final VoidCallback onUnmark;
  final VoidCallback onSnooze;
  final VoidCallback onSkip;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final l10n = controller.l10n;
    final (badgeBg, badgeFg, badgeText) = switch (dose.state) {
      DoseState.taken => (
          AppColors.emeraldSoft,
          AppColors.emeraldDark,
          dose.log != null
              ? l10n.takenAt(DateFormatters.timeFromMs(dose.log!.actionAtMs))
              : l10n.takenShort,
        ),
      DoseState.skipped => (AppColors.slateSoft, AppColors.slate, l10n.skipped),
      DoseState.overdue => (AppColors.redSoft, AppColors.red, l10n.dueNow),
      DoseState.missed => (AppColors.redSoft, AppColors.red, l10n.missed),
      DoseState.snoozed => (
          AppColors.amberSoft,
          AppColors.amber,
          dose.log?.snoozeUntilMs != null
              ? l10n.snoozedUntil(
                  DateFormatters.timeFromMs(dose.log!.snoozeUntilMs!),
                )
              : l10n.snoozed,
        ),
      DoseState.due => (AppColors.tealSoft, AppColors.tealDark, l10n.timeNow),
      DoseState.upcoming => (
          AppColors.surfaceMuted,
          AppColors.inkSecondary,
          l10n.upcoming,
        ),
    };

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: dose.state == DoseState.taken
              ? AppColors.emerald.withValues(alpha: 0.35)
              : (dose.state == DoseState.overdue
                  ? AppColors.red.withValues(alpha: 0.35)
                  : AppColors.border),
          width: dose.state == DoseState.overdue ? 1.5 : 1,
        ),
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
                size: 52,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      dose.medicine.name,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            decoration: dose.isTaken
                                ? TextDecoration.lineThrough
                                : null,
                            color: dose.isTaken
                                ? AppColors.inkMuted
                                : AppColors.ink,
                          ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          dose.time.format12h(),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.tealDark,
                          ),
                        ),
                        if (dose.medicine.dosageLabel.isNotEmpty)
                          Text(
                            '• ${dose.medicine.dosageLabel}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        Text(
                          '• ${l10n.mealLabel(dose.medicine.mealTiming, custom: dose.medicine.mealTimingCustom)}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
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
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  badgeText,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: badgeFg,
                  ),
                ),
              ),
              if (dose.isShiftedIn)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppColors.indigoSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    l10n.movedHere,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.indigo,
                    ),
                  ),
                ),
              if (dose.isOverrideExtra)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppColors.amberSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    l10n.oneTimeDose,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.amber,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (dose.isTaken)
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: onUnmark,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                ),
                icon: const Icon(Icons.close_rounded, size: 20),
                label: Text(l10n.notTaken),
              ),
            )
          else if (dose.isSkipped)
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: onUndo,
                icon: const Icon(Icons.undo_rounded, size: 18),
                label: Text(l10n.undo),
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                FilledButton.icon(
                  onPressed: onMarkTaken,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.emerald,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(54),
                  ),
                  icon: const Icon(Icons.check_circle_rounded, size: 22),
                  label: Text(l10n.markTaken),
                ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: onSnooze,
                        icon: const Icon(Icons.snooze_rounded, size: 18),
                        label: Text(
                          l10n.snoozeMinutes(dose.medicine.alertPolicy.snoozeMinutes),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: HoldToSkipButton(
                        label: l10n.holdToSkip,
                        onCompleted: onSkip,
                      ),
                    ),
                  ],
                ),
              ],
            ),
        ],
      ),
    );
  }
}
