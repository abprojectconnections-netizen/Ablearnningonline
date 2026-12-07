import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/di/app_dependencies.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/radius.dart';
import '../../../core/theme/typography.dart';
import '../../../data/mock/mock_repository.dart';
import '../../../data/mock/models.dart';
import '../../catalog/data/catalog_models.dart';

/// A course's sections and lessons. Numeric ids are real courses and load
/// from the API (`/courses/:id` and `/courses/:id/curriculum`); text ids
/// are the bundled demo courses.
class CurriculumScreen extends StatelessWidget {
  final String courseId;

  const CurriculumScreen({super.key, required this.courseId});

  @override
  Widget build(BuildContext context) {
    if (int.tryParse(courseId) != null) {
      return _ApiCurriculum(courseId: courseId);
    }
    final course = MockRepository.courseById(courseId);
    final sections = MockRepository.curriculumFor(courseId);

    return Scaffold(
      appBar: AppBar(title: Text(course.title)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.badge),
            child: LinearProgressIndicator(
              value: course.progress,
              minHeight: 8,
              backgroundColor: AppColors.cardBorder,
              valueColor: const AlwaysStoppedAnimation(AppColors.primary),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${course.completedLessons}/${course.totalLessons} lessons completed',
            style:
                AppTypography.caption.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 16),
          for (final section in sections)
            _SectionAccordion(courseId: courseId, section: section),
        ],
      ),
    );
  }
}

/// Real course: title and curriculum from the API.
class _ApiCurriculum extends StatefulWidget {
  const _ApiCurriculum({required this.courseId});

  final String courseId;

  @override
  State<_ApiCurriculum> createState() => _ApiCurriculumState();
}

class _ApiCurriculumState extends State<_ApiCurriculum> {
  String _title = '';
  List<CatalogSection>? _sections;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    final repo = AppDependencies.catalogRepository;
    try {
      final results = await Future.wait([
        repo.course(widget.courseId),
        repo.curriculum(widget.courseId),
      ]);
      final course = results[0] as CatalogCourse?;
      final sections = results[1] as List<CatalogSection>?;
      if (!mounted) return;
      setState(() {
        _title = course?.title ?? '';
        _sections = sections;
        _failed = sections == null;
      });
    } on Object catch (e) {
      debugPrint('curriculum failed to load: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sections = _sections;
    final Widget body;
    if (sections == null && _failed) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('โหลดบทเรียนไม่สำเร็จ'),
            TextButton(onPressed: _load, child: const Text('ลองใหม่')),
          ],
        ),
      );
    } else if (sections == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (sections.isEmpty) {
      body = const Center(child: Text('คอร์สนี้ยังไม่มีบทเรียน'));
    } else {
      body = ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final s in sections)
            _SectionAccordion(
              courseId: widget.courseId,
              section: CourseSection(
                title: s.title,
                lessons: [
                  for (final l in s.lessons)
                    LessonItem(
                      id: '${l.id}',
                      title: l.title,
                      duration: l.type == 'quiz' ? 'แบบทดสอบ' : l.durationLabel,
                      state: LessonState.inProgress,
                      hasQuiz: l.type == 'quiz',
                    ),
                ],
              ),
            ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(_title.isEmpty ? 'บทเรียน' : _title)),
      body: body,
    );
  }
}

class _SectionAccordion extends StatelessWidget {
  final String courseId;
  final CourseSection section;

  const _SectionAccordion({required this.courseId, required this.section});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            initiallyExpanded: true,
            title: Text(section.title, style: AppTypography.h2),
            childrenPadding: const EdgeInsets.only(bottom: 4),
            children: section.lessons
                .map((lesson) => _LessonRow(courseId: courseId, lesson: lesson))
                .toList(),
          ),
        ),
      ),
    );
  }
}

class _LessonRow extends StatelessWidget {
  final String courseId;
  final LessonItem lesson;

  const _LessonRow({required this.courseId, required this.lesson});

  IconData get _icon {
    switch (lesson.state) {
      case LessonState.completed:
        return Icons.check_circle;
      case LessonState.inProgress:
        return Icons.play_circle_fill;
      case LessonState.locked:
        return Icons.lock_outline;
    }
  }

  Color _iconColor() {
    switch (lesson.state) {
      case LessonState.completed:
        return AppColors.success;
      case LessonState.inProgress:
        return AppColors.primary;
      case LessonState.locked:
        return AppColors.textSecondary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = lesson.state == LessonState.locked;

    return ListTile(
      leading: Icon(_icon, color: _iconColor()),
      title: Text(
        lesson.title,
        style: AppTypography.body
            .copyWith(color: locked ? AppColors.textSecondary : AppColors.text),
      ),
      subtitle: Text(lesson.duration,
          style:
              AppTypography.caption.copyWith(color: AppColors.textSecondary)),
      trailing: locked ? null : const Icon(Icons.chevron_right, size: 18),
      enabled: !locked,
      onTap: locked
          ? null
          : () {
              if (lesson.hasQuiz) {
                context.push('/quiz/${lesson.id}');
              } else {
                context.push('/player/${lesson.id}');
              }
            },
    );
  }
}
