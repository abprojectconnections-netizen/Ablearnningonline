import 'dart:typed_data';

import 'package:ab_learning_app/core/di/app_dependencies.dart';
import 'package:ab_learning_app/core/network/rest_client.dart';
import 'package:ab_learning_app/core/network/token_store.dart';
import 'package:ab_learning_app/features/portfolio/data/portfolio_repository.dart';
import 'package:ab_learning_app/features/profile/presentation/portfolio_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_helpers.dart';

class _FakeAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      '{"headline":"Go dev","summary":"s","projects":[{"id":3,"title":"API",'
      '"skill_tags":["Go","MySQL"],"project_url":"https://x.dev"}]}',
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FakePortfolio implements PortfolioRepository {
  _FakePortfolio({this.failLoads = 0});

  int failLoads;
  int? refuseWith;
  PortfolioData data = const PortfolioData();
  final List<String> calls = [];
  int _next = 0;

  @override
  bool get bundledOnly => false;

  @override
  Future<PortfolioData> load() async {
    if (failLoads > 0) {
      failLoads--;
      throw const PortfolioException(0);
    }
    return data;
  }

  void _maybeRefuse() {
    final status = refuseWith;
    if (status != null) throw PortfolioException(status);
  }

  @override
  Future<PortfolioData> saveProfile(String headline, String summary) async {
    calls.add('profile:$headline');
    _maybeRefuse();
    return data = PortfolioData(
      headline: headline,
      summary: summary,
      projects: data.projects,
    );
  }

  @override
  Future<PortfolioData> setOpenToWork(PortfolioData current, bool on) async {
    calls.add('open:$on');
    _maybeRefuse();
    return data = PortfolioData(
      headline: current.headline,
      summary: current.summary,
      openToWork: on,
      projects: data.projects,
    );
  }

  @override
  Future<PortfolioData> saveProject(PortfolioProject project) async {
    calls.add('project:${project.id}:${project.title}:${project.tags}');
    _maybeRefuse();
    final saved = PortfolioProject(
      id: project.id == 0 ? ++_next : project.id,
      title: project.title,
      tags: project.tags,
      url: project.url,
    );
    return data = PortfolioData(
      headline: data.headline,
      projects: [
        saved,
        for (final p in data.projects)
          if (p.id != saved.id) p,
      ],
    );
  }

  @override
  Future<PortfolioData> deleteProject(int id) async {
    calls.add('delete:$id');
    return data = PortfolioData(
      headline: data.headline,
      projects: [
        for (final p in data.projects)
          if (p.id != id) p,
      ],
    );
  }
}

Future<void> _pump(WidgetTester t, PortfolioRepository repo) async {
  useViewport(t, mobileSize);
  AppDependencies.portfolioRepository = repo;
  await t.pumpWidget(const MaterialApp(home: PortfolioScreen()));
  await t.pumpAndSettle();
}

