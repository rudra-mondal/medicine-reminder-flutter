import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_colors.dart';
import '../../core/time/date_formatters.dart';
import '../../domain/models/dose_slot.dart';
import '../../domain/models/medicine.dart';
import '../../state/app_controller.dart';
import '../common/pill_badge.dart';

/// Clean single-dose card: single-tap Taken -> toggles to "Not taken" (no Undo on Taken),
/// Hold-to-skip (1.2s + haptic + short-tap hint), per-card in-flight lock, and keeps Undo on Skipped.
class DoseActionCard extends StatefulWidget {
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
  final Future<void> Function() onMarkTaken;
  final Future<void> Function() onUnmark;
  final Future<void> Function() onSnooze;
  final Future<void> Function() onSkip;
  final Future<void> Function() onUndo;

  @override
  State<DoseActionCard> createState() => _DoseActionCardState();
}

class _DoseActionCardState extends State<DoseActionCard> {
  bool _acting = false;

  Future<void> _runGuarded(Future<void> Function() action) async {
    if (_acting) return;
    setState(() => _acting = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dose = widget.dose;
    final controller = widget.controller;
    final p = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final l10n = controller.l10n;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final stackActions = textScale >= 1.25;

    final (badgeBg, badgeFg, badgeText) = switch (dose.state) {
      DoseState.taken => (
          p.emeraldSoft,
          p.emeraldDark,
          dose.log != null
              ? l10n.takenAt(DateFormatters.timeFromMs(dose.log!.actionAtMs))
              : l10n.takenShort,
        ),
      DoseState.skipped => (p.slateSoft, p.slate, l10n.skipped),
      DoseState.overdue => (p.redSoft, p.red, l10n.dueNow),
      DoseState.missed => (p.redSoft, p.red, l10n.missed),
      DoseState.snoozed => (
          p.amberSoft,
          p.amber,
          dose.log?.snoozeUntilMs != null
              ? l10n.snoozedUntil(
                  DateFormatters.timeFromMs(dose.log!.snoozeUntilMs!),
                )
              : l10n.snoozed,
        ),
      DoseState.due => (p.tealSoft, p.tealDark, l10n.timeNow),
      DoseState.upcoming => (
          p.surfaceMuted,
          p.inkSecondary,
          l10n.upcoming,
        ),
    };

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: dose.state == DoseState.taken
              ? p.emerald.withValues(alpha: 0.35)
              : (dose.state == DoseState.overdue
                  ? p.red.withValues(alpha: 0.35)
                  : p.border),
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
                            color: dose.isTaken ? p.inkMuted : p.ink,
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
                          l10n.belaLabel(dose.effectiveBela),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: p.tealDark,
                          ),
                        ),
                        if (dose.reminderEnabled)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                LucideIcons.alarmClock,
                                size: 13,
                                color: p.inkMuted,
                              ),
                              const SizedBox(width: 2),
                              Text(
                                dose.time.format12h(),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        Text(
                          '• ${formatUnitAmount(dose.effectiveUnits)} ${l10n.unitLabel(dose.medicine.effectiveUnitType)}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        Text(
                          '• ${dose.medicine.pillShape.isOral ? l10n.mealLabel(dose.effectiveMealTiming, custom: dose.effectiveMealTimingCustom, bela: dose.effectiveBela) : (dose.instruction.isNotEmpty ? dose.instruction : l10n.pillShapeLabel(dose.medicine.pillShape))}',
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
                    color: p.indigoSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    l10n.movedHere,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: p.indigo,
                    ),
                  ),
                ),
              if (dose.isOverrideExtra)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: p.amberSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    l10n.oneTimeDose,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: p.amber,
                    ),
                  ),
                ),
              if (dose.phaseIndex != null && dose.phaseCount != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: p.tealSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    l10n.isBangla
                        ? 'ধাপ ${dose.phaseIndex! + 1}/${dose.phaseCount}'
                        : 'Step ${dose.phaseIndex! + 1}/${dose.phaseCount}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: p.tealDark,
                    ),
                  ),
                ),
              if (dose.medicine.isLowStock)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: p.amberSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    l10n.refillSoon,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: p.amber,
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
                onPressed: _acting ? null : () => _runGuarded(widget.onUnmark),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                ),
                icon: const Icon(LucideIcons.x, size: 19),
                label: Text(l10n.notTaken),
              ),
            )
          else if (dose.isSkipped)
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: _acting ? null : () => _runGuarded(widget.onUndo),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                ),
                icon: const Icon(LucideIcons.undo2, size: 18),
                label: Text(l10n.undo),
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                FilledButton.icon(
                  onPressed: _acting ? null : () => _runGuarded(widget.onMarkTaken),
                  style: FilledButton.styleFrom(
                    backgroundColor:
                        isDark ? const Color(0xFF047857) : AppColors.emeraldDark,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(54),
                  ),
                  icon: const Icon(LucideIcons.circleCheck, size: 21),
                  label: Text(l10n.markTaken),
                ),
                const SizedBox(height: 8),
                if (stackActions) ...<Widget>[
                  if (dose.reminderEnabled) ...<Widget>[
                    OutlinedButton.icon(
                      onPressed: _acting ? null : () => _runGuarded(widget.onSnooze),
                      icon: const Icon(LucideIcons.timer, size: 18),
                      label: Text(
                        l10n.snoozeMinutes(
                          dose.medicine.alertPolicy.snoozeMinutes,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  HoldToSkipButton(
                    label: l10n.holdToSkip,
                    shortTapHint: l10n.holdToSkipHint,
                    onCompleted: () {
                      if (!_acting) _runGuarded(widget.onSkip);
                    },
                  ),
                ] else
                  Row(
                    children: <Widget>[
                      if (dose.reminderEnabled) ...<Widget>[
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed:
                                _acting ? null : () => _runGuarded(widget.onSnooze),
                            icon: const Icon(LucideIcons.timer, size: 18),
                            label: Text(
                              l10n.snoozeMinutes(
                                dose.medicine.alertPolicy.snoozeMinutes,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: HoldToSkipButton(
                          label: l10n.holdToSkip,
                          shortTapHint: l10n.holdToSkipHint,
                          onCompleted: () {
                            if (!_acting) _runGuarded(widget.onSkip);
                          },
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
