import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../../../core/format/baht.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/radius.dart';
import '../../../core/theme/typography.dart';
import '../../../core/widgets/kpi_card.dart';
import '../../../data/mock/models.dart';

double _money(Object? v) => v is num ? v.toDouble() : 0;

/// Screen 35 — Instructor Revenue, from `GET /instructor/revenue`
/// (totals and payout history in `creator_payouts`).
class InstructorRevenueScreen extends ConsumerStatefulWidget {
  const InstructorRevenueScreen({super.key});

  @override
  ConsumerState<InstructorRevenueScreen> createState() =>
      _InstructorRevenueScreenState();
}

class _InstructorRevenueScreenState
    extends ConsumerState<InstructorRevenueScreen> {
  Map<String, dynamic>? _data;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final data = await ref.read(apiClientProvider).getInstructorRevenue();
      if (mounted) setState(() => _data = data);
    } on Object catch (e) {
      debugPrint('instructor revenue failed to load: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  List<KpiStat> _kpis(Map<String, dynamic> d) {
    String m(String key) => formatBahtExact(_money(d[key]));
    return [
      KpiStat(label: 'Gross', value: m('gross')),
      KpiStat(
        label: 'Platform Fee',
        value: m('platform_fee'),
        deltaIsPositive: false,
      ),
      KpiStat(label: 'Net', value: m('net')),
      KpiStat(label: 'Pending', value: m('pending')),
      KpiStat(label: 'Paid Out', value: m('paid_out')),
    ];
  }

  Widget _payout(Map<String, dynamic> p) {
    final paid = p['status'] == 'paid';
    final period = '${p['period_start'] ?? ''} – ${p['period_end'] ?? ''}';
    return ListTile(
      leading: Icon(
        paid ? Icons.check_circle : Icons.hourglass_top,
        color: paid ? AppColors.success : AppColors.warning,
      ),
      title: Text(period, style: AppTypography.body),
      subtitle: Text(
        '${paid ? 'จ่ายแล้ว' : 'รอจ่าย'}'
        '${_money(p['adjustment_amount']) > 0 ? ' · หักคืนจากการคืนเงินผู้เรียน ${formatBahtExact(_money(p['adjustment_amount']))}' : ''}',
        style: AppTypography.caption.copyWith(color: AppColors.textSecondary),
      ),
      trailing: Text(
        formatBahtExact(_money(p['net_amount'])),
        style: AppTypography.body.copyWith(fontWeight: FontWeight.w600),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final Widget body;
    if (data == null && _failed) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('โหลดข้อมูลรายได้ไม่สำเร็จ'),
            TextButton(onPressed: _load, child: const Text('ลองใหม่')),
          ],
        ),
      );
    } else if (data == null) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      final payouts = (data['payouts'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();
      body = ListView(
        padding: const EdgeInsets.all(16),
        children: [
          KpiRow(stats: _kpis(data)),
          const SizedBox(height: 20),
          const Text('Payout History', style: AppTypography.h2),
          const SizedBox(height: 8),
          if (payouts.isEmpty)
            Text(
              'ยังไม่มีรอบการจ่ายเงิน',
              style:
                  AppTypography.body.copyWith(color: AppColors.textSecondary),
            )
          else
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(AppRadius.card),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  children: [for (final p in payouts) _payout(p)],
                ),
              ),
            ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Revenue')),
      body: body,
    );
  }
}
