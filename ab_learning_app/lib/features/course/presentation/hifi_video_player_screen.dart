import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/app_dependencies.dart';
import '../../../core/events/learning_events.dart';
import '../../../core/theme/colors.dart';
import '../../../data/mock/mock_repository.dart';
import '../../../data/mock/models.dart';
import '../../../core/theme/typography.dart';
import '../../../core/widgets/hifi_button.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_chip.dart';
import '../../../core/widgets/app_progress_bar.dart';
import '../../../core/widgets/app_state_view.dart';
import '../../../core/widgets/responsive.dart';
import '../../catalog/data/catalog_models.dart';
import '../../catalog/data/catalog_repository.dart';
import 'course_back_button.dart';

/// Demo content from `02-hifi-mockups.html` (screen 13), used only for the
/// bundled demo lessons (text ids, or `USE_MOCK_AUTH`). A real lesson that
/// fails to load shows an error with a retry, never this demo.
const _lessonTitle = 'REST API with Go';
const _nextLessonTitle = 'JWT Authentication';
const _tabs = <String>['Resources', 'Notes', 'Discussion', 'Ask AI ✨'];

class HifiVideoPlayerScreen extends StatefulWidget {
  final String lessonId;

  const HifiVideoPlayerScreen({super.key, required this.lessonId});

