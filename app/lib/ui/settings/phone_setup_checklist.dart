import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_colors.dart';
import '../../l10n/app_strings.dart';
import '../../state/app_controller.dart';

/// Multi-vendor Bangladesh phone setup checklist auto-detecting manufacturer.
/// Supports Tecno/Infinix/Itel, Xiaomi/Redmi/POCO, Realme/Oppo/OnePlus, Samsung, Vivo/iQOO, Stock.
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

  static VendorGuide resolveVendorGuide(String manufacturer, AppL10n l10n) {
    final m = manufacturer.toLowerCase();
    final bn = l10n.isBangla;

    if (m.contains('tecno') || m.contains('infinix') || m.contains('itel')) {
      return VendorGuide(
        brandLabel: bn ? 'Tecno / Infinix / Itel (HiOS/XOS)' : 'Tecno / Infinix / Itel (HiOS / XOS)',
        intro: bn
            ? 'এই ফোনগুলো ব্যাকগ্রাউন্ড অ্যাপ বন্ধ করে দেয়। নিচের ধাপগুলো একবার করে নিলে রিমাইন্ডার কখনো মিস হবে না।'
            : 'HiOS / XOS phones aggressively pause background apps. Complete these steps once so reminders never miss.',
        step4Title: bn ? '4. Phone Master -> Auto-start চালু করুন' : '4. Phone Master -> Auto-start',
        step4Desc: bn
            ? 'Phone Master -> Toolbox -> Auto-start Management-এ গিয়ে এই অ্যাপটি চালু করে দিন।'
            : 'Open Phone Master -> Toolbox -> Auto-start Management -> enable Medicine Reminder.',
        step4Btn: bn ? 'Phone Master খুলুন' : 'Open Phone Master',
        step5Title: bn ? '5. Power Marathon / Battery Lab' : '5. Power Marathon / Battery Lab',
        step5Desc: bn
            ? 'Screen-off push block এবং Sleep Mode Optimization বন্ধ রাখুন।'
            : 'Disable Screen-off push block & Sleep Mode Optimization for this app.',
        step5Btn: bn ? 'Power Settings খুলুন' : 'Open Power Settings',
        step6Desc: bn
            ? 'Recent Apps খুলে এই অ্যাপের উপরের মেনু/অ্যারো চেপে তালা (Lock) আইকনে ট্যাপ করুন।'
            : 'Open Recent Apps, tap the arrow/menu above Medicine Reminder, and tap the Padlock icon.',
      );
    }

    if (m.contains('xiaomi') || m.contains('redmi') || m.contains('poco')) {
      return VendorGuide(
        brandLabel: bn ? 'Xiaomi / Redmi / POCO (HyperOS/MIUI)' : 'Xiaomi / Redmi / POCO (HyperOS / MIUI)',
        intro: bn
            ? 'MIUI/HyperOS ফোনে ঠিক সময়ে অ্যালার্ম পেতে Autostart ও No Restrictions চালু করা জরুরি।'
            : 'MIUI/HyperOS kills background timers unless Autostart and No Restrictions are enabled.',
        step4Title: bn ? '4. Background Autostart চালু করুন' : '4. Enable Autostart',
        step4Desc: bn
            ? 'App Info -> Autostart (বা Background autostart) অপশনটি চালু করুন।'
            : 'Open App Info -> Autostart (or Background autostart) and toggle it ON.',
        step4Btn: bn ? 'Autostart খুলুন' : 'Open Autostart Settings',
        step5Title: bn ? '5. Battery Saver -> No restrictions' : '5. Battery Saver -> No restrictions',
        step5Desc: bn
            ? 'App Info -> Battery saver-এ গিয়ে "No restrictions" বেছে নিন।'
            : 'Open App Info -> Battery saver and choose "No restrictions".',
        step5Btn: bn ? 'App Info খুলুন' : 'Open App Info',
        step6Desc: bn
            ? 'Recent Apps-এ এই অ্যাপটি চেপে ধরে তালা (Lock) আইকনে ট্যাপ করুন।'
            : 'Open Recent Apps, long-press Medicine Reminder, and tap the Lock icon.',
      );
    }

    if (m.contains('realme') || m.contains('oppo') || m.contains('oneplus')) {
      return VendorGuide(
        brandLabel: bn ? 'Realme / Oppo / OnePlus (ColorOS/Realme UI)' : 'Realme / Oppo / OnePlus (ColorOS / Realme UI)',
        intro: bn
            ? 'ColorOS / Realme UI ফোনে রিমাইন্ডার সচল রাখতে Auto-launch ও Background activity চালু রাখুন।'
            : 'ColorOS / Realme UI / OxygenOS require Auto-launch and background activity enabled.',
        step4Title: bn ? '4. Auto-launch চালু করুন' : '4. Allow Auto-launch',
        step4Desc: bn
            ? 'App Info -> Battery usage -> Allow auto-launch এবং Allow background activity চালু করুন।'
            : 'Go to App Info -> Battery usage -> turn ON Allow auto-launch & Allow background activity.',
        step4Btn: bn ? 'App Info খুলুন' : 'Open App Info',
        step5Title: bn ? '5. Sleep Standby Optimization বন্ধ করুন' : '5. Disable Sleep Optimization',
        step5Desc: bn
            ? 'Battery -> More settings -> Sleep standby optimization বন্ধ রাখুন।'
            : 'Battery -> More settings -> turn off Sleep standby optimization.',
        step5Btn: bn ? 'Battery Settings খুলুন' : 'Open Battery Settings',
        step6Desc: bn
            ? 'Recent Apps খুলে তিন-ডট মেনু থেকে এই অ্যাপটি Lock করে দিন।'
            : 'Open Recent Apps -> tap the 3-dot menu above the app -> tap Lock.',
      );
    }

    if (m.contains('samsung')) {
      return VendorGuide(
        brandLabel: bn ? 'Samsung (One UI)' : 'Samsung (One UI)',
        intro: bn
            ? 'One UI অ্যাপগুলোকে Deep sleep-এ পাঠাতে পারে। নিচের সেটিংস দেখে নিন।'
            : 'One UI may put unused apps to Deep Sleep. Check these settings once.',
        step4Title: bn ? '4. Never Sleeping Apps-এ যোগ করুন' : '4. Add to Never Sleeping Apps',
        step4Desc: bn
            ? 'Device care -> Battery -> Background usage limits -> Never sleeping apps-এ এই অ্যাপ যোগ করুন।'
            : 'Settings -> Device care -> Battery -> Background usage limits -> Never sleeping apps -> add this app.',
        step4Btn: bn ? 'Battery Settings খুলুন' : 'Open Battery Settings',
        step5Title: bn ? '5. Battery -> Unrestricted' : '5. Set Battery to Unrestricted',
        step5Desc: bn
            ? 'App Info -> Battery -> Unrestricted বেছে নিন।'
            : 'Open App Info -> Battery -> choose Unrestricted.',
        step5Btn: bn ? 'App Info খুলুন' : 'Open App Info',
        step6Desc: bn
            ? 'Recent Apps-এ অ্যাপ আইকন ট্যাপ করে "Keep open" বেছে নিন।'
            : 'In Recent Apps, tap the app icon -> tap "Keep open".',
      );
    }

    if (m.contains('vivo') || m.contains('iqoo')) {
      return VendorGuide(
        brandLabel: bn ? 'Vivo / iQOO (FuntouchOS)' : 'Vivo / iQOO (FuntouchOS)',
        intro: bn
            ? 'FuntouchOS-এ অ্যালার্ম ঠিক সময়ে পেতে Autostart এবং High background power চালু রাখুন।'
            : 'FuntouchOS needs Autostart and unrestricted background power for reliable alarms.',
        step4Title: bn ? '4. Autostart চালু করুন' : '4. Enable Autostart',
        step4Desc: bn
            ? 'Settings -> Apps -> Autostart (বা iManager) থেকে এই অ্যাপ চালু করুন।'
            : 'Open Settings -> Apps -> Autostart (or iManager) and enable Medicine Reminder.',
        step4Btn: bn ? 'Autostart খুলুন' : 'Open Settings',
        step5Title: bn ? '5. Background power consumption' : '5. Allow Background Power',
        step5Desc: bn
            ? 'App Info -> Battery -> Background power consumption -> Unrestricted রাখুন।'
            : 'App Info -> Battery -> Background power consumption -> select Unrestricted.',
        step5Btn: bn ? 'Battery Settings খুলুন' : 'Open Battery Settings',
        step6Desc: bn
            ? 'Recent Apps-এ নিচে টেনে অথবা মেনু থেকে অ্যাপটি Lock করে দিন।'
            : 'Open Recent Apps and lock Medicine Reminder so it stays protected.',
      );
    }

    return VendorGuide(
      brandLabel: bn ? 'Walton / Symphony / Android ফোন' : '$manufacturer (Android)',
      intro: bn
          ? 'সবসময় ঠিক সময়ে রিমাইন্ডার পেতে নিচের ধাপগুলো একবার দেখে নিন।'
          : 'Complete these quick steps once so reminders always fire right on time.',
      step4Title: bn ? '4. ব্যাকগ্রাউন্ড চালু রাখুন' : '4. Allow Background Activity',
      step4Desc: bn
          ? 'App Info -> Battery -> Unrestricted / Background activity চালু রাখুন।'
          : 'Open App Info -> Battery -> ensure background activity is allowed.',
      step4Btn: bn ? 'App Info খুলুন' : 'Open App Info',
      step5Title: bn ? '5. ব্যাটারি সেভার ব্যতিক্রম' : '5. Check Battery Saver',
      step5Desc: bn
          ? 'কোনো ক্লিনার বা ব্যাটারি সেভার অ্যাপে Medicine Reminder হোয়াইটলিস্টে রাখুন।'
          : 'Whitelist Medicine Reminder inside any phone cleaner or battery saver app.',
      step5Btn: bn ? 'Battery Settings খুলুন' : 'Open Battery Settings',
      step6Desc: bn
          ? 'প্রয়োজনে Recent Apps-এ অ্যাপটি Lock করে রাখুন।'
          : 'If your phone supports it, lock Medicine Reminder in Recent Apps.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final h = controller.health;
        final l10n = controller.l10n;
        final bn = l10n.isBangla;
        final guide = resolveVendorGuide(h.manufacturer, l10n);

        final p = AppColors.of(context);
        return Scaffold(
          appBar: AppBar(title: Text(l10n.phoneChecklistTitle)),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: p.tealSoft,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: p.teal.withValues(alpha: 0.3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${guide.brandLabel} • ${h.model}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: p.tealDark,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      guide.intro,
                      style: TextStyle(fontSize: 13, color: p.inkSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _CheckStepCard(
                title: bn ? '1. নোটিফিকেশন চালু করুন' : '1. Allow Notifications',
                subtitle: bn
                    ? 'স্ক্রিনে রিমাইন্ডার দেখানোর জন্য এটি চালু থাকা জরুরি।'
                    : 'Lets reminders & sticky cards appear on screen.',
                statusOk: h.notificationsEnabled,
                actionLabel: bn ? 'Notification Settings খুলুন' : 'Open Notification Settings',
                onAction: () =>
                    controller.nativeBridge.openSystemSetting('notifications'),
              ),
              const SizedBox(height: 10),
              _CheckStepCard(
                title: bn ? '2. Exact Alarm অনুমতি দিন' : '2. Allow Exact Alarms',
                subtitle: bn
                    ? 'ঠিক নির্দিষ্ট মিনিটেই অ্যালার্ম বাজতে সাহায্য করে।'
                    : 'Fires reminders at the exact minute on Android 12+.',
                statusOk: h.exactAlarmAllowed,
                actionLabel: bn ? 'Alarms & Reminders খুলুন' : 'Open Alarms & Reminders',
                onAction: () =>
                    controller.nativeBridge.openSystemSetting('exact_alarm'),
              ),
              const SizedBox(height: 10),
              if (h.sdkInt >= 34) ...<Widget>[
                _CheckStepCard(
                  title: bn
                      ? '2b. ফুল-স্ক্রিন অ্যালার্ম অনুমতি'
                      : '2b. Full-Screen Alarm Permission',
                  subtitle: bn
                      ? 'লক স্ক্রিনে অ্যালার্ম দেখানোর জন্য এটি চালু রাখুন (Android 14+)।'
                      : 'Allows the wake-up alarm screen to appear over the lock screen (Android 14+).',
                  statusOk: h.fullScreenIntentAllowed,
                  actionLabel: bn ? 'Full-Screen Intent খুলুন' : 'Open Full-Screen Setting',
                  onAction: () =>
                      controller.nativeBridge.openSystemSetting('full_screen_intent'),
                ),
                const SizedBox(height: 10),
              ],
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: p.border),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(LucideIcons.info, size: 19, color: p.tealDark),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            l10n.batteryGuideTitle,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: p.ink,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            l10n.batteryGuideBody,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: p.inkSecondary,
                              height: 1.38,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              _CheckStepCard(
                title: bn ? '3. Battery -> Unrestricted' : '3. Battery -> Unrestricted',
                subtitle: bn
                    ? 'ফোন যেন ব্যাকগ্রাউন্ডে এই অ্যাপ বন্ধ না করে দেয়।'
                    : 'Stops Android from putting Medicine Reminder to sleep.',
                statusOk: h.batteryUnrestricted,
                actionLabel: bn ? 'Battery Settings খুলুন' : 'Open Battery Settings',
                onAction: () =>
                    controller.nativeBridge.openSystemSetting('battery'),
              ),
              const SizedBox(height: 10),
              _ManualStepCard(
                title: guide.step4Title,
                subtitle: guide.step4Desc,
                checked: _isAcked(0),
                onToggle: () => _toggleAck(0),
                actionLabel: guide.step4Btn,
                onAction: () =>
                    controller.nativeBridge.openSystemSetting('autostart'),
              ),
              const SizedBox(height: 10),
              _ManualStepCard(
                title: guide.step5Title,
                subtitle: guide.step5Desc,
                checked: _isAcked(1),
                onToggle: () => _toggleAck(1),
                actionLabel: guide.step5Btn,
                onAction: () =>
                    controller.nativeBridge.openSystemSetting('power_marathon'),
              ),
              const SizedBox(height: 10),
              _ManualStepCard(
                title: bn ? '6. Recent Apps-এ Lock করুন' : '6. Lock App in Recent Apps',
                subtitle: guide.step6Desc,
                checked: _isAcked(2),
                onToggle: () => _toggleAck(2),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () async {
                  final ok = await controller.nativeBridge.sendTestNotification();
                  if (!ok && context.mounted) {
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          duration: const Duration(seconds: 2),
                          content: Text(l10n.testNotifBlocked),
                        ),
                      );
                  }
                },
                icon: const Icon(LucideIcons.bellRing),
                label: Text(
                  bn ? 'টেস্ট নোটিফিকেশন পাঠান' : 'Send Test Notification',
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => controller.nativeBridge.previewFullScreenAlarm(
                  snoozeMinutes: controller.settings.defaultSnoozeMinutes,
                ),
                icon: const Icon(LucideIcons.alarmClock),
                label: Text(
                  bn ? 'ফুল-স্ক্রিন অ্যালার্ম দেখুন' : 'Preview Full-Screen Alarm',
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class VendorGuide {
  const VendorGuide({
    required this.brandLabel,
    required this.intro,
    required this.step4Title,
    required this.step4Desc,
    required this.step4Btn,
    required this.step5Title,
    required this.step5Desc,
    required this.step5Btn,
    required this.step6Desc,
  });

  final String brandLabel;
  final String intro;
  final String step4Title;
  final String step4Desc;
  final String step4Btn;
  final String step5Title;
  final String step5Desc;
  final String step5Btn;
  final String step6Desc;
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
    final p = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: statusOk
              ? p.emerald.withValues(alpha: 0.4)
              : p.amber.withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                statusOk ? LucideIcons.circleCheck : LucideIcons.triangleAlert,
                color: statusOk ? p.emerald : p.amber,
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
    final p = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Checkbox(
                value: checked,
                activeColor: p.emerald,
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
