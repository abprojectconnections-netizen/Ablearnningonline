import 'package:dio/dio.dart';

import '../../../core/format/baht.dart';
import '../../../core/network/rest_client.dart';

class JobPosting {
  const JobPosting({
    required this.id,
    required this.title,
    required this.company,
    this.description = '',
    this.requirements = '',
    this.skills = const [],
    this.location = '',
    this.remote = false,
    this.salaryMin,
    this.salaryMax,
    this.employmentType = 'full_time',
    this.status = 'open',
    this.applied = false,
    this.applicationStatus = '',
    this.matchScore,
  });

  factory JobPosting.fromJson(Map<String, dynamic> json) => JobPosting(
        id: (json['id'] as num?)?.toInt() ?? 0,
        title: json['title'] as String? ?? '',
        company: json['company'] as String? ?? '',
        description: json['description'] as String? ?? '',
        requirements: json['requirements'] as String? ?? '',
        skills: [
          for (final s in (json['skill_tags'] as List<dynamic>? ?? const []))
            '$s',
        ],
        location: json['location'] as String? ?? '',
        remote: json['is_remote'] as bool? ?? false,
        salaryMin: (json['salary_min'] as num?)?.toDouble(),
        salaryMax: (json['salary_max'] as num?)?.toDouble(),
        employmentType: json['employment_type'] as String? ?? 'full_time',
        status: json['status'] as String? ?? 'open',
        applied: json['applied'] as bool? ?? false,
        applicationStatus: json['application_status'] as String? ?? '',
        matchScore: (json['match_score'] as num?)?.toDouble(),
      );

  final int id;
  final String title;
  final String company;
  final String description;
  final String requirements;
  final List<String> skills;
  final String location;
  final bool remote;
  final double? salaryMin;
  final double? salaryMax;
  final String employmentType;
  final String status;
  final bool applied;
  final String applicationStatus;
  final double? matchScore;

  String get typeLabel {
    switch (employmentType) {
      case 'part_time':
        return 'พาร์ทไทม์';
      case 'contract':
        return 'สัญญาจ้าง';
      case 'internship':
        return 'ฝึกงาน';
      default:
        return 'งานประจำ';
    }
  }

  String get placeLabel {
    if (remote && location.isNotEmpty) return '$location · Remote ได้';
    if (remote) return 'Remote';
    return location.isEmpty ? 'ไม่ระบุสถานที่' : location;
  }

  /// "฿30,000 – ฿50,000", "฿30,000+" or "" when not given.
  String get salaryLabel {
    final lo = salaryMin;
    final hi = salaryMax;
    if (lo != null && hi != null) {
      return '${formatBahtExact(lo)} – ${formatBahtExact(hi)}';
    }
    if (lo != null) return '${formatBahtExact(lo)}+';
    if (hi != null) return 'ไม่เกิน ${formatBahtExact(hi)}';
    return '';
  }

  String get applicationLabel {
    switch (applicationStatus) {
      case 'reviewed':
        return 'ผู้ว่าจ้างดูแล้ว';
      case 'shortlisted':
        return 'ผ่านการคัดเลือกเบื้องต้น';
      case 'rejected':
        return 'ไม่ผ่านการคัดเลือก';
      case 'hired':
        return 'ได้รับการจ้างงาน';
      default:
        return 'ส่งใบสมัครแล้ว';
    }
  }
}

/// A refused or failed request; [status] is the HTTP status (0 = offline).
class JobsException implements Exception {
  const JobsException(this.status);

  final int status;
}

abstract class JobsRepository {
  bool get bundledOnly;

  Future<List<JobPosting>> list({String query = ''});
  Future<JobPosting> detail(int id);
  Future<JobPosting> apply(int id);
  Future<List<JobPosting>> myApplications();
}

List<JobPosting> _items(Map<String, dynamic>? json) => [
      for (final raw in (json?['items'] as List<dynamic>? ?? const []))
        if (raw is Map<String, dynamic>) JobPosting.fromJson(raw),
    ];

class ApiJobsRepository implements JobsRepository {
  ApiJobsRepository(this._client);

  final RestClient _client;

  @override
  bool get bundledOnly => false;

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on DioException catch (e) {
      throw JobsException(e.response?.statusCode ?? 0);
    }
  }

  @override
  Future<List<JobPosting>> list({String query = ''}) {
    return _guard(() async {
      final q = query.trim();
      final res = await _client.dio.get<Map<String, dynamic>>(
        '/jobs',
        queryParameters: {if (q.isNotEmpty) 'q': q},
      );
      return _items(res.data);
    });
  }

  @override
  Future<JobPosting> detail(int id) {
    return _guard(() async {
      final res = await _client.dio.get<Map<String, dynamic>>('/jobs/$id');
      return JobPosting.fromJson(res.data ?? const {});
    });
  }

  @override
  Future<JobPosting> apply(int id) {
    return _guard(() async {
      final res =
          await _client.dio.post<Map<String, dynamic>>('/jobs/$id/apply');
      return JobPosting.fromJson(res.data ?? const {});
    });
  }

  @override
  Future<List<JobPosting>> myApplications() {
    return _guard(() async {
      final res =
          await _client.dio.get<Map<String, dynamic>>('/me/applications');
      return _items(res.data);
    });
  }
}

/// Offline stand-in (`USE_MOCK_AUTH`, tests): one read-only demo job.
class OfflineJobsRepository implements JobsRepository {
  const OfflineJobsRepository();

  static const demo = JobPosting(
    id: 1,
    title: 'Junior Go Developer',
    company: 'AB LEARNING Partner',
    skills: ['Go', 'MySQL'],
    location: 'กรุงเทพฯ',
    remote: true,
  );

  @override
  bool get bundledOnly => true;

  @override
  Future<List<JobPosting>> list({String query = ''}) async => const [demo];

  @override
  Future<JobPosting> detail(int id) async => demo;

  @override
  Future<JobPosting> apply(int id) async {
    throw const JobsException(0);
  }

  @override
  Future<List<JobPosting>> myApplications() async => const [];
}
