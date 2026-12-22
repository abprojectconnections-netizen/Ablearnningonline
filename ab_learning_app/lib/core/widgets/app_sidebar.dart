import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../data/mock/current_user.dart';
import '../navigation/logout.dart';
import '../navigation/role_menus.dart';
import '../theme/colors.dart';
import '../theme/radius.dart';
import '../theme/typography.dart';
import 'app_avatar.dart';
import 'brand_mark.dart';

/// Desktop menu (240px), the same for every role. Its entries come from
/// [sidebarFor], so a module is added to the menu in one place only.
class AppSidebar extends StatelessWidget {
  const AppSidebar({
    super.key,
    this.role = AppRole.learner,
    this.activeRoute = '',
  });

  static const double width = 240;

  final AppRole role;

  /// Route of the highlighted entry; empty highlights none.
  final String activeRoute;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(right: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              child: Row(
                children: [
                  const BrandMark(size: 32, radius: 9),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'AB LEARNING',
                      style: AppTypography.base(
                        15,
                        weight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final item in sidebarFor(role))
                    AppMenuEntry(
                      item: item,
                      active: item.route == activeRoute,
                      onTap: () => context.go(item.route),
                    ),
                ],
              ),
            ),
            const Divider(),
            AppAccountTile(role: role),
          ],
        ),
      ),
    );
  }
}

/// One row of the menu, in the sidebar and in the mobile menu sheet.
class AppMenuEntry extends StatelessWidget {
  const AppMenuEntry({
    super.key,
    required this.item,
    required this.active,
    required this.onTap,
  });

  final RoleNavItem item;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = active ? AppColors.primary : AppColors.textSecondary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Semantics(
        button: true,
        selected: active,
        child: Material(
          color: active ? AppColors.primaryTint : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.input),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.input),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              child: Row(
                children: [
                  Icon(item.icon, size: 19, color: color),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      item.label,
                      style: AppTypography.base(
                        13,
                        weight: active ? FontWeight.w600 : FontWeight.w500,
                        color: color,
                        height: 1.3,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Who is signed in, with logout. Learners can tap it to open their profile.
class AppAccountTile extends StatelessWidget {
  const AppAccountTile({super.key, required this.role});

  final AppRole role;

  @override
  Widget build(BuildContext context) {
    final name = CurrentUser.name;
    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        leading: AppAvatar(
          initial: name.isEmpty ? '?' : name.characters.first.toUpperCase(),
          size: 34,
          fontSize: 13,
        ),
        title: Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.base(13, weight: FontWeight.w600),
        ),
        subtitle: Text(
          labelFor(role),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.base(11, color: AppColors.textSecondary),
        ),
        trailing: IconButton(
          tooltip: 'ออกจากระบบ',
          icon: const Icon(Icons.logout_rounded, size: 19),
          color: AppColors.textSecondary,
          onPressed: () => logoutAndOpenLogin(context),
        ),
        onTap: role == AppRole.learner ? () => context.go('/profile') : null,
      ),
    );
  }
}
