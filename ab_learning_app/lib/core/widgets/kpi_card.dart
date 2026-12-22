import 'package:flutter/material.dart';
import '../../data/mock/models.dart';
import '../theme/colors.dart';
import '../theme/typography.dart';
import 'app_card.dart';
import 'responsive.dart';

/// Label + large value, with an optional trend. The one figure card of every
/// dashboard and of the profile.
class KpiCard extends StatelessWidget {
  final KpiStat stat;

  const KpiCard({super.key, required this.stat});

  @override
  Widget build(BuildContext context) {
    final delta = stat.deltaLabel;
    final deltaColor =
        stat.deltaIsPositive ? AppColors.success : AppColors.error;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            stat.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.base(12, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 6),
          // Long amounts shrink to stay on one line instead of overflowing.
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              stat.value,
              maxLines: 1,
              style: AppTypography.base(22, weight: FontWeight.w700),
            ),
          ),
          if (delta != null) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(
                  stat.deltaIsPositive
                      ? Icons.trending_up
                      : Icons.trending_down,
                  size: 14,
                  color: deltaColor,
                ),
                const SizedBox(width: 2),
                Text(delta, style: AppTypography.base(11, color: deltaColor)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// [KpiCard]s in equal columns: two per row on phones, one row on desktop.
class KpiRow extends StatelessWidget {
  final List<KpiStat> stats;

  const KpiRow({super.key, required this.stats});

  static const _minWidth = 130.0;

  @override
  Widget build(BuildContext context) {
    if (stats.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final fit = (constraints.maxWidth / _minWidth).floor();
        return CardGrid(
          columns: fit.clamp(2, stats.length < 2 ? 2 : stats.length),
          spacing: 10,
          children: [for (final s in stats) KpiCard(stat: s)],
        );
      },
    );
  }
}
