import 'package:flutter/material.dart';

import '../../../core/di/app_dependencies.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/typography.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_progress_bar.dart';
import '../data/assignments_repository.dart';

/// "From your organization": learning paths assigned to the learner, shown
/// on My Learning. Renders nothing when there are none (or it cannot load),
/// so learners outside an organization never see an empty box.
class CompanyPathsSection extends StatefulWidget {
  const CompanyPathsSection({super.key});

  @override
  State<CompanyPathsSection> createState() => _CompanyPathsSectionState();
}

class _CompanyPathsSectionState extends State<CompanyPathsSection> {
  List<MyLearningPath> _paths = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final paths = await AppDependencies.assignmentsRepository.myPaths();
      if (mounted) setState(() => _paths = paths);
    } on Object catch (e) {
      debugPrint('company paths failed to load: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_paths.isEmpty) return const SizedBox.shrink();
    final muted = AppTypography.base(12, color: AppColors.textSecondary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'จากองค์กรของคุณ',
          style: AppTypography.base(14, weight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        for (final p in _paths) ...[
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.name,
                  style: AppTypography.base(14, weight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    p.organization,
                    if (p.deadline != null) 'ส่งภายใน ${p.deadline}',
                    '${p.courses.length} คอร์ส',
                  ].join(' · '),
                  style: muted,
                ),
                const SizedBox(height: 8),
                AppProgressBar(value: p.progress / 100),
                const SizedBox(height: 4),
                Text('${p.progress.toStringAsFixed(0)}%', style: muted),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        const SizedBox(height: 6),
      ],
    );
  }
}
