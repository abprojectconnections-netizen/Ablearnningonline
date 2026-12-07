import 'dart:typed_data';

import 'package:ab_learning_app/core/di/app_dependencies.dart';
import 'package:ab_learning_app/core/di/providers.dart';
import 'package:ab_learning_app/core/network/mock_api_client.dart';
import 'package:ab_learning_app/core/network/rest_client.dart';
import 'package:ab_learning_app/core/network/token_store.dart';
import 'package:ab_learning_app/features/corporate/data/assignments_repository.dart';
import 'package:ab_learning_app/features/corporate/presentation/company_paths_section.dart';
import 'package:ab_learning_app/features/corporate/presentation/path_assignments_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_helpers.dart';

class _FakeAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  int status = 200;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    var body = '[]';
    if (status != 200) {
      body = '{"error":"training budget too low: needs 1400.00"}';
    } else if (options.method == 'POST') {
      body = '{"assigned":2,"already_assigned":0,"new_enrollments":1,'
          '"charged":700,"budget_left":300}';
    } else if (options.path == '/me/learning-paths') {
      body = '[{"id":4,"name":"Seats","organization":"Acme",'
          '"deadline":"2030-01-31","progress_pct":50,'
          '"courses":[{"id":9,"title":"Go"}]}]';
    } else {
      body = '[{"organization_user_id":11,"name":"Ann","department":"HR",'
          '"progress_pct":50,"courses_completed":0,"courses_total":1}]';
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

class _FakeAssignments implements AssignmentsRepository {
  final List<String> calls = [];
  final List<PathAssignment> items = [];
  int? refuseWith;

  @override
  bool get bundledOnly => false;

  @override
  Future<List<PathAssignment>> assignments(int pathId) async {
    calls.add('list:$pathId');
    return List.of(items);
  }

  @override
  Future<AssignOutcome> assign(int pathId, List<int> orgUserIds) async {
    calls.add('assign:$pathId:${orgUserIds.join(',')}');
    final status = refuseWith;
    if (status != null) {
      throw AssignmentsException(status, 'needs 1400.00, 1000.00 available');
    }
    for (final id in orgUserIds) {
      items.add(PathAssignment(orgUserId: id, name: 'Emp $id', total: 1));
    }
    return const AssignOutcome(assigned: 1, charged: 700, budgetLeft: 300);
  }

  @override
  Future<void> unassign(int pathId, int orgUserId) async {
    calls.add('unassign:$orgUserId');
    items.removeWhere((a) => a.orgUserId == orgUserId);
  }

  @override
  Future<List<MyLearningPath>> myPaths() async => const [];
}

class _FakeApi extends MockApiClient {
  @override
  Future<List<dynamic>> getCorporateEmployees({
    String? query,
    String? department,
    String? status,
  }) async =>
      <dynamic>[
        {'id': 11, 'name': 'Ann', 'department': 'HR'},
        {'id': 12, 'name': 'Ben', 'department': 'Sales'},
      ];
}

Future<void> _pump(WidgetTester t, AssignmentsRepository repo) async {
  useViewport(t, mobileSize);
  AppDependencies.assignmentsRepository = repo;
  await t.pumpWidget(
    ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(_FakeApi())],
      child: const MaterialApp(
        home: CorporatePathScreen(pathId: 4, title: 'Seats', canAssign: true),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  tearDown(AppDependencies.reset);

  test('ApiAssignmentsRepository maps responses and budget errors', () async {
    final adapter = _FakeAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = adapter;
    final repo = ApiAssignmentsRepository(
      RestClient(tokenStore: MemoryTokenStore(), dio: dio),
    );

    final list = await repo.assignments(4);
    expect(list.single.name, 'Ann');
    expect(list.single.progress, 50);
    expect(
      adapter.requests.last.path,
      '/corporate/learning-paths/4/assignments',
    );

    final r = await repo.assign(4, [11, 12]);
    expect(r.assigned, 2);
    expect(r.budgetLeft, 300);
    expect(adapter.requests.last.data, {
      'organization_user_ids': [11, 12],
    });

    final mine = await repo.myPaths();
    expect(mine.single.organization, 'Acme');
    expect(mine.single.courses.single.title, 'Go');

    await repo.unassign(4, 11);
    expect(adapter.requests.last.method, 'DELETE');

    adapter.status = 409;
    Object? error;
    try {
      await repo.assign(4, [13]);
    } on AssignmentsException catch (e) {
      error = e;
    }
    final e = error as AssignmentsException?;
    expect(e?.status, 409);
    expect(e?.message, contains('budget too low'));
  });

  testWidgets('admin picks employees and sees the cost', (t) async {
    final repo = _FakeAssignments();
    await _pump(t, repo);
    expect(find.text('ยังไม่ได้มอบหมายให้ใคร'), findsOneWidget);

    await t.tap(find.text('มอบหมายพนักงาน'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('pick-12')));
    await t.pumpAndSettle();
    await t.tap(find.text('มอบหมาย 1 คน'));
    await t.pumpAndSettle();

    expect(repo.calls, contains('assign:4:12'));
    expect(find.text('Emp 12'), findsOneWidget);
    expect(
      find.text('มอบหมาย 1 คน ใช้งบ ฿700 งบคงเหลือ ฿300'),
      findsOneWidget,
    );

    await t.tap(find.byKey(const ValueKey('unassign-12')));
    await t.pumpAndSettle();
    expect(repo.calls.last, 'list:4');
    expect(find.text('Emp 12'), findsNothing);
  });

  testWidgets('a short budget is explained', (t) async {
    final repo = _FakeAssignments()..refuseWith = 409;
    await _pump(t, repo);
    await t.tap(find.text('มอบหมายพนักงาน'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('pick-11')));
    await t.pumpAndSettle();
    await t.tap(find.text('มอบหมาย 1 คน'));
    await t.pumpAndSettle();
    expect(
      find.text('งบฝึกอบรมไม่พอ: needs 1400.00, 1000.00 available'),
      findsOneWidget,
    );
  });

  testWidgets('learners see paths from their organization', (t) async {
    AppDependencies.assignmentsRepository = _MyPaths();
    await t.pumpWidget(
      const MaterialApp(home: Scaffold(body: CompanyPathsSection())),
    );
    await t.pumpAndSettle();
    expect(find.text('จากองค์กรของคุณ'), findsOneWidget);
    expect(find.text('Acme · ส่งภายใน 2030-01-31 · 1 คอร์ส'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
  });

  testWidgets('learners outside an organization see nothing', (t) async {
    AppDependencies.assignmentsRepository =
        const OfflineAssignmentsRepository();
    await t.pumpWidget(
      const MaterialApp(home: Scaffold(body: CompanyPathsSection())),
    );
    await t.pumpAndSettle();
    expect(find.text('จากองค์กรของคุณ'), findsNothing);
  });
}

class _MyPaths extends _FakeAssignments {
  @override
  Future<List<MyLearningPath>> myPaths() async => const [
        MyLearningPath(
          id: 4,
          name: 'Seats',
          organization: 'Acme',
          deadline: '2030-01-31',
          progress: 50,
          courses: [(id: 9, title: 'Go')],
        ),
      ];
}
