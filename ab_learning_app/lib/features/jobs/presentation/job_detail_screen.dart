import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/app_dependencies.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/typography.dart';
import '../../../core/widgets/app_chip.dart';
import '../../../core/widgets/hifi_button.dart';
import '../../../core/widgets/sub_page_scaffold.dart';
import '../data/jobs_repository.dart';
import 'jobs_widgets.dart';
import '../../../core/widgets/app_state_view.dart';

/// One job: details, the learner's skill match, and Apply with portfolio.
class JobDetailScreen extends StatefulWidget {
  const JobDetailScreen({required this.jobId, super.key});

  final String jobId;

  @override
  State<JobDetailScreen> createState() => _JobDetailScreenState();
}

class _JobDetailScreenState extends State<JobDetailScreen> {
  JobPosting? _job;
  bool _failed = false;
  bool _applying = false;
  int? _refusal;

  JobsRepository get _repo => AppDependencies.jobsRepository;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final job = await _repo.detail(int.tryParse(widget.jobId) ?? 0);
      if (mounted) setState(() => _job = job);
    } on Object catch (e) {
      debugPrint('job failed to load: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _apply(JobPosting job) async {
    if (_applying) return;
    setState(() {
      _applying = true;
      _refusal = null;
    });
    try {
      final updated = await _repo.apply(job.id);
      if (!mounted) return;
      setState(() {
        _job = updated;
        _applying = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ส่งใบสมัครแล้ว')),
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _applying = false;
        _refusal = e is JobsException ? e.status : 0;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(jobsErrorText(e))),
      );
    }
  }

  Widget _placeholder() {
    if (_failed) {
      return AppStateView.error(
          message: 'โหลดตำแหน่งงานไม่สำเร็จ', onRetry: _load);
    }
    return const AppStateView.loading();
  }

  List<Widget> _section(String title, String body) {
    if (body.trim().isEmpty) return const [];
    return [
      SectionLabel(title),
      Text(body, style: AppTypography.base(13, height: 1.5)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final job = _job;
    return SubPageScaffold(
      title: job?.title ?? 'Job',
      activeRoute: '/jobs',
      fallbackRoute: '/jobs',
      children: [
        if (job == null)
          _placeholder()
        else ...[
          JobCard(job: job),
          if (job.skills.isNotEmpty) ...[
            const SectionLabel('ทักษะที่ต้องการ'),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final s in job.skills) AppChip(label: s)],
            ),
          ],
          if (job.matchScore != null) ...[
            const SizedBox(height: 12),
            Text(
              'ตรงกับ Portfolio ของคุณ ${job.matchScore!.round()}%',
              style: AppTypography.base(
                13,
                weight: FontWeight.w600,
                color: AppColors.primary,
              ),
            ),
          ],
          ..._section('รายละเอียดงาน', job.description),
          ..._section('คุณสมบัติ', job.requirements),
          const SizedBox(height: 16),
          if (!_repo.bundledOnly && !job.applied && job.status == 'open')
            AppButton.primary(
              label: 'สมัครด้วย Portfolio',
              loading: _applying,
              onPressed: _applying ? null : () => _apply(job),
              expand: true,
            ),
          if (_refusal == 400) ...[
            const SizedBox(height: 8),
            AppButton.secondary(
              label: 'ไปที่ Portfolio',
              onPressed: () => context.push('/portfolio'),
              expand: true,
            ),
          ],
          if (job.status != 'open' && !job.applied)
            Text(
              'ตำแหน่งนี้ปิดรับสมัครแล้ว',
              style: AppTypography.base(12, color: AppColors.textSecondary),
            ),
        ],
      ],
    );
  }
}
