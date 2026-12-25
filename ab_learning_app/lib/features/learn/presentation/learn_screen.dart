import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/app_dependencies.dart';
import '../../../core/events/learning_events.dart';
import '../../../core/router/nav_targets.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/typography.dart';
import '../../../core/widgets/app_bottom_nav.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_progress_bar.dart';
import '../../../core/widgets/gradient_course_card.dart';
import '../../../core/widgets/responsive.dart';
import '../../corporate/presentation/company_paths_section.dart';
import '../application/continue_route.dart';
import 'learn_sample_data.dart';
import '../../../core/widgets/role_scaffold.dart';
import '../../../core/widgets/app_state_view.dart';

/// "My Learning" (bottom tab "Learn" / sidebar "My Learning").
///
/// There is no dedicated mockup for this screen: it is composed from the
/// existing Home "Continue learning" card and course list tile patterns.
class LearnScreen extends StatefulWidget {
  const LearnScreen({super.key});

  @override
  State<LearnScreen> createState() => _LearnScreenState();
}

class _LearnScreenState extends State<LearnScreen> {
  List<EnrolledCourse>? _courses;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    final repo = AppDependencies.learnRepository;
    if (repo.bundledOnly) {
      // The bundled demo needs no network, so the first frame already has it.
      _courses = LearnSampleData.enrolled;
    } else {
      _load();
      LearningEvents.changed.addListener(_refresh);
    }
  }

  @override
  void dispose() {
    LearningEvents.changed.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _courses = null;
      _failed = false;
    });
    await _fetch();
  }

  /// Back from a lesson: read the list again so progress and "continue"
  /// are up to date. The current list stays on screen meanwhile, and a
  /// failed reload keeps it.
  Future<void> _refresh() async {
    if (!mounted || AppDependencies.learnRepository.bundledOnly) return;
    if (_courses == null || _failed) return;
    try {
      final courses = await AppDependencies.learnRepository.enrolled();
      if (!mounted) return;
      setState(() => _courses = courses);
    } on Object catch (e) {
      debugPrint('my learning failed to refresh: $e');
    }
  }

  Future<void> _fetch() async {
    try {
      final courses = await AppDependencies.learnRepository.enrolled();
      if (!mounted) return;
      setState(() => _courses = courses);
    } on Object catch (e) {
      debugPrint('my learning failed to load: $e');
      if (!mounted) return;
      setState(() => _failed = true);
    }
  }

  /// Loading, error or empty content; null when there are courses to list.
  Widget? _stateView() {
    final courses = _courses;
    if (courses != null && courses.isNotEmpty) return null;
    if (_failed) {
      return AppStateView.error(
        message: 'โหลดคอร์สของคุณไม่สำเร็จ',
        onRetry: _load,
      );
    }
    if (courses == null) return const AppStateView.loading();
    return AppStateView.empty(
      message: 'ยังไม่มีคอร์สที่ลงทะเบียน',
      icon: Icons.school_outlined,
      actionLabel: 'เลือกคอร์ส',
      onAction: () => context.go('/explore'),
    );
  }

  Future<void> _resume(BuildContext context, EnrolledCourse c) async {
    final resume = c.resumeRoute;
    if (resume == null) {
      context.push('/player/${c.nextLessonId}');
      return;
    }
    final route = await continueRoute(c.id, resume);
    if (!context.mounted) return;
    await context.push(route);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveBuilder(
      mobile: (_) => _buildMobile(context),
      desktop: (_) => _buildDesktop(context),
    );
  }

  Widget _buildMobile(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
          child: CenteredContent(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'My Learning',
                  style: AppTypography.pageTitle,
                ),
                const SizedBox(height: 14),
                const CompanyPathsSection(),
                if (_stateView() case final view?) view,
                for (final c in _courses ?? const <EnrolledCourse>[]) ...[
                  AppCard(
                    onTap: () => _resume(context, c),
                    child: Row(
                      children: [
                        Container(
                          width: 80,
                          height: 56,
                          decoration: BoxDecoration(
                            gradient: c.gradient,
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                c.title,
                                style: AppTypography.base(
                                  12.5,
                                  weight: FontWeight.w600,
                                  height: 1.2,
                                ),
                              ),
                              const SizedBox(height: 6),
                              AppProgressBar(value: c.progress),
                              const SizedBox(height: 6),
                              _ProgressMeta(progress: c.progress),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: AppBottomNav(
        currentIndex: 2,
        onTap: (i) => NavTargets.onTab(context, i),
      ),
    );
  }

  Widget _buildDesktop(BuildContext context) {
    return DesktopShell(
      activeRoute: '/learn',
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'My Learning',
              style: AppTypography.pageTitle,
            ),
            const SizedBox(height: 20),
            const CompanyPathsSection(),
            if (_stateView() case final view?) view,
            CardGrid(
              columns: 3,
              children: [
                for (final c in _courses ?? const <EnrolledCourse>[])
                  GradientCourseCard(
                    title: c.title,
                    gradient: c.gradient,
                    extra: AppProgressBar(value: c.progress),
                    meta: _ProgressMeta(progress: c.progress),
                    onTap: () => _resume(context, c),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ProgressMeta extends StatelessWidget {
  const _ProgressMeta({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            '${(progress * 100).round()}% เสร็จแล้ว',
            overflow: TextOverflow.ellipsis,
            style: AppTypography.base(11, color: AppColors.textSecondary),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          'เรียนต่อ',
          style: AppTypography.base(
            11,
            weight: FontWeight.w600,
            color: AppColors.primary,
          ),
        ),
      ],
    );
  }
}
