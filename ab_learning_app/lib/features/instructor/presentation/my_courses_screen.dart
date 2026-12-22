import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/providers.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/typography.dart';
import '../../../core/widgets/app_state_view.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_tiles.dart';
import '../../../core/widgets/status_labels.dart';

/// Instructor course list backed by the authenticated instructor API.
class MyCoursesScreen extends ConsumerStatefulWidget {
  const MyCoursesScreen({super.key});

  @override
  ConsumerState<MyCoursesScreen> createState() => _MyCoursesScreenState();
}

class _MyCoursesScreenState extends ConsumerState<MyCoursesScreen> {
  static const _tabs = <String, String>{
    'เผยแพร่แล้ว': 'published',
    'ฉบับร่าง': 'draft',
    'รอตรวจ': 'pending_review',
    'ไม่ผ่าน': 'rejected',
  };

  List<Map<String, dynamic>> _courses = [];
  bool _loading = true;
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
      final rows = await ref.read(apiClientProvider).getInstructorCourses();
      if (mounted) {
        setState(() {
          _courses = rows.cast<Map<String, dynamic>>();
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

  Future<void> _createCourse() async {
    final courseId = await context.push<int>('/instructor/create-course');
    if (!mounted) return;
    await _load();
    if (courseId != null && mounted) {
      await context.push('/instructor/course-builder/$courseId');
      if (mounted) await _load();
    }
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: _tabs.length,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('My Courses'),
            bottom: TabBar(
              isScrollable: true,
              tabs: [for (final label in _tabs.keys) Tab(text: label)],
            ),
            actions: [
              IconButton(
                  onPressed: _load,
                  tooltip: 'รีเฟรช',
                  icon: const Icon(Icons.refresh))
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: _createCourse,
            icon: const Icon(Icons.add),
            label: const Text('สร้างคอร์ส'),
          ),
          body: _loading
              ? const AppStateView.loading()
              : _error != null
                  ? AppStateView.error(
                      message: 'โหลดคอร์สไม่สำเร็จ',
                      onRetry: _load,
                    )
                  : TabBarView(
                      children: _tabs.entries.map((tab) {
                      final courses = _courses
                          .where((course) => course['status'] == tab.value)
                          .toList();
                      if (courses.isEmpty) {
                        return AppStateView.empty(
                          message: 'ยังไม่มีคอร์สในสถานะ "${tab.key}"',
                          icon: Icons.video_library_outlined,
                        );
                      }
                      return ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                        itemCount: courses.length,
                        itemBuilder: (context, index) {
                          final course = courses[index];
                          return AppCard(
                            margin: const EdgeInsets.only(bottom: 10),
                            onTap: () => context.push(
                                '/instructor/course-builder/${course['id']}'),
                            child: Row(children: [
                              const AppIconBox(Icons.menu_book_outlined,
                                  size: 48),
                              const SizedBox(width: 12),
                              Expanded(
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                    Text(
                                        '${course['title'] ?? 'ยังไม่มีชื่อคอร์ส'}',
                                        style: AppTypography.body.copyWith(
                                            fontWeight: FontWeight.w600)),
                                    const SizedBox(height: 4),
                                    Text(
                                        '${course['category'] ?? '—'} · ${course['lesson_count'] ?? 0} บทเรียน · ${course['student_count'] ?? 0} ผู้เรียน',
                                        style: AppTypography.caption.copyWith(
                                            color: AppColors.textSecondary)),
                                    if (course['rejected_reason'] is String &&
                                        (course['rejected_reason'] as String)
                                            .isNotEmpty)
                                      Text(
                                          'เหตุผล: ${course['rejected_reason']}',
                                          style: AppTypography.caption.copyWith(
                                              color: AppColors.warning)),
                                  ])),
                              courseStatusPill(tab.value),
                            ]),
                          );
                        },
                      );
                    }).toList()),
        ),
      );
}
