import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/app_dependencies.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/typography.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/sub_page_scaffold.dart';
import '../../../data/mock/current_user.dart';
import '../data/career_repository.dart';
import '../../../core/widgets/app_state_view.dart';

class _Progress extends StatelessWidget {
  const _Progress(this.path);

  final CareerPath path;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: path.progressPct / 100,
            minHeight: 6,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'มีแล้ว ${path.haveCount}/${path.skillCount} ทักษะ · '
          '${path.progressPct}%',
          style: AppTypography.base(11, color: AppColors.textSecondary),
        ),
      ],
    );
  }
}

/// Career paths with the learner's progress on each.
class CareerScreen extends StatefulWidget {
  const CareerScreen({super.key});

  @override
  State<CareerScreen> createState() => _CareerScreenState();
}

class _CareerScreenState extends State<CareerScreen> {
  List<CareerPath>? _paths;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _paths = null;
      _failed = false;
    });
    try {
      final paths = await AppDependencies.careerRepository.paths();
      if (mounted) setState(() => _paths = paths);
    } on Object catch (e) {
      debugPrint('career paths failed to load: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final paths = _paths;
    return SubPageScaffold(
      title: 'Career',
      activeRoute: '/career',
      fallbackRoute: CurrentUser.homeRouteFor(CurrentUser.role),
      children: [
        Text(
          'ทักษะนับจากแท็กใน Portfolio และแบบทดสอบที่ได้ 60% ขึ้นไป',
          style: AppTypography.base(12, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 12),
        if (_failed)
          AppStateView.error(
              message: 'โหลดเส้นทางอาชีพไม่สำเร็จ', onRetry: _load)
        else if (paths == null)
          const AppStateView.loading()
        else if (paths.isEmpty)
          const AppStateView.empty(message: 'ยังไม่มีเส้นทางอาชีพ')
        else
          for (final p in paths) ...[
            AppCard(
              onTap: () => context.push('/career/${p.id}'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.title,
                    style: AppTypography.base(14, weight: FontWeight.w700),
                  ),
                  if (p.description.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      p.description,
                      style: AppTypography.base(
                        12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  _Progress(p),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
      ],
    );
  }
}

/// One path: each skill with have / missing, and courses for the gaps.
class CareerPathScreen extends StatefulWidget {
  const CareerPathScreen({required this.pathId, super.key});

  final String pathId;

  @override
  State<CareerPathScreen> createState() => _CareerPathScreenState();
}

class _CareerPathScreenState extends State<CareerPathScreen> {
  CareerPath? _path;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final id = int.tryParse(widget.pathId) ?? 0;
      final path = await AppDependencies.careerRepository.path(id);
      if (mounted) setState(() => _path = path);
    } on Object catch (e) {
      debugPrint('career path failed to load: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  Widget _body(CareerPath p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (p.description.isNotEmpty)
          Text(p.description, style: AppTypography.base(13, height: 1.5)),
        const SizedBox(height: 12),
        _Progress(p),
        const SectionLabel('ทักษะที่ต้องมี'),
        AppCard.list(
          child: Column(
            children: [
              for (final s in p.skills)
                ListTile(
                  leading: Icon(
                    s.have ? Icons.check_circle : Icons.radio_button_unchecked,
                    color: s.have ? AppColors.primary : AppColors.textSecondary,
                  ),
                  title: Text(s.name),
                  subtitle:
                      Text(s.have ? 'มีแล้ว' : 'ยังขาด · ${s.levelLabel}'),
                ),
            ],
          ),
        ),
        if (p.courses.isNotEmpty) ...[
          const SectionLabel('คอร์สแนะนำสำหรับทักษะที่ยังขาด'),
          AppCard.list(
            child: Column(
              children: [
                for (final c in p.courses)
                  ListTile(
                    leading: const Icon(Icons.play_circle_outline),
                    title: Text(c.title),
                    subtitle: Text(c.skill),
                    trailing: const Icon(Icons.chevron_right, size: 18),
                    onTap: () => context.push('/course/${c.id}'),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _path;
    return SubPageScaffold(
      title: p?.title ?? 'Career',
      activeRoute: '/career',
      fallbackRoute: '/career',
      children: [
        if (p != null)
          _body(p)
        else if (_failed)
          AppStateView.error(
              message: 'โหลดเส้นทางอาชีพไม่สำเร็จ', onRetry: _load)
        else
          const AppStateView.loading(),
      ],
    );
  }
}
