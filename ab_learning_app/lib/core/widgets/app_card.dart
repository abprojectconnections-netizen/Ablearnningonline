import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../theme/radius.dart';

/// `.card` from the mockup: white, 16px radius, 1px #EEF0F4 border, 14px padding.
///
/// Painted on a [Material], so list tiles and ink wells inside it show their
/// tap feedback.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.margin = EdgeInsets.zero,
    this.gradient,
    this.color = Colors.white,
    this.borderColor = AppColors.cardBorder,
    this.borderWidth = 1,
    this.onTap,
  });

  /// A card that holds list tiles, which bring their own padding.
  const AppCard.list({
    super.key,
    required this.child,
    this.margin = const EdgeInsets.only(bottom: 10),
    this.onTap,
  })  : padding = EdgeInsets.zero,
        gradient = null,
        color = Colors.white,
        borderColor = AppColors.cardBorder,
        borderWidth = 1;

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final Gradient? gradient;
  final Color color;
  final Color borderColor;
  final double borderWidth;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Padding(padding: padding, child: child);
    return Padding(
      padding: margin,
      child: Material(
        type: MaterialType.transparency,
        child: Ink(
          decoration: BoxDecoration(
            color: gradient == null ? color : null,
            gradient: gradient,
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: borderColor, width: borderWidth),
          ),
          child: onTap == null
              ? content
              : InkWell(
                  borderRadius: BorderRadius.circular(AppRadius.card),
                  onTap: onTap,
                  child: content,
                ),
        ),
      ),
    );
  }
}
