import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/app_dependencies.dart';
import '../../../core/events/learning_events.dart';
import '../../../core/router/nav_targets.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/typography.dart';
import '../../../core/widgets/app_avatar.dart';
import '../../../core/widgets/app_bottom_nav.dart';
import '../../../core/widgets/hifi_button.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_chip.dart';
import '../../../core/widgets/app_progress_bar.dart';
import '../../../core/widgets/responsive.dart';
import '../../auth/domain/auth_models.dart';
import '../../learn/presentation/learn_sample_data.dart';
import '../../../core/widgets/role_scaffold.dart';
import '../../../core/navigation/logout.dart';
import '../../../core/widgets/kpi_card.dart';
import '../../../data/mock/models.dart';
import '../../../core/navigation/role_menus.dart';

/// Shown only before the profile has loaded (the screen sits behind login).
const _fallbackName = 'ผู้เรียน';

/// The learner's own figures, from `GET /me/courses` and `GET /certificates`.
class ProfileStats {
  const ProfileStats({
    required this.courses,
    required this.completed,
    required this.certificates,
    required this.progress,
  });

  /// Average progress over enrolled courses, 0..1 (0 with no courses).
  factory ProfileStats.from(List<double> courseProgress, int certificates) {
    final completed = courseProgress.where((p) => p >= 1).length;
    final avg = courseProgress.isEmpty
        ? 0.0
        : courseProgress.reduce((a, b) => a + b) / courseProgress.length;
    return ProfileStats(
      courses: courseProgress.length,
      completed: completed,
      certificates: certificates,
      progress: avg.clamp(0, 1).toDouble(),
    );
  }

  final int courses;
  final int completed;
  final int certificates;
  final double progress;
}

/// Everything a learner can open that has no tab of its own on mobile.
const _menuItems = <RoleNavItem>[
  RoleNavItem('Edit Profile', Icons.edit_outlined, '/profile/edit'),
  RoleNavItem('My Courses', Icons.school_outlined, '/learn'),
  RoleNavItem('Live', Icons.live_tv_outlined, '/live'),
  RoleNavItem('AI Tutor', Icons.smart_toy_outlined, '/tutor'),
  RoleNavItem('Career', Icons.trending_up_rounded, '/career'),
  RoleNavItem('Portfolio', Icons.badge_outlined, '/portfolio'),
  RoleNavItem('Jobs', Icons.work_outline_rounded, '/jobs'),
  RoleNavItem('Wallet', Icons.account_balance_wallet_outlined, '/wallet'),
  RoleNavItem(
      'Certificates', Icons.workspace_premium_outlined, '/certificates'),
  RoleNavItem('Settings', Icons.settings_outlined, '/settings'),
  RoleNavItem('Help Center', Icons.help_outline_rounded, '/help'),
];
const _desktopTabs = [
  'My Courses',
  'Wallet',
  'Certificates',
  'Settings',
];

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  AuthUser? _user = AppDependencies.authRepository.currentUser;

  @override
  void initState() {
    super.initState();
    _refresh();
    LearningEvents.changed.addListener(_loadStats);
  }

  @override
  void dispose() {
    LearningEvents.changed.removeListener(_loadStats);
    super.dispose();
  }

  ProfileStats? _stats;

  Future<void> _refresh() async {
    unawaited(_loadStats());
    final user = await AppDependencies.authRepository.fetchProfile();
    if (mounted && user != null) setState(() => _user = user);
  }

  Future<void> _loadStats() async {
    try {
      final results = await Future.wait([
        AppDependencies.learnRepository.enrolled(),
        AppDependencies.certificatesRepository.list(),
      ]);
      final courses = results[0] as List<EnrolledCourse>;
      final certificates = results[1] as List<Object?>;
      if (!mounted) return;
      setState(() => _stats = ProfileStats.from(
            [for (final c in courses) c.progress],
            certificates.length,
          ));
    } on Object catch (e) {
      // The figures stay "–"; the rest of the profile still works.
      debugPrint('profile stats failed to load: $e');
    }
  }

  String get _name => _user?.displayName ?? _fallbackName;
  String get _email => _user?.email ?? '';
  String get _initial => _user?.initial ?? _fallbackName.characters.first;

  String _figure(int? n) => n == null ? '–' : '$n';

  List<KpiStat> get _kpis => [
        KpiStat(label: 'คอร์ส', value: _figure(_stats?.courses)),
        KpiStat(label: 'เรียนจบ', value: _figure(_stats?.completed)),
        KpiStat(label: 'ใบรับรอง', value: _figure(_stats?.certificates)),
      ];

  Future<void> _logout() => logoutAndOpenLogin(context);

  void _openMenu(String label) {
    final route = _menuItems.firstWhere((m) => m.label == label).route;
    // My Courses is a tab (replace); the rest are pushed so Back returns here.
    if (route == '/learn') {
      context.go(route);
    } else {
      context.push(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveBuilder(mobile: _buildMobile, desktop: _buildDesktop);
  }

  Widget _buildMobile(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          child: CenteredContent(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  children: [
                    AppAvatar(initial: _initial, size: 72, fontSize: 24),
                    const SizedBox(height: 10),
                    Text(
                      _name,
                      style: AppTypography.base(16, weight: FontWeight.w700),
                    ),
                    Text(
                      _email,
                      style: AppTypography.base(
                        12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                AppCard.list(
                  child: Column(
                    children: [
                      for (final item in _menuItems)
                        ListTile(
                          leading: Icon(item.icon, size: 20),
                          title: Text(item.label),
                          trailing: const Icon(
                            Icons.chevron_right,
                            size: 18,
                            color: AppColors.textSecondary,
                          ),
                          onTap: () => _openMenu(item.label),
                        ),
                    ],
                  ),
                ),
                AppCard.list(
                  child: ListTile(
                    leading: const Icon(
                      Icons.logout_rounded,
                      size: 20,
                      color: AppColors.danger,
                    ),
                    title: Text(
                      'ออกจากระบบ',
                      style: AppTypography.base(
                        14,
                        weight: FontWeight.w600,
                        color: AppColors.danger,
                      ),
                    ),
                    onTap: _logout,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: AppBottomNav(
        currentIndex: 4,
        onTap: (i) => NavTargets.onTab(context, i),
      ),
    );
  }

  Widget _buildDesktop(BuildContext context) {
    return DesktopShell(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 260,
              child: Column(
                children: [
                  AppAvatar(initial: _initial, size: 88, fontSize: 28),
                  const SizedBox(height: 12),
                  Text(
                    _name,
                    textAlign: TextAlign.center,
                    style: AppTypography.base(
                      17,
                      weight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    _email,
                    style: AppTypography.base(
                      12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  AppProgressBar(value: _stats?.progress ?? 0),
                  const SizedBox(height: 6),
                  Text(
                    _stats == null
                        ? 'Learning Progress'
                        : '${(_stats!.progress * 100).round()}% Learning Progress',
                    style: AppTypography.base(
                      11.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 20),
                  AppButton.ghost(
                      icon: Icons.logout_rounded,
                      label: 'ออกจากระบบ',
                      onPressed: _logout),
                ],
              ),
            ),
            const SizedBox(width: 36),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var i = 0; i < _desktopTabs.length; i++) ...[
                          if (i > 0) const SizedBox(width: 8),
                          AppChip(
                            label: _desktopTabs[i],
                            onTap: () => _openMenu(_desktopTabs[i]),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  KpiRow(stats: _kpis),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
