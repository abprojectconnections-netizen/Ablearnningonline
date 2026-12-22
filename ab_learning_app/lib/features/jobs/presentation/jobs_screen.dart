import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/app_dependencies.dart';
import '../../../core/widgets/sub_page_scaffold.dart';
import '../../../data/mock/current_user.dart';
import '../data/jobs_repository.dart';
import 'jobs_widgets.dart';
import '../../../core/widgets/app_state_view.dart';

/// Open jobs (searchable) or the learner's own applications.
class JobsScreen extends StatefulWidget {
  const JobsScreen({super.key});

  @override
  State<JobsScreen> createState() => _JobsScreenState();
}

class _JobsScreenState extends State<JobsScreen> {
  final _search = TextEditingController();
  bool _mine = false;
  List<JobPosting>? _items;
  bool _failed = false;
  Timer? _debounce;
  int _seq = 0;

  JobsRepository get _repo => AppDependencies.jobsRepository;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// A slower, older answer never replaces a newer one.
  Future<void> _load() async {
    final seq = ++_seq;
    setState(() {
      _items = null;
      _failed = false;
    });
    try {
      final items = _mine
          ? await _repo.myApplications()
          : await _repo.list(query: _search.text);
      if (!mounted || seq != _seq) return;
      setState(() => _items = items);
    } on Object catch (e) {
      debugPrint('jobs failed to load: $e');
      if (!mounted || seq != _seq) return;
      setState(() => _failed = true);
    }
  }

  void _onSearch(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _load);
  }

  void _switch(bool mine) {
    if (mine == _mine) return;
    setState(() => _mine = mine);
    _load();
  }

  Future<void> _open(JobPosting job) async {
    await context.push('/jobs/${job.id}');
    if (mounted) _load(); // the learner may have applied
  }

  String get _emptyText =>
      _mine ? 'ยังไม่ได้สมัครงาน' : 'ยังไม่มีตำแหน่งงานที่ตรงกับการค้นหา';

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return SubPageScaffold(
      title: 'Jobs',
      activeRoute: '/jobs',
      fallbackRoute: CurrentUser.homeRouteFor(CurrentUser.role),
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('ตำแหน่งงาน')),
            ButtonSegment(value: true, label: Text('ใบสมัครของฉัน')),
          ],
          showSelectedIcon: false,
          selected: {_mine},
          onSelectionChanged: (v) => _switch(v.first),
        ),
        if (!_mine) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _search,
            onChanged: _onSearch,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'ค้นหาตำแหน่ง บริษัท หรือทักษะ',
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (_failed)
          AppStateView.error(message: 'โหลดตำแหน่งงานไม่สำเร็จ', onRetry: _load)
        else if (items == null)
          const AppStateView.loading()
        else if (items.isEmpty)
          AppStateView.empty(message: _emptyText)
        else
          for (final j in items) ...[
            JobCard(job: j, onTap: () => _open(j)),
            const SizedBox(height: 8),
          ],
      ],
    );
  }
}
