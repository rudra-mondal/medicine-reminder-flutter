import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_colors.dart';
import '../../domain/models/calendar_models.dart';
import '../../l10n/app_strings.dart';

/// Lightweight pure CustomPainter adherence ring + streaks + per-medicine breakdown.
class AdherenceRingCard extends StatelessWidget {
  const AdherenceRingCard({
    super.key,
    required this.summary,
    required this.periodLabel,
    required this.l10n,
    required this.onExportReport,
  });

  final AdherenceSummary summary;
  final String periodLabel;
  final AppL10n l10n;
  final VoidCallback onExportReport;

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    final pct = summary.adherencePercent;
    final rate = summary.adherenceRate;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      l10n.adherenceTitle,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      periodLabel,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: onExportReport,
                icon: const Icon(LucideIcons.fileText, size: 17),
                label: Text(l10n.reportBtn),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              Semantics(
                label: '${l10n.adherenceTitle}: '
                    '${pct == null ? l10n.noDueLabel : '$pct%'}, '
                    '${l10n.statTaken} ${summary.takenCount}, '
                    '${l10n.statMissed} ${summary.missedCount}',
                child: SizedBox(
                  width: 96 *
                      MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.35),
                  height: 96 *
                      MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.35),
                  child: CustomPaint(
                    painter: _RingPainter(
                      progress: rate ?? 0,
                      hasData: rate != null,
                      trackColor: p.surfaceMuted,
                      goodColor: p.emerald,
                      midColor: p.amber,
                      lowColor: p.red,
                    ),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                pct == null ? '—' : '$pct%',
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700,
                                  color: p.ink,
                                ),
                              ),
                              Text(
                                pct == null ? l10n.noDueLabel : l10n.statTaken,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: p.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  children: <Widget>[
                    _StatRow(
                      dotColor: p.emerald,
                      label: l10n.statTaken,
                      value: '${summary.takenCount}',
                    ),
                    const SizedBox(height: 6),
                    _StatRow(
                      dotColor: p.red,
                      label: l10n.statMissed,
                      value: '${summary.missedCount}',
                    ),
                    const SizedBox(height: 6),
                    _StatRow(
                      dotColor: p.slate,
                      label: l10n.statSkipped,
                      value: '${summary.skippedCount}',
                    ),
                    const SizedBox(height: 6),
                    _StatRow(
                      dotColor: p.teal,
                      label: l10n.statRestDays,
                      value: '${summary.restDayCount}',
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              Expanded(
                child: _StreakChip(
                  icon: LucideIcons.flame,
                  iconColor: p.amber,
                  label: l10n.currentStreak,
                  value: l10n.daysCount(summary.currentStreak),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _StreakChip(
                  icon: LucideIcons.trophy,
                  iconColor: p.emerald,
                  label: l10n.bestStreak,
                  value: l10n.daysCount(summary.bestStreak),
                ),
              ),
            ],
          ),
          if (summary.perMedicine.length > 1) ...<Widget>[
            const SizedBox(height: 16),
            const Divider(),
            const SizedBox(height: 12),
            Text(l10n.byMedicine, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 10),
            for (final m in summary.perMedicine) ...<Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: Color(m.colorHex),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      m.medicineName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: p.ink,
                      ),
                    ),
                  ),
                  Text(
                    m.adherencePercent == null ? '—' : '${m.adherencePercent}%',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: p.inkSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: m.adherenceRate ?? 0,
                  minHeight: 7,
                  backgroundColor: p.surfaceMuted,
                  valueColor: AlwaysStoppedAnimation<Color>(Color(m.colorHex)),
                ),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ],
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({
    required this.dotColor,
    required this.label,
    required this.value,
  });

  final Color dotColor;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    return Row(
      children: <Widget>[
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: p.inkSecondary,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: p.ink,
          ),
        ),
      ],
    );
  }
}

class _StreakChip extends StatelessWidget {
  const _StreakChip({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: p.canvas,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 20, color: iconColor),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: p.inkMuted,
                  ),
                ),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: p.ink,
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

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.progress,
    required this.hasData,
    required this.trackColor,
    required this.goodColor,
    required this.midColor,
    required this.lowColor,
  });

  final double progress;
  final bool hasData;
  final Color trackColor;
  final Color goodColor;
  final Color midColor;
  final Color lowColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - 12) / 2;

    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..color = trackColor
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius, trackPaint);

    if (!hasData || progress <= 0) return;

    final sweepColor = progress >= 0.85
        ? goodColor
        : (progress >= 0.6 ? midColor : lowColor);
    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..color = sweepColor
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * progress.clamp(0.0, 1.0),
      false,
      arcPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.progress != progress ||
      old.hasData != hasData ||
      old.trackColor != trackColor ||
      old.goodColor != goodColor ||
      old.midColor != midColor ||
      old.lowColor != lowColor;
}
