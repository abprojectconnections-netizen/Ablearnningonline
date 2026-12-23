import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/radius.dart';
import '../../../core/theme/typography.dart';
import '../../../data/mock/models.dart';
import '../../../core/widgets/status_pill.dart';
import '../../../core/widgets/hifi_button.dart';

/// Screen 15 — Quiz Result. Shows a score ring, pass/fail badge, skill
/// analysis bars, and next-step actions.
class QuizResultScreen extends StatelessWidget {
  final QuizAttemptResult result;
  final List<QuizQuestion> questions;
  final String lessonId;

  const QuizResultScreen({
    super.key,
    required this.result,
    required this.questions,
    required this.lessonId,
  });

  void _showReviewAnswers(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.modal)),
      ),
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.85,
        maxChildSize: 0.95,
        expand: false,
        builder: (context, scrollController) => ListView.separated(
          controller: scrollController,
          padding: const EdgeInsets.all(20),
          itemCount: questions.length,
          separatorBuilder: (_, __) => const Divider(height: 32),
          itemBuilder: (context, i) {
            final q = questions[i];
            final selected = result.selectedAnswers[i];
            final isCorrect = selected == q.correctIndex;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Q${i + 1}. ${q.question}',
                    style: AppTypography.sectionTitle),
                const SizedBox(height: 8),
                for (var j = 0; j < q.options.length; j++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Icon(
                          j == q.correctIndex
                              ? Icons.check_circle
                              : (j == selected
                                  ? Icons.cancel
                                  : Icons.circle_outlined),
                          size: 18,
                          color: j == q.correctIndex
                              ? AppColors.success
                              : (j == selected
                                  ? AppColors.error
                                  : AppColors.textSecondary),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                            child:
                                Text(q.options[j], style: AppTypography.body)),
                      ],
                    ),
                  ),
                if (!isCorrect)
                  Text(
                    'คำตอบของคุณยังไม่ถูกต้อง',
                    style:
                        AppTypography.caption.copyWith(color: AppColors.error),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final percent = result.scorePercent;
    final isPass = result.isPass;
    final skills = result.skills ?? const <SkillScore>[];

    return Scaffold(
      appBar: AppBar(
          title: const Text('ผลแบบทดสอบ'), automaticallyImplyLeading: false),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Center(
                child: SizedBox(
                  width: 160,
                  height: 160,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox(
                        width: 160,
                        height: 160,
                        child: CircularProgressIndicator(
                          value: percent,
                          strokeWidth: 12,
                          backgroundColor: AppColors.cardBorder,
                          valueColor: AlwaysStoppedAnimation(
                              isPass ? AppColors.success : AppColors.error),
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('${(percent * 100).round()}%',
                              style: AppTypography.display),
                          Text(
                            'ตอบถูก ${result.correctCount}/${result.totalCount} ข้อ',
                            style: AppTypography.caption
                                .copyWith(color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: StatusPill(
                  label: isPass ? 'ผ่าน' : 'ยังไม่ผ่าน',
                  variant: isPass
                      ? StatusPillVariant.success
                      : StatusPillVariant.error,
                ),
              ),
              // Per-skill scores come from the server's grading; a quiz
              // without them (or the offline demo) shows no breakdown.
              if (skills.isNotEmpty) ...[
                const SizedBox(height: 28),
                const Text('วิเคราะห์ทักษะ', style: AppTypography.sectionTitle),
                const SizedBox(height: 12),
              ],
              ...skills.map(
                (skill) => Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(skill.skill, style: AppTypography.body),
                          Text('${(skill.percent * 100).round()}%',
                              style: AppTypography.caption),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadius.badge),
                        child: LinearProgressIndicator(
                          value: skill.percent,
                          minHeight: 8,
                          backgroundColor: AppColors.cardBorder,
                          valueColor: AlwaysStoppedAnimation(
                            skill.percent >= 0.7
                                ? AppColors.success
                                : AppColors.warning,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              AppButton.primary(
                label: 'กลับไปการเรียนของฉัน',
                onPressed: () => context.go('/my-learning'),
                expand: true,
              ),
              const SizedBox(height: 10),
              AppButton.secondary(
                label: 'ทบทวนคำตอบ',
                onPressed: () => _showReviewAnswers(context),
                expand: true,
              ),
              const SizedBox(height: 10),
              AppButton.ghost(
                label: 'ทำแบบทดสอบอีกครั้ง',
                onPressed: () => context.pushReplacement('/quiz/$lessonId'),
                expand: true,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
