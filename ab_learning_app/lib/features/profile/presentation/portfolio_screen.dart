import 'package:flutter/material.dart';

import '../../../core/di/app_dependencies.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/typography.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_chip.dart';
import '../../../core/widgets/hifi_button.dart';
import '../../../core/widgets/sub_page_scaffold.dart';
import '../../portfolio/data/portfolio_repository.dart';

String _errorText(Object e) {
  final status = e is PortfolioException ? e.status : 0;
  if (status == 400) {
    return 'ข้อมูลไม่ถูกต้อง: ตรวจความยาว ลิงก์ http(s) และแท็กไม่เกิน 10';
  }
  if (status == 404) return 'ไม่พบผลงานนี้';
  return 'บันทึกไม่สำเร็จ ลองอีกครั้ง';
}

/// The learner's portfolio from `/me/portfolio`: a headline, a summary and
/// projects. Online it is editable; the offline demo is read-only.
class PortfolioScreen extends StatefulWidget {
  const PortfolioScreen({super.key});

  @override
  State<PortfolioScreen> createState() => _PortfolioScreenState();
}

class _PortfolioScreenState extends State<PortfolioScreen> {
  PortfolioData? _data;
  bool _failed = false;

  PortfolioRepository get _repo => AppDependencies.portfolioRepository;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final data = await _repo.load();
      if (mounted) setState(() => _data = data);
    } on Object catch (e) {
      debugPrint('portfolio failed to load: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _editProfile(PortfolioData data) async {
    final saved = await showDialog<PortfolioData>(
      context: context,
      builder: (_) => _ProfileDialog(data: data),
    );
    if (saved != null && mounted) setState(() => _data = saved);
  }

  Future<void> _editProject([PortfolioProject? project]) async {
    final saved = await showDialog<PortfolioData>(
      context: context,
      builder: (_) => _ProjectDialog(project: project),
    );
    if (saved != null && mounted) setState(() => _data = saved);
  }

  Future<void> _delete(PortfolioProject p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('ลบผลงานนี้?'),
        content: Text(p.title),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('ยกเลิก'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('ลบ'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final data = await _repo.deleteProject(p.id);
      if (mounted) setState(() => _data = data);
    } on Object catch (e) {
      if (mounted) _toast(_errorText(e));
    }
  }

  Future<void> _setOpenToWork(PortfolioData data, bool on) async {
    try {
      final saved = await _repo.setOpenToWork(data, on);
      if (!mounted) return;
      setState(() => _data = saved);
      final message = on
          ? 'บริษัทค้นหาโปรไฟล์ของคุณได้แล้ว'
          : 'ซ่อนโปรไฟล์จากการค้นหาของบริษัทแล้ว';
      _toast(message);
    } on Object catch (e) {
      if (mounted) _toast(_errorText(e));
    }
  }

  Widget _openToWork(PortfolioData data) {
    return AppCard(
      padding: EdgeInsets.zero,
      child: Material(
        type: MaterialType.transparency,
        child: SwitchListTile(
          key: const ValueKey('open-to-work'),
          title: Text(
            'เปิดรับงาน (Open to work)',
            style: AppTypography.base(14, weight: FontWeight.w700),
          ),
          subtitle: Text(
            'ให้บริษัทค้นหาโปรไฟล์ของคุณได้ บริษัทเห็นชื่อ หัวข้อ และผลงาน '
            'แต่ไม่เห็นอีเมล',
            style: AppTypography.base(12, color: AppColors.textSecondary),
          ),
          value: data.openToWork,
          onChanged: (on) => _setOpenToWork(data, on),
        ),
      ),
    );
  }

  Widget _header(PortfolioData data, bool editable) {
    final secondary = AppTypography.base(12, color: AppColors.textSecondary);
    return AppCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  data.headline.isEmpty ? 'ยังไม่มีหัวข้อ' : data.headline,
                  style: AppTypography.base(14, weight: FontWeight.w700),
                ),
                if (data.summary.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(data.summary, style: secondary),
                ],
              ],
            ),
          ),
          if (editable)
            IconButton(
              tooltip: 'แก้ไขโปรไฟล์',
              icon: const Icon(Icons.edit_outlined, size: 18),
              onPressed: () => _editProfile(data),
            ),
        ],
      ),
    );
  }

  Widget _project(PortfolioProject p, bool editable) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  p.title,
                  style: AppTypography.base(14, weight: FontWeight.w700),
                ),
              ),
              if (editable) ...[
                IconButton(
                  tooltip: 'แก้ไขผลงาน',
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  onPressed: () => _editProject(p),
                ),
                IconButton(
                  tooltip: 'ลบผลงาน',
                  icon: const Icon(Icons.delete_outline, size: 18),
                  onPressed: () => _delete(p),
                ),
              ],
            ],
          ),
          if (p.description.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              p.description,
              style: AppTypography.base(
                12,
                color: AppColors.textSecondary,
                height: 1.5,
              ),
            ),
          ],
          if (p.url.isNotEmpty) ...[
            const SizedBox(height: 6),
            SelectableText(p.url, style: AppTypography.base(12)),
          ],
          if (p.tags.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final t in p.tags) AppChip(label: t)],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final editable = !_repo.bundledOnly;
    final secondary = AppTypography.base(13, color: AppColors.textSecondary);
    return SubPageScaffold(
      title: 'Portfolio',
      children: [
        const SizedBox(height: 8),
        if (data == null && _failed)
          Column(
            children: [
              Text('โหลด Portfolio ไม่สำเร็จ', style: secondary),
              TextButton(onPressed: _load, child: const Text('ลองใหม่')),
            ],
          )
        else if (data == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: CircularProgressIndicator()),
          )
        else ...[
          if (editable || data.headline.isNotEmpty) ...[
            _header(data, editable),
            const SizedBox(height: 12),
          ],
          if (editable) ...[
            _openToWork(data),
            const SizedBox(height: 12),
          ],
          if (editable) ...[
            AppButton.secondary(
              label: 'เพิ่มผลงาน',
              onPressed: () => _editProject(),
              expand: true,
            ),
            const SizedBox(height: 12),
          ],
          if (data.projects.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'ยังไม่มีผลงาน เพิ่มโปรเจกต์แรกเพื่อให้ผู้ว่าจ้างเห็น',
                textAlign: TextAlign.center,
                style: secondary,
              ),
            )
          else
            for (final p in data.projects) ...[
              _project(p, editable),
              const SizedBox(height: 8),
            ],
        ],
      ],
    );
  }
}

