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

/// Screen 40 — Admin Dashboard.
class AdminDashboardScreen extends ConsumerWidget {
  const AdminDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboard = ref.watch(adminDashboardProvider);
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
              onRetry: () => ref.invalidate(adminDashboardProvider),
            ),
            data: (data) => KpiRow(stats: [
              KpiStat(
                  label: 'ผู้ใช้ทั้งหมด', value: '${data['users_total'] ?? 0}'),
              KpiStat(label: 'ผู้สอน', value: '${data['instructors'] ?? 0}'),
              KpiStat(
                  label: 'คอร์สที่เผยแพร่',
                  value: '${data['courses_published'] ?? 0}'),
              KpiStat(
                  label: 'คอร์สรอตรวจ',
                  value: '${data['courses_pending'] ?? 0}'),
              KpiStat(
                  label: 'รายได้แพลตฟอร์ม',
                  value: formatBahtJson(data['revenue'])),
              KpiStat(
                  label: 'รายงานที่ยังไม่ปิด',
                  value: '${data['open_reports'] ?? 0}'),
            ]),
          ),
          const AppSectionHeader('เมนูลัด'),
          AppShortcutGrid(
            items: [
              AppShortcut(
                icon: Icons.people_alt_outlined,
                label: 'Users',
                onTap: () => context.go('/admin/users'),
              ),
              AppShortcut(
                icon: Icons.fact_check_outlined,
                label: 'Course Moderation',
                onTap: () => context.go('/admin/moderation'),
              ),
              AppShortcut(
                icon: Icons.credit_card_outlined,
                label: 'Payments',
                onTap: () => context.go('/admin/payments'),
              ),
              AppShortcut(
                icon: Icons.payments_outlined,
                label: 'Payouts',
                onTap: () => context.go('/admin/payouts'),
              ),
            ],
          ),
          const AppSectionHeader('การเติบโตของแพลตฟอร์ม'),
          dashboard.when(
            loading: () => const AppStateView.loading(),
            error: (error, _) => AppStateView.error(
              message: 'โหลดข้อมูลไม่สำเร็จ',
              onRetry: () => ref.invalidate(adminDashboardProvider),
            ),
            data: (data) => AppCard(
              child: Text('มูลค่าการขายรวม: ${formatBahtJson(data['gmv'])}',
                  style: AppTypography.caption
                      .copyWith(color: AppColors.textSecondary)),
            ),
          ),
        ],
      ),
    );
  }
}
