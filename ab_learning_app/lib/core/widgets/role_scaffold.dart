import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../navigation/role_menus.dart';
import '../theme/colors.dart';
import 'app_bottom_nav.dart';
import 'app_sidebar.dart';
import 'responsive.dart';

/// Chrome around every page of a signed-in role: the sidebar on desktop, the
/// bottom bar on mobile. Pages never build their own menu.
class RoleScaffold extends StatelessWidget {
  const RoleScaffold({
    required this.role,
    required this.activeRoute,
    required this.child,
    super.key,
  });

  final AppRole role;

  /// Menu entry to highlight. A page that is not in the menu passes the
  /// entry it belongs to.
  final String activeRoute;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ResponsiveBuilder(
      mobile: _mobile,
      desktop: (_) => DesktopShell(
        role: role,
        activeRoute: activeRoute,
        child: child,
      ),
    );
  }

  Widget _mobile(BuildContext context) {
    final tabs = bottomTabsFor(role);
    final index = tabs.indexWhere((t) => t.route == activeRoute);
    return Scaffold(
      body: child,
      bottomNavigationBar: AppBottomNav(
        items: tabs,
        // Modules that live in the menu sheet light up the Menu tab.
        currentIndex: index < 0 ? tabs.length - 1 : index,
        onTap: (i) {
          if (tabs[i] == menuTab) {
            _openMenu(context);
          } else {
            context.go(tabs[i].route);
          }
        },
      ),
    );
  }

  Future<void> _openMenu(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final item in menuSheetItemsFor(role))
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: AppMenuEntry(
                    item: item,
                    active: item.route == activeRoute,
                    onTap: () {
                      Navigator.of(sheet).pop();
                      context.go(item.route);
                    },
                  ),
                ),
              const Divider(height: 16),
              AppAccountTile(role: role),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sidebar plus content, for screens that lay out desktop themselves.
class DesktopShell extends StatelessWidget {
  const DesktopShell({
    super.key,
    this.role = AppRole.learner,
    this.activeRoute = '',
    required this.child,
  });

  /// Lists and forms stop growing here, so rows stay readable on wide
  /// monitors.
  static const double maxContentWidth = 1200;

  final AppRole role;
  final String activeRoute;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSidebar(role: role, activeRoute: activeRoute),
          Expanded(
            child: Align(
              alignment: Alignment.topLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: maxContentWidth),
                child: child,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
