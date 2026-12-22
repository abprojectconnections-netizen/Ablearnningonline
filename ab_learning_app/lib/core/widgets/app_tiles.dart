import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../theme/radius.dart';
import '../theme/typography.dart';
import 'app_card.dart';

/// Tinted square with an icon: the leading picture of rows and shortcuts.
class AppIconBox extends StatelessWidget {
  const AppIconBox(this.icon, {super.key, this.size = 40});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.primaryTint,
        borderRadius: BorderRadius.circular(AppRadius.button),
      ),
      child: Icon(icon, size: size * 0.5, color: AppColors.primary),
    );
  }
}

/// A dashboard shortcut to another module.
class AppShortcut {
  const AppShortcut({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

/// Shortcuts of a dashboard in equal columns: two on phones, up to four on
/// wide screens. Used by every role so the dashboards look the same.
class AppShortcutGrid extends StatelessWidget {
  const AppShortcutGrid({super.key, required this.items});

  final List<AppShortcut> items;

  static const _gap = 10.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 720 ? 4 : 2;
        final width = (constraints.maxWidth - _gap * (columns - 1)) / columns;
        return Wrap(
          spacing: _gap,
          runSpacing: _gap,
          children: [
            for (final item in items)
              SizedBox(width: width, child: _ShortcutTile(item)),
          ],
        );
      },
    );
  }
}

class _ShortcutTile extends StatelessWidget {
  const _ShortcutTile(this.item);

  final AppShortcut item;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: item.onTap,
      child: SizedBox(
        height: 40,
        child: Row(
          children: [
            AppIconBox(item.icon),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                item.label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.base(
                  13,
                  weight: FontWeight.w600,
                  height: 1.3,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Heading of a block, with an optional action on the right.
class AppSectionHeader extends StatelessWidget {
  const AppSectionHeader(
    this.title, {
    super.key,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 10),
      child: Row(
        children: [
          Expanded(child: Text(title, style: AppTypography.sectionTitle)),
          if (onAction != null)
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
        ],
      ),
    );
  }
}

/// Amber hint box: what to know before the next step.
class AppNotice extends StatelessWidget {
  const AppNotice(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.noticeBg,
        borderRadius: BorderRadius.circular(AppRadius.input),
        border: Border.all(color: AppColors.noticeBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, size: 18, color: AppColors.pillWarnFg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: AppTypography.base(
                12,
                color: AppColors.pillWarnFg,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
