import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../core/time/date_formatters.dart';
import '../../core/time/date_key.dart';
import '../../domain/models/dose_slot.dart';
import '../../l10n/app_strings.dart';
import '../../state/app_controller.dart';
import 'adherence_ring_card.dart';
import 'day_detail_sheet.dart';
import 'doctor_report_sheet.dart';

/// Full premium offline Calendar: Month + Week/Agenda, live future projection,
/// medicine filters, Saturday default week start, overrides & adherence analytics.
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  static const int _initialPage = 1200; // ±100 years swipe range
  late final PageController _monthPageCtrl =
      PageController(initialPage: _initialPage);

  int _monthOffset = 0;
  bool _weekMode = false;
  late DateKey _focusedWeekAnchor = widget.controller.today;
  String? _filterMedicineId;

  DateKey get _baseMonth => widget.controller.today.firstOfMonth;

  DateKey get _visibleMonth => _baseMonth.addMonths(_monthOffset);

  bool get _isOnCurrentPeriod {
    if (_weekMode) {
      final ws = widget.controller.settings.weekStartDay;
      return _focusedWeekAnchor.weekStartFor(ws) ==
          widget.controller.today.weekStartFor(ws);
    }
    return _monthOffset == 0;
  }

  @override
  void dispose() {
    _monthPageCtrl.dispose();
    super.dispose();
  }

  void _jumpToToday() {
    setState(() {
      _monthOffset = 0;
      _focusedWeekAnchor = widget.controller.today;
    });
    if (!_weekMode && _monthPageCtrl.hasClients) {
      _monthPageCtrl.animateToPage(
        _initialPage,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final weekStart = ctrl.settings.weekStartDay;
    final month = _visibleMonth;
    final monthStart = month.firstOfMonth;
    final monthEnd = month.lastOfMonth;

    // Validate filter still references an existing medicine.
    if (_filterMedicineId != null &&
        !ctrl.allMedicines.any((m) => m.id == _filterMedicineId)) {
      _filterMedicineId = null;
    }

    final adherence = ctrl.adherenceForRange(
      monthStart,
      monthEnd,
      filterMedicineId: _filterMedicineId,
    );

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    AppStrings.navCalendar,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                ),
                if (!_isOnCurrentPeriod) ...<Widget>[
                  TextButton.icon(
                    onPressed: _jumpToToday,
                    style: TextButton.styleFrom(
                      backgroundColor: AppColors.tealSoft,
                      foregroundColor: AppColors.tealDark,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    icon: const Icon(Icons.today_rounded, size: 17),
                    label: const Text(AppStrings.jumpToToday),
                  ),
                  const SizedBox(width: 8),
                ],
                SegmentedButton<bool>(
                  segments: const <ButtonSegment<bool>>[
                    ButtonSegment<bool>(value: false, label: Text(AppStrings.viewMonth)),
                    ButtonSegment<bool>(value: true, label: Text(AppStrings.viewWeek)),
                  ],
                  selected: <bool>{_weekMode},
                  onSelectionChanged: (sel) => setState(() => _weekMode = sel.first),
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ],
            ),
            if (ctrl.activeMedicines.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              SizedBox(
                height: 38,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: <Widget>[
                    _FilterChip(
                      label: AppStrings.allMedicines,
                      dotColor: AppColors.teal,
                      selected: _filterMedicineId == null,
                      onTap: () => setState(() => _filterMedicineId = null),
                    ),
                    for (final m in ctrl.activeMedicines) ...<Widget>[
                      const SizedBox(width: 8),
                      _FilterChip(
                        label: m.name,
                        dotColor: Color(m.colorHex),
                        selected: _filterMedicineId == m.id,
                        onTap: () => setState(() => _filterMedicineId = m.id),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            if (_weekMode)
              _WeekAgendaCard(
                controller: ctrl,
                weekStart: _focusedWeekAnchor.weekStartFor(weekStart),
                filterMedicineId: _filterMedicineId,
                onPrevWeek: () => setState(
                  () => _focusedWeekAnchor = _focusedWeekAnchor.addDays(-7),
                ),
                onNextWeek: () => setState(
                  () => _focusedWeekAnchor = _focusedWeekAnchor.addDays(7),
                ),
                onTapDay: (date) => showDayDetailSheet(
                  context,
                  controller: ctrl,
                  date: date,
                  filterMedicineId: _filterMedicineId,
                ),
              )
            else
              _MonthCalendarCard(
                controller: ctrl,
                pageController: _monthPageCtrl,
                initialPage: _initialPage,
                visibleMonth: month,
                weekStart: weekStart,
                filterMedicineId: _filterMedicineId,
                onPageChanged: (page) =>
                    setState(() => _monthOffset = page - _initialPage),
                onPrevMonth: () => _monthPageCtrl.previousPage(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                ),
                onNextMonth: () => _monthPageCtrl.nextPage(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                ),
                onTapDay: (date) => showDayDetailSheet(
                  context,
                  controller: ctrl,
                  date: date,
                  filterMedicineId: _filterMedicineId,
                ),
              ),
            const SizedBox(height: 12),
            const _LegendRow(),
            const SizedBox(height: 16),
            AdherenceRingCard(
              summary: adherence,
              periodLabel: DateFormatters.monthYear(month.year, month.month),
              onExportReport: () => showDoctorReportSheet(
                context,
                controller: ctrl,
                filterMedicineId: _filterMedicineId,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.dotColor,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color dotColor;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? AppColors.tealSoft : AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? AppColors.teal : AppColors.border,
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: selected ? AppColors.tealDark : AppColors.inkSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthCalendarCard extends StatelessWidget {
  const _MonthCalendarCard({
    required this.controller,
    required this.pageController,
    required this.initialPage,
    required this.visibleMonth,
    required this.weekStart,
    required this.filterMedicineId,
    required this.onPageChanged,
    required this.onPrevMonth,
    required this.onNextMonth,
    required this.onTapDay,
  });

  final AppController controller;
  final PageController pageController;
  final int initialPage;
  final DateKey visibleMonth;
  final WeekStartDay weekStart;
  final String? filterMedicineId;
  final ValueChanged<int> onPageChanged;
  final VoidCallback onPrevMonth;
  final VoidCallback onNextMonth;
  final ValueChanged<DateKey> onTapDay;

  @override
  Widget build(BuildContext context) {
    final headers = weekStart.shortDayHeaders();
    final baseMonth = controller.today.firstOfMonth;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              IconButton(
                onPressed: onPrevMonth,
                icon: const Icon(Icons.chevron_left_rounded),
                tooltip: 'Previous month',
              ),
              Expanded(
                child: Text(
                  DateFormatters.monthYear(visibleMonth.year, visibleMonth.month),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                onPressed: onNextMonth,
                icon: const Icon(Icons.chevron_right_rounded),
                tooltip: 'Next month',
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: headers
                .map((h) => Expanded(
                      child: Center(
                        child: Text(
                          h,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.inkMuted,
                          ),
                        ),
                      ),
                    ))
                .toList(),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 300,
            child: PageView.builder(
              controller: pageController,
              onPageChanged: onPageChanged,
              itemBuilder: (context, index) {
                final m = baseMonth.addMonths(index - initialPage);
                final grid = DateKey.monthGrid42(m.year, m.month, weekStart);
                final summaries = controller.summariesForRange(
                  grid.first,
                  grid.last,
                  filterMedicineId: filterMedicineId,
                );
                return Column(
                  children: List<Widget>.generate(6, (row) {
                    return Expanded(
                      child: Row(
                        children: List<Widget>.generate(7, (col) {
                          final summary = summaries[row * 7 + col];
                          final inMonth = summary.date.month == m.month;
                          return Expanded(
                            child: _DayCell(
                              summary: summary,
                              inMonth: inMonth,
                              isToday: summary.date == controller.today,
                              onTap: () => onTapDay(summary.date),
                            ),
                          );
                        }),
                      ),
                    );
                  }),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.summary,
    required this.inMonth,
    required this.isToday,
    required this.onTap,
  });

  final DaySummary summary;
  final bool inMonth;
  final bool isToday;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (bg, dotColor, dotIcon) = switch (summary.status) {
      DayStatus.allTaken => (AppColors.emeraldSoft, AppColors.emeraldDark, Icons.check_rounded),
      DayStatus.missed => (AppColors.redSoft, AppColors.red, null),
      DayStatus.overdue || DayStatus.partial => (AppColors.amberSoft, AppColors.amber, null),
      DayStatus.takeToday || DayStatus.upcomingTake => (AppColors.tealSoft, AppColors.teal, null),
      DayStatus.skipped => (AppColors.slateSoft, AppColors.slate, null),
      DayStatus.paused => (Colors.transparent, AppColors.inkMuted, Icons.pause_rounded),
      _ => (Colors.transparent, AppColors.slate.withValues(alpha: 0.25), null),
    };

    return Opacity(
      opacity: inMonth ? 1.0 : 0.35,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          margin: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: inMonth ? bg : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: isToday
                ? Border.all(color: AppColors.teal, width: 1.8)
                : null,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Text(
                    '${summary.date.day}',
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: isToday ? FontWeight.w700 : FontWeight.w600,
                      color: isToday ? AppColors.tealDark : AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  if (dotIcon != null)
                    Icon(dotIcon, size: 11, color: dotColor)
                  else if (summary.status == DayStatus.restDay ||
                      summary.status == DayStatus.empty)
                    Container(
                      width: 8,
                      height: 2,
                      decoration: BoxDecoration(
                        color: dotColor,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    )
                  else
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                ],
              ),
              if (summary.hasOverride)
                const Positioned(
                  top: 3,
                  right: 3,
                  child: Icon(
                    Icons.swap_horiz_rounded,
                    size: 10,
                    color: AppColors.indigo,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WeekAgendaCard extends StatelessWidget {
  const _WeekAgendaCard({
    required this.controller,
    required this.weekStart,
    required this.filterMedicineId,
    required this.onPrevWeek,
    required this.onNextWeek,
    required this.onTapDay,
  });

  final AppController controller;
  final DateKey weekStart;
  final String? filterMedicineId;
  final VoidCallback onPrevWeek;
  final VoidCallback onNextWeek;
  final ValueChanged<DateKey> onTapDay;

  @override
  Widget build(BuildContext context) {
    final end = weekStart.addDays(6);
    final days = controller.summariesForRange(
      weekStart,
      end,
      filterMedicineId: filterMedicineId,
    );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              IconButton(
                onPressed: onPrevWeek,
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: Text(
                  '${DateFormatters.shortDateWithDay(weekStart)} – ${DateFormatters.shortDateWithDay(end)}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              IconButton(
                onPressed: onNextWeek,
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          const Divider(),
          for (final d in days) ...<Widget>[
            InkWell(
              onTap: () => onTapDay(d.date),
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: 60,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            DateFormatters.weekdayShort(d.date.weekday),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: d.date == controller.today
                                  ? AppColors.teal
                                  : AppColors.inkMuted,
                            ),
                          ),
                          Text(
                            '${d.date.day} ${DateFormatters.monthShort(d.date.month)}',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: d.doses.isEmpty
                          ? Text(
                              d.status == DayStatus.paused
                                  ? 'Paused'
                                  : 'REST DAY — no medicine',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: AppColors.slate,
                              ),
                            )
                          : Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: d.doses.map((dose) {
                                final done = dose.isTaken;
                                return Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: done
                                        ? AppColors.emeraldSoft
                                        : AppColors.tealSoft,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '${dose.time.format12h()} ${dose.medicine.name}${done ? ' ✓' : ''}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: done
                                          ? AppColors.emeraldDark
                                          : AppColors.tealDark,
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                    ),
                    if (d.hasOverride)
                      const Icon(
                        Icons.swap_horiz_rounded,
                        size: 16,
                        color: AppColors.indigo,
                      ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.inkMuted,
                      size: 18,
                    ),
                  ],
                ),
              ),
            ),
            if (d != days.last) const Divider(height: 1),
          ],
        ],
      ),
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow();

  @override
  Widget build(BuildContext context) {
    return const Wrap(
      alignment: WrapAlignment.center,
      spacing: 12,
      runSpacing: 6,
      children: <Widget>[
        _LegendItem(color: AppColors.emerald, label: 'Taken'),
        _LegendItem(color: AppColors.teal, label: 'Take'),
        _LegendItem(color: AppColors.amber, label: 'Partial/Due'),
        _LegendItem(color: AppColors.red, label: 'Missed'),
        _LegendItem(color: AppColors.slate, label: 'Rest'),
        _LegendItem(color: AppColors.indigo, label: 'Moved'),
      ],
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: AppColors.inkSecondary,
          ),
        ),
      ],
    );
  }
}