class _ProfileDialog extends StatefulWidget {
  const _ProfileDialog({required this.data});

  final PortfolioData data;

  @override
  State<_ProfileDialog> createState() => _ProfileDialogState();
}

class _ProfileDialogState extends State<_ProfileDialog> {
  late final _headline = TextEditingController(text: widget.data.headline);
  late final _summary = TextEditingController(text: widget.data.summary);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _headline.dispose();
    _summary.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final data = await AppDependencies.portfolioRepository.saveProfile(
        _headline.text.trim(),
        _summary.text.trim(),
      );
      if (mounted) Navigator.of(context).pop(data);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('แก้ไขโปรไฟล์'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _headline,
            maxLength: 200,
            decoration: const InputDecoration(labelText: 'หัวข้อ'),
          ),
          TextField(
            controller: _summary,
            maxLength: 2000,
            maxLines: 4,
            minLines: 2,
            decoration: const InputDecoration(labelText: 'เกี่ยวกับฉัน'),
          ),
          if (_error != null) _DialogError(_error!),
        ],
      ),
      actions: _dialogActions(context, _saving, _save),
    );
  }
}

class _ProjectDialog extends StatefulWidget {
  const _ProjectDialog({this.project});

  final PortfolioProject? project;

  @override
  State<_ProjectDialog> createState() => _ProjectDialogState();
}

class _ProjectDialogState extends State<_ProjectDialog> {
  late final _title = TextEditingController(text: widget.project?.title);
  late final _description =
      TextEditingController(text: widget.project?.description);
  late final _tags =
      TextEditingController(text: widget.project?.tags.join(', '));
  late final _url = TextEditingController(text: widget.project?.url);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _tags.dispose();
    _url.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'กรอกชื่อผลงาน');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final project = PortfolioProject(
      id: widget.project?.id ?? 0,
      title: title,
      description: _description.text.trim(),
      tags: [
        for (final t in _tags.text.split(','))
          if (t.trim().isNotEmpty) t.trim(),
      ],
      url: _url.text.trim(),
    );
    try {
      final data =
          await AppDependencies.portfolioRepository.saveProject(project);
      if (mounted) Navigator.of(context).pop(data);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.project == null ? 'เพิ่มผลงาน' : 'แก้ไขผลงาน'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _title,
              maxLength: 200,
              decoration: const InputDecoration(labelText: 'ชื่อผลงาน'),
            ),
            TextField(
              controller: _description,
              maxLength: 2000,
              maxLines: 3,
              minLines: 1,
              decoration: const InputDecoration(labelText: 'รายละเอียด'),
            ),
            TextField(
              controller: _tags,
              decoration: const InputDecoration(
                labelText: 'ทักษะ (คั่นด้วย , )',
              ),
            ),
            TextField(
              controller: _url,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(labelText: 'ลิงก์ https://'),
            ),
            if (_error != null) _DialogError(_error!),
          ],
        ),
      ),
      actions: _dialogActions(context, _saving, _save),
    );
  }
}

List<Widget> _dialogActions(
  BuildContext context,
  bool saving,
  VoidCallback onSave,
) {
  return [
    TextButton(
      onPressed: saving ? null : () => Navigator.of(context).pop(),
      child: const Text('ยกเลิก'),
    ),
    TextButton(
      onPressed: saving ? null : onSave,
      child: const Text('บันทึก'),
    ),
  ];
}

class _DialogError extends StatelessWidget {
  const _DialogError(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        text,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    );
  }
}
