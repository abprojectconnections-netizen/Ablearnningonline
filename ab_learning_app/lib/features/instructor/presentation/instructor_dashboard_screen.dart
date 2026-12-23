import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/di/providers.dart';
import '../../../core/format/baht.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/typography.dart';
import '../../../core/widgets/kpi_card.dart';
import '../../../core/widgets/role_switcher_sheet.dart';
import '../../../data/mock/models.dart';
import '../../../core/widgets/app_state_view.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_tiles.dart';

/// Screen 31 — Instructor Dashboard.
class InstructorDashboardScreen extends ConsumerWidget {
  const InstructorDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboard = ref.watch(instructorDashboardProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard'),
        actions: [
          IconButton(
            icon: const Icon(Icons.swap_horiz),
            tooltip: 'สลับบทบาท',
            onPressed: () => showRoleSwitcherSheet(context),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          dashboard.when(
            loading: () => const AppStateView.loading(),
            error: (error, _) => AppStateView.error(
              message: 'โหลดข้อมูลไม่สำเร็จ',
              onRetry: () => ref.invalidate(instructorDashboardProvider),
            ),
            data: (data) => KpiRow(stats: [
              KpiStat(
                  label: 'รายได้',
                  value: formatBahtJson(data['revenue_total'])),
              KpiStat(
                  label: 'ผู้เรียน', value: '${data['students_total'] ?? 0}'),
              KpiStat(label: 'คอร์ส', value: '${data['courses_total'] ?? 0}'),
              KpiStat(
                  label: 'คะแนนเฉลี่ย',
                  value:
                      '${(data['rating_avg'] as num? ?? 0).toStringAsFixed(1)} ★'),
            ]),
          ),
          const AppSectionHeader('เมนูลัด'),
          AppShortcutGrid(
            items: [
              AppShortcut(
                icon: Icons.add_circle_outline,
                label: 'สร้างคอร์ส',
                onTap: () => context.go('/instructor/create-course'),
              ),
              AppShortcut(
                icon: Icons.podcasts_outlined,
                label: 'Go Live',
                onTap: () => context.go('/instructor/go-live'),
              ),
              AppShortcut(
                icon: Icons.payments_outlined,
                label: 'Revenue',
                onTap: () => context.go('/instructor/revenue'),
              ),
              AppShortcut(
                icon: Icons.insights_outlined,
                label: 'Analytics',
                onTap: () => context.go('/instructor/analytics'),
              ),
            ],
          ),
          AppSectionHeader(
            'ผลตอบรับของคอร์ส',
            actionLabel: 'ดูทั้งหมด',
            onAction: () => context.go('/instructor/courses'),
          ),
          dashboard.when(
            loading: () => const AppStateView.loading(),
            error: (error, _) => AppStateView.error(
              message: 'โหลดข้อมูลไม่สำเร็จ',
              onRetry: () => ref.invalidate(instructorDashboardProvider),
            ),
            data: (data) {
              final courses =
                  (data['top_courses'] as List<dynamic>? ?? const [])
                      .cast<Map<String, dynamic>>();
              if (courses.isEmpty) {
                return const AppStateView.empty(
                    message: 'ยังไม่มีคอร์สที่เผยแพร่',
                    icon: Icons.menu_book_outlined);
              }
              return AppCard.list(
                child: Column(
                  children: courses
                      .map((c) => ListTile(
                            leading: const AppIconBox(Icons.menu_book_outlined),
                            title: Text('${c['title'] ?? ''}',
                                style: AppTypography.body),
                            subtitle: Text(
                              '${c['student_count'] ?? 0} ผู้เรียน · ★ ${(c['rating_avg'] as num? ?? 0).toStringAsFixed(1)}',
                              style: AppTypography.caption
                                  .copyWith(color: AppColors.textSecondary),
                            ),
                            trailing: const Icon(Icons.chevron_right, size: 18),
                            onTap: () => context.push('/instructor/courses'),
                          ))
                      .toList(),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
