import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/app_dependencies.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/typography.dart';
import '../../../core/widgets/hifi_button.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/responsive.dart';
import '../../../core/widgets/status_pill.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../learn/presentation/learn_sample_data.dart';
import 'course_back_button.dart';
import '../../../core/widgets/app_state_view.dart';
import 'course_content.dart';
import '../../../core/widgets/role_scaffold.dart';
import '../../../data/mock/current_user.dart';

class HifiCourseDetailScreen extends StatefulWidget {
  /// Route parameter: a numeric id loads from the API, anything else (the
  /// bundled `go-backend` slug) shows the sample content.
  final String courseId;

  const HifiCourseDetailScreen({super.key, required this.courseId});

  @override
  State<HifiCourseDetailScreen> createState() => _HifiCourseDetailScreenState();
}

class _HifiCourseDetailScreenState extends State<HifiCourseDetailScreen> {
  CourseContent? _content;
  bool _failed = false;

  /// Set when the signed-in learner already owns this course: the page then
  /// offers "start/continue" instead of "buy", and every lesson is open.
  _Ownership? _owned;

  /// A course on the server (numeric id, online). Text ids are the bundled
  /// demo courses.
  late final bool _isApiCourse =
      !AppDependencies.catalogRepository.bundledOnly &&
          ApiCatalogRepository.numericId(widget.courseId) != null;

  @override
  void initState() {
    super.initState();
    if (_isApiCourse) {
      _load();
    } else {
      _content = CourseContent.sample();
    }
  }

  /// Back from a lesson or checkout: read the course and ownership again.
  /// The page stays as it is while that loads.
  void _refresh() {
    if (mounted && _isApiCourse && !_failed) _load(refresh: true);
  }

  /// A real course that fails to load (offline, 404/5xx) shows an error with
  /// a retry, never the demo course, which could then be "bought".
  Future<void> _load({bool refresh = false}) async {
    if (_failed) setState(() => _failed = false);
    final repo = AppDependencies.catalogRepository;
    CourseContent? content;
    try {
      final course = await repo.course(widget.courseId);
      final sections =
          course == null ? null : await repo.curriculum(widget.courseId);
      if (course != null) {
        content = CourseContent.fromApi(course, sections ?? const []);
      }
    } on Object catch (e) {
      debugPrint('course failed to load: $e');
    }
    final owned = content == null ? null : await _ownership(content);
    if (!mounted) return;
    // A refresh that fails keeps what the page already shows.
    if (refresh && content == null) return;
    setState(() {
      _content = owned == null ? content : content!.unlocked();
      _owned = owned;
      _failed = content == null;
    });
  }

  /// The app only saves a lesson when it is completed, so the server's
  /// last lesson is one already done: continue with the lesson after it, or
  /// that lesson again when it was the last one.
  static String _afterLastLesson(CourseContent content, String resume) {
    final i = content.lessons.indexWhere((l) => l.route == resume);
    if (i >= 0 && i + 1 < content.lessons.length) {
      return content.lessons[i + 1].route;
    }
    return resume;
  }

