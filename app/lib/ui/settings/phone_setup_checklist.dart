import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../state/app_controller.dart';

/// Step-by-step Tecno Pop 7 (BF6 / Android 12 Go / HiOS) background reliability checklist.
class PhoneSetupChecklistScreen extends StatelessWidget {
  const PhoneSetupChecklistScreen({super.key, required this.controller});

  final AppController controller;

  bool _isAcked(int bit) => (controller.settings.hiosChecklistMask & (1 << bit)) != 0;

  Future<void> _toggleAck(int bit) async {
    final mask = controller.settings.hiosChecklistMask ^ (1 << bit);
    await controller.updateSettings(
      controller.settings.copyWith(hiosChecklistMask: mask),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final h = controller.health;
        return Scaffold(
          appBar: AppBar(title: const Text('Phone Setup Checklist')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.tealSoft,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.teal.withValues(alpha: 0.3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Detected: ${h.manufacturer} ${h.model} (API ${h.sdkInt})',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.tealDark,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Tecno / HiOS phones aggressively pause apps in the background. Complete these quick steps once so reminders never get missed.',
                      style: TextStyle(fontSize: 13, color: AppColors.inkSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _CheckStepCard(
                title: '1. Allow Notifications',
                subtitle: 'Lets reminders & sticky cards appear on screen.',
                statusOk: h.notificationsEnabled,
                actionLabel: 'Open Notification Settings',
                onAction: () =>
                    controller.nativeBridge.openSystemSetting('notifications'),
              ),
              const SizedBox(height: 10),
              _CheckStepCard(
                title: '2. Allow Exact Alarms',
                subtitle: 'Fires reminders at the exact minute on Android 12.',
                statusOk: h.exactAlarmAllowed,
                actionLabel: 'Open Alarms & Reminders',
                onAction: () =>
                    controller.nativeBridge.openSystemSetting('exact_alarm'),
              ),
              const SizedBox(height: 10),
              _CheckStepCard(
                title: '3. Battery -> Unrestricted',
                subtitle: 'Stops Android from putting Medicine Reminder to sleep.',
                statusOk: h.batteryUnrestricted,
                actionLabel: 'Open Battery Settings',
                onAction: () =>
                    controller.nativeBridge.openSystemSetting('battery'),
              ),
              const SizedBox(height: 10),
              _ManualStepCard(
                title: '4. Phone Master -> Auto-start',
                subtitle:
                    'Open Phone Master -> Toolbox -> Auto-start Management -> enable Medicine Reminder.',
                checked: _isAcked(0),
                onToggle: () => _toggleAck(0),
                actionLabel: 'Open Phone Master',
                onAction: () =>
                    controller.nativeBridge.openSystemSetting('autostart'),
              ),
              const SizedBox(height: 10),
              _ManualStepCard(
                title: '5. Power Marathon / Battery Lab',
                subtitle:
                    'Disable Screen-off push block & Sleep Mode Optimization for this app.',
                checked: _isAcked(1),
                onToggle: () => _toggleAck(1),
                actionLabel: 'Open Power Settings',
                onAction: () =>
                    controller.nativeBridge.openSystemSetting('power_marathon'),
              ),
              const SizedBox(height: 10),
              _ManualStepCard(
                title: '6. Lock App in Recent Apps',
                subtitle:
                    'Open Recent Apps, tap the arrow/menu above Medicine Reminder, and tap the Padlock icon.',
                checked: _isAcked(2),
                onToggle: () => _toggleAck(2),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () => controller.nativeBridge.sendTestNotification(),
                icon: const Icon(Icons.notifications_active_rounded),
                label: const Text('Send Test Notification'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => controller.nativeBridge.previewFullScreenAlarm(),
                icon: const Icon(Icons.alarm_rounded),
                label: const Text('Preview Full-Screen Alarm'),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CheckStepCard extends StatelessWidget {
  const _CheckStepCard({
    required this.title,
    required this.subtitle,
    required this.statusOk,
    required this.actionLabel,
    required this.onAction,
  });

  final String title;
  final String subtitle;
  final bool statusOk;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: statusOk
              ? AppColors.emerald.withValues(alpha: 0.4)
              : AppColors.amber.withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                statusOk ? Icons.check_circle_rounded : Icons.warning_rounded,
                color: statusOk ? AppColors.emerald : AppColors.amber,
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title, style: Theme.of(context).textTheme.titleSmall),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(subtitle, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 10),
          OutlinedButton(onPressed: onAction, child: Text(actionLabel)),
        ],
      ),
    );
  }
}

class _ManualStepCard extends StatelessWidget {
  const _ManualStepCard({
    required this.title,
    required this.subtitle,
    required this.checked,
    required this.onToggle,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String subtitle;
  final bool checked;
  final VoidCallback onToggle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Checkbox(
                value: checked,
                activeColor: AppColors.emerald,
                onChanged: (_) => onToggle(),
              ),
              Expanded(
                child: Text(title, style: Theme.of(context).textTheme.titleSmall),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Text(subtitle, style: Theme.of(context).textTheme.bodyMedium),
          ),
          if (actionLabel != null && onAction != null) ...<Widget>[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
            ),
          ],
        ],
      ),
    );
  }
}