  @override
  State<HifiVideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<HifiVideoPlayerScreen> {
  int _tab = 0;

  /// Server data for a numeric lesson id (null for the bundled demo lessons).
  LessonDetail? _detail;

  /// Every lesson of the same course, in order, for "next lesson".
  List<CatalogLesson> _siblings = const [];
  bool _loading = false;

  /// The course's title and the learner's progress in it, for the desktop
  /// sidebar. Null when they could not be read; the sidebar then leaves
  /// them out rather than show the mockup's.
  String? _courseTitle;
  double? _courseProgress;

  /// Whether the learner owns this course: true or false once `/me/courses`
  /// has answered, null when it could not be read. Someone watching a free
  /// preview does not own it, and the paid lessons are refused (403).
  bool? _ownsCourse;

  /// A lesson that lives on the server (numeric id, online).
  late final bool _isApiLesson =
      !AppDependencies.catalogRepository.bundledOnly &&
          ApiCatalogRepository.numericId(widget.lessonId) != null;

  @override
  void initState() {
    super.initState();
    if (_isApiLesson) {
      _loading = true;
      _loadFromApi();
    }
  }

  Future<void> _loadFromApi() async {
    if (!_loading) setState(() => _loading = true);
    final repo = AppDependencies.catalogRepository;
    LessonDetail? detail;
    List<CatalogSection>? sections;
    try {
      detail = await repo.lesson(widget.lessonId);
      sections =
          detail == null ? null : await repo.curriculum('${detail.courseId}');
    } on Object catch (e) {
      debugPrint('lesson failed to load: $e');
    }
    String? courseTitle;
    double? progress;
    bool? owns;
    if (detail != null) {
      final courseId = '${detail.courseId}';
      try {
        courseTitle = (await repo.course(courseId))?.title;
      } on Object catch (e) {
        debugPrint('course title failed to load: $e');
      }
      try {
        final enrolled = await AppDependencies.learnRepository.enrolled();
        owns = false;
        for (final c in enrolled) {
          if (c.id == courseId) {
            progress = c.progress;
            owns = true;
          }
        }
      } on Object catch (e) {
        debugPrint('course progress failed to load: $e');
      }
    }
    if (!mounted) return;
    setState(() {
      _detail = detail;
      _siblings = [for (final s in sections ?? const []) ...s.lessons];
      _courseTitle = courseTitle;
      _courseProgress = progress;
      _ownsCourse = owns;
      _loading = false;
    });
  }

  bool get _fromApi => _detail != null;

  int get _apiIndex =>
      _siblings.indexWhere((l) => '${l.id}' == widget.lessonId);

  CatalogLesson? get _apiNext {
    final i = _apiIndex;
    return i >= 0 && i + 1 < _siblings.length ? _siblings[i + 1] : null;
  }

  /// A lesson the learner can't open yet: they don't own the course and it
  /// is neither a free preview nor a quiz (the curriculum's own rule).
  bool _isLocked(CatalogLesson l) =>
      _ownsCourse == false &&
      l.type != 'quiz' &&
      !l.isPreview &&
      l.videoUrl == null;

  /// Where a lesson in the list leads: the lesson itself, or the course
  /// page to buy it when it is locked.
  String _routeFor(CatalogLesson l) {
    if (_isLocked(l)) return '/course/${_detail!.courseId}';
    return l.type == 'quiz' ? '/quiz/${l.id}' : '/player/${l.id}';
  }

  String get _title => _detail?.title ?? _lessonTitle;

  String get _durationLabel => _detail?.durationLabel ?? '24:35';

  int get _lessonNumber => _fromApi ? (_apiIndex < 0 ? 1 : _apiIndex + 1) : 8;

  /// The lesson comes from the shared [MockRepository] when its id is known
  /// (ids `l1`, `l2`, ...). Any other id is the mockup's demo lesson, which
  /// continues with the first lesson that is not completed yet.
  bool get _isKnownLesson => MockRepository.lessonById(widget.lessonId) != null;

  LessonItem? get _nextLesson {
    if (_isKnownLesson) return MockRepository.nextLessonAfter(widget.lessonId);
    for (final section in MockRepository.curriculumFor('')) {
      for (final lesson in section.lessons) {
        if (lesson.state != LessonState.completed) return lesson;
      }
    }
    return null;
  }

  String get _nextTitle {
    if (_fromApi) return _apiNext?.title ?? 'จบหลักสูตร';
    if (!_isKnownLesson) return _nextLessonTitle;
    return _nextLesson?.title ?? 'จบหลักสูตร';
  }

  Future<void> _goNext() async {
    if (_fromApi) {
      await _goNextFromApi();
      return;
    }
    if (_isKnownLesson) MockRepository.completeLesson(widget.lessonId);
    final next = _nextLesson;
    if (next == null) {
      _showCourseCompleteDialog();
      return;
    }
    context.push(next.hasQuiz ? '/quiz/${next.id}' : '/player/${next.id}');
  }

  /// Marks this lesson completed on the server, then opens the next one.
  Future<void> _goNextFromApi() async {
    final detail = _detail!;
    final next = _apiNext;
    if (_ownsCourse == false) {
      // A free preview: nothing to save, and the next paid lesson would be
      // refused, so "next" goes on to it only when it is open too.
      if (next == null) {
        context.push('/course/${detail.courseId}');
      } else {
        context.push(_routeFor(next));
      }
      return;
    }
    final saved = await AppDependencies.catalogRepository.saveProgress(
      widget.lessonId,
      watchedSeconds: detail.durationSeconds,
      status: 'completed',
    );
    if (!mounted) return;
    final repo = AppDependencies.catalogRepository;
    final watchMore =
        repo is ApiCatalogRepository ? repo.lastWatchMoreSeconds : 0;
    if (watchMore > 0) {
      // The admin's minimum watch rule: stay on this lesson.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(watchMoreMessage(watchMore))),
      );
      return;
    }
    if (saved) {
      LearningEvents.notifyChanged();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('บันทึกความคืบหน้าไม่สำเร็จ')),
      );
    }
    if (next == null) {
      _showCourseCompleteDialog();
      return;
    }
    context.push(_routeFor(next));
  }

  void _showCourseCompleteDialog() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('เรียนครบทุกบทแล้ว!'),
        content: const Text('ยอดเยี่ยม คุณเรียนจบทุกบทในหลักสูตรนี้แล้ว'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              if (context.canPop()) {
                context.pop();
              } else {
                context.go('/learn');
              }
            },
            child: const Text('กลับ'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_isApiLesson && _detail == null) {
      return Scaffold(
        // The default back arrow: the translucent white one is for over
        // the video and can't be seen on this light bar.
        appBar: AppBar(),
        body: AppStateView.error(
          message: 'โหลดบทเรียนไม่สำเร็จ',
          onRetry: _loadFromApi,
        ),
      );
    }
    return Scaffold(
      body: ResponsiveBuilder(
        mobile: _buildMobile,
        desktop: _buildDesktop,
      ),
    );
  }

  Widget _tabContent() {
    if (_tab != 0) {
      return AppCard(
        child: Text(
          'ยังไม่มีข้อมูลในแท็บนี้',
          style: AppTypography.base(12.5, color: AppColors.textSecondary),
        ),
      );
    }
    return AppCard(
      child: SizedBox(
        width: double.infinity,
        child: Text(
          '📎 slides-rest-api.pdf\n📎 source-code.zip',
          style: AppTypography.base(12.5, color: AppColors.textSecondary),
        ),
      ),
    );
  }

  Widget _buildMobile(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            child: CenteredContent(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    label: 'Video player, lesson ${widget.lessonId}',
                    child: Container(
                      height: 210,
                      color: AppColors.playerSurface,
                      child: const Stack(
                        children: [
                          Center(
                            child: Icon(
                              Icons.play_arrow,
                              size: 36,
                              color: Colors.white,
                            ),
                          ),
                          SafeArea(
                            bottom: false,
                            child: Align(
                              alignment: Alignment.topLeft,
                              child: CourseBackButton(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _title,
                          style:
                              AppTypography.base(14, weight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'บทเรียนที่ $_lessonNumber · $_durationLabel · ถัดไป: $_nextTitle',
                          style: AppTypography.base(
                            11.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        // Resources, notes, discussion and Ask AI have no
                        // API yet; a real lesson shows none of the mockup's.
                        if (!_fromApi) ...[
                          const SizedBox(height: 12),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (var i = 0; i < _tabs.length; i++) ...[
                                  if (i > 0) const SizedBox(width: 8),
                                  AppChip(
                                    label: _tabs[i],
                                    active: i == _tab,
                                    onTap: () => setState(() => _tab = i),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          _tabContent(),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // Sticky "Next lesson" bar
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
                child: AppButton.primary(
                  label: 'บทเรียนถัดไป: $_nextTitle →',
                  onPressed: _goNext,
                  expand: true,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDesktop(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Container(
            color: AppColors.playerSurface,
            child: Column(
              children: [
                Expanded(
                  child: Semantics(
                    label: 'Video player, lesson ${widget.lessonId}',
                    child: const Stack(
                      children: [
                        Center(
                          child: Icon(
                            Icons.play_arrow,
                            size: 52,
                            color: Colors.white,
                          ),
                        ),
                        SafeArea(
                          child: Align(
                            alignment: Alignment.topLeft,
                            child: CourseBackButton(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (!_fromApi)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 16,
                    ),
                    color: AppColors.playerSurface,
                    child: Row(
                      children: [
                        for (final (i, label) in const [
                          'Transcript',
                          'Notes',
                          'Discussion'
                        ].indexed) ...[
                          if (i > 0) const SizedBox(width: 16),
                          i == 0
                              ? AppChip(label: label, active: true)
                              : Text(
                                  label,
                                  style: AppTypography.base(
                                    12.5,
                                    color: AppColors.textOnDarkMuted,
                                  ),
                                ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        Container(
          width: 360,
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(left: BorderSide(color: AppColors.border)),
          ),
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _fromApi ? _apiSidebar() : _demoSidebar(),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The real course: its title, the learner's progress and every lesson,
  /// the current one highlighted and the others one tap away.
  List<Widget> _apiSidebar() {
    final progress = _courseProgress;
    return [
      if (_courseTitle != null)
        Text(
          _courseTitle!,
          style: AppTypography.base(14, weight: FontWeight.w600),
        ),
      if (progress != null) ...[
        const SizedBox(height: 10),
        AppProgressBar(value: progress),
        const SizedBox(height: 10),
        Text(
          '${(progress * 100).round()}% เสร็จแล้ว',
          style: AppTypography.base(11, color: AppColors.textSecondary),
        ),
      ],
      const SizedBox(height: 16),
      // The only way to mark this lesson done on a wide screen: the lesson
      // list below just opens lessons and saves nothing.
      AppButton.primary(
        label: 'บทเรียนถัดไป: $_nextTitle →',
        onPressed: _goNext,
        expand: true,
      ),
      const SizedBox(height: 16),
      if (_siblings.isEmpty) _currentLessonCard(),
      for (final lesson in _siblings) ...[
        '${lesson.id}' == widget.lessonId
            ? _currentLessonCard()
            : AppCard(
                onTap: () => context.push(_routeFor(lesson)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isLocked(lesson) ? '🔒 ${lesson.title}' : lesson.title,
                      style: AppTypography.base(
                        12.5,
                        color: _isLocked(lesson)
                            ? AppColors.textSecondary
                            : AppColors.text,
                      ),
                    ),
                    Text(
                      _isLocked(lesson)
                          ? 'ซื้อคอร์สเพื่อเรียนบทนี้'
                          : lesson.type == 'quiz'
                              ? 'แบบทดสอบ'
                              : lesson.durationLabel,
                      style: AppTypography.base(
                        11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
        const SizedBox(height: 8),
      ],
    ];
  }

  Widget _currentLessonCard() => AppCard(
        borderColor: AppColors.primary,
        borderWidth: 2,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '▶ $_title',
              style: AppTypography.base(12.5, weight: FontWeight.w600),
            ),
            Text(
              '$_durationLabel · กำลังเล่น',
              style: AppTypography.base(11, color: AppColors.textSecondary),
            ),
          ],
        ),
      );

  /// The bundled demo lesson keeps the mockup's sidebar (screen 13).
  List<Widget> _demoSidebar() => [
        Text(
          'Go Backend Professional',
          style: AppTypography.base(14, weight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        const AppProgressBar(value: 0.68),
        const SizedBox(height: 10),
        Text(
          '68% เสร็จแล้ว',
          style: AppTypography.base(11, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 16),
        _currentLessonCard(),
        const SizedBox(height: 8),
        AppCard(
          onTap: _goNext,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_nextTitle, style: AppTypography.base(12.5)),
              Text(
                '18:02',
                style: AppTypography.base(11, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '🔒 Production Deployment',
                style: AppTypography.base(12.5, color: AppColors.textSecondary),
              ),
              Text(
                '40:00',
                style: AppTypography.base(11, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      ];
}

/// "Keep watching" text for the minimum watch rule, e.g. 'อีก 1 นาที 5 วินาที'.
String watchMoreMessage(int seconds) {
  final m = seconds ~/ 60, s = seconds % 60;
  final parts = [if (m > 0) '$m นาที', if (s > 0 || m == 0) '$s วินาที'];
  return 'ต้องดูวิดีโอบทนี้ต่ออีก ${parts.join(' ')} จึงจะนับว่าเรียนจบ';
}
