import 'dart:typed_data';

import 'package:ab_learning_app/core/di/app_dependencies.dart';
import 'package:ab_learning_app/core/network/rest_client.dart';
import 'package:ab_learning_app/core/network/token_store.dart';
import 'package:ab_learning_app/features/employer/data/talent_repository.dart';
import 'package:ab_learning_app/features/employer/presentation/employer_workflows.dart';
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
    var body = '{"shortlisted":true}';
    if (options.method == 'GET') {
      body = '{"items":[{"user_id":5,"display_name":"Somchai J.",'
          '"headline":"Go dev","skills":["Go","SQL"],"project_count":2,'
          '"shortlisted":true}],"next_offset":20}';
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

class _FakeTalent implements TalentRepository {
  final List<String> calls = [];
  int? refuseWith;

  @override
  bool get bundledOnly => false;

  @override
  Future<TalentPage> search({
    String query = '',
    String skill = '',
    bool shortlistedOnly = false,
    int offset = 0,
  }) async {
    calls.add('search:$query:$shortlistedOnly:$offset');
    if (offset > 0) {
      return const TalentPage(
        items: [TalentCandidate(userId: 2, displayName: 'Second P.')],
      );
    }
    return const TalentPage(
      items: [
        TalentCandidate(
          userId: 1,
          displayName: 'First P.',
          headline: 'Flutter dev',
          skills: ['Flutter'],
          projectCount: 3,
        ),
      ],
      nextOffset: 20,
    );
  }

  @override
  Future<void> setShortlisted(int userId, bool on) async {
    calls.add('shortlist:$userId:$on');
    final status = refuseWith;
    if (status != null) throw TalentException(status);
  }
}

Future<void> _pump(WidgetTester t, TalentRepository repo) async {
  useViewport(t, mobileSize);
  AppDependencies.talentRepository = repo;
  await t.pumpWidget(const MaterialApp(home: EmployerTalentScreen()));
  await t.pumpAndSettle();
}

void main() {
  tearDown(AppDependencies.reset);

  test('ApiTalentRepository maps the page and the shortlist calls', () async {
    final adapter = _FakeAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = adapter;
    final repo = ApiTalentRepository(
      RestClient(tokenStore: MemoryTokenStore(), dio: dio),
    );

    final page = await repo.search(query: 'go', shortlistedOnly: true);
    final c = page.items.single;
    expect(c.displayName, 'Somchai J.');
    expect(c.skills, ['Go', 'SQL']);
    expect(c.shortlisted, isTrue);
    expect(page.nextOffset, 20);
    expect(adapter.requests.last.queryParameters, {
      'q': 'go',
      'shortlisted': 'true',
    });

    await repo.setShortlisted(5, true);
    expect(adapter.requests.last.method, 'PUT');
    expect(adapter.requests.last.path, '/employer/talent/5/shortlist');
    await repo.setShortlisted(5, false);
    expect(adapter.requests.last.method, 'DELETE');
  });

  testWidgets('lists candidates, saves one and loads more', (t) async {
    final repo = _FakeTalent();
    await _pump(t, repo);
    expect(find.text('First P.'), findsOneWidget);
    expect(find.text('3 ผลงาน'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('shortlist-1')));
    await t.pumpAndSettle();
    expect(repo.calls.last, 'shortlist:1:true');
    expect(find.byIcon(Icons.bookmark), findsOneWidget);

    await t.tap(find.text('โหลดเพิ่ม'));
    await t.pumpAndSettle();
    expect(repo.calls.last, 'search::false:20');
    expect(find.text('Second P.'), findsOneWidget);
    expect(find.text('โหลดเพิ่ม'), findsNothing);
  });

  testWidgets('typing searches after a pause; saved view filters', (t) async {
    final repo = _FakeTalent();
    await _pump(t, repo);
    await t.enterText(find.byType(TextField), 'flutter');
    await t.pump(const Duration(milliseconds: 350));
    await t.pumpAndSettle();
    expect(repo.calls.last, 'search:flutter:false:0');

    await t.tap(find.text('บันทึกไว้'));
    await t.pumpAndSettle();
    expect(repo.calls.last, 'search:flutter:true:0');
  });

  testWidgets('a learner who opted out cannot be saved', (t) async {
    final repo = _FakeTalent()..refuseWith = 404;
    await _pump(t, repo);
    await t.tap(find.byKey(const ValueKey('shortlist-1')));
    await t.pumpAndSettle();
    expect(find.text('ผู้เรียนคนนี้ปิดการค้นหาโปรไฟล์แล้ว'), findsOneWidget);
    expect(find.byIcon(Icons.bookmark_border), findsOneWidget);
  });
}
