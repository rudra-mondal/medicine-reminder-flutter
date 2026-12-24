import 'package:flutter/material.dart';

/// Pure light Calm Clinical Teal / Emerald semantic color tokens.
abstract final class AppColors {
  // Surfaces
  static const canvas = Color(0xFFF6F9F8);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceMuted = Color(0xFFEEF4F2);
  static const border = Color(0xFFDEE8E5);
  static const borderStrong = Color(0xFFC5D5D0);

  // Brand / Interactive
  static const teal = Color(0xFF0D7C72);
  static const tealDark = Color(0xFF085C54);
  static const tealSoft = Color(0xFFE3F3F1);

  // Ink
  static const ink = Color(0xFF102320);
  static const inkSecondary = Color(0xFF4B6360);
  static const inkMuted = Color(0xFF748A87);

  // Semantic statuses (accessible high-contrast pairs)
  static const emerald = Color(0xFF0E9F6E);
  static const emeraldDark = Color(0xFF07724E);
  static const emeraldSoft = Color(0xFFE7F7F1);

  static const slate = Color(0xFF5A6B73);
  static const slateSoft = Color(0xFFEEF2F4);

  static const amber = Color(0xFFC27803);
  static const amberSoft = Color(0xFFFEF6E7);

  static const red = Color(0xFFC81E1E);
  static const redSoft = Color(0xFFFDEEEE);

  static const indigo = Color(0xFF3F51B5);
  static const indigoSoft = Color(0xFFECEFFA);

  /// Curated medicine tag colors (high readability on light surfaces).
  static const List<int> medicinePalette = <int>[
    0xFF0D7C72, // Clinical Teal
    0xFF0E9F6E, // Emerald
    0xFF2563EB, // Calm Blue
    0xFF7C3AED, // Soft Violet
    0xFFD97706, // Warm Amber
    0xFFDB2777, // Rose
    0xFF0891B2, // Cyan
    0xFF4F46E5, // Indigo
  ];
}
