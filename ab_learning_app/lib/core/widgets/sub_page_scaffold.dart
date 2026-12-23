import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../data/mock/current_user.dart';
import '../theme/colors.dart';
import '../theme/typography.dart';
import 'responsive.dart';
import 'role_scaffold.dart';

/// Shared frame for pages opened from the menu or from another page
/// (Settings, Wallet, Jobs, ...): title bar and a width-capped scrollable
/// body, keyboard-safe. On desktop the role's sidebar stays visible.
///
/// The back button pops when possible, otherwise goes to [fallbackRoute] so a
/// deep link (or web refresh) never strands the user.
class SubPageScaffold extends StatelessWidget {
  const SubPageScaffold({
    super.key,
    required this.title,
    required this.children,
    this.activeRoute = '',
    this.fallbackRoute = '/profile',
    this.bottom,
    this.padding = const EdgeInsets.fromLTRB(16, 4, 16, 24),
  });

  final String title;
  final List<Widget> children;

  /// Menu entry this page belongs to, highlighted in the desktop sidebar.
  final String activeRoute;
  final String fallbackRoute;

  /// Pinned below the scroll area (e.g. a chat input or a checkout button).
  final Widget? bottom;
  final EdgeInsetsGeometry padding;

  static const double _desktopWidth = 840;

  void _back(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(fallbackRoute);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveBuilder(
      mobile: (context) => Scaffold(
        body: SafeArea(
          child: CenteredContent(child: _page(context, showBack: true)),
        ),
      ),
      desktop: (context) => DesktopShell(
        role: CurrentUser.role,
        activeRoute: activeRoute,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _desktopWidth),
          // A page opened from the sidebar has nothing to go back to.
          child: _page(
            context,
            showBack: activeRoute.isEmpty || Navigator.of(context).canPop(),
          ),
        ),
      ),
    );
  }

  Widget _page(BuildContext context, {required bool showBack}) {
    return Column(
      children: [
        SizedBox(
          height: kToolbarHeight,
          child: Padding(
            padding: EdgeInsets.only(left: showBack ? 4 : 16, right: 16),
            child: Row(
              children: [
                if (showBack) ...[
                  IconButton(
                    tooltip: 'กลับ',
                    onPressed: () => _back(context),
                    icon: const Icon(Icons.arrow_back, size: 22),
                  ),
                  const SizedBox(width: 4),
                ],
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.pageTitle,
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: padding,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: children,
          ),
        ),
        if (bottom != null) bottom!,
      ],
    );
  }
}

/// Small section caption used on secondary pages.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Text(
        text,
        style: AppTypography.base(
          12,
          weight: FontWeight.w600,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }
}
