import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/app_dependencies.dart';
import '../../../core/di/providers.dart';
import '../../../core/format/baht.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/typography.dart';
import '../data/assignments_repository.dart';

/// One learning path: who it is assigned to and how far they are. The org
/// admin can assign more employees; each new seat is charged to the
/// organization's training budget.
class CorporatePathScreen extends ConsumerStatefulWidget {
  const CorporatePathScreen({
    super.key,
    required this.pathId,
    this.title = 'Learning Path',
    this.canAssign = false,
  });

  final int pathId;
  final String title;
  final bool canAssign;

  @override
  ConsumerState<CorporatePathScreen> createState() =>
      _CorporatePathScreenState();
}

class _CorporatePathScreenState extends ConsumerState<CorporatePathScreen> {
  List<PathAssignment>? _items;
  bool _failed = false;
  bool _busy = false;

  AssignmentsRepository get _repo => AppDependencies.assignmentsRepository;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final items = await _repo.assignments(widget.pathId);
      if (mounted) setState(() => _items = items);
    } on Object catch (e) {
      debugPrint('assignments failed to load: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _assign() async {
    final List<Map<String, dynamic>> employees;
    try {
      final rows = await ref
          .read(apiClientProvider)
          .getCorporateEmployees(status: 'active');
      employees = rows.whereType<Map<String, dynamic>>().toList();
    } on Object catch (e) {
      debugPrint('employees failed to load: $e');
      if (mounted) _toast('โหลดรายชื่อพนักงานไม่สำเร็จ');
      return;
    }
    if (!mounted) return;
    final assigned = {for (final a in _items ?? const []) a.orgUserId};
    final choices = [
      for (final e in employees)
        if (!assigned.contains(e['id'])) e,
    ];
    if (choices.isEmpty) {
      _toast('พนักงานทุกคนได้รับมอบหมายแล้ว');
      return;
    }
    final picked = await showDialog<List<int>>(
      context: context,
      builder: (_) => _PickEmployeesDialog(employees: choices),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      final r = await _repo.assign(widget.pathId, picked);
      if (!mounted) return;
      _toast(
        'มอบหมาย ${r.assigned} คน ใช้งบ ${formatBahtExact(r.charged)} '
        'งบคงเหลือ ${formatBahtExact(r.budgetLeft)}',
      );
      await _load();
    } on Object catch (e) {
      if (!mounted) return;
      final message = e is AssignmentsException && e.status == 409
          ? 'งบฝึกอบรมไม่พอ: ${e.message}'
          : 'มอบหมายไม่สำเร็จ ลองอีกครั้ง';
      _toast(message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unassign(PathAssignment a) async {
    try {
      await _repo.unassign(widget.pathId, a.orgUserId);
      if (!mounted) return;
      _toast('ยกเลิกการมอบหมายแล้ว (ยังเข้าเรียนคอร์สเดิมได้)');
      await _load();
    } on Object catch (e) {
      debugPrint('unassign failed: $e');
      if (mounted) _toast('ยกเลิกไม่สำเร็จ ลองอีกครั้ง');
    }
  }

  Widget _tile(PathAssignment a) {
    final pct = a.progress.clamp(0, 100) / 100;
    return Card(
      child: ListTile(
        title: Text(a.name),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${a.department.isEmpty ? '-' : a.department} · '
              'จบ ${a.completed}/${a.total} คอร์ส · '
              '${a.progress.toStringAsFixed(0)}%',
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(value: pct.toDouble()),
          ],
        ),
        trailing: widget.canAssign && !_repo.bundledOnly
            ? IconButton(
                key: ValueKey('unassign-${a.orgUserId}'),
                tooltip: 'ยกเลิกการมอบหมาย',
                icon: const Icon(Icons.person_remove_outlined),
                onPressed: () => _unassign(a),
              )
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final Widget body;
    if (items == null && _failed) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('โหลดข้อมูลไม่สำเร็จ'),
            TextButton(onPressed: _load, child: const Text('ลองใหม่')),
          ],
        ),
      );
    } else if (items == null) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('ผู้ได้รับมอบหมาย ${items.length} คน', style: AppTypography.h2),
          const SizedBox(height: 4),
          Text(
            'มอบหมายแล้วพนักงานจะลงทะเบียนเรียนทันที ค่าคอร์สหักจากงบ'
            'ฝึกอบรมขององค์กร คอร์สที่มีอยู่แล้วไม่เสียค่าใช้จ่าย',
            style: AppTypography.base(12, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(child: Text('ยังไม่ได้มอบหมายให้ใคร')),
            ),
          for (final a in items) _tile(a),
        ],
      );
    }
    final showAssign = widget.canAssign && !_repo.bundledOnly;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      floatingActionButton: showAssign
          ? FloatingActionButton.extended(
              onPressed: _busy ? null : _assign,
              icon: const Icon(Icons.group_add_outlined),
              label: const Text('มอบหมายพนักงาน'),
            )
          : null,
      body: body,
    );
  }
}

class _PickEmployeesDialog extends StatefulWidget {
  const _PickEmployeesDialog({required this.employees});

  final List<Map<String, dynamic>> employees;

  @override
  State<_PickEmployeesDialog> createState() => _PickEmployeesDialogState();
}

class _PickEmployeesDialogState extends State<_PickEmployeesDialog> {
  final Set<int> _picked = {};

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('เลือกพนักงาน'),
      content: SizedBox(
        width: 360,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final e in widget.employees)
              CheckboxListTile(
                key: ValueKey('pick-${e['id']}'),
                title: Text('${e['name'] ?? e['email'] ?? ''}'),
                subtitle: Text('${e['department'] ?? ''}'),
                value: _picked.contains(e['id']),
                onChanged: (on) => setState(() {
                  final id = (e['id'] as num).toInt();
                  if (on == true) {
                    _picked.add(id);
                  } else {
                    _picked.remove(id);
                  }
                }),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('ยกเลิก'),
        ),
        TextButton(
          onPressed: _picked.isEmpty
              ? null
              : () => Navigator.of(context).pop(_picked.toList()),
          child: Text('มอบหมาย ${_picked.length} คน'),
        ),
      ],
    );
  }
}
