import 'package:flutter/material.dart';

import '../../../core/theme/colors.dart';
import '../../../core/theme/typography.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/sub_page_scaffold.dart';

/// The app's version, as in pubspec.yaml. Builds can override it with
/// `--dart-define=APP_VERSION=...`.
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: '0.1.0');

/// Settings: what the app actually supports today.
///
/// The mockup also had switches for push notifications, a weekly progress
/// e-mail, autoplaying the next lesson and Wi-Fi-only downloads. None of
/// those features exist yet (no push provider, no weekly e-mail, no real
/// video playback or offline downloads), so their switches changed nothing
/// and were removed. Add each back together with its feature.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Widget _row(String label, String value) => AppCard(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: AppTypography.base(13, weight: FontWeight.w600)),
            Text(
              value,
              style: AppTypography.base(13, color: AppColors.textSecondary),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return SubPageScaffold(
      title: 'Settings',
      activeRoute: '/settings',
      children: [
        const SectionLabel('ทั่วไป'),
        _row('ภาษา', 'ไทย'),
        const SizedBox(height: 8),
        _row('เวอร์ชันแอป', appVersion),
      ],
    );
  }
}
