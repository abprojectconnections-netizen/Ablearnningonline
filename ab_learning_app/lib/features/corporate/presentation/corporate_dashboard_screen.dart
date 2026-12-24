import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/colors.dart';
import '../../../core/di/providers.dart';
import '../../../core/navigation/role_menus.dart';
import '../../../core/format/baht.dart';
import '../../../core/theme/typography.dart';
import '../../../core/widgets/kpi_card.dart';
import '../../../core/widgets/role_account_action.dart';
import '../../../data/mock/current_user.dart';
import '../../../data/mock/models.dart';
import '../../../core/widgets/app_state_view.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_tiles.dart';
import '../../../core/widgets/hifi_button.dart';
import '../../../core/widgets/app_progress_bar.dart';

/// Screen 36 — Corporate Dashboard.
class CorporateDashboardScreen extends ConsumerWidget {
  const CorporateDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboard = ref.watch(corporateDashboardProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard'),
        actions: const [RoleAccountAction()],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'เข้าใช้งานในบทบาท ${CurrentUser.role.label}',
              style: AppTypography.caption
                  .copyWith(color: AppColors.textSecondary),
            ),
          ),
          dashboard.when(
            loading: () => const AppStateView.loading(),
            error: (error, _) => AppStateView.error(
              message: 'โหลดข้อมูลไม่สำเร็จ',
              onRetry: () => ref.invalidate(corporateDashboardProvider),
            ),
            data: (data) => KpiRow(stats: [
              KpiStat(
                  label: 'พนักงาน',
                  value: '${data['registered_employees'] ?? 0}'),
              KpiStat(
                  label: 'ผู้เรียนที่กำลังเรียน',
                  value: '${data['active_learners'] ?? 0}'),
              KpiStat(
                  label: 'อัตราเรียนจบ',
                  value:
                      '${(data['completion_rate_pct'] as num? ?? 0).toStringAsFixed(0)}%'),
              KpiStat(
                  label: 'ชั่วโมงเรียนที่จบแล้ว',
                  value:
                      (data['training_hours'] as num? ?? 0).toStringAsFixed(1)),
              KpiStat(
                  label: 'งบฝึกอบรมคงเหลือ',
                  value: formatBahtJson(data['training_budget'])),
            ]),
          ),
          const AppSectionHeader('เมนูลัด'),
          AppShortcutGrid(
            items: [
              AppShortcut(
                icon: Icons.groups_outlined,
                label: 'Employees',
                onTap: () => context.go('/corporate/employees'),
              ),
              AppShortcut(
                icon: Icons.route_outlined,
                label: 'Learning Paths',
                onTap: () => context.go('/corporate/learning-paths'),
              ),
            ],
          ),
          const AppSectionHeader('ผลการเรียนรายแผนก'),
          dashboard.when(
            loading: () => const AppStateView.loading(),
            error: (error, _) => AppStateView.error(
              message: 'โหลดข้อมูลไม่สำเร็จ',
              onRetry: () => ref.invalidate(corporateDashboardProvider),
            ),
            data: (data) {
              final departments =
                  (data['departments'] as List<dynamic>? ?? const [])
                      .cast<Map<String, dynamic>>();
              if (departments.isEmpty) {
                return const AppStateView.empty(message: 'ยังไม่มีข้อมูลแผนก');
              }
              return AppCard.list(
                child: Column(children: [
                  for (final department in departments)
                    _DeptRow(
                        name: _departmentName(department['department']),
                        progress: ((department['avg_progress'] as num? ?? 0)
                                    .toDouble() /
                                100)
                            .clamp(0.0, 1.0))
                ]),
              );
            },
          ),
          // Only a corporate admin may create paths (the API refuses a
          // manager, and the paths page offers create to admins only).
          if (CurrentUser.role == AppRole.corpAdmin) ...[
            const SizedBox(height: 16),
            AppButton.secondary(
              icon: Icons.add,
              label: 'สร้างเส้นทางการเรียน',
              onPressed: () => context.go('/corporate/learning-paths'),
              expand: true,
            ),
          ],
        ],
      ),
    );
  }
}

/// The API files staff without a department under 'Unassigned'.
String _departmentName(Object? name) =>
    name == null || name == 'Unassigned' ? 'ไม่ระบุแผนก' : '$name';

class _DeptRow extends StatelessWidget {
  final String name;
  final double progress;

  const _DeptRow({required this.name, required this.progress});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(name, style: AppTypography.body),
              Text('${(progress * 100).round()}%',
                  style: AppTypography.caption),
            ],
          ),
          const SizedBox(height: 6),
          AppProgressBar(value: progress),
        ],
      ),
    );
  }
}
