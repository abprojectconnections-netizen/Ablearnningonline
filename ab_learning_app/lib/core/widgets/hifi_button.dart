import 'package:flutter/material.dart';

import '../theme/button_styles.dart';
import '../theme/colors.dart';

enum _AppButtonKind { primary, danger, secondary, ghost, inverse }

/// The app's button. Styles live in [AppButtonStyles]; a screen only picks
/// the kind that fits the action.
class AppButton extends StatelessWidget {
  /// Main action of a page or dialog.
  const AppButton.primary({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.expand = false,
    this.loading = false,
  }) : _kind = _AppButtonKind.primary;

  /// Main action that deletes something or cannot be undone.
  const AppButton.danger({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.expand = false,
    this.loading = false,
  }) : _kind = _AppButtonKind.danger;

  /// Other actions next to the main one.
  const AppButton.secondary({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.expand = false,
    this.loading = false,
  }) : _kind = _AppButtonKind.secondary;

  /// Low-emphasis action with a neutral border.
  const AppButton.ghost({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.expand = false,
    this.loading = false,
  }) : _kind = _AppButtonKind.ghost;

  /// White button with primary text, for use on gradient cards.
  const AppButton.inverse({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.expand = false,
    this.loading = false,
  }) : _kind = _AppButtonKind.inverse;

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool expand;
  final bool loading;
  final _AppButtonKind _kind;

  bool get _filled =>
      _kind == _AppButtonKind.primary || _kind == _AppButtonKind.danger;

  Widget _content() {
    if (loading) {
      return SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: _filled ? Colors.white : AppColors.primary,
        ),
      );
    }
    final text = Text(label, textAlign: TextAlign.center);
    if (icon == null) return text;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon),
        const SizedBox(width: 8),
        Flexible(child: text),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final onTap = loading ? null : onPressed;
    final child = _content();
    final Widget button = switch (_kind) {
      // While loading the button keeps its full-strength colour; disabled
      // without loading is dimmed.
      _AppButtonKind.primary => ElevatedButton(
          onPressed: onTap,
          style: AppButtonStyles.primary(loading: loading),
          child: child,
        ),
      _AppButtonKind.danger => ElevatedButton(
          onPressed: onTap,
          style: AppButtonStyles.danger(),
          child: child,
        ),
      _AppButtonKind.inverse => ElevatedButton(
          onPressed: onTap,
          style: AppButtonStyles.inverse(),
          child: child,
        ),
      _AppButtonKind.secondary => OutlinedButton(
          onPressed: onTap,
          style: AppButtonStyles.secondary(),
          child: child,
        ),
      _AppButtonKind.ghost => OutlinedButton(
          onPressed: onTap,
          style: AppButtonStyles.ghost(),
          child: child,
        ),
    };
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}
