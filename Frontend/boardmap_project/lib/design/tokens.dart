import 'package:flutter/material.dart';

/// BoardMap design tokens. Screens should use these (or the theme built from them)
/// instead of literal colors, sizes, and radii.
///
/// Color roles:
/// * primary (navy) — main actions, active navigation, links that move users forward.
/// * secondary (teal) — supporting accents: selected chips, highlights, map pins.
/// * success / warning / error / info — states only (approved, pending, rejected, notices).
/// * neutrals — text, borders, surfaces. Status is never shown by color alone.
abstract final class BmColors {
  static const primary = Color(0xFF173B63);
  static const primaryDark = Color(0xFF102B49);
  static const primaryLight = Color(0xFFEAF1F8);
  static const secondary = Color(0xFF168C83);
  static const secondaryLight = Color(0xFFE5F5F2);

  static const background = Color(0xFFF6F8FB);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceAlt = Color(0xFFF0F3F7);

  static const text = Color(0xFF1D2939);
  static const textSecondary = Color(0xFF667085);
  static const textMuted = Color(0xFF98A2B3);

  static const border = Color(0xFFE4E7EC);
  static const divider = Color(0xFFEAECF0);

  static const success = Color(0xFF16A36A);
  static const warning = Color(0xFFE9A23B);
  static const error = Color(0xFFD92D20);
  static const info = Color(0xFF2970B8);

  // Text-safe variants (WCAG AA on their light backgrounds).
  static const successText = Color(0xFF067647);
  static const warningText = Color(0xFF93590A);
  static const errorText = Color(0xFFB42318);
  static const infoText = Color(0xFF1F5A96);
  static const successLight = Color(0xFFE7F6EF);
  static const warningLight = Color(0xFFFEF4E4);
  static const errorLight = Color(0xFFFDECEA);
  static const infoLight = Color(0xFFEAF2FB);

  // Dark theme.
  static const darkBackground = Color(0xFF0E1624);
  static const darkSurface = Color(0xFF161F30);
  static const darkSurfaceAlt = Color(0xFF1E2A3E);
  static const darkBorder = Color(0xFF2C3A52);
  static const darkPrimary = Color(0xFF9CC1EA);
  static const darkSecondary = Color(0xFF5CC8BD);
  static const darkText = Color(0xFFE6EAF0);
  static const darkTextSecondary = Color(0xFFA9B4C4);
}

/// Spacing scale (4-point grid).
abstract final class BmSpace {
  static const xxs = 4.0;
  static const xs = 8.0;
  static const sm = 12.0;
  static const md = 16.0;
  static const lg = 24.0;
  static const xl = 32.0;
  static const xxl = 48.0;

  /// Horizontal page padding by layout size.
  static double page(double width) => width < 600 ? md : width < 1100 ? lg : xl;
}

abstract final class BmRadius {
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const pill = 999.0;
  static final card = BorderRadius.circular(lg);
  static final control = BorderRadius.circular(md);
}

/// Layout breakpoints shared by every screen.
abstract final class BmBreakpoints {
  /// Below this: phone layout (bottom navigation, single column).
  static const tablet = 700.0;

  /// At or above this: full desktop layout (expanded sidebar, multi-column).
  static const desktop = 1100.0;

  static bool isPhone(BuildContext context) => MediaQuery.sizeOf(context).width < tablet;
  static bool isDesktop(BuildContext context) => MediaQuery.sizeOf(context).width >= desktop;
}

/// Minimum interactive size for touch targets.
const bmMinTouchTarget = 44.0;
