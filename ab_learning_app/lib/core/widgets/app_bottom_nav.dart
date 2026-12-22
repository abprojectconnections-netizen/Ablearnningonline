import 'package:flutter/material.dart';

import '../navigation/role_menus.dart';
import '../theme/colors.dart';
import '../theme/typography.dart';

/// `.bottomnav`: the mobile menu bar, the same for every role.
class AppBottomNav extends StatelessWidget {
  const AppBottomNav({
    super.key,
    this.items = learnerBottomTabs,
    this.currentIndex = 0,
    this.onTap,
  });

  final List<RoleNavItem> items;
  final int currentIndex;
  final ValueChanged<int>? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: const Border(top: BorderSide(color: AppColors.border)),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 60,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: _Tab(
                    item: items[i],
                    active: i == currentIndex,
                    onTap: onTap == null ? null : () => onTap!(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.item, required this.active, required this.onTap});

  final RoleNavItem item;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = active ? AppColors.primary : AppColors.textSecondary;
    return Semantics(
      button: true,
      selected: active,
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(item.icon, size: 22, color: color),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              // Long module names shrink instead of being cut off.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  item.tabLabel,
                  maxLines: 1,
                  style: AppTypography.base(
                    11,
                    weight: active ? FontWeight.w600 : FontWeight.w400,
                    color: color,
                    height: 1.2,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
