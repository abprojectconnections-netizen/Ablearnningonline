import 'dart:typed_data';

import 'package:ab_learning_app/core/di/app_dependencies.dart';
import 'package:ab_learning_app/core/network/rest_client.dart';
import 'package:ab_learning_app/core/network/token_store.dart';
import 'package:ab_learning_app/features/admin/settings/admin_settings_repository.dart';
import 'package:ab_learning_app/features/admin/settings/admin_settings_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_helpers.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.status);

  int status;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final String body;
    if (status != 200) {
      body = '{"code":"VALIDATION","message":"max_upload_mb: bad"}';
    } else if (options.path == '/admin/audit-logs') {
      body = '{"items":[{"id":9,"actor":"admin@x","action":"user.suspend",'
          '"target_type":"user","target_id":4,'
          '"created_at":"2026-11-30T05:00:00Z"}],"next_before":9}';
    } else {
      body = '{"items":[{"key":"maintenance_mode","label":"m",'
          '"value":true,"is_default":false,"updated_by":"admin@x"}]}';
    }
    return ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FakeSettings implements AdminSettingsRepository {
  _FakeSettings({this.refuse = false});

  bool refuse;
  final List<Map<String, Object?>> updates = [];
  final List<String> auditCalls = [];
  List<SystemSetting> items = const [
    SystemSetting(
      key: 'maintenance_mode',
      label: 'โหมดปิดปรับปรุง',
      value: false,
    ),
    SystemSetting(key: 'max_upload_mb', label: 'ขนาดไฟล์สูงสุด', value: 200),
  ];

  @override
  bool get bundledOnly => false;

  @override
  Future<List<SystemSetting>> settings() async => items;

  @override
  Future<List<SystemSetting>> update(Map<String, Object?> changes) async {
    updates.add(changes);
    if (refuse) throw const AdminSettingsException(400, 'bad value');
    return items = [for (final s in items) _apply(s, changes)];
  }

  SystemSetting _apply(SystemSetting s, Map<String, Object?> changes) {
    if (!changes.containsKey(s.key)) return s;
    return SystemSetting(
      key: s.key,
      label: s.label,
      value: changes[s.key],
      isDefault: false,
      updatedBy: 'admin@ablearning.co',
    );
  }

  @override
  Future<AuditPage> audit({String action = '', int? before}) async {
    auditCalls.add('$action:$before');
    if (before == null) {
      return const AuditPage(
        items: [AuditEntry(id: 2, actor: 'a', action: 'settings.update')],
        nextBefore: 2,
      );
    }
    return const AuditPage(
      items: [AuditEntry(id: 1, actor: 'a', action: 'user.suspend')],
    );
  }
}

Future<void> _pump(WidgetTester t, Widget screen, _FakeSettings repo) async {
  useViewport(t, mobileSize);
  AppDependencies.adminSettingsRepository = repo;
  await t.pumpWidget(MaterialApp(home: screen));
  await t.pumpAndSettle();
}

void main() {
  tearDown(AppDependencies.reset);

  test('ApiAdminSettingsRepository maps settings, audit and errors', () async {
    final adapter = _FakeAdapter(200);
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = adapter;
    final repo = ApiAdminSettingsRepository(
      RestClient(tokenStore: MemoryTokenStore(), dio: dio),
    );

    final items = await repo.update({'maintenance_mode': true});
    expect(items.single.value, isTrue);
    expect(adapter.requests.last.method, 'PUT');
    expect(adapter.requests.last.data, {'maintenance_mode': true});

    final page = await repo.audit(action: 'user.', before: 20);
    expect(page.items.single.target, 'user #4');
    expect(page.nextBefore, 9);
    expect(adapter.requests.last.queryParameters['before'], 20);

    adapter.status = 400;
    Object? error;
    try {
      await repo.update({'max_upload_mb': -1});
    } on AdminSettingsException catch (e) {
      error = e;
    }
    expect((error as AdminSettingsException?)?.message, 'max_upload_mb: bad');
  });

  testWidgets('a switch saves immediately and shows who changed it', (t) async {
    final repo = _FakeSettings();
    await _pump(t, const AdminSettingsScreen(), repo);
    await t.tap(find.byKey(const ValueKey('setting-maintenance_mode')));
    await t.pumpAndSettle();
    expect(repo.updates.single, {'maintenance_mode': true});
    expect(find.text('แก้ไขโดย admin@ablearning.co'), findsOneWidget);
  });

  testWidgets('a number is edited in a dialog and sent as an int', (t) async {
    final repo = _FakeSettings();
    await _pump(t, const AdminSettingsScreen(), repo);
    await t.tap(find.byKey(const ValueKey('setting-max_upload_mb')));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '512');
    await t.tap(find.text('บันทึก'));
    await t.pumpAndSettle();
    expect(repo.updates.single, {'max_upload_mb': 512});
  });

  testWidgets('a refused value shows the reason', (t) async {
    final repo = _FakeSettings(refuse: true);
    await _pump(t, const AdminSettingsScreen(), repo);
    await t.tap(find.byKey(const ValueKey('setting-maintenance_mode')));
    await t.pumpAndSettle();
    expect(find.text('ค่าไม่ถูกต้อง: bad value'), findsOneWidget);
  });

  testWidgets('audit log filters and loads older pages', (t) async {
    final repo = _FakeSettings();
    await _pump(t, const AdminAuditLogScreen(), repo);
    expect(find.textContaining('settings.update'), findsOneWidget);

    await t.tap(find.text('โหลดเพิ่ม'));
    await t.pumpAndSettle();
    expect(repo.auditCalls.last, ':2');
    expect(find.textContaining('user.suspend'), findsOneWidget);
    expect(find.text('โหลดเพิ่ม'), findsNothing);

    await t.tap(find.text('ผู้ใช้'));
    await t.pumpAndSettle();
    expect(repo.auditCalls.last, 'user.:null');
  });
}
