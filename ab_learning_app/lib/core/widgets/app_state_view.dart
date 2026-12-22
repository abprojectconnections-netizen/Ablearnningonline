import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../theme/typography.dart';
import 'hifi_button.dart';

/// The loading, error and empty states of every list and page.
class AppStateView extends StatelessWidget {
  const AppStateView.loading({super.key})
      : message = null,
        icon = null,
        actionLabel = null,
        onAction = null;

  /// Something failed to load; [onRetry] tries again.
  const AppStateView.error({
    super.key,
    required String this.message,
    required VoidCallback onRetry,
  })  : icon = Icons.cloud_off_outlined,
        actionLabel = 'ลองอีกครั้ง',
        onAction = onRetry;

  /// Loaded, but there is nothing to show.
  const AppStateView.empty({
    super.key,
    required String this.message,
    this.icon = Icons.inbox_outlined,
    this.actionLabel,
    this.onAction,
  });

  final String? message;
  final IconData? icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final text = message;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: Center(
        heightFactor: 1,
        child: text == null
            ? const CircularProgressIndicator()
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 36, color: AppColors.textOnDarkMuted),
                  const SizedBox(height: 10),
                  Text(
                    text,
                    textAlign: TextAlign.center,
                    style: AppTypography.base(
                      13,
                      color: AppColors.textSecondary,
                      height: 1.5,
                    ),
                  ),
                  if (onAction != null) ...[
                    const SizedBox(height: 14),
                    AppButton.secondary(
                      label: actionLabel!,
                      onPressed: onAction,
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}
