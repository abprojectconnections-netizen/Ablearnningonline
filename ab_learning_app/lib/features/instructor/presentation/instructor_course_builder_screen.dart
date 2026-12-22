import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import 'quiz_editor_screen.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_state_view.dart';
import '../../../core/widgets/app_tiles.dart';
import '../../../core/widgets/status_labels.dart';

class InstructorCourseBuilderScreen extends ConsumerStatefulWidget {
  const InstructorCourseBuilderScreen({required this.courseId, super.key});
  final int courseId;

  @override
  ConsumerState<InstructorCourseBuilderScreen> createState() =>
      _InstructorCourseBuilderScreenState();
}

class _InstructorCourseBuilderScreenState
    extends ConsumerState<InstructorCourseBuilderScreen> {
  Map<String, dynamic>? _course;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final course = await ref
          .read(apiClientProvider)
          .getInstructorCourse(widget.courseId);
      if (mounted) {
        setState(() {
          _course = course;
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _loading = false;
        });
      }
    }
  }

  bool get _editable =>
      _course?['status'] == 'draft' || _course?['status'] == 'rejected';

  bool get _readyToSubmit {
    final sections = _course?['sections'] as List<dynamic>? ?? const [];
    final lessons = sections
        .cast<Map<String, dynamic>>()
        .expand((section) => section['lessons'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>()
        .toList();
    return lessons.isNotEmpty &&
        lessons.every((lesson) =>
            lesson['type'] != 'video' ||
            (lesson['video_url'] as String? ?? '').isNotEmpty) &&
        lessons.every(
            (lesson) => lesson['type'] != 'quiz' || _questionCount(lesson) > 0);
  }

  static int _questionCount(Map<String, dynamic> lesson) =>
      (lesson['question_count'] as num?)?.toInt() ?? 0;

  Future<void> _addQuizLesson(Map<String, dynamic> section) async {
    // The dialog owns its text controller: disposing one here while the
    // dialog's closing animation still renders the field is an error.
    final name = (await showDialog<String>(
                context: context,
                builder: (context) => const _QuizLessonNameDialog()) ??
            '')
        .trim();
    if (name.isEmpty || !mounted) return;
    Map<String, dynamic>? lesson;
    await _perform(() async {
      final lessons = section['lessons'] as List<dynamic>? ?? const [];
      lesson = await ref.read(apiClientProvider).createInstructorLesson({
        'section_id': (section['id'] as num).toInt(),
        'title': name,
        'type': 'quiz',
        'duration_seconds': 0,
        'is_preview': false,
        'sort_order': lessons.length + 1,
      });
    });
    final created = lesson;
    if (created != null && mounted && _error == null) {
      await _openQuiz(created);
    }
  }

  Future<void> _openQuiz(Map<String, dynamic> lesson) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => QuizEditorScreen(
              lessonId: (lesson['id'] as num).toInt(),
              lessonTitle: '${lesson['title'] ?? ''}',
              editable: _editable,
            )));
    if (saved == true && mounted) await _load();
  }

  static IconData _lessonIcon(String? type) => switch (type) {
        'quiz' => Icons.quiz_outlined,
        'article' => Icons.article_outlined,
        'project' => Icons.assignment_outlined,
        _ => Icons.play_circle_outline,
      };

  Future<void> _addSection() async {
    final title = TextEditingController();
    final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('เพิ่มบท'),
              content: TextField(
                  controller: title,
                  decoration: const InputDecoration(labelText: 'ชื่อบท')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('ยกเลิก')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('เพิ่ม'))
              ],
            ));
    if (accepted == true && title.text.trim().isNotEmpty) {
      await _perform(() async {
        final sections = _course?['sections'] as List<dynamic>? ?? const [];
        await ref.read(apiClientProvider).createInstructorSection({
          'course_id': widget.courseId,
          'title': title.text.trim(),
          'sort_order': sections.length + 1,
        });
      });
    }
    title.dispose();
  }

  Future<void> _addVideoLesson(Map<String, dynamic> section) async {
    final title = TextEditingController();
    final messenger = ScaffoldMessenger.of(context);
    final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('เพิ่มวิดีโอบทเรียน'),
              content: TextField(
                  controller: title,
                  decoration: const InputDecoration(labelText: 'ชื่อบทเรียน')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('ยกเลิก')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('เลือกวิดีโอ'))
              ],
            ));
    if (accepted != true || title.text.trim().isEmpty) {
      title.dispose();
      return;
    }
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['mp4', 'webm'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.single;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        throw StateError('อ่านไฟล์วิดีโอไม่สำเร็จ');
      }
      if (file.size > 500 * 1024 * 1024) {
        throw StateError('ขนาดไฟล์ต้องไม่เกิน 500 MB');
      }
      await _perform(() async {
        final upload = await ref
            .read(apiClientProvider)
            .uploadInstructorVideo(bytes: bytes, filename: file.name);
        final lessons = section['lessons'] as List<dynamic>? ?? const [];
        await ref.read(apiClientProvider).createInstructorLesson({
          'section_id': (section['id'] as num).toInt(),
          'title': title.text.trim(),
          'type': 'video',
          'video_url': upload['url'],
          'duration_seconds': 0,
          'is_preview': false,
          'sort_order': lessons.length + 1,
        });
      });
    } catch (error) {
      if (mounted) {
        messenger.showSnackBar(
            SnackBar(content: Text('เพิ่มวิดีโอไม่สำเร็จ: $error')));
      }
    } finally {
      title.dispose();
    }
  }

  Future<void> _submit() async {
    await _perform(() async {
      await ref.read(apiClientProvider).submitInstructorCourse(widget.courseId);
    });
    if (mounted && _error == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('ส่งคอร์สให้ผู้ดูแลตรวจสอบแล้ว')));
    }
  }

  Future<void> _perform(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final course = _course;
    final sections = (course?['sections'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    return Scaffold(
      appBar:
          AppBar(title: Text(course?['title'] as String? ?? 'Course Builder')),
      floatingActionButton: _editable
          ? FloatingActionButton.extended(
              onPressed: _busy ? null : _addSection,
              icon: const Icon(Icons.add),
              label: const Text('เพิ่มบท'))
          : null,
      body: _loading
          ? const AppStateView.loading()
          : _error != null
              ? AppStateView.error(message: _error!, onRetry: _load)
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                  children: [
                      Row(children: [
                        courseStatusPill('${course?['status'] ?? 'draft'}')
                      ]),
                      const SizedBox(height: 12),
                      if (sections.isEmpty)
                        const AppStateView.empty(
                            message:
                                'เพิ่มบทและวิดีโอบทเรียนเพื่อเตรียมส่งตรวจสอบ',
                            icon: Icons.playlist_add_outlined),
                      for (final section in sections)
                        AppCard.list(
                          child: ExpansionTile(
                            key: PageStorageKey('section-${section['id']}'),
                            initiallyExpanded: true,
                            title: Text('${section['title'] ?? 'บทเรียน'}'),
                            subtitle: Text(
                                '${(section['lessons'] as List<dynamic>? ?? const []).length} บทเรียน'),
                            children: [
                              for (final lesson
                                  in (section['lessons'] as List<dynamic>? ??
                                      const []))
                                ListTile(
                                    leading: Icon(
                                        _lessonIcon(lesson['type'] as String?)),
                                    title: Text('${lesson['title'] ?? ''}'),
                                    subtitle: lesson['type'] == 'quiz'
                                        ? Text(_questionCount(lesson) > 0
                                            ? '${_questionCount(lesson)} คำถาม'
                                            : 'ยังไม่มีคำถาม')
                                        : null,
                                    trailing: lesson['type'] == 'quiz'
                                        ? const Icon(Icons.chevron_right)
                                        : null,
                                    onTap: lesson['type'] == 'quiz' && !_busy
                                        ? () => _openQuiz((lesson as Map)
                                            .cast<String, dynamic>())
                                        : null),
                              if (_editable)
                                Align(
                                    alignment: Alignment.centerRight,
                                    child: Wrap(spacing: 4, children: [
                                      TextButton.icon(
                                          onPressed: _busy
                                              ? null
                                              : () => _addQuizLesson(section),
                                          icon: const Icon(Icons.quiz_outlined),
                                          label: const Text('เพิ่มแบบทดสอบ')),
                                      TextButton.icon(
                                          onPressed: _busy
                                              ? null
                                              : () => _addVideoLesson(section),
                                          icon: const Icon(
                                              Icons.video_library_outlined),
                                          label: const Text('เพิ่มวิดีโอ')),
                                    ])),
                            ],
                          ),
                        ),
                      if (_editable && !_readyToSubmit)
                        const Padding(
                            padding: EdgeInsets.only(top: 12),
                            child: AppNotice(
                                'ก่อนส่งตรวจสอบ: ต้องมีบทเรียนอย่างน้อยหนึ่งรายการ ทุกวิดีโอต้องอัปโหลดแล้ว และทุกแบบทดสอบต้องมีคำถาม')),
                      if (_editable)
                        Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: FilledButton.icon(
                                onPressed:
                                    _busy || !_readyToSubmit ? null : _submit,
                                icon: _busy
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2))
                                    : const Icon(Icons.send_outlined),
                                label: const Text('ส่งตรวจสอบ'))),
                      if (course?['status'] == 'pending_review')
                        const Text('คอร์สอยู่ระหว่างการตรวจสอบ'),
                      if (course?['status'] == 'published')
                        const Text('คอร์สนี้เผยแพร่แล้ว'),
                    ]),
    );
  }
}

class _QuizLessonNameDialog extends StatefulWidget {
  const _QuizLessonNameDialog();

  @override
  State<_QuizLessonNameDialog> createState() => _QuizLessonNameDialogState();
}

class _QuizLessonNameDialogState extends State<_QuizLessonNameDialog> {
  final _title = TextEditingController();

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('เพิ่มแบบทดสอบ'),
      content: TextField(
          key: const Key('quiz-lesson-title'),
          controller: _title,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'ชื่อแบบทดสอบ')),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('ยกเลิก')),
        FilledButton(
            onPressed: () => Navigator.pop(context, _title.text),
            child: const Text('สร้างและเขียนคำถาม')),
      ],
    );
  }
}
