import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/app_dependencies.dart';
import '../../../core/router/nav_targets.dart';
import '../../../core/theme/typography.dart';
import '../../../core/widgets/app_bottom_nav.dart';
import '../../../core/widgets/hifi_button.dart';
import '../../../core/widgets/app_chip.dart';
import '../../../core/widgets/hifi_text_field.dart';
import '../../../core/widgets/gradient_course_card.dart';
import '../../../core/widgets/responsive.dart';
import '../data/course_catalog_sample.dart';
import '../data/explore_repository.dart';
import 'course_filter_sheet.dart';
import 'course_list_tile.dart';
import '../../../core/widgets/role_scaffold.dart';
import '../../../core/widgets/app_state_view.dart';

const _searchHint = 'ค้นหาคอร์ส, สกิล, อาจารย์...';

class HifiExploreScreen extends StatefulWidget {
  const HifiExploreScreen({super.key});

  @override
  State<HifiExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<HifiExploreScreen> {
  int _category = 0;
  CourseFilter _filter = const CourseFilter();

  /// The demo's labels offline; on the API, filled by `_loadCategories`
  /// (chips without a server slug would filter nothing).
  late List<ExploreCategory> _categories = _repo.bundledOnly
      ? [
          for (final label in CourseCatalogSample.categories)
            ExploreCategory(label: label),
        ]
      : const [];
  List<CatalogCourse>? _courses;
  bool _failed = false;

  ExploreRepository get _repo => AppDependencies.exploreRepository;

  @override
  void initState() {
    super.initState();
    if (_repo.bundledOnly) {
      // The bundled demo needs no network, so the first frame already has it.
      _courses = CourseCatalogSample.all;
    } else {
      _loadCategories();
      _loadCourses();
    }
  }

  Future<void> _loadCategories() async {
    try {
      final categories = await _repo.categories();
      if (mounted) setState(() => _categories = categories);
    } on Object catch (e) {
      debugPrint('categories failed to load: $e');
    }
  }

  Future<void> _loadCourses() async {
    setState(() {
      _courses = null;
      _failed = false;
    });
    final slug =
        _category < _categories.length ? _categories[_category].slug : null;
    try {
      final courses = await _repo.courses(category: slug);
      if (!mounted) return;
      setState(() => _courses = courses);
    } on Object catch (e) {
      debugPrint('explore failed to load: $e');
      if (!mounted) return;
      setState(() => _failed = true);
    }
  }

  void _selectCategory(int i) {
    if (i == _category) return;
    setState(() => _category = i);
    if (!_repo.bundledOnly) _loadCourses();
  }

  List<String> get _labels => [for (final c in _categories) c.label];

  List<CatalogCourse> get _trending =>
      (_courses ?? const <CatalogCourse>[]).take(2).toList();

  /// Loading, error or empty content; null when there are courses to show.
  Widget? _stateView() {
    final courses = _courses;
    if (courses != null && courses.isNotEmpty) return null;
    if (_failed) {
      return AppStateView.error(
        message: 'โหลดคอร์สไม่สำเร็จ',
        onRetry: _loadCourses,
      );
    }
    if (courses == null) return const AppStateView.loading();
    return const AppStateView.empty(message: 'ยังไม่มีคอร์สในหมวดนี้');
  }

  void _openSearch() => context.push('/search');

  Future<void> _openFilter() async {
    final result = await showCourseFilterSheet(context, _filter);
    if (result != null && mounted) setState(() => _filter = result);
  }

  List<CatalogCourse> get _filteredAll =>
      (_courses ?? const <CatalogCourse>[]).where(_filter.matches).toList();

  Widget _categoryChips(List<String> categories) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < categories.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            AppChip(
              label: categories[i],
              active: i == _category,
              onTap: () => _selectCategory(i),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveBuilder(mobile: _buildMobile, desktop: _buildDesktop);
  }

  // ---------------------------------------------------------------- mobile

  Widget _buildMobile(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          child: CenteredContent(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: HifiTextField(
                          hint: _searchHint,
                          readOnly: true,
                          onTap: _openSearch,
                        ),
                      ),
                      const SizedBox(width: 8),
                      AppButton.ghost(
                        icon: Icons.tune_rounded,
                        label: _filter.isActive ? 'ตัวกรอง •' : 'ตัวกรอง',
                        onPressed: _openFilter,
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: _categoryChips(_labels.take(6).toList()),
                ),
                if (_stateView() case final view?) view,
                if (_trending.isNotEmpty)
                  const _MobileSectionTitle('กำลังมาแรง'),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < _trending.length; i++) ...[
                          if (i > 0) const SizedBox(width: 12),
                          _courseCard(context, _trending[i], width: 180),
                        ],
                      ],
                    ),
                  ),
                ),
                if (_trending.isNotEmpty)
                  const _MobileSectionTitle('คอร์สทั้งหมด'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    children: [
                      for (final c
                          in _filteredAll.skip(_filter.isActive ? 0 : 2)) ...[
                        CourseListTile(
                          course: c,
                          onTap: () => context.push('/course/${c.id}'),
                        ),
                        const SizedBox(height: 10),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: AppBottomNav(
        currentIndex: 1,
        onTap: (i) => NavTargets.onTab(context, i),
      ),
    );
  }

  // --------------------------------------------------------------- desktop

  Widget _buildDesktop(BuildContext context) {
    return DesktopShell(
      activeRoute: '/explore',
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: HifiTextField(
                    hint: _searchHint,
                    readOnly: true,
                    onTap: _openSearch,
                  ),
                ),
                const SizedBox(width: 12),
                AppButton.ghost(
                  icon: Icons.tune_rounded,
                  label: _filter.isActive ? 'ตัวกรอง •' : 'ตัวกรอง',
                  onPressed: _openFilter,
                ),
              ],
            ),
            const SizedBox(height: 16),
            _categoryChips(_labels),
            const SizedBox(height: 20),
            const Text(
              'คอร์สทั้งหมด',
              style: AppTypography.sectionTitle,
            ),
            const SizedBox(height: 14),
            if (_stateView() case final view?) view,
            CardGrid(
              columns: 4,
              children: [
                for (final c in _filteredAll) _courseCard(context, c),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Widget _courseCard(BuildContext context, CatalogCourse c, {double? width}) {
  return GradientCourseCard(
    width: width,
    title: c.title,
    gradient: c.gradient,
    meta: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [Text(c.rating), Text(c.price)],
    ),
    onTap: () => context.push('/course/${c.id}'),
  );
}

class _MobileSectionTitle extends StatelessWidget {
  const _MobileSectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
      child: Text(text, style: AppTypography.sectionTitle),
    );
  }
}
