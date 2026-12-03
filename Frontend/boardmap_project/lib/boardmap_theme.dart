import 'package:flutter/material.dart';

import 'design/tokens.dart';

/// Shared visual language for BoardMap, built from [BmColors], [BmSpace], and [BmRadius].
///
/// Type scale (Roboto): display 32, page title 24, section 18, card title 16, body 14–16,
/// labels 13–14, captions 12. Nothing in the app should go below 12px.
abstract final class BoardMapTheme {
  // Kept for existing references; these now map to the navy/teal palette.
  static const forest = BmColors.primary;
  static const emerald = BmColors.secondary;
  static const lightCanvas = BmColors.background;
  static const darkCanvas = BmColors.darkBackground;

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static TextTheme _textTheme(Color text, Color secondary) => TextTheme(
    displaySmall: TextStyle(fontSize: 32, height: 1.2, fontWeight: FontWeight.w700, letterSpacing: -.5, color: text),
    headlineMedium: TextStyle(fontSize: 28, height: 1.25, fontWeight: FontWeight.w700, letterSpacing: -.3, color: text),
    headlineSmall: TextStyle(fontSize: 24, height: 1.3, fontWeight: FontWeight.w700, letterSpacing: -.2, color: text),
    titleLarge: TextStyle(fontSize: 18, height: 1.35, fontWeight: FontWeight.w600, color: text),
    titleMedium: TextStyle(fontSize: 16, height: 1.4, fontWeight: FontWeight.w600, color: text),
    titleSmall: TextStyle(fontSize: 14, height: 1.4, fontWeight: FontWeight.w600, color: text),
    bodyLarge: TextStyle(fontSize: 16, height: 1.5, color: text),
    bodyMedium: TextStyle(fontSize: 14, height: 1.5, color: text),
    bodySmall: TextStyle(fontSize: 13, height: 1.45, color: secondary),
    labelLarge: const TextStyle(fontSize: 14, height: 1.3, fontWeight: FontWeight.w600, letterSpacing: .1),
    labelMedium: TextStyle(fontSize: 13, height: 1.3, fontWeight: FontWeight.w500, color: secondary),
    labelSmall: TextStyle(fontSize: 12, height: 1.3, fontWeight: FontWeight.w500, letterSpacing: .2, color: secondary),
  );

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final primary = isDark ? BmColors.darkPrimary : BmColors.primary;
    final secondary = isDark ? BmColors.darkSecondary : BmColors.secondary;
    final surface = isDark ? BmColors.darkSurface : BmColors.surface;
    final surfaceAlt = isDark ? BmColors.darkSurfaceAlt : BmColors.surfaceAlt;
    final border = isDark ? BmColors.darkBorder : BmColors.border;
    final text = isDark ? BmColors.darkText : BmColors.text;
    final textSecondary = isDark ? BmColors.darkTextSecondary : BmColors.textSecondary;
    final scheme = ColorScheme(
      brightness: brightness,
      primary: primary,
      onPrimary: isDark ? BmColors.primaryDark : Colors.white,
      primaryContainer: isDark ? const Color(0xFF223A5C) : BmColors.primaryLight,
      onPrimaryContainer: isDark ? const Color(0xFFD6E5F7) : BmColors.primaryDark,
      secondary: secondary,
      onSecondary: isDark ? const Color(0xFF00201D) : Colors.white,
      secondaryContainer: isDark ? const Color(0xFF113F3B) : BmColors.secondaryLight,
      onSecondaryContainer: isDark ? const Color(0xFFB8EDE6) : const Color(0xFF0D5C56),
      tertiary: isDark ? const Color(0xFFF2C27B) : BmColors.warningText,
      onTertiary: isDark ? const Color(0xFF3D2600) : Colors.white,
      tertiaryContainer: isDark ? const Color(0xFF4A3410) : BmColors.warningLight,
      onTertiaryContainer: isDark ? const Color(0xFFFFE0B2) : BmColors.warningText,
      error: isDark ? const Color(0xFFFFB4AB) : BmColors.error,
      onError: isDark ? const Color(0xFF690005) : Colors.white,
      errorContainer: isDark ? const Color(0xFF5C1A15) : BmColors.errorLight,
      onErrorContainer: isDark ? const Color(0xFFFFDAD6) : BmColors.errorText,
      surface: surface,
      onSurface: text,
      onSurfaceVariant: textSecondary,
      surfaceContainerLowest: surface,
      surfaceContainerLow: isDark ? const Color(0xFF131C2B) : const Color(0xFFF9FAFC),
      surfaceContainer: surfaceAlt,
      surfaceContainerHigh: surfaceAlt,
      surfaceContainerHighest: surfaceAlt,
      outline: isDark ? const Color(0xFF4A5A75) : const Color(0xFFD0D5DD),
      outlineVariant: border,
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: isDark ? BmColors.darkText : BmColors.text,
      onInverseSurface: isDark ? BmColors.darkBackground : Colors.white,
      inversePrimary: isDark ? BmColors.primary : BmColors.darkPrimary,
    );
    final controlShape = RoundedRectangleBorder(borderRadius: BmRadius.control);
    OutlineInputBorder inputBorder(Color color, [double width = 1]) =>
        OutlineInputBorder(borderRadius: BmRadius.control, borderSide: BorderSide(color: color, width: width));
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: isDark ? BmColors.darkBackground : BmColors.background,
      fontFamily: 'Roboto',
      textTheme: _textTheme(text, textSecondary),
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      iconTheme: IconThemeData(color: textSecondary, size: 22),
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        foregroundColor: text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        shape: Border(bottom: BorderSide(color: border)),
        titleTextStyle: TextStyle(fontFamily: 'Roboto', fontSize: 18, fontWeight: FontWeight.w600, color: text),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BmRadius.card, side: BorderSide(color: border)),
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, bmMinTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: controlShape,
          textStyle: const TextStyle(fontFamily: 'Roboto', fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, bmMinTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          foregroundColor: primary,
          side: BorderSide(color: isDark ? const Color(0xFF4A5A75) : const Color(0xFFD0D5DD)),
          shape: controlShape,
          textStyle: const TextStyle(fontFamily: 'Roboto', fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          minimumSize: const Size(48, bmMinTouchTarget),
          shape: controlShape,
          textStyle: const TextStyle(fontFamily: 'Roboto', fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(bmMinTouchTarget, bmMinTouchTarget)),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: scheme.primaryContainer,
          selectedForegroundColor: scheme.onPrimaryContainer,
          side: BorderSide(color: border),
          shape: controlShape,
          textStyle: const TextStyle(fontFamily: 'Roboto', fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: textSecondary,
        textColor: text,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        shape: RoundedRectangleBorder(borderRadius: BmRadius.control),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surface,
        selectedColor: scheme.secondaryContainer,
        disabledColor: surfaceAlt,
        secondarySelectedColor: scheme.secondaryContainer,
        labelStyle: TextStyle(fontFamily: 'Roboto', fontSize: 13, color: text, fontWeight: FontWeight.w500),
        secondaryLabelStyle: TextStyle(fontFamily: 'Roboto', fontSize: 13, color: scheme.onSecondaryContainer),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BmRadius.pill), side: BorderSide(color: border)),
        side: BorderSide(color: border),
        checkmarkColor: scheme.onSecondaryContainer,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      ),
      badgeTheme: BadgeThemeData(backgroundColor: scheme.error, textColor: scheme.onError),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? primary : null),
        checkColor: WidgetStatePropertyAll(scheme.onPrimary),
        side: BorderSide(color: scheme.outline, width: 1.5),
      ),
      radioTheme: RadioThemeData(fillColor: WidgetStatePropertyAll(primary)),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) ? scheme.onPrimary : scheme.outline),
        trackColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) ? secondary : surfaceAlt),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) ? secondary : scheme.outline),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        isDense: false,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        hintStyle: TextStyle(color: isDark ? const Color(0xFF7D8AA0) : BmColors.textMuted),
        labelStyle: TextStyle(color: textSecondary),
        floatingLabelStyle: TextStyle(color: primary, fontWeight: FontWeight.w600),
        helperStyle: TextStyle(color: textSecondary, fontSize: 12),
        errorStyle: TextStyle(color: scheme.error, fontSize: 12),
        prefixIconColor: textSecondary,
        border: inputBorder(isDark ? const Color(0xFF4A5A75) : const Color(0xFFD0D5DD)),
        enabledBorder: inputBorder(isDark ? const Color(0xFF4A5A75) : const Color(0xFFD0D5DD)),
        focusedBorder: inputBorder(primary, 2),
        errorBorder: inputBorder(scheme.error),
        focusedErrorBorder: inputBorder(scheme.error, 2),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        textStyle: TextStyle(color: text),
        inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: surface),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primaryContainer,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
          fontFamily: 'Roboto',
          fontSize: 12,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          color: states.contains(WidgetState.selected) ? primary : textSecondary,
        )),
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
          color: states.contains(WidgetState.selected) ? scheme.onPrimaryContainer : textSecondary,
        )),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: surface,
        indicatorColor: scheme.primaryContainer,
        selectedIconTheme: IconThemeData(color: scheme.onPrimaryContainer),
        unselectedIconTheme: IconThemeData(color: textSecondary),
        selectedLabelTextStyle: TextStyle(fontFamily: 'Roboto', fontSize: 12, fontWeight: FontWeight.w700, color: primary),
        unselectedLabelTextStyle: TextStyle(fontFamily: 'Roboto', fontSize: 12, color: textSecondary),
      ),
      drawerTheme: DrawerThemeData(backgroundColor: surface, surfaceTintColor: Colors.transparent),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BmRadius.control),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BmRadius.lg)),
        titleTextStyle: TextStyle(fontFamily: 'Roboto', fontSize: 18, fontWeight: FontWeight.w600, color: text),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(BmRadius.lg))),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BmRadius.control, side: BorderSide(color: border)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: primary, linearTrackColor: surfaceAlt),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: scheme.inverseSurface, borderRadius: BorderRadius.circular(BmRadius.sm)),
        textStyle: TextStyle(fontFamily: 'Roboto', fontSize: 12, color: scheme.onInverseSurface),
      ),
      dataTableTheme: DataTableThemeData(
        headingTextStyle: TextStyle(fontFamily: 'Roboto', fontSize: 13, fontWeight: FontWeight.w600, color: textSecondary),
        dataTextStyle: TextStyle(fontFamily: 'Roboto', fontSize: 14, color: text),
        headingRowColor: WidgetStatePropertyAll(surfaceAlt),
        dividerThickness: 1,
        dataRowMinHeight: 56,
        dataRowMaxHeight: 72,
      ),
    );
  }
}
