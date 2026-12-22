import 'package:flutter/material.dart';

import 'button_styles.dart';
import 'colors.dart';
import 'radius.dart';
import 'typography.dart';

/// Central ThemeData. Every Material widget a screen can use is styled here,
/// so screens stay consistent without styling anything themselves.
///
/// Light only: no dark-mode tokens exist in design-tokens.json, so dark mode
/// is intentionally not defined yet.
class HifiTheme {
  static ThemeData get light {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      primary: AppColors.primary,
      secondary: AppColors.secondary,
      tertiary: AppColors.accent,
      error: AppColors.error,
      surface: Colors.white,
      onSurface: AppColors.text,
      onSurfaceVariant: AppColors.textSecondary,
      outline: AppColors.border,
      outlineVariant: AppColors.border,
    );

    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.input),
      borderSide: const BorderSide(color: AppColors.border),
    );
    final card = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.card),
      side: const BorderSide(color: AppColors.cardBorder),
    );
    final button = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.button),
    );
    final caption = AppTypography.base(12, color: AppColors.textSecondary);

    Color onSelected(Set<WidgetState> s) => s.contains(WidgetState.selected)
        ? Colors.white
        : AppColors.textSecondary;

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      primaryColor: AppColors.primary,
      scaffoldBackgroundColor: AppColors.background,
      fontFamily: AppTypography.fontFamily,
      fontFamilyFallback: AppTypography.fontFamilyFallback,
      // Desktop and web would otherwise shrink buttons, chips and lists.
      visualDensity: VisualDensity.standard,
      textTheme: const TextTheme(
        displaySmall: AppTypography.display,
        headlineMedium: AppTypography.h1,
        titleLarge: AppTypography.h2,
        titleMedium: AppTypography.sectionTitle,
        bodyLarge: AppTypography.body,
        bodyMedium: AppTypography.caption,
        bodySmall: AppTypography.micro,
      ).apply(
        bodyColor: AppColors.text,
        displayColor: AppColors.text,
      ),
      dividerColor: AppColors.border,
      dividerTheme: const DividerThemeData(
        color: AppColors.cardBorder,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: AppTypography.pageTitle,
        iconTheme: IconThemeData(color: AppColors.text, size: 22),
        actionsIconTheme:
            IconThemeData(color: AppColors.textSecondary, size: 22),
      ),
      elevatedButtonTheme:
          ElevatedButtonThemeData(style: AppButtonStyles.primary()),
      filledButtonTheme:
          FilledButtonThemeData(style: AppButtonStyles.primary()),
      outlinedButtonTheme:
          OutlinedButtonThemeData(style: AppButtonStyles.secondary()),
      textButtonTheme: TextButtonThemeData(style: AppButtonStyles.text()),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 2,
        shape: button,
        extendedTextStyle: AppTypography.base(14, weight: FontWeight.w600),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(
            Size(0, AppButtonStyles.height),
          ),
          visualDensity: VisualDensity.standard,
          shape: WidgetStatePropertyAll(button),
          side: const WidgetStatePropertyAll(
            BorderSide(color: AppColors.border),
          ),
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected)
                ? AppColors.primary
                : Colors.white,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(onSelected),
          textStyle: WidgetStatePropertyAll(
            AppTypography.base(13, weight: FontWeight.w600),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        color: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? AppColors.primary
              : AppColors.chipBg,
        ),
        labelStyle: AppTypography.base(12.5).copyWith(
          color: WidgetStateColor.resolveWith(onSelected),
        ),
        side: BorderSide.none,
        shape: const StadiumBorder(),
        showCheckmark: false,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: AppColors.primary,
        unselectedLabelColor: AppColors.textSecondary,
        indicatorColor: AppColors.primary,
        dividerColor: AppColors.border,
        tabAlignment: TabAlignment.start,
        labelStyle: AppTypography.base(13, weight: FontWeight.w600),
        unselectedLabelStyle: AppTypography.base(13),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: const EdgeInsets.only(bottom: 10),
        clipBehavior: Clip.antiAlias,
        shape: card,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: AppColors.primary,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14),
        titleTextStyle: AppTypography.base(14, weight: FontWeight.w600),
        subtitleTextStyle: caption,
        leadingAndTrailingTextStyle: caption,
      ),
      expansionTileTheme: const ExpansionTileThemeData(
        shape: Border(),
        collapsedShape: Border(),
        iconColor: AppColors.textSecondary,
        collapsedIconColor: AppColors.textSecondary,
        textColor: AppColors.text,
        tilePadding: EdgeInsets.symmetric(horizontal: 14),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackColor: WidgetStateProperty.resolveWith((s) {
          final on = s.contains(WidgetState.selected);
          if (s.contains(WidgetState.disabled)) {
            return on ? AppColors.primaryDisabled : AppColors.track;
          }
          return on ? AppColors.primary : AppColors.switchOff;
        }),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.primary,
        linearTrackColor: AppColors.track,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.modal),
        ),
        titleTextStyle: AppTypography.pageTitle,
        contentTextStyle: AppTypography.base(13.5, height: 1.5),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.modal),
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.text,
        contentTextStyle: AppTypography.base(13, color: Colors.white),
        shape: button,
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: Colors.white,
        // Fields line up with the 44px buttons.
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: inputBorder.copyWith(
          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
        errorBorder: inputBorder.copyWith(
          borderSide: const BorderSide(color: AppColors.error),
        ),
        hintStyle: AppTypography.base(13, color: AppColors.textSecondary),
        labelStyle: AppTypography.base(13, color: AppColors.textSecondary),
        prefixIconColor: AppColors.textSecondary,
      ),
      splashFactory: InkRipple.splashFactory,
    );
  }
}
