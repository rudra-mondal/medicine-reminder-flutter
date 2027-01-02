import 'package:material_ui/material_ui.dart';
import 'app_colors.dart';

/// Light (Calm Clinical Teal) & Dark (Midnight Navy & Coral) Material 3 themes
/// tuned for older-eye readability and 60 Hz low-RAM rendering.
abstract final class AppTheme {
  static const String fontFamily = 'PlusJakartaSans';
  static const String banglaFontFamily = 'HindSiliguri';

  static ThemeData light({String localeCode = 'en'}) =>
      _build(brightness: Brightness.light, palette: AppPalette.light, localeCode: localeCode);

  static ThemeData dark({String localeCode = 'en'}) =>
      _build(brightness: Brightness.dark, palette: AppPalette.dark, localeCode: localeCode);

  static ThemeData _build({
    required Brightness brightness,
    required AppPalette palette,
    required String localeCode,
  }) {
    final isDark = brightness == Brightness.dark;
    final activeFont = localeCode == 'bn' ? banglaFontFamily : fontFamily;
    final fallbackFonts = localeCode == 'bn'
        ? const <String>[fontFamily]
        : const <String>[banglaFontFamily];

    final colorScheme = isDark
        ? ColorScheme(
            brightness: Brightness.dark,
            primary: palette.tealDark, // #FFB199 Warm Peach for crisp contrast
            onPrimary: const Color(0xFF0F213B),
            primaryContainer: palette.tealSoft,
            onPrimaryContainer: palette.tealDark,
            secondary: palette.emerald,
            onSecondary: const Color(0xFF06241B),
            secondaryContainer: palette.emeraldSoft,
            onSecondaryContainer: palette.emeraldDark,
            tertiary: palette.amber,
            onTertiary: const Color(0xFF281A04),
            tertiaryContainer: palette.amberSoft,
            onTertiaryContainer: palette.amber,
            error: palette.red,
            onError: const Color(0xFF2B0B10),
            errorContainer: palette.redSoft,
            onErrorContainer: palette.red,
            surface: palette.surface,
            onSurface: palette.ink,
            onSurfaceVariant: palette.inkSecondary,
            outline: palette.borderStrong,
            outlineVariant: palette.border,
            surfaceContainerHighest: palette.surfaceMuted,
            shadow: const Color(0x52000000),
            scrim: const Color(0x80000000),
            inverseSurface: const Color(0xFFF4F7FB),
            onInverseSurface: const Color(0xFF0F213B),
            inversePrimary: const Color(0xFFF06E53),
          )
        : ColorScheme(
            brightness: Brightness.light,
            primary: palette.teal,
            onPrimary: Colors.white,
            primaryContainer: palette.tealSoft,
            onPrimaryContainer: palette.tealDark,
            secondary: palette.emerald,
            onSecondary: Colors.white,
            secondaryContainer: palette.emeraldSoft,
            onSecondaryContainer: palette.emeraldDark,
            tertiary: palette.amber,
            onTertiary: Colors.white,
            tertiaryContainer: palette.amberSoft,
            onTertiaryContainer: palette.amber,
            error: palette.red,
            onError: Colors.white,
            errorContainer: palette.redSoft,
            onErrorContainer: palette.red,
            surface: palette.surface,
            onSurface: palette.ink,
            onSurfaceVariant: palette.inkSecondary,
            outline: palette.borderStrong,
            outlineVariant: palette.border,
            surfaceContainerHighest: palette.surfaceMuted,
            shadow: const Color(0x14000000),
            scrim: const Color(0x52000000),
            inverseSurface: palette.ink,
            onInverseSurface: Colors.white,
            inversePrimary: const Color(0xFFFFB199),
          );

    final baseText = TextTheme(
      displaySmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 30,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
        height: 1.15,
        color: palette.ink,
      ),
      headlineMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 24,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        height: 1.2,
        color: palette.ink,
      ),
      titleLarge: TextStyle(
        fontFamily: fontFamily,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: palette.ink,
      ),
      titleMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 17,
        fontWeight: FontWeight.w600,
        color: palette.ink,
      ),
      titleSmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: palette.ink,
      ),
      bodyLarge: TextStyle(
        fontFamily: fontFamily,
        fontSize: 16,
        fontWeight: FontWeight.w500,
        height: 1.4,
        color: palette.ink,
      ),
      bodyMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w400,
        height: 1.4,
        color: palette.inkSecondary,
      ),
      bodySmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: palette.inkMuted,
      ),
      labelLarge: const TextStyle(
        fontFamily: fontFamily,
        fontSize: 15,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.2,
      ),
      labelMedium: const TextStyle(
        fontFamily: fontFamily,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
      labelSmall: const TextStyle(
        fontFamily: fontFamily,
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.3,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      extensions: <ThemeExtension<dynamic>>[palette],
      scaffoldBackgroundColor: palette.canvas,
      fontFamily: activeFont,
      fontFamilyFallback: fallbackFonts,
      textTheme: baseText.apply(
        fontFamily: activeFont,
        fontFamilyFallback: fallbackFonts,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: palette.canvas,
        foregroundColor: palette.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: activeFont,
          fontFamilyFallback: fallbackFonts,
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          color: palette.ink,
        ),
      ),
      cardTheme: CardThemeData(
        color: palette.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: palette.border),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: TextStyle(
            fontFamily: activeFont,
            fontFamilyFallback: fallbackFonts,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          side: BorderSide(color: palette.borderStrong),
          foregroundColor: palette.ink,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: TextStyle(
            fontFamily: activeFont,
            fontFamilyFallback: fallbackFonts,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: isDark ? palette.tealDark : palette.teal,
          textStyle: TextStyle(
            fontFamily: activeFont,
            fontFamilyFallback: fallbackFonts,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: isDark ? palette.tealDark : palette.teal,
            width: 1.8,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.red),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: palette.surface,
        indicatorColor: palette.tealSoft,
        elevation: 0,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: activeFont,
            fontFamilyFallback: fallbackFonts,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? palette.tealDark : palette.inkMuted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? palette.tealDark : palette.inkMuted,
            size: 24,
          );
        }),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return palette.tealSoft;
            return palette.surface;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return palette.tealDark;
            return palette.inkSecondary;
          }),
          side: WidgetStateProperty.all(BorderSide(color: palette.borderStrong)),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: palette.surface,
        selectedColor: palette.tealSoft,
        side: BorderSide(color: palette.border),
        labelStyle: TextStyle(
          fontFamily: activeFont,
          fontFamilyFallback: fallbackFonts,
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: palette.ink,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      dividerTheme: DividerThemeData(
        color: palette.border,
        thickness: 1,
        space: 1,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        showDragHandle: true,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: isDark ? const Color(0xFF1F3F6B) : palette.ink,
        contentTextStyle: TextStyle(
          fontFamily: activeFont,
          fontFamilyFallback: fallbackFonts,
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: Colors.white,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: palette.surface,
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: palette.surface,
      ),
    );
  }
}
