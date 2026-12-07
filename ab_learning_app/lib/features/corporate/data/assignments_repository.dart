import 'package:dio/dio.dart';

import '../../../core/network/rest_client.dart';

double _num(Object? v) => v is num ? v.toDouble() : 0;

/// One employee's progress on a learning path.
class PathAssignment {
  const PathAssignment({
    required this.orgUserId,
    required this.name,
    this.department = '',
    this.progress = 0,
    this.completed = 0,
    this.total = 0,
  });

  factory PathAssignment.fromJson(Map<String, dynamic> json) {
    return PathAssignment(
      orgUserId: _num(json['organization_user_id']).toInt(),
      name: json['name'] as String? ?? '',
      department: json['department'] as String? ?? '',
      progress: _num(json['progress_pct']),
      completed: _num(json['courses_completed']).toInt(),
      total: _num(json['courses_total']).toInt(),
    );
  }

  final int orgUserId;
  final String name;
  final String department;
  final double progress;
  final int completed;
  final int total;
}

class AssignOutcome {
  const AssignOutcome({
    this.assigned = 0,
    this.alreadyAssigned = 0,
    this.charged = 0,
    this.budgetLeft = 0,
  });

  final int assigned;
  final int alreadyAssigned;
  final double charged;
  final double budgetLeft;
}

/// A learning path the signed-in learner's organization assigned to them.
class MyLearningPath {
  const MyLearningPath({
    required this.id,
    required this.name,
    this.organization = '',
    this.deadline,
    this.progress = 0,
    this.courses = const [],
  });

  factory MyLearningPath.fromJson(Map<String, dynamic> json) {
    return MyLearningPath(
      id: _num(json['id']).toInt(),
      name: json['name'] as String? ?? '',
      organization: json['organization'] as String? ?? '',
      deadline: json['deadline'] as String?,
      progress: _num(json['progress_pct']),
      courses: [
        for (final c in (json['courses'] as List<dynamic>? ?? const []))
          if (c is Map<String, dynamic>)
            (id: _num(c['id']).toInt(), title: c['title'] as String? ?? ''),
      ],
    );
  }

  final int id;
  final String name;
  final String organization;
  final String? deadline;
  final double progress;
  final List<({int id, String title})> courses;
}

/// [message] is the server's explanation, e.g. how much budget is missing.
class AssignmentsException implements Exception {
  const AssignmentsException(this.status, [this.message = '']);

  final int status;
  final String message;
}

abstract class AssignmentsRepository {
  bool get bundledOnly;

  Future<List<PathAssignment>> assignments(int pathId);
  Future<AssignOutcome> assign(int pathId, List<int> orgUserIds);
  Future<void> unassign(int pathId, int orgUserId);
  Future<List<MyLearningPath>> myPaths();
}

class ApiAssignmentsRepository implements AssignmentsRepository {
  ApiAssignmentsRepository(this._client);

  final RestClient _client;

  @override
  bool get bundledOnly => false;

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on DioException catch (e) {
      final data = e.response?.data;
      final message = data is Map ? '${data['error'] ?? ''}' : '';
      throw AssignmentsException(e.response?.statusCode ?? 0, message);
    }
  }

  String _path(int pathId) => '/corporate/learning-paths/$pathId/assignments';

  @override
  Future<List<PathAssignment>> assignments(int pathId) {
    return _guard(() async {
      final res = await _client.dio.get<List<dynamic>>(_path(pathId));
      return [
        for (final raw in res.data ?? const [])
          if (raw is Map<String, dynamic>) PathAssignment.fromJson(raw),
      ];
    });
  }

  @override
  Future<AssignOutcome> assign(int pathId, List<int> orgUserIds) {
    return _guard(() async {
      final res = await _client.dio.post<Map<String, dynamic>>(
        _path(pathId),
        data: {'organization_user_ids': orgUserIds},
      );
      final d = res.data ?? const {};
      return AssignOutcome(
        assigned: _num(d['assigned']).toInt(),
        alreadyAssigned: _num(d['already_assigned']).toInt(),
        charged: _num(d['charged']),
        budgetLeft: _num(d['budget_left']),
      );
    });
  }

  @override
  Future<void> unassign(int pathId, int orgUserId) {
    return _guard(
      () => _client.dio.delete<void>('${_path(pathId)}/$orgUserId'),
    );
  }

  @override
  Future<List<MyLearningPath>> myPaths() {
    return _guard(() async {
      final res = await _client.dio.get<List<dynamic>>('/me/learning-paths');
      return [
        for (final raw in res.data ?? const [])
          if (raw is Map<String, dynamic>) MyLearningPath.fromJson(raw),
      ];
    });
  }
}

/// Offline stand-in (`USE_MOCK_AUTH`, tests): nothing assigned, read-only.
class OfflineAssignmentsRepository implements AssignmentsRepository {
  const OfflineAssignmentsRepository();

  @override
  bool get bundledOnly => true;

  @override
  Future<List<PathAssignment>> assignments(int pathId) async => const [];

  @override
  Future<AssignOutcome> assign(int pathId, List<int> orgUserIds) async {
    throw const AssignmentsException(0);
  }

  @override
  Future<void> unassign(int pathId, int orgUserId) async {
    throw const AssignmentsException(0);
  }

  @override
  Future<List<MyLearningPath>> myPaths() async => const [];
}
