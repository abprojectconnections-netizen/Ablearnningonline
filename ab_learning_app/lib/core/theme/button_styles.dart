import 'package:flutter/material.dart';

import 'colors.dart';
import 'radius.dart';
import 'typography.dart';

/// The one look for every button. [HifiTheme] applies these to the Material
/// buttons and `AppButton` uses them directly, so a screen gets the same
/// button whichever widget it uses. Do not restyle buttons in a screen.
class AppButtonStyles {
  AppButtonStyles._();

  static const double height = 44;
  static const double compactHeight = 36;

  static final _shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AppRadius.button),
  );

  static ButtonStyle _base({bool compact = false}) => ButtonStyle(
        minimumSize: WidgetStatePropertyAll(
          Size(compact ? 0 : 64, compact ? compactHeight : height),
        ),
        padding: WidgetStatePropertyAll(
          EdgeInsets.symmetric(
            horizontal: compact ? 14 : 18,
            vertical: compact ? 6 : 10,
          ),
        ),
        shape: WidgetStatePropertyAll(_shape),
        elevation: const WidgetStatePropertyAll(0),
        // Same height on desktop, where Material shrinks buttons by default.
        visualDensity: VisualDensity.standard,
        iconSize: const WidgetStatePropertyAll(18),
        textStyle: WidgetStatePropertyAll(
          AppTypography.base(
            compact ? 13 : 14,
            weight: FontWeight.w600,
            height: 1.3,
          ),
        ),
      );

  static WidgetStateProperty<Color?> _fg(Color color) =>
      WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.disabled)
            ? AppColors.textOnDarkMuted
            : color,
      );

  static WidgetStateProperty<BorderSide?> _side(Color color) =>
      WidgetStateProperty.resolveWith(
        (s) => BorderSide(
          color: s.contains(WidgetState.disabled) ? AppColors.border : color,
        ),
      );

  /// Main action of a page or dialog.
  static ButtonStyle primary({bool loading = false}) => _base().copyWith(
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled) && !loading
              ? AppColors.primaryDisabled
              : AppColors.btnPrimaryBg,
        ),
        foregroundColor: const WidgetStatePropertyAll(Colors.white),
        iconColor: const WidgetStatePropertyAll(Colors.white),
      );

  /// Main action that deletes, refunds or cannot be undone.
  static ButtonStyle danger() => primary().copyWith(
        backgroundColor: const WidgetStatePropertyAll(AppColors.danger),
      );

  /// Other actions next to the main one.
  static ButtonStyle secondary() => _base().copyWith(
        backgroundColor: const WidgetStatePropertyAll(Colors.white),
        foregroundColor: _fg(AppColors.primary),
        iconColor: _fg(AppColors.primary),
        side: _side(AppColors.btnOutlineBorder),
      );

  /// Low-emphasis action with a neutral border.
  static ButtonStyle ghost() => _base().copyWith(
        backgroundColor: const WidgetStatePropertyAll(Colors.white),
        foregroundColor: _fg(AppColors.textSecondary),
        iconColor: _fg(AppColors.textSecondary),
        side: _side(AppColors.border),
      );

  /// White button on a gradient card.
  static ButtonStyle inverse() => _base(compact: true).copyWith(
        backgroundColor: const WidgetStatePropertyAll(Colors.white),
        foregroundColor: _fg(AppColors.primary),
      );

  /// Text-only action: links, "cancel", row actions.
  static ButtonStyle text() => _base(compact: true).copyWith(
        foregroundColor: _fg(AppColors.primary),
        iconColor: _fg(AppColors.primary),
      );
}
