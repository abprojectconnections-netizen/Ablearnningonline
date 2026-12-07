import 'package:flutter/material.dart';

import '../../../core/di/app_dependencies.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/typography.dart';
import '../../../core/widgets/app_card.dart';
import 'admin_settings_repository.dart';

String _errorText(Object e) {
  if (e is AdminSettingsException) {
    if (e.status == 400) {
      if (e.message.isEmpty) return 'ค่าไม่ถูกต้อง';
      return 'ค่าไม่ถูกต้อง: ${e.message}';
    }
    if (e.status == 403) return 'เฉพาะผู้ดูแลระบบเท่านั้น';
  }
  return 'บันทึกไม่สำเร็จ ลองอีกครั้ง';
}

/// Admin system settings from `/admin/settings`. Switches save at once;
/// text and number values save from a dialog. Every change is audited.
class AdminSettingsScreen extends StatefulWidget {
  const AdminSettingsScreen({super.key});

  @override
  State<AdminSettingsScreen> createState() => _AdminSettingsScreenState();
}

class _AdminSettingsScreenState extends State<AdminSettingsScreen> {
  List<SystemSetting>? _items;
  bool _failed = false;
  String? _saving;

  AdminSettingsRepository get _repo => AppDependencies.adminSettingsRepository;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final items = await _repo.settings();
      if (mounted) setState(() => _items = items);
    } on Object catch (e) {
      debugPrint('settings failed to load: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _save(String key, Object? value) async {
    if (_saving != null) return;
    setState(() => _saving = key);
    try {
      final items = await _repo.update({key: value});
      if (!mounted) return;
      setState(() {
        _items = items;
        _saving = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('บันทึกแล้ว')),
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _saving = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_errorText(e))),
      );
    }
  }

  Future<void> _edit(SystemSetting s) async {
    final input = TextEditingController(text: '${s.value ?? ''}');
    final isNumber = s.value is num;
    final text = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.label),
        content: TextField(
          controller: input,
          autofocus: true,
          keyboardType: isNumber ? TextInputType.number : TextInputType.text,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('ยกเลิก'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(input.text),
            child: const Text('บันทึก'),
          ),
        ],
      ),
    );
    if (text == null) return;
    if (!isNumber) {
      await _save(s.key, text.trim());
      return;
    }
    final n = int.tryParse(text.trim());
    if (n == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('กรอกเป็นตัวเลขจำนวนเต็ม')),
      );
      return;
    }
    await _save(s.key, n);
  }

  Widget _tile(SystemSetting s) {
    final editable = !_repo.bundledOnly && _saving == null;
    final note = s.isDefault ? 'ค่าเริ่มต้น' : 'แก้ไขโดย ${s.updatedBy}';
    final value = s.value;
    if (value is bool) {
      return SwitchListTile(
        key: ValueKey('setting-${s.key}'),
        title: Text(s.label),
        subtitle: Text(note),
        value: value,
        onChanged: editable ? (v) => _save(s.key, v) : null,
      );
    }
    return ListTile(
      key: ValueKey('setting-${s.key}'),
      title: Text(s.label),
      subtitle: Text('$value · $note'),
      trailing: editable ? const Icon(Icons.edit_outlined, size: 18) : null,
      onTap: editable ? () => _edit(s) : null,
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
            const Text('โหลดการตั้งค่าไม่สำเร็จ'),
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
          AppCard(
            padding: EdgeInsets.zero,
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                children: [
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    _tile(items[i]),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _repo.bundledOnly
                ? 'โหมดออฟไลน์: แก้ไขไม่ได้'
                : 'ทุกการเปลี่ยนแปลงถูกบันทึกใน Audit Log',
            style: AppTypography.base(11, color: AppColors.textSecondary),
          ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('ตั้งค่าระบบ')),
      body: body,
    );
  }
}

/// Read-only audit log, newest first, filterable by area.
class AdminAuditLogScreen extends StatefulWidget {
  const AdminAuditLogScreen({super.key});

  @override
  State<AdminAuditLogScreen> createState() => _AdminAuditLogScreenState();
}

class _AdminAuditLogScreenState extends State<AdminAuditLogScreen> {
  static const _filters = <String, String>{
    '': 'ทั้งหมด',
    'settings.': 'ตั้งค่า',
    'user.': 'ผู้ใช้',
    'course.': 'คอร์ส',
    'payment.': 'การชำระเงิน',
    'payout.': 'รายได้ผู้สอน',
  };

  String _filter = '';
  final List<AuditEntry> _items = [];
  int? _nextBefore;
  bool _loading = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({required bool reset}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _failed = false;
      if (reset) {
        _items.clear();
        _nextBefore = null;
      }
    });
    try {
      final page = await AppDependencies.adminSettingsRepository.audit(
        action: _filter,
        before: reset ? null : _nextBefore,
      );
      if (!mounted) return;
      setState(() {
        _items.addAll(page.items);
        _nextBefore = page.nextBefore;
        _loading = false;
      });
    } on Object catch (e) {
      debugPrint('audit log failed to load: $e');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Widget _entry(AuditEntry e) {
    final meta = e.metadata.isEmpty ? '' : '\n${e.metadata}';
    return ListTile(
      dense: true,
      title: Text('${e.action} · ${e.target}'),
      subtitle: Text('${e.actor} · ${e.when}$meta'),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Audit Log')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 8,
            children: [
              for (final f in _filters.entries)
                ChoiceChip(
                  label: Text(f.value),
                  selected: _filter == f.key,
                  onSelected: (_) {
                    if (_filter == f.key) return;
                    setState(() => _filter = f.key);
                    _load(reset: true);
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (_items.isEmpty && _loading)
            const Center(child: CircularProgressIndicator())
          else if (_items.isEmpty && _failed)
            Column(
              children: [
                const Text('โหลด Audit Log ไม่สำเร็จ'),
                TextButton(
                  onPressed: () => _load(reset: true),
                  child: const Text('ลองใหม่'),
                ),
              ],
            )
          else if (_items.isEmpty)
            const Center(child: Text('ยังไม่มีรายการ'))
          else ...[
            for (final e in _items) _entry(e),
            if (_nextBefore != null)
              TextButton(
                onPressed: _loading ? null : () => _load(reset: false),
                child: const Text('โหลดเพิ่ม'),
              ),
          ],
        ],
      ),
    );
  }
}
