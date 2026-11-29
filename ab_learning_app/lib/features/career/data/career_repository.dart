import '../../../core/network/rest_client.dart';

class CareerSkill {
  const CareerSkill({
    required this.name,
    this.level = 'intermediate',
    this.have = false,
  });

  factory CareerSkill.fromJson(Map<String, dynamic> json) => CareerSkill(
        name: json['name'] as String? ?? '',
        level: json['required_level'] as String? ?? 'intermediate',
        have: json['have'] as bool? ?? false,
      );

  final String name;
  final String level;
  final bool have;

  String get levelLabel {
    switch (level) {
      case 'beginner':
        return 'พื้นฐาน';
      case 'advanced':
        return 'ขั้นสูง';
      default:
        return 'ระดับกลาง';
    }
  }
}

class CareerCourse {
  const CareerCourse({
    required this.id,
    required this.title,
    required this.skill,
  });

  factory CareerCourse.fromJson(Map<String, dynamic> json) => CareerCourse(
        id: (json['id'] as num?)?.toInt() ?? 0,
        title: json['title'] as String? ?? '',
        skill: json['skill'] as String? ?? '',
      );

  final int id;
  final String title;
  final String skill;
}

class CareerPath {
  const CareerPath({
    required this.id,
    required this.title,
    this.description = '',
    this.skillCount = 0,
    this.haveCount = 0,
    this.progressPct = 0,
    this.skills = const [],
    this.courses = const [],
  });

  factory CareerPath.fromJson(Map<String, dynamic> json) {
    final skills = json['skills'] as List<dynamic>? ?? const [];
    final courses = json['recommended_courses'] as List<dynamic>? ?? const [];
    return CareerPath(
      id: (json['id'] as num?)?.toInt() ?? 0,
      title: json['title'] as String? ?? '',
      description: json['description'] as String? ?? '',
      skillCount: (json['skill_count'] as num?)?.toInt() ?? 0,
      haveCount: (json['have_count'] as num?)?.toInt() ?? 0,
      progressPct: (json['progress_pct'] as num?)?.toInt() ?? 0,
      skills: [
        for (final raw in skills)
          if (raw is Map<String, dynamic>) CareerSkill.fromJson(raw),
      ],
      courses: [
        for (final raw in courses)
          if (raw is Map<String, dynamic>) CareerCourse.fromJson(raw),
      ],
    );
  }

  final int id;
  final String title;
  final String description;
  final int skillCount;
  final int haveCount;
  final int progressPct;
  final List<CareerSkill> skills;
  final List<CareerCourse> courses;
}

abstract class CareerRepository {
  bool get bundledOnly;

  /// Both throw when the server cannot be reached so screens can retry.
  Future<List<CareerPath>> paths();
  Future<CareerPath> path(int id);
}

class ApiCareerRepository implements CareerRepository {
  ApiCareerRepository(this._client);

  final RestClient _client;

  @override
  bool get bundledOnly => false;

  @override
  Future<List<CareerPath>> paths() async {
    final res = await _client.dio.get<Map<String, dynamic>>('/career-paths');
    return [
      for (final raw in (res.data?['items'] as List<dynamic>? ?? const []))
        if (raw is Map<String, dynamic>) CareerPath.fromJson(raw),
    ];
  }

  @override
  Future<CareerPath> path(int id) async {
    final res =
        await _client.dio.get<Map<String, dynamic>>('/career-paths/$id');
    return CareerPath.fromJson(res.data ?? const {});
  }
}

/// Offline stand-in (`USE_MOCK_AUTH`, tests): one demo path.
class OfflineCareerRepository implements CareerRepository {
  const OfflineCareerRepository();

  static const demo = CareerPath(
    id: 1,
    title: 'Backend Developer',
    description: 'สร้าง API และระบบหลังบ้านด้วย Go และฐานข้อมูล',
    skillCount: 3,
    haveCount: 1,
    progressPct: 33,
    skills: [
      CareerSkill(name: 'Go', have: true),
      CareerSkill(name: 'MySQL'),
      CareerSkill(name: 'Docker', level: 'beginner'),
    ],
  );

  @override
  bool get bundledOnly => true;

  @override
  Future<List<CareerPath>> paths() async => const [demo];

  @override
  Future<CareerPath> path(int id) async => demo;
}
