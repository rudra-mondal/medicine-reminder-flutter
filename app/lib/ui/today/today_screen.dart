import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../domain/models/dose_log.dart';
import '../../domain/models/dose_slot.dart';
import '../../l10n/app_strings.dart';
import '../../state/app_controller.dart';
import 'dose_action_card.dart';

/// Primary Mom-friendly Today screen: unmistakable status hero + fast 2s feedback toasts.
class TodayScreen extends StatelessWidget {
  const TodayScreen({
    super.key,
    required this.controller,
    required this.onStartTemplate,
    required this.onAddMedicine,
    required this.onOpenCalendar,
  });

  final AppController controller;
  final VoidCallback onStartTemplate;
  final VoidCallback onAddMedicine;
  final VoidCallback onOpenCalendar;

  static const Duration _toastDuration = Duration(seconds: 2);

  @override
  Widget build(BuildContext context) {
    final l10n = controller.l10n;
    final today = controller.today;
    final tomorrow = today.addDays(1);
    final summary = controller.summaryForDate(today);
    final tomorrowSummary = controller.summaryForDate(tomorrow);

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        l10n.fullDate(today),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: AppColors.tealDark,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.appName,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                    ],
                  ),
                ),
                IconButton.filledTonal(
                  onPressed: onOpenCalendar,
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.tealSoft,
                    foregroundColor: AppColors.tealDark,
                    minimumSize: const Size(48, 48),
                  ),
                  icon: const Icon(Icons.calendar_month_rounded),
                  tooltip: l10n.navCalendar,
                ),
              ],
            ),
            const SizedBox(height: 14),
            _HeroStatusBanner(summary: summary, l10n: l10n),
            const SizedBox(height: 12),
            if (summary.status == DayStatus.empty) ...<Widget>[
              _EmptyStarterCard(
                l10n: l10n,
                onStartTemplate: onStartTemplate,
                onAddMedicine: onAddMedicine,
              ),
            ] else ...<Widget>[
              _TomorrowCard(
                tomorrowSummary: tomorrowSummary,
                l10n: l10n,
                onTap: onOpenCalendar,
              ),
              const SizedBox(height: 14),
              if (summary.doses.isNotEmpty) ...<Widget>[
                Text(
                  l10n.todaysDosesHeader(summary.takenCount, summary.totalCount),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 10),
                for (final dose in summary.doses) ...<Widget>[
                  DoseActionCard(
                    dose: dose,
                    controller: controller,
                    onMarkTaken: () => _handleMarkTaken(context, dose),
                    onUnmark: () => _handleUnmark(context, dose),
                    onSnooze: () => _handleSnooze(context, dose),
                    onSkip: () => _handleSkip(context, dose),
                    onUndo: () => _handleUndo(context, dose),
                  ),
                  const SizedBox(height: 12),
                ],
              ] else if (summary.status == DayStatus.restDay) ...<Widget>[
                const SizedBox(height: 8),
                _WeekPreviewStrip(
                  controller: controller,
                  onTap: onOpenCalendar,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  void _showShortToast(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: _toastDuration,
          content: Text(message),
        ),
      );
  }

  Future<void> _handleMarkTaken(
    BuildContext context,
    ScheduledDoseInstance dose,
  ) async {
    await controller.logDoseAction(
      medicine: dose.medicine,
      date: dose.date,
      time: dose.time,
      status: DoseLogStatus.taken,
      source: DoseActionSource.app,
    );
    if (!context.mounted) return;
    // Brief 2s confirmation only (NO Undo action — card button switches to "Not taken").
    _showShortToast(context, controller.l10n.toastMarkedTaken(dose.medicine.name));
  }

  Future<void> _handleUnmark(
    BuildContext context,
    ScheduledDoseInstance dose,
  ) async {
    await controller.undoDose(
      medicine: dose.medicine,
      date: dose.date,
      time: dose.time,
    );
    if (!context.mounted) return;
    _showShortToast(context, controller.l10n.toastUnmarked(dose.medicine.name));
  }

  Future<void> _handleSnooze(
    BuildContext context,
    ScheduledDoseInstance dose,
  ) async {
    await controller.logDoseAction(
      medicine: dose.medicine,
      date: dose.date,
      time: dose.time,
      status: DoseLogStatus.snoozed,
      source: DoseActionSource.app,
    );
    if (!context.mounted) return;
    _showShortToast(
      context,
      controller.l10n.toastSnoozed(dose.medicine.alertPolicy.snoozeMinutes),
    );
  }

  Future<void> _handleSkip(
    BuildContext context,
    ScheduledDoseInstance dose,
  ) async {
    await controller.logDoseAction(
      medicine: dose.medicine,
      date: dose.date,
      time: dose.time,
      status: DoseLogStatus.skipped,
      source: DoseActionSource.app,
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: _toastDuration,
          content: Text(controller.l10n.toastSkipped(dose.medicine.name)),
          action: SnackBarAction(
            label: controller.l10n.undo,
            textColor: const Color(0xFF6DD4C8),
            onPressed: () {
              controller.undoDose(
                medicine: dose.medicine,
                date: dose.date,
                time: dose.time,
              );
            },
          ),
        ),
      );
  }

  Future<void> _handleUndo(
    BuildContext context,
    ScheduledDoseInstance dose,
  ) async {
    await controller.undoDose(
      medicine: dose.medicine,
      date: dose.date,
      time: dose.time,
    );
  }
}

