import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/di/app_dependencies.dart';
import '../../../core/di/providers.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/typography.dart';
import '../data/talent_repository.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_state_view.dart';
import '../../../core/widgets/app_tiles.dart';
import '../../../core/widgets/app_chip.dart';
import '../../../core/widgets/status_labels.dart';

/// Talent search over learners who opted in ("open to work"), from
/// `/employer/talent`, with a shortlist saved on the server.
class EmployerTalentScreen extends StatefulWidget {
  const EmployerTalentScreen({super.key});

  @override
  State<EmployerTalentScreen> createState() => _EmployerTalentScreenState();
}

class _EmployerTalentScreenState extends State<EmployerTalentScreen> {
  final _query = TextEditingController();
  Timer? _debounce;
  final List<TalentCandidate> _items = [];
  int? _nextOffset;
  bool _shortlistedOnly = false;
  bool _loading = false;
  bool _failed = false;
  int _generation = 0;

  TalentRepository get _repo => AppDependencies.talentRepository;

  static final _muted =
      AppTypography.caption.copyWith(color: AppColors.textSecondary);

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onQueryChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 300),
      () => _load(reset: true),
    );
  }

  Future<void> _load({required bool reset}) async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _failed = false;
      if (reset) {
        _items.clear();
        _nextOffset = null;
      }
    });
    try {
      final page = await _repo.search(
        query: _query.text.trim(),
        shortlistedOnly: _shortlistedOnly,
        offset: reset ? 0 : (_nextOffset ?? 0),
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _items.addAll(page.items);
        _nextOffset = page.nextOffset;
        _loading = false;
      });
    } on Object catch (e) {
      debugPrint('talent search failed: $e');
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _toggle(TalentCandidate c) async {
    final on = !c.shortlisted;
    try {
      await _repo.setShortlisted(c.userId, on);
      if (!mounted) return;
      setState(() {
        final i = _items.indexWhere((x) => x.userId == c.userId);
        if (i < 0) return;
        if (_shortlistedOnly && !on) {
          _items.removeAt(i);
        } else {
          _items[i] = c.withShortlisted(on);
        }
      });
    } on Object catch (e) {
      debugPrint('shortlist failed: $e');
      if (!mounted) return;
      final hidden = e is TalentException && e.status == 404;
      final message = hidden
          ? 'ผู้เรียนคนนี้ปิดการค้นหาโปรไฟล์แล้ว'
          : 'บันทึกรายชื่อไม่สำเร็จ ลองอีกครั้ง';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    }
  }

  Widget _card(TalentCandidate c) {
    return AppCard(
      margin: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  c.displayName,
                  style:
                      AppTypography.body.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                key: ValueKey('shortlist-${c.userId}'),
                tooltip: c.shortlisted ? 'นำออกจากรายชื่อ' : 'บันทึกรายชื่อ',
                icon: Icon(
                  c.shortlisted ? Icons.bookmark : Icons.bookmark_border,
                  color: AppColors.primary,
                ),
                onPressed: _repo.bundledOnly ? null : () => _toggle(c),
              ),
            ],
          ),
          if (c.headline.isNotEmpty) Text(c.headline, style: _muted),
          if (c.summary.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(c.summary, style: AppTypography.caption),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final s in c.skills) AppChip(label: s),
              AppChip(label: '${c.projectCount} ผลงาน'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _results() {
    if (_items.isEmpty && _loading) {
      return const AppStateView.loading();
    }
    if (_items.isEmpty && _failed) {
      return AppStateView.error(
        message: 'โหลดรายชื่อไม่สำเร็จ',
        onRetry: () => _load(reset: true),
      );
    }
    if (_items.isEmpty) {
      final text = _shortlistedOnly
          ? 'ยังไม่มีรายชื่อที่บันทึกไว้'
          : 'ยังไม่มีผู้เรียนที่เปิดรับงานตรงกับคำค้นนี้';
      return AppStateView.empty(
        message: text,
        icon: Icons.person_search_outlined,
      );
    }
    return Column(
      children: [
        for (final c in _items) _card(c),
        if (_nextOffset != null)
          TextButton(
            onPressed: _loading ? null : () => _load(reset: false),
            child: const Text('โหลดเพิ่ม'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Talent Search')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _query,
            onChanged: _onQueryChanged,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'ค้นหาตามทักษะ หัวข้อ หรือชื่อผลงาน',
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('ทั้งหมด'),
                selected: !_shortlistedOnly,
                onSelected: (_) {
                  if (!_shortlistedOnly) return;
                  setState(() => _shortlistedOnly = false);
                  _load(reset: true);
                },
              ),
              ChoiceChip(
                label: const Text('บันทึกไว้'),
                selected: _shortlistedOnly,
                onSelected: (_) {
                  if (_shortlistedOnly) return;
                  setState(() => _shortlistedOnly = true);
                  _load(reset: true);
                },
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'แสดงเฉพาะผู้เรียนที่เปิดรับงาน (Open to work) ไม่แสดงอีเมล',
            style: _muted,
          ),
          const SizedBox(height: 12),
          _results(),
        ],
      ),
    );
  }
}