void main() {
  tearDown(AppDependencies.reset);

  test('ApiPortfolioRepository maps data and picks POST or PUT', () async {
    final adapter = _FakeAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = adapter;
    final repo = ApiPortfolioRepository(
      RestClient(tokenStore: MemoryTokenStore(), dio: dio),
    );

    final data = await repo.load();
    expect(data.headline, 'Go dev');
    expect(data.projects.single.tags, ['Go', 'MySQL']);

    await repo.saveProject(const PortfolioProject(id: 0, title: 'New'));
    expect(adapter.requests.last.method, 'POST');
    expect(adapter.requests.last.path, '/me/portfolio/projects');
    await repo.saveProject(const PortfolioProject(id: 3, title: 'Edit'));
    expect(adapter.requests.last.method, 'PUT');
    expect(adapter.requests.last.path, '/me/portfolio/projects/3');
    expect((adapter.requests.last.data as Map)['title'], 'Edit');
  });

  testWidgets('empty portfolio invites a first project', (t) async {
    await _pump(t, _FakePortfolio());
    expect(find.textContaining('ยังไม่มีผลงาน'), findsOneWidget);
    expect(find.text('เพิ่มผลงาน'), findsOneWidget);
  });

  testWidgets('adds a project with comma-separated skills', (t) async {
    final repo = _FakePortfolio();
    await _pump(t, repo);
    await t.tap(find.text('เพิ่มผลงาน'));
    await t.pumpAndSettle();

    await t.tap(find.text('บันทึก'));
    await t.pumpAndSettle();
    expect(find.text('กรอกชื่อผลงาน'), findsOneWidget);

    final fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await t.enterText(fields.at(0), 'ระบบจองคิว');
    await t.enterText(fields.at(2), 'Go, MySQL , ');
    await t.tap(find.text('บันทึก'));
    await t.pumpAndSettle();

    expect(repo.calls, contains('project:0:ระบบจองคิว:[Go, MySQL]'));
    expect(find.text('ระบบจองคิว'), findsOneWidget);
    expect(find.text('MySQL'), findsOneWidget);
  });

  testWidgets('edits the headline', (t) async {
    final repo = _FakePortfolio();
    await _pump(t, repo);
    await t.tap(find.byTooltip('แก้ไขโปรไฟล์'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'Backend developer');
    await t.tap(find.text('บันทึก'));
    await t.pumpAndSettle();
    expect(repo.calls, contains('profile:Backend developer'));
    expect(find.text('Backend developer'), findsOneWidget);
  });

  testWidgets('a refused save keeps the dialog open with the reason',
      (t) async {
    final repo = _FakePortfolio()..refuseWith = 400;
    await _pump(t, repo);
    await t.tap(find.text('เพิ่มผลงาน'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'x');
    await t.tap(find.text('บันทึก'));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining('ข้อมูลไม่ถูกต้อง'), findsOneWidget);
  });

  testWidgets('deletes a project after confirming', (t) async {
    final repo = _FakePortfolio()
      ..data = const PortfolioData(
        projects: [PortfolioProject(id: 7, title: 'เก่า')],
      );
    await _pump(t, repo);
    await t.tap(find.byTooltip('ลบผลงาน'));
    await t.pumpAndSettle();
    await t.tap(find.text('ลบ'));
    await t.pumpAndSettle();
    expect(repo.calls, contains('delete:7'));
    expect(find.text('เก่า'), findsNothing);
  });

  testWidgets('error state has a working retry', (t) async {
    await _pump(t, _FakePortfolio(failLoads: 1));
    expect(find.text('โหลด Portfolio ไม่สำเร็จ'), findsOneWidget);
    await t.tap(find.text('ลองอีกครั้ง'));
    await t.pumpAndSettle();
    expect(find.text('เพิ่มผลงาน'), findsOneWidget);
  });

  testWidgets('open to work is off by default and can be switched on',
      (t) async {
    final repo = _FakePortfolio()
      ..data = const PortfolioData(headline: 'Go dev', summary: 'APIs');
    await _pump(t, repo);
    final toggle = find.byKey(const ValueKey('open-to-work'));
    expect(t.widget<SwitchListTile>(toggle).value, isFalse);

    await t.tap(toggle);
    await t.pumpAndSettle();
    expect(repo.calls.last, 'open:true');
    expect(repo.data.headline, 'Go dev');
    expect(t.widget<SwitchListTile>(toggle).value, isTrue);
    expect(find.text('บริษัทค้นหาโปรไฟล์ของคุณได้แล้ว'), findsOneWidget);
  });

  testWidgets('offline demo is read-only', (t) async {
    await _pump(t, const OfflinePortfolioRepository());
    expect(find.text('ระบบจองคิวร้านอาหาร'), findsOneWidget);
    expect(find.text('เพิ่มผลงาน'), findsNothing);
    expect(find.byTooltip('ลบผลงาน'), findsNothing);
    expect(find.byKey(const ValueKey('open-to-work')), findsNothing);
  });
}
