import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/colors.dart';
import '../../../core/theme/typography.dart';
import '../../../core/widgets/kpi_card.dart';
import '../../../core/widgets/role_switcher_sheet.dart';
import '../../../data/mock/models.dart';
import '../application/employer_controller.dart';
import '../../../core/widgets/app_state_view.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_tiles.dart';

/// Employer KPIs and recommended candidates are served by role-guarded APIs.
class EmployerDashboardScreen extends ConsumerWidget {
  const EmployerDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboard = ref.watch(employerDashboardProvider);
    final talent = ref.watch(topApplicantsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard'),
        actions: [
          IconButton(
              icon: const Icon(Icons.swap_horiz),
              tooltip: 'สลับบทบาท',
              onPressed: () => showRoleSwitcherSheet(context))
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        dashboard.maybeWhen(
          data: (data) => data.companyName.isEmpty
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    data.companyName,
                    style: AppTypography.caption
                        .copyWith(color: AppColors.textSecondary),
                  ),
                ),
          orElse: () => const SizedBox.shrink(),
        ),
        dashboard.when(
          loading: () => const AppStateView.loading(),
          error: (error, _) => AppStateView.error(
            message: 'โหลดข้อมูลไม่สำเร็จ',
            onRetry: () => ref.invalidate(employerDashboardProvider),
          ),
          data: (data) => KpiRow(stats: [
            KpiStat(label: 'งานที่เปิดรับ', value: '${data.openJobs}'),
            KpiStat(label: 'ใบสมัคร', value: '${data.totalApplications}'),
            KpiStat(
                label: 'ผ่านการคัดเลือก', value: '${data.shortlistedCount}'),
            KpiStat(label: 'รับเข้าทำงาน', value: '${data.hiredCount}'),
          ]),
        ),
        const AppSectionHeader('เมนูลัด'),
        AppShortcutGrid(
          items: [
            AppShortcut(
              icon: Icons.work_outline_rounded,
              label: 'Jobs',
              onTap: () => context.go('/employer/jobs'),
            ),
            AppShortcut(
              icon: Icons.description_outlined,
              label: 'Applications',
              onTap: () => context.go('/employer/applications'),
            ),
          ],
        ),
        AppSectionHeader(
          'ผู้สมัครแนะนำ',
          actionLabel: 'ดูทั้งหมด',
          onAction: () => context.go('/employer/talent'),
        ),
        talent.when(
          loading: () => const AppStateView.loading(),
          error: (error, _) => AppStateView.error(
            message: 'โหลดข้อมูลไม่สำเร็จ',
            onRetry: () => ref.invalidate(topApplicantsProvider),
          ),
          data: (people) => people.isEmpty
              ? const AppStateView.empty(
                  message: 'ยังไม่มีผู้สมัครที่แนะนำ',
                  icon: Icons.person_search_outlined)
              : Column(
                  children: people
                      .take(3)
                      .map((person) => AppCard(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: Row(children: [
                              const AppIconBox(Icons.person_outline_rounded),
                              const SizedBox(width: 12),
                              Expanded(
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                    Text(person.name,
                                        style: AppTypography.body.copyWith(
                                            fontWeight: FontWeight.w600)),
                                    Text(
                                        '${person.headline} · ${person.jobTitle}',
                                        style: AppTypography.caption.copyWith(
                                            color: AppColors.textSecondary)),
                                  ])),
                              Text('${person.matchScore.round()}%',
                                  style: AppTypography.body.copyWith(
                                      color: AppColors.primary,
                                      fontWeight: FontWeight.w700)),
                            ]),
                          ))
                      .toList()),
        ),
      ]),
    );
  }
}
