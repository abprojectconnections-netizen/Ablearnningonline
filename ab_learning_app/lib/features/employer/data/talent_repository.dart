import 'package:dio/dio.dart';

import '../../../core/network/rest_client.dart';

/// A learner who opted in to talent search ("open to work").
class TalentCandidate {
  const TalentCandidate({
    required this.userId,
    required this.displayName,
    this.headline = '',
    this.summary = '',
    this.skills = const [],
    this.projectCount = 0,
    this.shortlisted = false,
  });

  factory TalentCandidate.fromJson(Map<String, dynamic> json) {
    return TalentCandidate(
      userId: (json['user_id'] as num?)?.toInt() ?? 0,
      displayName: json['display_name'] as String? ?? '',
      headline: json['headline'] as String? ?? '',
      summary: json['summary'] as String? ?? '',
      skills: [
        for (final s in (json['skills'] as List<dynamic>? ?? const []))
          if (s is String) s,
      ],
      projectCount: (json['project_count'] as num?)?.toInt() ?? 0,
      shortlisted: json['shortlisted'] as bool? ?? false,
    );
  }

  final int userId;
  final String displayName;
  final String headline;
  final String summary;
  final List<String> skills;
  final int projectCount;
  final bool shortlisted;

  TalentCandidate withShortlisted(bool value) {
    return TalentCandidate(
      userId: userId,
      displayName: displayName,
      headline: headline,
      summary: summary,
      skills: skills,
      projectCount: projectCount,
      shortlisted: value,
    );
  }
}

class TalentPage {
  const TalentPage({this.items = const [], this.nextOffset});

  final List<TalentCandidate> items;
  final int? nextOffset;
}

/// A refused or failed request; [status] is the HTTP status (0 = offline).
class TalentException implements Exception {
  const TalentException(this.status);

  final int status;
}

abstract class TalentRepository {
  bool get bundledOnly;

  Future<TalentPage> search({
    String query = '',
    String skill = '',
    bool shortlistedOnly = false,
    int offset = 0,
  });

  Future<void> setShortlisted(int userId, bool on);
}

class ApiTalentRepository implements TalentRepository {
  ApiTalentRepository(this._client);

  final RestClient _client;

  @override
  bool get bundledOnly => false;

  @override
  Future<TalentPage> search({
    String query = '',
    String skill = '',
    bool shortlistedOnly = false,
    int offset = 0,
  }) async {
    try {
      final res = await _client.dio.get<Map<String, dynamic>>(
        '/employer/talent',
        queryParameters: {
          if (query.isNotEmpty) 'q': query,
          if (skill.isNotEmpty) 'skill': skill,
          if (shortlistedOnly) 'shortlisted': 'true',
          if (offset > 0) 'offset': offset,
        },
      );
      final data = res.data ?? const {};
      return TalentPage(
        items: [
          for (final raw in (data['items'] as List<dynamic>? ?? const []))
            if (raw is Map<String, dynamic>) TalentCandidate.fromJson(raw),
        ],
        nextOffset: (data['next_offset'] as num?)?.toInt(),
      );
    } on DioException catch (e) {
      throw TalentException(e.response?.statusCode ?? 0);
    }
  }

  @override
  Future<void> setShortlisted(int userId, bool on) async {
    final path = '/employer/talent/$userId/shortlist';
    try {
      if (on) {
        await _client.dio.put<Map<String, dynamic>>(path);
      } else {
        await _client.dio.delete<Map<String, dynamic>>(path);
      }
    } on DioException catch (e) {
      throw TalentException(e.response?.statusCode ?? 0);
    }
  }
}

/// Offline stand-in (`USE_MOCK_AUTH`, tests): nobody has opted in.
class OfflineTalentRepository implements TalentRepository {
  const OfflineTalentRepository();

  @override
  bool get bundledOnly => true;

  @override
  Future<TalentPage> search({
    String query = '',
    String skill = '',
    bool shortlistedOnly = false,
    int offset = 0,
  }) async =>
      const TalentPage();

  @override
  Future<void> setShortlisted(int userId, bool on) async {
    throw const TalentException(0);
  }
}
