import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../core/time/date_formatters.dart';
import '../../domain/models/dose_log.dart';
import '../../domain/models/dose_slot.dart';
import '../../l10n/app_strings.dart';
import '../../state/app_controller.dart';
import 'dose_action_card.dart';

/// Primary Mom-friendly Today screen: unmistakable TAKE TODAY / REST DAY / ALL DONE hero.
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

  @override
  Widget build(BuildContext context) {
    final today = controller.today;
    final tomorrow = today.addDays(1);
    final summary = controller.summaryForDate(today);
    final tomorrowSummary = controller.summaryForDate(tomorrow);

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        DateFormatters.fullDate(today),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: AppColors.tealDark,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        AppStrings.appName,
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
                  tooltip: 'Open calendar',
                ),
              ],
            ),
            const SizedBox(height: 20),
            _HeroStatusBanner(summary: summary),
            const SizedBox(height: 18),
            if (summary.status == DayStatus.empty) ...<Widget>[
              _EmptyStarterCard(
                onStartTemplate: onStartTemplate,
                onAddMedicine: onAddMedicine,
              ),
            ] else ...<Widget>[
              // Compact Tomorrow reassurance pill so Mom always knows what comes next.
              _TomorrowCard(
                tomorrowSummary: tomorrowSummary,
                onTap: onOpenCalendar,
              ),
              const SizedBox(height: 20),
              if (summary.doses.isNotEmpty) ...<Widget>[
                Text(
                  'Today\'s Doses (${summary.takenCount}/${summary.totalCount})',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                for (final dose in summary.doses) ...<Widget>[
                  DoseActionCard(
                    dose: dose,
                    controller: controller,
                    onMarkTaken: () => _handleMarkTaken(context, dose),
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
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('${dose.medicine.name} marked Taken'),
          action: SnackBarAction(
            label: AppStrings.undo,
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
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Snoozed for ${dose.medicine.alertPolicy.snoozeMinutes} minutes',
          ),
        ),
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
          content: Text('${dose.medicine.name} skipped for today'),
          action: SnackBarAction(
            label: AppStrings.undo,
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
  const _HeroStatusBanner({required this.summary});

  final DaySummary summary;

  @override
  Widget build(BuildContext context) {
    final (bg, border, fg, icon, title, subtitle) = switch (summary.status) {
      DayStatus.allTaken => (
          AppColors.emeraldSoft,
          AppColors.emerald.withValues(alpha: 0.35),
          AppColors.emeraldDark,
          Icons.check_circle_rounded,
          AppStrings.heroAllDoneTitle,
          AppStrings.heroAllDoneSubtitle,
        ),
      DayStatus.restDay => (
          AppColors.slateSoft,
          AppColors.borderStrong,
          AppColors.slate,
          Icons.spa_rounded,
          AppStrings.heroRestTitle,
          AppStrings.heroRestSubtitle,
        ),
      DayStatus.paused => (
          AppColors.slateSoft,
          AppColors.borderStrong,
          AppColors.slate,
          Icons.pause_circle_rounded,
          AppStrings.heroPausedTitle,
          AppStrings.heroPausedSubtitle,
        ),
      DayStatus.overdue || DayStatus.missed => (
          AppColors.amberSoft,
          AppColors.amber.withValues(alpha: 0.4),
          AppColors.amber,
          Icons.notifications_active_rounded,
          AppStrings.heroOverdueTitle,
          '${summary.pendingCount} dose${summary.pendingCount == 1 ? '' : 's'} waiting to be taken.',
        ),
      DayStatus.skipped => (
          AppColors.slateSoft,
          AppColors.borderStrong,
          AppColors.slate,
          Icons.skip_next_rounded,
          AppStrings.heroSkippedTitle,
          'All doses for today were skipped.',
        ),
      DayStatus.empty => (
          AppColors.tealSoft,
          AppColors.teal.withValues(alpha: 0.28),
          AppColors.tealDark,
          Icons.medication_rounded,
          AppStrings.heroEmptyTitle,
          AppStrings.heroEmptySubtitle,
        ),
      DayStatus.takeToday || DayStatus.partial || DayStatus.upcomingTake => (
          AppColors.tealSoft,
          AppColors.teal.withValues(alpha: 0.35),
          AppColors.tealDark,
          Icons.medication_rounded,
          AppStrings.heroTakeTodayTitle,
          '${summary.pendingCount} of ${summary.totalCount} dose${summary.totalCount == 1 ? '' : 's'} remaining today.',
        ),
    };

    return Container(
      padding: const EdgeInsets.all(22),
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
    required this.onTap,
  });

  final DaySummary tomorrowSummary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isRest = tomorrowSummary.totalCount == 0;
    final label = tomorrowSummary.status == DayStatus.paused
        ? 'Tomorrow: Paused'
        : (isRest
            ? 'Tomorrow: REST DAY (no medicine)'
            : 'Tomorrow: TAKE ${tomorrowSummary.totalCount} dose${tomorrowSummary.totalCount == 1 ? '' : 's'}');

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
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.inkMuted,
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyStarterCard extends StatelessWidget {
  const _EmptyStarterCard({
    required this.onStartTemplate,
    required this.onAddMedicine,
  });

  final VoidCallback onStartTemplate;
  final VoidCallback onAddMedicine;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'Quick Start',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'Pre-filled for alternating days (take one day, skip the next). You can customize everything freely.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: onStartTemplate,
            icon: const Icon(Icons.auto_awesome_rounded),
            label: const Text(AppStrings.addEveryOtherDay),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: onAddMedicine,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Create custom schedule'),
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
            Text(
              'This Week\'s Pattern',
              style: Theme.of(context).textTheme.titleSmall,
            ),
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
                            DateFormatters.weekdayShort(d.date.weekday)
                                .substring(0, 2),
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
