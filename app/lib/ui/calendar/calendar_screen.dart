import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../core/time/date_key.dart';
import '../../domain/models/dose_slot.dart';
import '../../l10n/app_strings.dart';
import '../../state/app_controller.dart';
import 'adherence_ring_card.dart';
import 'day_detail_sheet.dart';
import 'doctor_report_sheet.dart';

/// Full premium offline Calendar with per-medicine colored dots + day status tints.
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
    final l10n = ctrl.l10n;
    final weekStart = ctrl.settings.weekStartDay;
    final month = _visibleMonth;
    final monthStart = month.firstOfMonth;
    final monthEnd = month.lastOfMonth;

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
                    l10n.navCalendar,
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
                    label: Text(l10n.jumpToToday),
                  ),
                  const SizedBox(width: 8),
                ],
                SegmentedButton<bool>(
                  segments: <ButtonSegment<bool>>[
                    ButtonSegment<bool>(value: false, label: Text(l10n.viewMonth)),
                    ButtonSegment<bool>(value: true, label: Text(l10n.viewWeek)),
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
                      label: l10n.allMedicines,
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
                l10n: l10n,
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
                l10n: l10n,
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
            _LegendRow(l10n: l10n),
            const SizedBox(height: 16),
            AdherenceRingCard(
              summary: adherence,
              l10n: l10n,
              periodLabel: l10n.monthYear(month.year, month.month),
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
          color: selected ? dotColor.withValues(alpha: 0.14) : AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? dotColor : AppColors.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: selected ? AppColors.ink : AppColors.inkSecondary,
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
    required this.l10n,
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
  final AppL10n l10n;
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
    final headers = l10n.weekHeaders(weekStart);
    final baseMonth = controller.today.firstOfMonth;

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 14),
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
              ),
              Expanded(
                child: Text(
                  l10n.monthYear(visibleMonth.year, visibleMonth.month),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                onPressed: onNextMonth,
                icon: const Icon(Icons.chevron_right_rounded),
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
                          maxLines: 1,
                          overflow: TextOverflow.clip,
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
            height: 318,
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
    final bg = switch (summary.status) {
      DayStatus.allTaken => AppColors.emeraldSoft,
      DayStatus.missed => AppColors.redSoft,
      DayStatus.overdue || DayStatus.partial => AppColors.amberSoft,
      DayStatus.takeToday || DayStatus.upcomingTake => AppColors.tealSoft,
      DayStatus.skipped => AppColors.slateSoft,
      _ => Colors.transparent,
    };

    // Deduplicate medicines preserving schedule order so each scheduled medicine
    // displays its own distinct custom color dot (up to 4 dots + "+N").
    final seenMedIds = <String>{};
    final dotColors = <int>[];
    for (final dose in summary.doses) {
      if (seenMedIds.add(dose.medicine.id)) {
        dotColors.add(dose.medicine.colorHex);
      }
    }
    final showOverflow = dotColors.length > 4;
    final visibleDots = showOverflow
        ? dotColors.take(3).toList()
        : dotColors.toList();
    final overflowCount = dotColors.length - visibleDots.length;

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
                  const SizedBox(height: 3),
                  if (visibleDots.isNotEmpty)
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          for (var i = 0; i < visibleDots.length; i++) ...<Widget>[
                            if (i > 0) const SizedBox(width: 2.5),
                            Container(
                              width: visibleDots.length >= 4 ? 5.2 : 6.0,
                              height: visibleDots.length >= 4 ? 5.2 : 6.0,
                              decoration: BoxDecoration(
                                color: Color(visibleDots[i]),
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                          if (overflowCount > 0) ...<Widget>[
                            const SizedBox(width: 2),
                            Text(
                              '+$overflowCount',
                              style: const TextStyle(
                                fontSize: 7.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.inkSecondary,
                                height: 1,
                              ),
                            ),
                          ],
                        ],
                      ),
                    )
                  else if (summary.status == DayStatus.paused)
                    const Icon(
                      Icons.pause_rounded,
                      size: 10,
                      color: AppColors.inkMuted,
                    )
                  else
                    Container(
                      width: 8,
                      height: 2,
                      decoration: BoxDecoration(
                        color: AppColors.slate.withValues(alpha: 0.28),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                ],
              ),
              if (summary.status == DayStatus.allTaken)
                const Positioned(
                  top: 3,
                  left: 3,
                  child: Icon(
                    Icons.check_rounded,
                    size: 10,
                    color: AppColors.emeraldDark,
                  ),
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
    required this.l10n,
    required this.weekStart,
    required this.filterMedicineId,
    required this.onPrevWeek,
    required this.onNextWeek,
    required this.onTapDay,
  });

  final AppController controller;
  final AppL10n l10n;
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
                  '${l10n.shortDateWithDay(weekStart)} – ${l10n.shortDateWithDay(end)}',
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
                      width: 66,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            l10n.weekdayShort(d.date.weekday),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: d.date == controller.today
                                  ? AppColors.teal
                                  : AppColors.inkMuted,
                            ),
                          ),
                          Text(
                            '${d.date.day} ${l10n.monthShort(d.date.month)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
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
                                  ? l10n.paused
                                  : l10n.heroRestTitle,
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
                                final medColor = Color(dose.medicine.colorHex);
                                return Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: done
                                        ? AppColors.emeraldSoft
                                        : medColor.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      Container(
                                        width: 6,
                                        height: 6,
                                        decoration: BoxDecoration(
                                          color: medColor,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        '${dose.time.format12h()} ${dose.medicine.name}${done ? ' ✓' : ''}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: done
                                              ? AppColors.emeraldDark
                                              : AppColors.ink,
                                        ),
                                      ),
                                    ],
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
  const _LegendRow({required this.l10n});

  final AppL10n l10n;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 12,
      runSpacing: 6,
      children: <Widget>[
        _LegendItem(color: AppColors.emerald, label: l10n.legendTaken),
        _LegendItem(color: AppColors.teal, label: l10n.legendTake),
        _LegendItem(color: AppColors.amber, label: l10n.legendPartial),
        _LegendItem(color: AppColors.red, label: l10n.legendMissed),
        _LegendItem(color: AppColors.slate, label: l10n.legendRest),
        _LegendItem(color: AppColors.indigo, label: l10n.legendMoved),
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
