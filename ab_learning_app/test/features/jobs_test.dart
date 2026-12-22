import 'dart:typed_data';

import 'package:ab_learning_app/core/di/app_dependencies.dart';
import 'package:ab_learning_app/core/network/rest_client.dart';
import 'package:ab_learning_app/core/network/token_store.dart';
import 'package:ab_learning_app/features/jobs/data/jobs_repository.dart';
import 'package:ab_learning_app/features/jobs/presentation/job_detail_screen.dart';
import 'package:ab_learning_app/features/jobs/presentation/jobs_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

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
    if (options.path == '/jobs' || options.path == '/me/applications') {
      body = '{"items":[{"id":5,"title":"Go dev","company":"ACME",'
          '"skill_tags":["Go"],"salary_min":30000,"salary_max":50000,'
          '"is_remote":true,"location":"BKK"}]}';
    } else {
      body = '{"id":5,"title":"Go dev","applied":true,'
          '"application_status":"shortlisted","match_score":66.66}';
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

const _job = JobPosting(
  id: 5,
  title: 'Go Developer',
  company: 'ACME',
  skills: ['Go', 'MySQL'],
  location: 'กรุงเทพฯ',
  description: 'สร้าง API',
  matchScore: 50,
);

class _FakeJobs implements JobsRepository {
  _FakeJobs({this.failLoads = 0, this.refuseWith});

  int failLoads;
  int? refuseWith;
  JobPosting job = _job;
  final List<String> calls = [];

  @override
  bool get bundledOnly => false;

  @override
  Future<List<JobPosting>> list({String query = ''}) async {
    calls.add('list:$query');
    if (failLoads > 0) {
      failLoads--;
      throw const JobsException(0);
    }
    return [job];
  }

  @override
  Future<JobPosting> detail(int id) async => job;

  @override
  Future<JobPosting> apply(int id) async {
    calls.add('apply:$id');
    final status = refuseWith;
    if (status != null) throw JobsException(status);
    return job = JobPosting(
      id: job.id,
      title: job.title,
      company: job.company,
      skills: job.skills,
      applied: true,
      applicationStatus: 'submitted',
      matchScore: 50,
    );
  }

  @override
  Future<List<JobPosting>> myApplications() async {
    calls.add('mine');
    return job.applied ? [job] : const [];
  }
}

Widget _app(String initial) => MaterialApp.router(
      routerConfig: GoRouter(
        initialLocation: initial,
        routes: [
          GoRoute(path: '/jobs', builder: (_, __) => const JobsScreen()),
          GoRoute(
            path: '/jobs/:id',
            builder: (_, s) => JobDetailScreen(jobId: s.pathParameters['id']!),
          ),
          GoRoute(
            path: '/portfolio',
            builder: (_, __) => const Scaffold(body: Text('PORTFOLIO')),
          ),
        ],
      ),
    );

Future<void> _pump(WidgetTester t, JobsRepository repo, String at) async {
  useViewport(t, mobileSize);
  AppDependencies.jobsRepository = repo;
  await t.pumpWidget(_app(at));
  await t.pumpAndSettle();
}

void main() {
  tearDown(AppDependencies.reset);

  test('JobPosting labels', () {
    const j = JobPosting(
      id: 1,
      title: 't',
      company: 'c',
      salaryMin: 30000,
      salaryMax: 50000,
      remote: true,
      location: 'BKK',
      employmentType: 'internship',
    );
    expect(j.salaryLabel, '฿30,000 – ฿50,000');
    expect(j.placeLabel, 'BKK · Remote ได้');
    expect(j.typeLabel, 'ฝึกงาน');
    expect(const JobPosting(id: 1, title: 't', company: 'c').salaryLabel, '');
  });

  test('ApiJobsRepository maps list, apply and refusals', () async {
    final adapter = _FakeAdapter(200);
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = adapter;
    final repo = ApiJobsRepository(
      RestClient(tokenStore: MemoryTokenStore(), dio: dio),
    );

    final list = await repo.list(query: ' go ');
    expect(list.single.company, 'ACME');
    expect(adapter.requests.last.queryParameters['q'], 'go');

    final applied = await repo.apply(5);
    expect(applied.applied, isTrue);
    expect(applied.applicationLabel, 'ผ่านการคัดเลือกเบื้องต้น');
    expect(adapter.requests.last.path, '/jobs/5/apply');

    adapter.status = 409;
    await expectLater(
      repo.apply(5),
      throwsA(isA<JobsException>().having((e) => e.status, 'status', 409)),
    );
  });

  testWidgets('lists jobs, searches after typing stops', (t) async {
    final repo = _FakeJobs();
    await _pump(t, repo, '/jobs');
    expect(find.text('Go Developer'), findsOneWidget);

    await t.enterText(find.byType(TextField), 'flutter');
    await t.pump(const Duration(milliseconds: 100));
    expect(repo.calls.last, 'list:');
    await t.pump(const Duration(milliseconds: 300));
    await t.pumpAndSettle();
    expect(repo.calls.last, 'list:flutter');
  });

  testWidgets('applies from the detail page', (t) async {
    final repo = _FakeJobs();
    await _pump(t, repo, '/jobs/5');
    expect(find.text('ตรงกับ Portfolio ของคุณ 50%'), findsOneWidget);
    await t.tap(find.text('สมัครด้วย Portfolio'));
    await t.pumpAndSettle();
    expect(repo.calls, contains('apply:5'));
    expect(find.text('ส่งใบสมัครแล้ว'), findsWidgets);
    expect(find.text('สมัครด้วย Portfolio'), findsNothing);
  });

  testWidgets('no portfolio: explains and links to Portfolio', (t) async {
    await _pump(t, _FakeJobs(refuseWith: 400), '/jobs/5');
    await t.tap(find.text('สมัครด้วย Portfolio'));
    await t.pumpAndSettle();
    expect(find.textContaining('เพิ่มผลงานใน Portfolio'), findsOneWidget);
    await t.tap(find.text('ไปที่ Portfolio'));
    await t.pumpAndSettle();
    expect(find.text('PORTFOLIO'), findsOneWidget);
  });

  testWidgets('my applications tab', (t) async {
    final repo = _FakeJobs()..job = await _FakeJobs().apply(5);
    await _pump(t, repo, '/jobs');
    await t.tap(find.text('ใบสมัครของฉัน'));
    await t.pumpAndSettle();
    expect(repo.calls, contains('mine'));
    expect(find.text('ส่งใบสมัครแล้ว'), findsOneWidget);
  });

  testWidgets('error state has a working retry', (t) async {
    await _pump(t, _FakeJobs(failLoads: 1), '/jobs');
    expect(find.text('โหลดตำแหน่งงานไม่สำเร็จ'), findsOneWidget);
    await t.tap(find.text('ลองอีกครั้ง'));
    await t.pumpAndSettle();
    expect(find.text('Go Developer'), findsOneWidget);
  });

  testWidgets('offline demo cannot apply', (t) async {
    await _pump(t, const OfflineJobsRepository(), '/jobs/1');
    expect(find.text('Junior Go Developer'), findsWidgets);
    expect(find.text('สมัครด้วย Portfolio'), findsNothing);
  });
}