class EmployerJobsScreen extends ConsumerStatefulWidget {
  const EmployerJobsScreen({super.key});

  @override
  ConsumerState<EmployerJobsScreen> createState() => _EmployerJobsScreenState();
}

class _EmployerJobsScreenState extends ConsumerState<EmployerJobsScreen> {
  List<Map<String, dynamic>> _jobs = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final jobs = await ref.read(apiClientProvider).getEmployerJobs();
      if (mounted) {
        setState(() {
          _jobs = jobs.cast<Map<String, dynamic>>();
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _createJob() async {
    final messenger = ScaffoldMessenger.of(context);
    // The dialog owns its text controllers: disposing them here while the
    // dialog's closing animation still renders the fields is an error.
    final job = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => const _CreateJobDialog(),
    );
    if (job == null || !mounted) return;
    try {
      await ref.read(apiClientProvider).createEmployerJob(job);
      await _load();
      messenger.showSnackBar(
          SnackBar(content: Text('สร้างตำแหน่ง ${job['title']} แล้ว')));
    } catch (error) {
      if (mounted) {
        messenger.showSnackBar(
            SnackBar(content: Text('สร้างตำแหน่งไม่สำเร็จ: $error')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Jobs')),
        floatingActionButton: FloatingActionButton.extended(
            onPressed: _createJob,
            icon: const Icon(Icons.add),
            label: const Text('เพิ่มตำแหน่ง')),
        body: _loading
            ? const AppStateView.loading()
            : _error != null
                ? AppStateView.error(
                    message: 'โหลดตำแหน่งงานไม่สำเร็จ',
                    onRetry: _load,
                  )
                : _jobs.isEmpty
                    ? const AppStateView.empty(
                        message: 'ยังไม่มีตำแหน่งงาน',
                        icon: Icons.work_outline_rounded)
                    : ListView(padding: const EdgeInsets.all(16), children: [
                        for (final job in _jobs)
                          AppCard.list(
                            child: ListTile(
                                leading: const AppIconBox(
                                    Icons.work_outline_rounded),
                                title: Text('${job['title'] ?? 'ตำแหน่งงาน'}',
                                    style: AppTypography.body
                                        .copyWith(fontWeight: FontWeight.w600)),
                                subtitle: Text('${job['location'] ?? '-'}'),
                                trailing:
                                    jobStatusPill('${job['status'] ?? '-'}')),
                          )
                      ]),
      );
}

class EmployerApplicationsScreen extends ConsumerStatefulWidget {
  const EmployerApplicationsScreen({super.key});

  @override
  ConsumerState<EmployerApplicationsScreen> createState() =>
      _EmployerApplicationsScreenState();
}

class _EmployerApplicationsScreenState
    extends ConsumerState<EmployerApplicationsScreen> {
  // "submitted" is shown for new applications but cannot be chosen: the
  // API only accepts the four review outcomes.
  static const _statuses = {
    'submitted': 'ใบสมัครใหม่',
    'reviewed': 'ตรวจแล้ว',
    'shortlisted': 'ผ่านการคัดเลือก',
    'rejected': 'ปฏิเสธ',
    'hired': 'รับเข้าทำงาน'
  };
  List<Map<String, dynamic>> _applications = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await ref.read(apiClientProvider).getEmployerApplications();
      if (mounted) {
        setState(() {
          _applications = rows.cast<Map<String, dynamic>>();
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Applications')),
        body: _loading
            ? const AppStateView.loading()
            : _error != null
                ? AppStateView.error(
                    message: 'โหลดใบสมัครไม่สำเร็จ',
                    onRetry: _load,
                  )
                : _applications.isEmpty
                    ? const AppStateView.empty(
                        message: 'ยังไม่มีใบสมัคร',
                        icon: Icons.description_outlined)
                    : ListView(padding: const EdgeInsets.all(16), children: [
                        for (final application in _applications)
                          AppCard.list(
                            child: ListTile(
                              leading: const AppIconBox(
                                  Icons.person_outline_rounded),
                              title: Text(
                                  '${application['name'] ?? application['email'] ?? 'ผู้สมัคร'}'),
                              subtitle: Text(
                                  '${application['job_title'] ?? '-'} · ${application['email'] ?? ''}'),
                              trailing: DropdownButton<String>(
                                  value: _statuses
                                          .containsKey(application['status'])
                                      ? application['status'] as String
                                      : 'submitted',
                                  items: _statuses.entries
                                      .map((entry) => DropdownMenuItem(
                                          value: entry.key,
                                          enabled: entry.key != 'submitted',
                                          child: Text(entry.value)))
                                      .toList(),
                                  onChanged: (status) async {
                                    if (status == null ||
                                        status == application['status']) {
                                      return;
                                    }
                                    final messenger =
                                        ScaffoldMessenger.of(context);
                                    try {
                                      await ref
                                          .read(apiClientProvider)
                                          .updateEmployerApplication(
                                              (application['id'] as num)
                                                  .toInt(),
                                              status: status);
                                      await _load();
                                    } catch (error) {
                                      if (mounted) {
                                        messenger.showSnackBar(SnackBar(
                                            content: Text(
                                                'ปรับสถานะไม่สำเร็จ: $error')));
                                      }
                                    }
                                  }),
                            ),
                          ),
                      ]),
      );
}

class _CreateJobDialog extends StatefulWidget {
  const _CreateJobDialog();

  @override
  State<_CreateJobDialog> createState() => _CreateJobDialogState();
}

class _CreateJobDialogState extends State<_CreateJobDialog> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _location = TextEditingController();

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _location.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('สร้างตำแหน่งงาน'),
        content: Form(
          key: _form,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(
                key: const Key('job-title'),
                controller: _title,
                decoration: const InputDecoration(labelText: 'ชื่อตำแหน่ง'),
                validator: (v) => (v ?? '').trim().length < 3
                    ? 'ชื่อตำแหน่งอย่างน้อย 3 ตัวอักษร'
                    : null),
            TextFormField(
                key: const Key('job-description'),
                controller: _description,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'รายละเอียด')),
            TextFormField(
                key: const Key('job-location'),
                controller: _location,
                decoration: const InputDecoration(labelText: 'สถานที่'))
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('ยกเลิก')),
          FilledButton(
              onPressed: () {
                if (!(_form.currentState?.validate() ?? false)) return;
                Navigator.pop(context, {
                  'title': _title.text.trim(),
                  'description': _description.text.trim(),
                  'location': _location.text.trim(),
                });
              },
              child: const Text('สร้าง'))
        ],
      );
}
