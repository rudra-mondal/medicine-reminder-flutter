import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/theme/app_colors.dart';
import '../../state/app_controller.dart';
import '../common/brand_mark.dart';

/// Calm 3-step first-run welcome covering offline privacy, medical disclaimer,
/// EN/BN & light/dark quick pick, and optional notification setup.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({
    super.key,
    required this.controller,
    this.isReplay = false,
  });

  final AppController controller;
  final bool isReplay;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  int _step = 0;
  bool _notifRequested = false;

  Future<void> _finish() async {
    if (widget.isReplay) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    await widget.controller.completeOnboarding();
  }

  Future<void> _requestNotif() async {
    final granted =
        await widget.controller.nativeBridge.requestNotificationPermission();
    if (granted && mounted) {
      await widget.controller.onAppResumed();
    }
    if (mounted) setState(() => _notifRequested = true);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final p = AppColors.of(context);
        final l10n = widget.controller.l10n;
        final s = widget.controller.settings;
        final notifOk =
            widget.controller.health.notificationsEnabled && _notifRequested;

        return Scaffold(
          body: SafeArea(
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                  child: Row(
                    children: <Widget>[
                      if (widget.isReplay)
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(LucideIcons.x),
                        )
                      else
                        const SizedBox(width: 48),
                      Expanded(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: List<Widget>.generate(3, (i) {
                            final active = i == _step;
                            return AnimatedContainer(
                              duration: const Duration(milliseconds: 220),
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              width: active ? 28 : 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: active ? p.teal : p.borderStrong,
                                borderRadius: BorderRadius.circular(8),
                              ),
                            );
                          }),
                        ),
                      ),
                      TextButton(
                        onPressed: _finish,
                        child: Text(l10n.welcomeSkip),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: switch (_step) {
                          0 => _buildStep1(context, p, l10n),
                          1 => _buildStep2(context, p, l10n, s.localeCode, s.isDarkMode),
                          _ => _buildStep3(context, p, l10n, notifOk),
                        },
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Row(
                      children: <Widget>[
                        if (_step > 0) ...<Widget>[
                          OutlinedButton.icon(
                            onPressed: () => setState(() => _step--),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 52),
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                            ),
                            icon: const Icon(LucideIcons.arrowLeft, size: 18),
                            label: Text(l10n.welcomeBack),
                          ),
                          const SizedBox(width: 12),
                        ],
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () {
                              if (_step < 2) {
                                setState(() => _step++);
                              } else {
                                _finish();
                              }
                            },
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(52),
                            ),
                            icon: Icon(
                              _step < 2
                                  ? LucideIcons.arrowRight
                                  : LucideIcons.check,
                              size: 19,
                            ),
                            label: Text(
                              _step < 2
                                  ? l10n.welcomeNext
                                  : l10n.welcomeGetStarted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildStep1(BuildContext context, AppPalette p, dynamic l10n) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const Center(child: BrandAppIcon(size: 84, borderRadius: 24)),
        const SizedBox(height: 18),
        Text(
          'Medicine Reminder',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 8),
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: p.emeraldSoft,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(LucideIcons.shieldCheck, size: 16, color: p.emeraldDark),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    l10n.welcomeOfflineBadge as String,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: p.emeraldDark,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 22),
        Text(
          l10n.welcomeStep1Title as String,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        Text(
          l10n.welcomeStep1Body as String,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: p.inkSecondary,
              ),
        ),
        const SizedBox(height: 20),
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
              Icon(LucideIcons.info, size: 20, color: p.amber),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      l10n.medicalDisclaimerTitle as String,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: p.ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.medicalDisclaimerBody as String,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: p.inkSecondary,
                            height: 1.4,
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStep2(
    BuildContext context,
    AppPalette p,
    dynamic l10n,
    String localeCode,
    bool isDarkMode,
  ) {
    final s = widget.controller.settings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Center(
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: p.tealSoft,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Icon(LucideIcons.slidersHorizontal, size: 34, color: p.tealDark),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          l10n.welcomeStep2Title as String,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        Text(
          l10n.welcomeStep2Body as String,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: p.inkSecondary,
              ),
        ),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: p.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                l10n.languageLabel as String,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 10),
              SegmentedButton<String>(
                segments: const <ButtonSegment<String>>[
                  ButtonSegment<String>(value: 'en', label: Text('English')),
                  ButtonSegment<String>(value: 'bn', label: Text('বাংলা')),
                ],
                selected: <String>{localeCode},
                onSelectionChanged: (sel) => widget.controller.updateSettings(
                  s.copyWith(localeCode: sel.first),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                l10n.themeLabel as String,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 10),
              SegmentedButton<String>(
                segments: <ButtonSegment<String>>[
                  ButtonSegment<String>(
                    value: 'light',
                    icon: const Icon(LucideIcons.sun, size: 17),
                    label: Text(l10n.themeLight as String),
                  ),
                  ButtonSegment<String>(
                    value: 'dark',
                    icon: const Icon(LucideIcons.moon, size: 17),
                    label: Text(l10n.themeDark as String),
                  ),
                ],
                selected: <String>{isDarkMode ? 'dark' : 'light'},
                onSelectionChanged: (sel) => widget.controller.updateSettings(
                  s.copyWith(themeMode: sel.first),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStep3(
    BuildContext context,
    AppPalette p,
    dynamic l10n,
    bool notifOk,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Center(
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: p.emeraldSoft,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Icon(LucideIcons.bellRing, size: 34, color: p.emeraldDark),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          l10n.welcomeStep3Title as String,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        Text(
          l10n.welcomeStep3Body as String,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: p.inkSecondary,
              ),
        ),
        const SizedBox(height: 24),
        FilledButton.tonalIcon(
          onPressed: notifOk ? null : _requestNotif,
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
          ),
          icon: Icon(
            notifOk ? LucideIcons.check : LucideIcons.bell,
            size: 19,
          ),
          label: Text(
            notifOk
                ? l10n.welcomeNotificationsOn as String
                : l10n.welcomeAllowNotifications as String,
          ),
        ),
      ],
    );
  }
}