  /// Looks this course up in the learner's own courses (`/me/courses`). A
  /// guest, or a list that fails to load, leaves the page as a course to buy:
  /// the API refuses a second purchase anyway.
  Future<_Ownership?> _ownership(CourseContent content) async {
    EnrolledCourse? mine;
    try {
      final enrolled = await AppDependencies.learnRepository.enrolled();
      for (final c in enrolled) {
        if (c.id == widget.courseId) mine = c;
      }
    } on Object catch (e) {
      debugPrint('my courses failed to load: $e');
    }
    if (mine == null) return null;
    final resume = mine.resumeRoute;
    final started =
        mine.progress > 0 || (resume?.startsWith('/player/') ?? false);
    final route = resume != null && resume.startsWith('/player/')
        ? _afterLastLesson(content, resume)
        : (content.lessons.isEmpty ? null : content.lessons.first.route);
    return _Ownership(
      label: started ? 'เรียนต่อ' : 'เริ่มเรียน',
      route: route,
      progress: mine.progress,
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = _content;
    if (content == null && _failed) {
      return Scaffold(
        appBar: AppBar(title: const Text('คอร์ส')),
        body: AppStateView.error(
          message: 'โหลดข้อมูลคอร์สไม่สำเร็จ',
          onRetry: _load,
        ),
      );
    }
    if (content == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final courseId = widget.courseId;
    return ResponsiveBuilder(
      mobile: (_) => Scaffold(
        body: _CourseMobile(
          courseId: courseId,
          content: content,
          owned: _owned,
        ),
      ),
      desktop: (_) => DesktopShell(
        role: CurrentUser.role,
        activeRoute: '/explore',
        child: _CourseDesktop(
          courseId: courseId,
          content: content,
          owned: _owned,
        ),
      ),
    );
  }
}

/// Opens a lesson or checkout from the course page, then reloads the page
/// on the way back, so the progress and "owned" state are not stale.
Future<void> _openAndRefresh(BuildContext context, String route) async {
  final page = context.findAncestorStateOfType<_HifiCourseDetailScreenState>();
  await context.push(route);
  page?._refresh();
}

/// What an owner sees in place of the price and the buy button.
class _Ownership {
  const _Ownership({
    required this.label,
    required this.route,
    required this.progress,
  });

  /// "เริ่มเรียน" for a course never opened, "เรียนต่อ" after that.
  final String label;

  /// The lesson to open: where the learner stopped, else the first lesson.
  /// Null for a course with no lessons yet, which hides the button.
  final String? route;

  /// 0-1.
  final double progress;

  String get statusLine =>
      'คุณซื้อคอร์สนี้แล้ว · เรียนไป ${(progress * 100).round()}%';
}

class _OwnedButton extends StatelessWidget {
  const _OwnedButton({required this.owned});

  final _Ownership owned;

  @override
  Widget build(BuildContext context) {
    final route = owned.route;
    if (route == null) return const SizedBox.shrink();
    return AppButton.primary(
      label: owned.label,
      onPressed: () => _openAndRefresh(context, route),
      expand: true,
    );
  }
}

// ---------------------------------------------------------------- mobile

class _CourseMobile extends StatelessWidget {
  final String courseId;
  final CourseContent content;
  final _Ownership? owned;

  const _CourseMobile({
    required this.courseId,
    required this.content,
    this.owned,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            child: CenteredContent(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    height: 200,
                    decoration:
                        const BoxDecoration(gradient: AppGradients.brand),
                    child: const SafeArea(
                      bottom: false,
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: CourseBackButton(),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          content.title,
                          style:
                              AppTypography.base(17, weight: FontWeight.w700),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          content.metaMobile,
                          style: AppTypography.base(
                            12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (owned != null)
                          Text(
                            owned!.statusLine,
                            style: AppTypography.base(
                              13,
                              weight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                          )
                        else
                          _PriceRow(
                            priceSize: 22,
                            priceLabel: content.priceLabel,
                            oldPriceLabel: content.oldPriceLabel,
                            discountLabel: content.discountBadge,
                            oldPriceSize: 13,
                          ),
                        const SizedBox(height: 16),
                        if (content.outcomes.isNotEmpty) ...[
                          const _SectionHeading('สิ่งที่คุณจะได้เรียนรู้'),
                          Text(
                            [for (final o in content.outcomes) '✓ $o']
                                .join('\n'),
                            style: AppTypography.base(
                              12.5,
                              color: AppColors.textSecondary,
                              height: 1.8,
                            ),
                          ),
                        ],
                        const _SectionHeading('หลักสูตร'),
                        for (var i = 0; i < content.lessons.length; i++) ...[
                          if (i > 0) const SizedBox(height: 8),
                          _CurriculumCard(
                            lesson: content.lessons[i],
                            durationSize: 11,
                          ),
                        ],
                        _ReviewsLink(courseId: courseId),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // Sticky bottom CTA
        Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: CenteredContent(
                child: owned != null
                    ? _OwnedButton(owned: owned!)
                    : AppButton.primary(
                        label: 'ซื้อคอร์สนี้เลย — ${content.priceLabel}',
                        onPressed: () =>
                            _openAndRefresh(context, '/checkout/$courseId'),
                        expand: true,
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// --------------------------------------------------------------- desktop

class _CourseDesktop extends StatelessWidget {
  final String courseId;
  final CourseContent content;
  final _Ownership? owned;

  const _CourseDesktop({
    required this.courseId,
    required this.content,
    this.owned,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 320,
                      decoration: BoxDecoration(
                        gradient: AppGradients.brand,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Align(
                        alignment: Alignment.topLeft,
                        child: CourseBackButton(),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      content.title,
                      style: AppTypography.base(24, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      content.metaDesktop,
                      style: AppTypography.base(
                        13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 18),
                    if (content.outcomes.isNotEmpty) ...[
                      const _SectionHeading('สิ่งที่คุณจะได้เรียนรู้'),
                      CardGrid(
                        columns: 3,
                        children: [
                          for (final o in content.outcomes.take(3))
                            AppCard(
                              child: Text(
                                '✓ $o',
                                style: AppTypography.base(
                                  12.5,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                    const _SectionHeading('หลักสูตร'),
                    for (var i = 0; i < content.lessons.length; i++) ...[
                      if (i > 0) const SizedBox(height: 8),
                      _CurriculumCard(
                        lesson: content.lessons[i],
                        durationSize: 11.5,
                      ),
                    ],
                    _ReviewsLink(courseId: courseId),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 24),
            SizedBox(
              width: 300,
              child: SingleChildScrollView(
                child: owned != null
                    ? _OwnedCard(owned: owned!, content: content)
                    : _PurchaseCard(courseId: courseId, content: content),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PurchaseCard extends StatelessWidget {
  final String courseId;
  final CourseContent content;

  const _PurchaseCard({required this.courseId, required this.content});

  @override
  Widget build(BuildContext context) {
    final infoStyle = AppTypography.base(
      12,
      color: AppColors.textSecondary,
      height: 2,
    );
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                content.priceLabel,
                style: AppTypography.base(
                  24,
                  weight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
              if (content.oldPriceLabel != null) ...[
                const SizedBox(width: 8),
                Text(
                  content.oldPriceLabel!,
                  style: AppTypography.base(
                    13,
                    color: AppColors.textSecondary,
                  ).copyWith(decoration: TextDecoration.lineThrough),
                ),
              ],
            ],
          ),
          if (content.savingsBadge != null) ...[
            const SizedBox(height: 4),
            StatusPill(
              label: content.savingsBadge!,
              variant: StatusPillVariant.error,
            ),
          ],
          const SizedBox(height: 16),
          AppButton.primary(
            label: 'ซื้อคอร์สนี้เลย',
            onPressed: () => _openAndRefresh(context, '/checkout/$courseId'),
            expand: true,
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.only(top: 12),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.cardBorder)),
            ),
            child: Text(content.infoLines, style: infoStyle),
          ),
        ],
      ),
    );
  }
}

/// The desktop side card for a course the learner already owns.
class _OwnedCard extends StatelessWidget {
  const _OwnedCard({required this.owned, required this.content});

  final _Ownership owned;
  final CourseContent content;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            owned.statusLine,
            style: AppTypography.base(
              14,
              weight: FontWeight.w700,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: owned.progress,
              minHeight: 6,
              backgroundColor: AppColors.border,
            ),
          ),
          const SizedBox(height: 16),
          _OwnedButton(owned: owned),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.only(top: 12),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.cardBorder)),
            ),
            child: Text(
              content.infoLines,
              style: AppTypography.base(
                12,
                color: AppColors.textSecondary,
                height: 2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- shared

class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 10),
      child: Text(text, style: AppTypography.sectionTitle),
    );
  }
}

class _PriceRow extends StatelessWidget {
  const _PriceRow({
    required this.priceSize,
    required this.priceLabel,
    required this.oldPriceLabel,
    required this.discountLabel,
    required this.oldPriceSize,
  });

  final double priceSize;
  final String priceLabel;
  final String? oldPriceLabel;
  final String? discountLabel;
  final double oldPriceSize;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          priceLabel,
          style: AppTypography.base(
            priceSize,
            weight: FontWeight.w700,
            color: AppColors.primary,
          ),
        ),
        if (oldPriceLabel != null) ...[
          const SizedBox(width: 8),
          Text(
            oldPriceLabel!,
            style: AppTypography.base(
              oldPriceSize,
              color: AppColors.textSecondary,
            ).copyWith(decoration: TextDecoration.lineThrough),
          ),
        ],
        if (discountLabel != null) ...[
          const SizedBox(width: 8),
          StatusPill(
            label: discountLabel!,
            variant: StatusPillVariant.error,
          ),
        ],
      ],
    );
  }
}

class _CurriculumCard extends StatelessWidget {
  const _CurriculumCard({required this.lesson, required this.durationSize});

  final CourseLessonRow lesson;
  final double durationSize;

  @override
  Widget build(BuildContext context) {
    final color = lesson.locked ? AppColors.textSecondary : AppColors.text;
    return AppCard(
      // Spec 12: tapping an unlocked lesson row navigates straight to the player.
      onTap:
          lesson.locked ? null : () => _openAndRefresh(context, lesson.route),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              '${lesson.prefix} ${lesson.title}',
              style: AppTypography.base(13, color: color),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            lesson.duration,
            style: AppTypography.base(
              durationSize,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens the reviews page. Only shown for courses that exist on the server
/// (numeric id, online), since the bundled demo courses have no reviews.
class _ReviewsLink extends StatelessWidget {
  const _ReviewsLink({required this.courseId});

  final String courseId;

  @override
  Widget build(BuildContext context) {
    if (AppDependencies.catalogRepository.bundledOnly ||
        int.tryParse(courseId) == null) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: AppButton.secondary(
        label: 'รีวิวและให้คะแนนคอร์ส',
        onPressed: () => context.push('/course/$courseId/reviews'),
        expand: true,
      ),
    );
  }
}
