import 'package:flutter/material.dart';

/// Every role the backend knows about (must match the `roles.code` values
/// seeded in `db/init/02_seed.sql` and the JWT `role` claim `pkg/jwtx`
/// issues) plus GUEST, which never has a token at all.
enum AppRole {
  guest,
  learner,
  instructor,
  corpAdmin,
  corpManager,
  employer,
  admin
}

AppRole roleFromString(String value) {
  switch (value) {
    case 'LEARNER':
      return AppRole.learner;
    case 'INSTRUCTOR':
      return AppRole.instructor;
    case 'CORP_ADMIN':
      return AppRole.corpAdmin;
    case 'CORP_MANAGER':
      return AppRole.corpManager;
    case 'EMPLOYER':
      return AppRole.employer;
    case 'ADMIN':
      return AppRole.admin;
    default:
      return AppRole.guest;
  }
}

/// Where a freshly-logged-in user of this role should land, and which
/// route prefix `app_router.dart`'s guard treats as "belongs to this role".
String homeRouteForRole(AppRole role) {
  switch (role) {
    case AppRole.learner:
      return '/home';
    case AppRole.instructor:
      return '/instructor';
    case AppRole.corpAdmin:
    case AppRole.corpManager:
      return '/corporate';
    case AppRole.employer:
      return '/employer';
    case AppRole.admin:
      return '/admin';
    case AppRole.guest:
      return '/login';
  }
}

/// One entry in a role's menu. The same entry (label, icon, route) is used by
/// the desktop sidebar, the mobile bottom bar and the mobile menu sheet.
class RoleNavItem {
  const RoleNavItem(this.label, this.icon, this.route, {String? tabLabel})
      : tabLabel = tabLabel ?? label;
  final String label;

  /// Shorter name for the narrow mobile tabs, when [label] is too long.
  final String tabLabel;
  final IconData icon;
  final String route;
}

/// Learner's mobile tabs, matching the mockup. Modules that are only in
/// [learnerSidebar] are listed on the Profile tab.
const List<RoleNavItem> learnerBottomTabs = <RoleNavItem>[
  RoleNavItem('Home', Icons.home_outlined, '/home'),
  RoleNavItem('Explore', Icons.search_rounded, '/explore'),
  RoleNavItem('Learn', Icons.school_outlined, '/learn'),
  RoleNavItem('Community', Icons.forum_outlined, '/community'),
  RoleNavItem('Profile', Icons.person_outline_rounded, '/profile'),
];

const List<RoleNavItem> learnerSidebar = <RoleNavItem>[
  RoleNavItem('Home', Icons.home_outlined, '/home'),
  RoleNavItem('Explore', Icons.search_rounded, '/explore'),
  RoleNavItem('My Learning', Icons.school_outlined, '/learn'),
  RoleNavItem('Live', Icons.live_tv_outlined, '/live'),
  RoleNavItem('Community', Icons.forum_outlined, '/community'),
  RoleNavItem('AI Tutor', Icons.smart_toy_outlined, '/tutor'),
  RoleNavItem('Career', Icons.trending_up_rounded, '/career'),
  RoleNavItem('Portfolio', Icons.badge_outlined, '/portfolio'),
  RoleNavItem('Jobs', Icons.work_outline_rounded, '/jobs'),
  RoleNavItem('Wallet', Icons.account_balance_wallet_outlined, '/wallet'),
  RoleNavItem('Settings', Icons.settings_outlined, '/settings'),
];

const List<RoleNavItem> instructorMenu = <RoleNavItem>[
  RoleNavItem('Dashboard', Icons.dashboard_outlined, '/instructor'),
  RoleNavItem(
      'My Courses', Icons.video_library_outlined, '/instructor/courses'),
  RoleNavItem(
      'Course Builder', Icons.build_outlined, '/instructor/create-course',
      tabLabel: 'Builder'),
  RoleNavItem('Revenue', Icons.payments_outlined, '/instructor/revenue'),
  RoleNavItem('Go Live', Icons.podcasts_outlined, '/instructor/go-live'),
  RoleNavItem('Analytics', Icons.insights_outlined, '/instructor/analytics'),
];

const List<RoleNavItem> corporateMenu = <RoleNavItem>[
  RoleNavItem('Dashboard', Icons.dashboard_outlined, '/corporate'),
  RoleNavItem('Employees', Icons.groups_outlined, '/corporate/employees'),
  RoleNavItem(
      'Learning Paths', Icons.route_outlined, '/corporate/learning-paths',
      tabLabel: 'Paths'),
  RoleNavItem('Reports', Icons.bar_chart_outlined, '/corporate/reports'),
];

const List<RoleNavItem> employerMenu = <RoleNavItem>[
  RoleNavItem('Dashboard', Icons.dashboard_outlined, '/employer'),
  RoleNavItem('Jobs', Icons.work_outline_rounded, '/employer/jobs'),
  RoleNavItem(
      'Applications', Icons.description_outlined, '/employer/applications'),
  RoleNavItem('Talent Search', Icons.person_search_outlined, '/employer/talent',
      tabLabel: 'Talent'),
];

const List<RoleNavItem> adminMenu = <RoleNavItem>[
  RoleNavItem('Dashboard', Icons.dashboard_outlined, '/admin'),
  RoleNavItem('Users', Icons.people_alt_outlined, '/admin/users'),
  RoleNavItem(
      'Course Moderation', Icons.fact_check_outlined, '/admin/moderation',
      tabLabel: 'Moderation'),
  RoleNavItem('Payments', Icons.credit_card_outlined, '/admin/payments'),
  RoleNavItem('Payouts', Icons.payments_outlined, '/admin/payouts'),
  RoleNavItem('Audit Log', Icons.history_outlined, '/admin/audit'),
  RoleNavItem('Settings', Icons.settings_outlined, '/admin/settings'),
];

/// Last mobile tab of the business roles: opens the rest of the menu and the
/// account. It has no page of its own.
const RoleNavItem menuTab = RoleNavItem('Menu', Icons.menu_rounded, '');

const int _directTabs = 4;

/// Five mobile tabs for every role, so the bar looks the same everywhere.
List<RoleNavItem> bottomTabsFor(AppRole role) => role == AppRole.learner
    ? learnerBottomTabs
    : [...sidebarFor(role).take(_directTabs), menuTab];

/// Entries of the mobile menu sheet: those without a tab of their own.
List<RoleNavItem> menuSheetItemsFor(AppRole role) =>
    sidebarFor(role).skip(_directTabs).toList();

List<RoleNavItem> sidebarFor(AppRole role) {
  switch (role) {
    case AppRole.learner:
      return learnerSidebar;
    case AppRole.instructor:
      return instructorMenu;
    case AppRole.corpAdmin:
    case AppRole.corpManager:
      return corporateMenu;
    case AppRole.employer:
      return employerMenu;
    case AppRole.admin:
      return adminMenu;
    case AppRole.guest:
      return const <RoleNavItem>[];
  }
}

String labelFor(AppRole role) {
  switch (role) {
    case AppRole.learner:
      return 'Learner';
    case AppRole.instructor:
      return 'Instructor';
    case AppRole.corpAdmin:
      return 'Corporate Admin';
    case AppRole.corpManager:
      return 'Corporate Manager';
    case AppRole.employer:
      return 'Employer';
    case AppRole.admin:
      return 'Admin';
    case AppRole.guest:
      return 'Guest';
  }
}
