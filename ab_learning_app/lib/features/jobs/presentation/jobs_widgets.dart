import 'package:flutter/material.dart';

import '../../../core/theme/colors.dart';
import '../../../core/theme/typography.dart';
import '../../../core/widgets/app_card.dart';
import '../data/jobs_repository.dart';

String jobsErrorText(Object error) {
  final status = error is JobsException ? error.status : 0;
  switch (status) {
    case 400:
      return 'เพิ่มผลงานใน Portfolio อย่างน้อย 1 ชิ้นก่อนสมัครงาน';
    case 403:
      return 'สมัครงานของตัวเองไม่ได้';
    case 404:
      return 'ไม่พบตำแหน่งงานนี้';
    case 409:
      return 'สมัครไปแล้ว หรือตำแหน่งนี้ปิดรับสมัคร';
    case 429:
      return 'สมัครถี่เกินไป รอสักครู่แล้วลองใหม่';
    default:
      return 'ทำรายการไม่สำเร็จ ลองอีกครั้ง';
  }
}

class JobCard extends StatelessWidget {
  const JobCard({required this.job, this.onTap, super.key});

  final JobPosting job;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final meta = AppTypography.base(11, color: AppColors.textSecondary);
    final salary = job.salaryLabel;
    return AppCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            job.title,
            style: AppTypography.base(14, weight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text('${job.company} · ${job.placeLabel}', style: meta),
          const SizedBox(height: 2),
          Text(
            salary.isEmpty ? job.typeLabel : '${job.typeLabel} · $salary',
            style: meta,
          ),
          if (job.applied) ...[
            const SizedBox(height: 6),
            Text(
              job.applicationLabel,
              style: AppTypography.base(
                11.5,
                weight: FontWeight.w600,
                color: AppColors.primary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class JobsMessage extends StatelessWidget {
  const JobsMessage({required this.text, this.onRetry, super.key});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: AppTypography.base(13, color: AppColors.textSecondary),
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('ลองใหม่')),
        ],
      ),
    );
  }
}
