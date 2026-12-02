import 'package:dio/dio.dart';

import '../../../core/network/rest_client.dart';
import '../../profile/presentation/profile_sample_data.dart';

class PortfolioProject {
  const PortfolioProject({
    required this.id,
    required this.title,
    this.description = '',
    this.tags = const [],
    this.url = '',
  });

  factory PortfolioProject.fromJson(Map<String, dynamic> json) =>
      PortfolioProject(
        id: (json['id'] as num?)?.toInt() ?? 0,
        title: json['title'] as String? ?? '',
        description: json['description'] as String? ?? '',
        tags: [
          for (final t in (json['skill_tags'] as List<dynamic>? ?? const []))
            '$t',
        ],
        url: json['project_url'] as String? ?? '',
      );

  final int id;
  final String title;
  final String description;
  final List<String> tags;
  final String url;

  Map<String, dynamic> toJson() => {
        'title': title,
        'description': description,
        'skill_tags': tags,
        'project_url': url,
      };
}

class PortfolioData {
  const PortfolioData({
    this.headline = '',
    this.summary = '',
    this.openToWork = false,
    this.projects = const [],
  });

  factory PortfolioData.fromJson(Map<String, dynamic> json) => PortfolioData(
        headline: json['headline'] as String? ?? '',
        summary: json['summary'] as String? ?? '',
        openToWork: json['open_to_work'] as bool? ?? false,
        projects: [
          for (final raw in (json['projects'] as List<dynamic>? ?? const []))
            if (raw is Map<String, dynamic>) PortfolioProject.fromJson(raw),
        ],
      );

  final String headline;
  final String summary;

  /// Employers may find this portfolio in talent search (opt-in).
  final bool openToWork;
  final List<PortfolioProject> projects;
}

/// A refused or failed request; [status] is the HTTP status (0 = offline).
class PortfolioException implements Exception {
  const PortfolioException(this.status);

  final int status;
}

abstract class PortfolioRepository {
  bool get bundledOnly;

  Future<PortfolioData> load();
  Future<PortfolioData> saveProfile(String headline, String summary);

  /// Turns talent-search visibility on or off, keeping [current]'s text.
  Future<PortfolioData> setOpenToWork(PortfolioData current, bool on);

  /// Adds [project] when its id is 0, otherwise updates it.
  Future<PortfolioData> saveProject(PortfolioProject project);
  Future<PortfolioData> deleteProject(int id);
}

class ApiPortfolioRepository implements PortfolioRepository {
  ApiPortfolioRepository(this._client);

  final RestClient _client;

  static const _base = '/me/portfolio';

  @override
  bool get bundledOnly => false;

  Future<PortfolioData> _call(
    Future<Response<Map<String, dynamic>>> Function() request,
  ) async {
    try {
      final res = await request();
      return PortfolioData.fromJson(res.data ?? const {});
    } on DioException catch (e) {
      throw PortfolioException(e.response?.statusCode ?? 0);
    }
  }

  @override
  Future<PortfolioData> load() {
    return _call(() => _client.dio.get<Map<String, dynamic>>(_base));
  }

  @override
  Future<PortfolioData> saveProfile(String headline, String summary) {
    return _call(
      () => _client.dio.put<Map<String, dynamic>>(
        _base,
        data: {'headline': headline, 'summary': summary},
      ),
    );
  }

  @override
  Future<PortfolioData> setOpenToWork(PortfolioData current, bool on) {
    return _call(
      () => _client.dio.put<Map<String, dynamic>>(
        _base,
        data: {
          'headline': current.headline,
          'summary': current.summary,
          'open_to_work': on,
        },
      ),
    );
  }

  @override
  Future<PortfolioData> saveProject(PortfolioProject project) {
    final dio = _client.dio;
    if (project.id == 0) {
      return _call(
        () => dio.post<Map<String, dynamic>>(
          '$_base/projects',
          data: project.toJson(),
        ),
      );
    }
    return _call(
      () => dio.put<Map<String, dynamic>>(
        '$_base/projects/${project.id}',
        data: project.toJson(),
      ),
    );
  }

  @override
  Future<PortfolioData> deleteProject(int id) {
    return _call(
      () => _client.dio.delete<Map<String, dynamic>>('$_base/projects/$id'),
    );
  }
}

/// Offline stand-in (`USE_MOCK_AUTH`, tests): the mockup's read-only list.
class OfflinePortfolioRepository implements PortfolioRepository {
  const OfflinePortfolioRepository();

  @override
  bool get bundledOnly => true;

  @override
  Future<PortfolioData> load() async => PortfolioData(
        projects: [
          for (var i = 0; i < ProfileSampleData.portfolio.length; i++)
            PortfolioProject(
              id: i + 1,
              title: ProfileSampleData.portfolio[i].title,
              description: ProfileSampleData.portfolio[i].summary,
              tags: ProfileSampleData.portfolio[i].tags,
            ),
        ],
      );

  @override
  Future<PortfolioData> saveProfile(String headline, String summary) async {
    throw const PortfolioException(0);
  }

  @override
  Future<PortfolioData> setOpenToWork(PortfolioData current, bool on) async {
    throw const PortfolioException(0);
  }

  @override
  Future<PortfolioData> saveProject(PortfolioProject project) async {
    throw const PortfolioException(0);
  }

  @override
  Future<PortfolioData> deleteProject(int id) async {
    throw const PortfolioException(0);
  }
}