class _HeroStatusBanner extends StatelessWidget {
  const _HeroStatusBanner({required this.summary, required this.l10n});

  final DaySummary summary;
  final AppL10n l10n;

  @override
  Widget build(BuildContext context) {
    final (bg, border, fg, icon, title, subtitle) = switch (summary.status) {
      DayStatus.allTaken => (
          AppColors.emeraldSoft,
          AppColors.emerald.withValues(alpha: 0.35),
          AppColors.emeraldDark,
          Icons.check_circle_rounded,
          l10n.heroAllDoneTitle,
          l10n.heroAllDoneSubtitle,
        ),
      DayStatus.restDay => (
          AppColors.slateSoft,
          AppColors.borderStrong,
          AppColors.slate,
          Icons.spa_rounded,
          l10n.heroRestTitle,
          l10n.heroRestSubtitle,
        ),
      DayStatus.paused => (
          AppColors.slateSoft,
          AppColors.borderStrong,
          AppColors.slate,
          Icons.pause_circle_rounded,
          l10n.heroPausedTitle,
          l10n.heroPausedSubtitle,
        ),
      DayStatus.overdue || DayStatus.missed => (
          AppColors.amberSoft,
          AppColors.amber.withValues(alpha: 0.4),
          AppColors.amber,
          Icons.notifications_active_rounded,
          l10n.heroOverdueTitle,
          l10n.pendingWaiting(summary.pendingCount),
        ),
      DayStatus.skipped => (
          AppColors.slateSoft,
          AppColors.borderStrong,
          AppColors.slate,
          Icons.skip_next_rounded,
          l10n.heroSkippedTitle,
          l10n.heroAllSkippedSubtitle,
        ),
      DayStatus.empty => (
          AppColors.tealSoft,
          AppColors.teal.withValues(alpha: 0.28),
          AppColors.tealDark,
          Icons.medication_rounded,
          l10n.heroEmptyTitle,
          l10n.heroEmptySubtitle,
        ),
      DayStatus.takeToday || DayStatus.partial || DayStatus.upcomingTake => (
          AppColors.tealSoft,
          AppColors.teal.withValues(alpha: 0.35),
          AppColors.tealDark,
          Icons.medication_rounded,
          l10n.heroTakeTodayTitle,
          l10n.remainingDoses(summary.pendingCount, summary.totalCount),
        ),
    };

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: border, width: 1.4),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(icon, color: fg, size: 32),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: Theme.of(context).textTheme.displaySmall?.copyWith(
                        fontSize: 24,
                        color: fg,
                      ),
                ),
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: AppColors.inkSecondary,
                        height: 1.38,
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TomorrowCard extends StatelessWidget {
  const _TomorrowCard({
    required this.tomorrowSummary,
    required this.l10n,
    required this.onTap,
  });

  final DaySummary tomorrowSummary;
  final AppL10n l10n;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isRest = tomorrowSummary.totalCount == 0;
    final label = tomorrowSummary.status == DayStatus.paused
        ? l10n.tomorrowPaused()
        : (isRest
            ? l10n.tomorrowRest()
            : l10n.tomorrowTake(tomorrowSummary.totalCount));

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: <Widget>[
            Icon(
              isRest ? Icons.bedtime_outlined : Icons.event_available_rounded,
              color: isRest ? AppColors.slate : AppColors.teal,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: isRest ? AppColors.slate : AppColors.ink,
                    ),
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: AppColors.inkMuted),
          ],
        ),
      ),
    );
  }
}

class _EmptyStarterCard extends StatelessWidget {
  const _EmptyStarterCard({
    required this.l10n,
    required this.onStartTemplate,
    required this.onAddMedicine,
  });

  final AppL10n l10n;
  final VoidCallback onStartTemplate;
  final VoidCallback onAddMedicine;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(l10n.quickStartTitle, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(l10n.quickStartDesc, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: onStartTemplate,
            icon: const Icon(Icons.auto_awesome_rounded),
            label: Text(l10n.addEveryOtherDay),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: onAddMedicine,
            icon: const Icon(Icons.add_rounded),
            label: Text(l10n.createCustomSchedule),
          ),
        ],
      ),
    );
  }
}

class _WeekPreviewStrip extends StatelessWidget {
  const _WeekPreviewStrip({
    required this.controller,
    required this.onTap,
  });

  final AppController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = controller.l10n;
    final start = controller.today.weekStartFor(controller.settings.weekStartDay);
    final days = controller.summariesForRange(start, start.addDays(6));

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(l10n.thisWeekPattern, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                for (final d in days)
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color: d.date == controller.today
                            ? AppColors.tealSoft
                            : AppColors.canvas,
                        borderRadius: BorderRadius.circular(12),
                        border: d.date == controller.today
                            ? Border.all(color: AppColors.teal, width: 1.4)
                            : null,
                      ),
                      child: Column(
                        children: <Widget>[
                          Text(
                            l10n.weekdayCompact2(d.date.weekday),
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.inkMuted,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${d.date.day}',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Icon(
                            d.status == DayStatus.allTaken
                                ? Icons.check_circle_rounded
                                : (d.totalCount > 0
                                    ? Icons.circle
                                    : Icons.remove_rounded),
                            size: 12,
                            color: d.status == DayStatus.allTaken
                                ? AppColors.emerald
                                : (d.totalCount > 0
                                    ? AppColors.teal
                                    : AppColors.slate.withValues(alpha: 0.45)),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
