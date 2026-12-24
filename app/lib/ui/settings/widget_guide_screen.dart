import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';

class WidgetGuideScreen extends StatelessWidget {
  const WidgetGuideScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Home Screen Widgets')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: const <Widget>[
          _InfoBanner(
            text:
                'To add a widget: press & hold an empty spot on your phone home screen, tap "Widgets", and choose "Medicine Reminder".',
          ),
          SizedBox(height: 16),
          _WidgetPreviewCard(
            size: '1×1 / 2×1',
            title: 'Medicine Badge',
            description:
                'Ultra-compact colored icon tile showing at a glance whether today is TAKE (number), DONE (✓), or REST (—).',
            icon: Icons.check_circle_outline_rounded,
          ),
          SizedBox(height: 12),
          _WidgetPreviewCard(
            size: '2×2 / 3×1',
            title: 'Today Status & Check-Off',
            description:
                'Big bold TAKE TODAY vs REST DAY banner with the next medicine name, meal cue, and a direct MARK TAKEN button.',
            icon: Icons.today_rounded,
          ),
          SizedBox(height: 12),
          _WidgetPreviewCard(
            size: '4×2',
            title: 'Today & Tomorrow Schedule',
            description:
                'Interactive checklist of today\'s doses (tap a row to mark Taken immediately) plus a Tomorrow preview line.',
            icon: Icons.checklist_rounded,
          ),
          SizedBox(height: 12),
          _WidgetPreviewCard(
            size: '4×1',
            title: 'Weekly Pattern Strip',
            description:
                '7-day strip displaying your alternating take/skip pattern across the whole week with Today highlighted.',
            icon: Icons.view_week_rounded,
          ),
          SizedBox(height: 16),
          _InfoBanner(
            isNote: true,
            text:
                'Android 12 (Go edition) tip: Some stock Go launchers restrict home screen widgets. If "Widgets" does not appear on Tecno Pop 7, a lightweight launcher like Lawnchair or Nova enables all 4 widgets cleanly.',
          ),
        ],
      ),
    );
  }
}

class _WidgetPreviewCard extends StatelessWidget {
  const _WidgetPreviewCard({
    required this.size,
    required this.title,
    required this.description,
    required this.icon,
  });

  final String size;
  final String title;
  final String description;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: AppColors.tealSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: AppColors.tealDark, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        title,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        size,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.inkSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(description, style: Theme.of(context).textTheme.bodyMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoBanner extends StatelessWidget {
  const _InfoBanner({required this.text, this.isNote = false});

  final String text;
  final bool isNote;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isNote ? AppColors.amberSoft : AppColors.tealSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: isNote ? AppColors.ink : AppColors.tealDark,
          height: 1.4,
        ),
      ),
    );
  }
}
