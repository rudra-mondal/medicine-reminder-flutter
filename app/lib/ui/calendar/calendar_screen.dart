import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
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
    final p = AppColors.of(context);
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
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                Text(
                  l10n.navCalendar,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    if (!_isOnCurrentPeriod)
                      TextButton.icon(
                        onPressed: _jumpToToday,
                        style: TextButton.styleFrom(
                          backgroundColor: p.tealSoft,
                          foregroundColor: p.tealDark,
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        icon: const Icon(LucideIcons.calendarCheck, size: 17),
                        label: Text(l10n.jumpToToday),
                      ),
                    SegmentedButton<bool>(
                      segments: <ButtonSegment<bool>>[
                        ButtonSegment<bool>(
                          value: false,
                          label: Text(l10n.viewMonth),
                        ),
                        ButtonSegment<bool>(
                          value: true,
                          label: Text(l10n.viewWeek),
                        ),
                      ],
                      selected: <bool>{_weekMode},
                      onSelectionChanged: (sel) =>
                          setState(() => _weekMode = sel.first),
                    ),
                  ],
                ),
              ],
            ),
            if (ctrl.activeMedicines.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: <Widget>[
                    _FilterChip(
                      label: l10n.allMedicines,
                      dotColor: p.teal,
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
    final p = AppColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? dotColor.withValues(alpha: 0.16) : p.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: selected ? dotColor : p.border,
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
                  color: selected ? p.ink : p.inkSecondary,
                ),
              ),
            ],
          ),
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
    final p = AppColors.of(context);
    final headers = l10n.weekHeaders(weekStart);
    final baseMonth = controller.today.firstOfMonth;

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: p.border),
      ),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              IconButton(
                onPressed: onPrevMonth,
                icon: const Icon(LucideIcons.chevronLeft),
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
                icon: const Icon(LucideIcons.chevronRight),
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
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: p.inkMuted,
                          ),
                        ),
                      ),
                    ))
                .toList(),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 318 *
                MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.45),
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
    final p = AppColors.of(context);
    final bg = switch (summary.status) {
      DayStatus.allTaken => p.emeraldSoft,
      DayStatus.missed => p.redSoft,
      DayStatus.overdue || DayStatus.partial => p.amberSoft,
      DayStatus.takeToday || DayStatus.upcomingTake => p.tealSoft,
      DayStatus.skipped => p.slateSoft,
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

    final semanticsLabel = '${summary.date.iso}, ${summary.status.name}, '
        '${summary.takenCount}/${summary.totalCount}';

    return Opacity(
      opacity: inMonth ? 1.0 : 0.35,
      child: Semantics(
        button: true,
        label: semanticsLabel,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
          margin: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: inMonth ? bg : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: isToday
                ? Border.all(color: p.teal, width: 1.8)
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
                      color: isToday ? p.tealDark : p.ink,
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
                              style: TextStyle(
                                fontSize: 7.5,
                                fontWeight: FontWeight.w700,
                                color: p.inkSecondary,
                                height: 1,
                              ),
                            ),
                          ],
                        ],
                      ),
                    )
                  else if (summary.status == DayStatus.paused)
                    Icon(
                      LucideIcons.pause,
                      size: 10,
                      color: p.inkMuted,
                    )
                  else
                    Container(
                      width: 8,
                      height: 2,
                      decoration: BoxDecoration(
                        color: p.slate.withValues(alpha: 0.28),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                ],
              ),
              if (summary.status == DayStatus.allTaken)
                Positioned(
                  top: 3,
                  left: 3,
                  child: Icon(
                    LucideIcons.check,
                    size: 10,
                    color: p.emeraldDark,
                  ),
                ),
              if (summary.hasOverride)
                Positioned(
                  top: 3,
                  right: 3,
                  child: Icon(
                    LucideIcons.arrowLeftRight,
                    size: 10,
                    color: p.indigo,
                  ),
                ),
            ],
          ),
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
    final p = AppColors.of(context);
    final end = weekStart.addDays(6);
    final days = controller.summariesForRange(
      weekStart,
      end,
      filterMedicineId: filterMedicineId,
    );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: p.border),
      ),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              IconButton(
                onPressed: onPrevWeek,
                icon: const Icon(LucideIcons.chevronLeft),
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
                icon: const Icon(LucideIcons.chevronRight),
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
                      width: 84,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            l10n.weekdayShort(d.date.weekday),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: d.date == controller.today
                                  ? p.tealDark
                                  : p.inkMuted,
                            ),
                          ),
                          Text(
                            '${d.date.day} ${l10n.monthShort(d.date.month)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: p.ink,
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
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: p.slate,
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
                                        ? p.emeraldSoft
                                        : medColor.withValues(alpha: 0.16),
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
                                      Flexible(
                                        child: Text(
                                          '${dose.time.format12h()} ${dose.medicine.name}${done ? ' ✓' : ''}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: done
                                                ? p.emeraldDark
                                                : p.ink,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }).toList(),
                            ),
                    ),
                    if (d.hasOverride)
                      Icon(
                        d.doses.any((x) => x.isOverrideExtra)
                            ? LucideIcons.circlePlus
                            : (d.doses.any((x) => x.isShiftedIn)
                                ? LucideIcons.arrowLeftRight
                                : LucideIcons.calendarX),
                        size: 16,
                        color: p.indigo,
                      ),
                    Icon(
                      LucideIcons.chevronRight,
                      color: p.inkMuted,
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
    final p = AppColors.of(context);
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 12,
      runSpacing: 6,
      children: <Widget>[
        _LegendItem(color: p.emerald, label: l10n.legendTaken),
        _LegendItem(color: p.teal, label: l10n.legendTake),
        _LegendItem(color: p.amber, label: l10n.legendPartial),
        _LegendItem(color: p.red, label: l10n.legendMissed),
        _LegendItem(color: p.slate, label: l10n.legendRest),
        _LegendItem(color: p.indigo, label: l10n.legendMoved),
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
    final p = AppColors.of(context);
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
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: p.inkSecondary,
          ),
        ),
      ],
    );
  }
}
