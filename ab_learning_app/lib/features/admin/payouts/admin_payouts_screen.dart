import 'package:flutter/material.dart';

import '../../../core/di/app_dependencies.dart';
import '../../../core/format/baht.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/typography.dart';
import 'payouts_repository.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_state_view.dart';
import '../../../core/widgets/status_pill.dart';

String _date(DateTime d) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

String _errorText(Object e) {
  if (e is PayoutsException && e.message.isNotEmpty) return e.message;
  return 'ทำรายการไม่สำเร็จ ลองอีกครั้ง';
}

/// Instructor payouts: calculate a finished period, then record each bank
/// transfer. Money is moved outside the app; this is the ledger.
class AdminPayoutsScreen extends StatefulWidget {
  const AdminPayoutsScreen({super.key, this.today});

  /// For tests; defaults to the current date.
  final DateTime? today;

  @override
  State<AdminPayoutsScreen> createState() => _AdminPayoutsScreenState();
}

class _AdminPayoutsScreenState extends State<AdminPayoutsScreen> {
  static const _filters = <String, String>{
    'pending': 'รอโอน',
    'paid': 'โอนแล้ว',
    '': 'ทั้งหมด',
  };

  String _filter = 'pending';
  List<InstructorPayout>? _items;
  bool _failed = false;
  bool _busy = false;

  PayoutsRepository get _repo => AppDependencies.payoutsRepository;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _failed = false;
      _items = null;
    });
    try {
      final items = await _repo.list(status: _filter);
      if (mounted) setState(() => _items = items);
    } on Object catch (e) {
      debugPrint('payouts failed to load: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<String?> _ask(String title, List<Widget> fields) {
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Column(mainAxisSize: MainAxisSize.min, children: fields),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop('ok'),
            child: const Text('ยืนยัน'),
          ),
        ],
      ),
    );
  }

  Future<void> _run() async {
    // Default: the whole previous calendar month.
    final today = widget.today ?? DateTime.now();
    final firstOfMonth = DateTime(today.year, today.month);
    final lastMonthEnd = firstOfMonth.subtract(const Duration(days: 1));
    final start = TextEditingController(
      text: _date(DateTime(lastMonthEnd.year, lastMonthEnd.month)),
    );
    final end = TextEditingController(text: _date(lastMonthEnd));
    final ok = await _ask('คำนวณรายได้ผู้สอน', [
      TextField(
        key: const ValueKey('period-start'),
        controller: start,
        decoration: const InputDecoration(labelText: 'ตั้งแต่ (YYYY-MM-DD)'),
      ),
      TextField(
        key: const ValueKey('period-end'),
        controller: end,
        decoration: const InputDecoration(labelText: 'ถึง (YYYY-MM-DD)'),
      ),
    ]);
    if (ok == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final r = await _repo.run(start.text.trim(), end.text.trim());
      if (!mounted) return;
      _toast(
        'สร้าง ${r.created} รายการ ข้าม ${r.skipped} '
        '(ส่วนแบ่งแพลตฟอร์ม ${r.fee}%)',
      );
      await _load();
    } on Object catch (e) {
      if (mounted) _toast(_errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _markPaid(InstructorPayout p) async {
    final reference = TextEditingController();
    final ok = await _ask('บันทึกการโอนให้ ${p.instructorName}', [
      Text('ยอดสุทธิ ${formatBahtExact(p.net)}'),
      TextField(
        key: const ValueKey('transfer-reference'),
        controller: reference,
        decoration: const InputDecoration(labelText: 'เลขอ้างอิงการโอน'),
      ),
    ]);
    if (ok == null || !mounted) return;
    try {
      await _repo.markPaid(p.id, reference.text.trim());
      if (!mounted) return;
      _toast('บันทึกการโอนแล้ว');
      await _load();
    } on Object catch (e) {
      if (mounted) _toast(_errorText(e));
    }
  }

  Widget _tile(InstructorPayout p) {
    final muted = AppTypography.base(12, color: AppColors.textSecondary);
    final detail = 'รวม ${formatBahtExact(p.gross)} · '
        'หักแพลตฟอร์ม ${formatBahtExact(p.platformFee)}'
        '${p.adjustment > 0 ? ' · หักคืน (คืนเงินหลังรอบก่อน) ${formatBahtExact(p.adjustment)}' : ''}';
    return AppCard.list(
      child: ListTile(
        title: Text('${p.instructorName} · ${formatBahtExact(p.net)}'),
        subtitle: Text(
          '${p.periodStart} – ${p.periodEnd}\n$detail'
          '${p.isPaid ? '\nอ้างอิง ${p.reference}' : ''}',
          style: muted,
        ),
        isThreeLine: true,
        trailing: p.isPaid || _repo.bundledOnly
            ? StatusPill(
                label: p.isPaid ? 'โอนแล้ว' : 'รอโอน',
                variant: p.isPaid
                    ? StatusPillVariant.success
                    : StatusPillVariant.warn,
              )
            : TextButton(
                key: ValueKey('pay-${p.id}'),
                onPressed: () => _markPaid(p),
                child: const Text('บันทึกการโอน'),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final Widget list;
    if (items == null && _failed) {
      list = AppStateView.error(
        message: 'โหลดรายการไม่สำเร็จ',
        onRetry: _load,
      );
    } else if (items == null) {
      list = const AppStateView.loading();
    } else if (items.isEmpty) {
      list = const AppStateView.empty(
          message: 'ไม่มีรายการ', icon: Icons.payments_outlined);
    } else {
      list = Column(children: [for (final p in items) _tile(p)]);
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Payouts')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final f in _filters.entries)
                      ChoiceChip(
                        label: Text(f.value),
                        selected: _filter == f.key,
                        onSelected: (_) {
                          if (_filter == f.key) return;
                          setState(() => _filter = f.key);
                          _load();
                        },
                      ),
                  ],
                ),
              ),
              if (!_repo.bundledOnly)
                FilledButton(
                  onPressed: _busy ? null : _run,
                  child: const Text('คำนวณรอบใหม่'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'โอนเงินนอกระบบ แล้วบันทึกเลขอ้างอิงที่นี่ ทุกรายการถูกบันทึกใน '
            'Audit Log',
            style: AppTypography.base(11, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          list,
        ],
      ),
    );
  }
}
