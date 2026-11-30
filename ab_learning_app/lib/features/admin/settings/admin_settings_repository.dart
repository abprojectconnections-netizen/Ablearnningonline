import 'package:dio/dio.dart';

import '../../../core/network/rest_client.dart';
import '../../wallet/data/wallet_repository.dart' show thaiDate;

class SystemSetting {
  const SystemSetting({
    required this.key,
    required this.label,
    required this.value,
    this.isDefault = true,
    this.updatedBy = '',
  });

  factory SystemSetting.fromJson(Map<String, dynamic> json) => SystemSetting(
        key: json['key'] as String? ?? '',
        label: json['label'] as String? ?? '',
        value: json['value'],
        isDefault: json['is_default'] as bool? ?? true,
        updatedBy: json['updated_by'] as String? ?? '',
      );

  final String key;
  final String label;

  /// A String, bool or num, as the server stores it.
  final Object? value;
  final bool isDefault;
  final String updatedBy;
}

class AuditEntry {
  const AuditEntry({
    required this.id,
    required this.actor,
    required this.action,
    this.targetType = '',
    this.targetId,
    this.metadata = const {},
    this.createdAt,
  });

  factory AuditEntry.fromJson(Map<String, dynamic> json) => AuditEntry(
        id: (json['id'] as num?)?.toInt() ?? 0,
        actor: json['actor'] as String? ?? '',
        action: json['action'] as String? ?? '',
        targetType: json['target_type'] as String? ?? '',
        targetId: (json['target_id'] as num?)?.toInt(),
        metadata: json['metadata'] as Map<String, dynamic>? ?? const {},
        createdAt: DateTime.tryParse(json['created_at'] as String? ?? ''),
      );

  final int id;
  final String actor;
  final String action;
  final String targetType;
  final int? targetId;
  final Map<String, dynamic> metadata;
  final DateTime? createdAt;

  String get when {
    final at = createdAt?.toLocal();
    if (at == null) return '';
    final hh = at.hour.toString().padLeft(2, '0');
    final mm = at.minute.toString().padLeft(2, '0');
    return '${thaiDate(at)} $hh:$mm';
  }

  String get target => targetId == null ? targetType : '$targetType #$targetId';
}

class AuditPage {
  const AuditPage({required this.items, this.nextBefore});

  final List<AuditEntry> items;

  /// Pass back as `before` for the next (older) page; null on the last one.
  final int? nextBefore;
}

/// A refused or failed request; [status] is the HTTP status (0 = offline),
/// [message] the server's explanation when it sent one.
class AdminSettingsException implements Exception {
  const AdminSettingsException(this.status, [this.message = '']);

  final int status;
  final String message;
}

abstract class AdminSettingsRepository {
  bool get bundledOnly;

  Future<List<SystemSetting>> settings();
  Future<List<SystemSetting>> update(Map<String, Object?> changes);
  Future<AuditPage> audit({String action = '', int? before});
}

List<SystemSetting> _settings(Map<String, dynamic>? json) => [
      for (final raw in (json?['items'] as List<dynamic>? ?? const []))
        if (raw is Map<String, dynamic>) SystemSetting.fromJson(raw),
    ];

class ApiAdminSettingsRepository implements AdminSettingsRepository {
  ApiAdminSettingsRepository(this._client);

  final RestClient _client;

  @override
  bool get bundledOnly => false;

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on DioException catch (e) {
      final data = e.response?.data;
      final message = data is Map ? '${data['message'] ?? ''}' : '';
      throw AdminSettingsException(e.response?.statusCode ?? 0, message);
    }
  }

  @override
  Future<List<SystemSetting>> settings() {
    return _guard(() async {
      final res =
          await _client.dio.get<Map<String, dynamic>>('/admin/settings');
      return _settings(res.data);
    });
  }

  @override
  Future<List<SystemSetting>> update(Map<String, Object?> changes) {
    return _guard(() async {
      final res = await _client.dio.put<Map<String, dynamic>>(
        '/admin/settings',
        data: changes,
      );
      return _settings(res.data);
    });
  }

  @override
  Future<AuditPage> audit({String action = '', int? before}) {
    return _guard(() async {
      final res = await _client.dio.get<Map<String, dynamic>>(
        '/admin/audit-logs',
        queryParameters: {
          'limit': 50,
          if (action.isNotEmpty) 'action': action,
          if (before != null) 'before': before,
        },
      );
      final data = res.data ?? const {};
      return AuditPage(
        items: [
          for (final raw in (data['items'] as List<dynamic>? ?? const []))
            if (raw is Map<String, dynamic>) AuditEntry.fromJson(raw),
        ],
        nextBefore: (data['next_before'] as num?)?.toInt(),
      );
    });
  }
}

/// Offline stand-in (`USE_MOCK_AUTH`, tests): defaults, read-only.
class OfflineAdminSettingsRepository implements AdminSettingsRepository {
  const OfflineAdminSettingsRepository();

  @override
  bool get bundledOnly => true;

  @override
  Future<List<SystemSetting>> settings() async => const [
        SystemSetting(
          key: 'platform_name',
          label: 'ชื่อแพลตฟอร์ม',
          value: 'AB LEARNING',
        ),
        SystemSetting(
          key: 'maintenance_mode',
          label: 'โหมดปิดปรับปรุง',
          value: false,
        ),
        SystemSetting(
          key: 'allow_registration',
          label: 'เปิดรับสมัครสมาชิกใหม่',
          value: true,
        ),
      ];

  @override
  Future<List<SystemSetting>> update(Map<String, Object?> changes) async {
    throw const AdminSettingsException(0);
  }

  @override
  Future<AuditPage> audit({String action = '', int? before}) async {
    return const AuditPage(items: []);
  }
}
