import 'dart:typed_data';

import 'package:ab_learning_app/core/di/app_dependencies.dart';
import 'package:ab_learning_app/core/network/rest_client.dart';
import 'package:ab_learning_app/core/network/token_store.dart';
import 'package:ab_learning_app/features/career/data/career_repository.dart';
import 'package:ab_learning_app/features/career/presentation/career_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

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
    final String body;
    if (options.path == '/career-paths') {
      body = '{"items":[{"id":2,"title":"Backend","skill_count":4,'
          '"have_count":3,"progress_pct":75}]}';
    } else {
      body = '{"id":2,"title":"Backend","skills":[{"name":"Go","have":true},'
          '{"name":"Docker","required_level":"beginner"}],'
          '"recommended_courses":[{"id":9,"title":"Docker 101",'
          '"skill":"Docker"}]}';
    }
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _path = CareerPath(
  id: 2,
  title: 'Backend Developer',
  description: 'สร้าง API',
  skillCount: 2,
  haveCount: 1,
  progressPct: 50,
  skills: [
    CareerSkill(name: 'Go', have: true),
    CareerSkill(name: 'Docker', level: 'beginner'),
  ],
  courses: [CareerCourse(id: 9, title: 'Docker 101', skill: 'Docker')],
);

class _FakeCareer implements CareerRepository {
  _FakeCareer({this.failLoads = 0});

  int failLoads;

  @override
  bool get bundledOnly => false;

  @override
  Future<List<CareerPath>> paths() async {
    if (failLoads > 0) {
      failLoads--;
      throw Exception('offline');
    }
    return const [_path];
  }

  @override
  Future<CareerPath> path(int id) async => _path;
}

Widget _app(String at) => MaterialApp.router(
      routerConfig: GoRouter(
        initialLocation: at,
        routes: [
          GoRoute(path: '/career', builder: (_, __) => const CareerScreen()),
          GoRoute(
            path: '/career/:id',
            builder: (_, s) =>
                CareerPathScreen(pathId: s.pathParameters['id']!),
          ),
          GoRoute(
            path: '/course/:id',
            builder: (_, s) => Text('COURSE ${s.pathParameters['id']}'),
          ),
        ],
      ),
    );

Future<void> _pump(WidgetTester t, CareerRepository repo, String at) async {
  useViewport(t, mobileSize);
  AppDependencies.careerRepository = repo;
  await t.pumpWidget(_app(at));
  await t.pumpAndSettle();
}

void main() {
  tearDown(AppDependencies.reset);

  test('ApiCareerRepository maps list and detail', () async {
    final adapter = _FakeAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = adapter;
    final repo = ApiCareerRepository(
      RestClient(tokenStore: MemoryTokenStore(), dio: dio),
    );

    final list = await repo.paths();
    expect(list.single.progressPct, 75);
    final p = await repo.path(2);
    expect(p.skills.first.have, isTrue);
    expect(p.skills.last.levelLabel, 'พื้นฐาน');
    expect(p.courses.single.title, 'Docker 101');
    expect(adapter.requests.last.path, '/career-paths/2');
  });

  testWidgets('lists paths with progress and opens one', (t) async {
    await _pump(t, _FakeCareer(), '/career');
    expect(find.text('Backend Developer'), findsOneWidget);
    expect(find.text('มีแล้ว 1/2 ทักษะ · 50%'), findsOneWidget);

    await t.tap(find.text('Backend Developer'));
    await t.pumpAndSettle();
    expect(find.text('มีแล้ว'), findsOneWidget);
    expect(find.text('ยังขาด · พื้นฐาน'), findsOneWidget);

    await t.tap(find.text('Docker 101'));
    await t.pumpAndSettle();
    expect(find.text('COURSE 9'), findsOneWidget);
  });

  testWidgets('error state has a working retry', (t) async {
    await _pump(t, _FakeCareer(failLoads: 1), '/career');
    expect(find.text('โหลดเส้นทางอาชีพไม่สำเร็จ'), findsOneWidget);
    await t.tap(find.text('ลองอีกครั้ง'));
    await t.pumpAndSettle();
    expect(find.text('Backend Developer'), findsOneWidget);
  });

  testWidgets('offline demo shows the sample path', (t) async {
    await _pump(t, const OfflineCareerRepository(), '/career');
    expect(find.text('มีแล้ว 1/3 ทักษะ · 33%'), findsOneWidget);
  });
}
