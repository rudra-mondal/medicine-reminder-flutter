import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/theme/app_colors.dart';
import '../../core/time/date_formatters.dart';
import '../../core/time/date_key.dart';
import '../../state/app_controller.dart';

/// Offline Doctor Visit Summary sheet exporting formatted `.txt` and formula-safe `.csv`.
Future<void> showDoctorReportSheet(
  BuildContext context, {
  required AppController controller,
  String? filterMedicineId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _DoctorReportBody(
      controller: controller,
      filterMedicineId: filterMedicineId,
    ),
  );
}

class _DoctorReportBody extends StatefulWidget {
  const _DoctorReportBody({
    required this.controller,
    this.filterMedicineId,
  });

  final AppController controller;
  final String? filterMedicineId;

  @override
  State<_DoctorReportBody> createState() => _DoctorReportBodyState();
}

class _DoctorReportBodyState extends State<_DoctorReportBody> {
  int _rangeDays = 30;
  bool _exporting = false;
  String? _statusMessage;

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    final l10n = widget.controller.l10n;
    final end = widget.controller.today;
    final start = end.addDays(-(_rangeDays - 1));
    final stats = widget.controller.adherenceForRange(
      start,
      end,
      filterMedicineId: widget.filterMedicineId,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            l10n.doctorReportTitle,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          Text(
            l10n.isBangla
                ? 'ডাক্তার দেখানোর জন্য সহজ রিপোর্ট — অফলাইনে Documents/MedicineReminder/reports/ ফোল্ডারে সেভ হয়।'
                : 'Export a clean summary for your doctor — saved offline to Documents/MedicineReminder/reports/.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            children: <int>[7, 30, 90].map((d) {
              final selected = _rangeDays == d;
              return ChoiceChip(
                label: Text(l10n.isBangla ? 'শেষ $d দিন' : 'Last $d days'),
                selected: selected,
                selectedColor: p.tealSoft,
                onSelected: (_) => setState(() => _rangeDays = d),
              );
            }).toList(),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.canvas,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: p.border),
            ),
            child: Text(
              l10n.isBangla
                  ? '${l10n.shortDateWithDay(start)} – ${l10n.shortDateWithDay(end)}\n'
                      'নিয়মিত খাওয়া: ${stats.adherencePercent == null ? 'প্রযোজ্য নয়' : '${stats.adherencePercent}%'}  •  '
                      '${l10n.statTaken}: ${stats.takenCount}  •  ${l10n.statMissed}: ${stats.missedCount}  •  ${l10n.statSkipped}: ${stats.skippedCount}'
                  : '${DateFormatters.mediumDate(start)} – ${DateFormatters.mediumDate(end)}\n'
                      'Adherence: ${stats.adherencePercent == null ? 'N/A' : '${stats.adherencePercent}%'}  •  '
                      'Taken: ${stats.takenCount}  •  Missed: ${stats.missedCount}  •  Skipped: ${stats.skippedCount}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: p.ink,
                height: 1.45,
              ),
            ),
          ),
          if (_statusMessage != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              _statusMessage!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: p.emeraldDark,
              ),
            ),
          ],
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: _exporting ? null : () => _export(start, end, shareText: true),
            icon: const Icon(LucideIcons.share2),
            label: Text(
              _exporting
                  ? (l10n.isBangla ? 'তৈরি হচ্ছে...' : 'Generating...')
                  : (l10n.isBangla ? 'টেক্সট রিপোর্ট সেভ ও শেয়ার করুন' : 'Save & Share Text Summary'),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _exporting ? null : () => _export(start, end, shareText: false),
            icon: const Icon(LucideIcons.table),
            label: Text(
              l10n.isBangla ? '.CSV ফাইল সেভ ও শেয়ার করুন' : 'Save & Share Spreadsheet (.CSV)',
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _export(
    DateKey start,
    DateKey end, {
    required bool shareText,
  }) async {
    setState(() => _exporting = true);
    try {
      final res = await widget.controller.generateDoctorReport(
        start: start,
        end: end,
        filterMedicineId: widget.filterMedicineId,
      );
      if (!mounted) return;
      setState(() {
        _statusMessage = shareText
            ? (res.savedTextPath != null
                ? (widget.controller.l10n.isBangla ? 'সেভ হয়েছে: ${res.savedTextPath}' : 'Saved to ${res.savedTextPath}')
                : (widget.controller.l10n.isBangla ? 'শেয়ার করার জন্য তৈরি' : 'Ready to share'))
            : (res.savedCsvPath != null
                ? (widget.controller.l10n.isBangla ? 'সেভ হয়েছে: ${res.savedCsvPath}' : 'Saved to ${res.savedCsvPath}')
                : (widget.controller.l10n.isBangla ? 'শেয়ার করার জন্য তৈরি' : 'Ready to share'));
      });
      await SharePlus.instance.share(
        ShareParams(
          text: shareText ? res.textContent : res.csvContent,
          subject: widget.controller.l10n.doctorReportTitle,
        ),
      );
    } on Object {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 2),
            content: Text(
              widget.controller.l10n.isBangla
                  ? 'রিপোর্ট শেয়ার করা যায়নি।'
                  : 'Could not share report right now.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }
}
