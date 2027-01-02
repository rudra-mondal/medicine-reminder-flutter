import 'package:material_ui/material_ui.dart';

/// Theme-aware semantic color palette for Calm Clinical Light & Midnight Navy Dark modes.
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.canvas,
    required this.surface,
    required this.surfaceMuted,
    required this.border,
    required this.borderStrong,
    required this.teal,
    required this.tealDark,
    required this.tealSoft,
    required this.ink,
    required this.inkSecondary,
    required this.inkMuted,
    required this.emerald,
    required this.emeraldDark,
    required this.emeraldSoft,
    required this.slate,
    required this.slateSoft,
    required this.amber,
    required this.amberSoft,
    required this.red,
    required this.redSoft,
    required this.indigo,
    required this.indigoSoft,
    required this.wordmark,
    required this.heroIconBg,
    required this.navBorder,
    required this.toggleBg,
    required this.toggleFg,
  });

  final Color canvas;
  final Color surface;
  final Color surfaceMuted;
  final Color border;
  final Color borderStrong;
  final Color teal;
  final Color tealDark;
  final Color tealSoft;
  final Color ink;
  final Color inkSecondary;
  final Color inkMuted;
  final Color emerald;
  final Color emeraldDark;
  final Color emeraldSoft;
  final Color slate;
  final Color slateSoft;
  final Color amber;
  final Color amberSoft;
  final Color red;
  final Color redSoft;
  final Color indigo;
  final Color indigoSoft;
  final Color wordmark;
  final Color heroIconBg;
  final Color navBorder;
  final Color toggleBg;
  final Color toggleFg;

  static const AppPalette light = AppPalette(
    canvas: AppColors.canvas,
    surface: AppColors.surface,
    surfaceMuted: AppColors.surfaceMuted,
    border: AppColors.border,
    borderStrong: AppColors.borderStrong,
    teal: AppColors.teal,
    tealDark: AppColors.tealDark,
    tealSoft: AppColors.tealSoft,
    ink: AppColors.ink,
    inkSecondary: AppColors.inkSecondary,
    inkMuted: AppColors.inkMuted,
    emerald: AppColors.emerald,
    emeraldDark: AppColors.emeraldDark,
    emeraldSoft: AppColors.emeraldSoft,
    slate: AppColors.slate,
    slateSoft: AppColors.slateSoft,
    amber: AppColors.amber,
    amberSoft: AppColors.amberSoft,
    red: AppColors.red,
    redSoft: AppColors.redSoft,
    indigo: AppColors.indigo,
    indigoSoft: AppColors.indigoSoft,
    wordmark: Color(0xFF0F213B),
    heroIconBg: Color(0xFFFFFFFF),
    navBorder: Color(0xFFDCE5F0),
    toggleBg: Color(0xFFE8EEF6),
    toggleFg: Color(0xFF0F213B),
  );

  /// Cohesive Midnight Navy & Coral dark palette matching `medicine-reminder-horizontal-dark.svg`.
  static const AppPalette dark = AppPalette(
    canvas: Color(0xFF091426),
    surface: Color(0xFF0F213B),
    surfaceMuted: Color(0xFF172E4F),
    border: Color(0xFF1F3F6B),
    borderStrong: Color(0xFF2E5487),
    teal: Color(0xFFF06E53),
    tealDark: Color(0xFFFFB199),
    tealSoft: Color(0xFF2A2636),
    ink: Color(0xFFF4F7FB),
    inkSecondary: Color(0xFFCBD8E8),
    inkMuted: Color(0xFF92A9C7),
    emerald: Color(0xFF34D399),
    emeraldDark: Color(0xFF6EE7B7),
    emeraldSoft: Color(0xFF10322E),
    slate: Color(0xFF9FB3CC),
    slateSoft: Color(0xFF182C4A),
    amber: Color(0xFFFBBF24),
    amberSoft: Color(0xFF332914),
    red: Color(0xFFF87171),
    redSoft: Color(0xFF381B22),
    indigo: Color(0xFF93B4FF),
    indigoSoft: Color(0xFF1A2B52),
    wordmark: Color(0xFFFFFFFF),
    heroIconBg: Color(0xFF162E4E),
    navBorder: Color(0xFF1F3F6B),
    toggleBg: Color(0xFF1A3356),
    toggleFg: Color(0xFFFFB199),
  );

  @override
  AppPalette copyWith({
    Color? canvas,
    Color? surface,
    Color? surfaceMuted,
    Color? border,
    Color? borderStrong,
    Color? teal,
    Color? tealDark,
    Color? tealSoft,
    Color? ink,
    Color? inkSecondary,
    Color? inkMuted,
    Color? emerald,
    Color? emeraldDark,
    Color? emeraldSoft,
    Color? slate,
    Color? slateSoft,
    Color? amber,
    Color? amberSoft,
    Color? red,
    Color? redSoft,
    Color? indigo,
    Color? indigoSoft,
    Color? wordmark,
    Color? heroIconBg,
    Color? navBorder,
    Color? toggleBg,
    Color? toggleFg,
  }) {
    return AppPalette(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceMuted: surfaceMuted ?? this.surfaceMuted,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      teal: teal ?? this.teal,
      tealDark: tealDark ?? this.tealDark,
      tealSoft: tealSoft ?? this.tealSoft,
      ink: ink ?? this.ink,
      inkSecondary: inkSecondary ?? this.inkSecondary,
      inkMuted: inkMuted ?? this.inkMuted,
      emerald: emerald ?? this.emerald,
      emeraldDark: emeraldDark ?? this.emeraldDark,
      emeraldSoft: emeraldSoft ?? this.emeraldSoft,
      slate: slate ?? this.slate,
      slateSoft: slateSoft ?? this.slateSoft,
      amber: amber ?? this.amber,
      amberSoft: amberSoft ?? this.amberSoft,
      red: red ?? this.red,
      redSoft: redSoft ?? this.redSoft,
      indigo: indigo ?? this.indigo,
      indigoSoft: indigoSoft ?? this.indigoSoft,
      wordmark: wordmark ?? this.wordmark,
      heroIconBg: heroIconBg ?? this.heroIconBg,
      navBorder: navBorder ?? this.navBorder,
      toggleBg: toggleBg ?? this.toggleBg,
      toggleFg: toggleFg ?? this.toggleFg,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return AppPalette(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceMuted: Color.lerp(surfaceMuted, other.surfaceMuted, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      teal: Color.lerp(teal, other.teal, t)!,
      tealDark: Color.lerp(tealDark, other.tealDark, t)!,
      tealSoft: Color.lerp(tealSoft, other.tealSoft, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      inkSecondary: Color.lerp(inkSecondary, other.inkSecondary, t)!,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t)!,
      emerald: Color.lerp(emerald, other.emerald, t)!,
      emeraldDark: Color.lerp(emeraldDark, other.emeraldDark, t)!,
      emeraldSoft: Color.lerp(emeraldSoft, other.emeraldSoft, t)!,
      slate: Color.lerp(slate, other.slate, t)!,
      slateSoft: Color.lerp(slateSoft, other.slateSoft, t)!,
      amber: Color.lerp(amber, other.amber, t)!,
      amberSoft: Color.lerp(amberSoft, other.amberSoft, t)!,
      red: Color.lerp(red, other.red, t)!,
      redSoft: Color.lerp(redSoft, other.redSoft, t)!,
      indigo: Color.lerp(indigo, other.indigo, t)!,
      indigoSoft: Color.lerp(indigoSoft, other.indigoSoft, t)!,
      wordmark: Color.lerp(wordmark, other.wordmark, t)!,
      heroIconBg: Color.lerp(heroIconBg, other.heroIconBg, t)!,
      navBorder: Color.lerp(navBorder, other.navBorder, t)!,
      toggleBg: Color.lerp(toggleBg, other.toggleBg, t)!,
      toggleFg: Color.lerp(toggleFg, other.toggleFg, t)!,
    );
  }
}

/// Pure light Calm Clinical Teal / Emerald semantic color tokens + brightness-aware lookup.
abstract final class AppColors {
  static AppPalette of(BuildContext context) {
    final ext = Theme.of(context).extension<AppPalette>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark
        ? AppPalette.dark
        : AppPalette.light;
  }

  // Light surfaces (Pattern 2 Soft Ice cool neutrals matching the logo)
  static const canvas = Color(0xFFF4F7FA);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceMuted = Color(0xFFEDF2F7);
  static const border = Color(0xFFDCE5F0);
  static const borderStrong = Color(0xFFC2D1E2);

  // Light brand / Interactive (approved Midnight Navy & Slate Navy accents)
  static const teal = Color(0xFF1F3F6B);
  static const tealDark = Color(0xFF0F213B);
  static const tealSoft = Color(0xFFE8EEF6);

  // Light ink (WCAG AA compliant on white & #F4F7FA canvas)
  static const ink = Color(0xFF0F213B);
  static const inkSecondary = Color(0xFF475C75);
  static const inkMuted = Color(0xFF52657A);

  // Light semantic statuses (WCAG AA >= 4.5:1 text & button contrast)
  static const emerald = Color(0xFF0E9F6E);
  static const emeraldDark = Color(0xFF07724E);
  static const emeraldSoft = Color(0xFFE7F7F1);

  static const slate = Color(0xFF52657A);
  static const slateSoft = Color(0xFFEEF2F6);

  static const amber = Color(0xFF92400E);
  static const amberSoft = Color(0xFFFEF6E7);

  static const red = Color(0xFFC81E1E);
  static const redSoft = Color(0xFFFDEEEE);

  static const indigo = Color(0xFF3F51B5);
  static const indigoSoft = Color(0xFFECEFFA);

  /// Curated medicine tag colors (high readability on both light & dark surfaces).
  static const List<int> medicinePalette = <int>[
    0xFF1F3F6B, // Slate Navy (brand)
    0xFFF06E53, // Coral Tablet (brand)
    0xFF0E9F6E, // Emerald
    0xFF2563EB, // Calm Blue
    0xFF7C3AED, // Soft Violet
    0xFFD97706, // Warm Amber
    0xFFDB2777, // Rose
    0xFF0891B2, // Cyan
  ];
}
