import 'package:ab_learning_app/core/network/rest_exception.dart';
import 'package:ab_learning_app/core/network/token_store.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_backend.dart';

/// Contract tests for [DioApiClient], the default (non-mock) transport behind
/// `apiClientProvider`. Each endpoint is checked for the HTTP method, path,
/// query and body the Go handlers expect (paths match the `mux.Handle`
/// routes in `ab-learning-api/internal/*/handler.go`), and for how responses
/// and errors come back to the screens.
void main() {
  late FakeBackend backend;

  setUp(() => backend = FakeBackend());

  group('auth', () {
    test('login posts the identifier and password and returns the body',
        () async {
      backend.reply('POST', '/auth/login', {'access_token': 'acc'});

      final r = await backend
          .client()
          .login(identifier: 'learner@ablearning.co', password: 'pw');

      expect(r['access_token'], 'acc');
      expect(FakeBackend.bodyOf(backend.last), {
        'identifier': 'learner@ablearning.co',
        'password': 'pw',
      });
    });

    test('login with wrong credentials surfaces the 401 as a failed login',
        () async {
      backend.reply(
        'POST',
        '/auth/login',
        {'code': 'INVALID_CREDENTIALS', 'message': 'bad'},
        401,
      );

      await expectLater(
        backend.client().login(identifier: 'x', password: 'y'),
        throwsA(
          isA<RestException>()
              .having((e) => e.statusCode, 'status', 401)
              .having((e) => e.code, 'code', 'INVALID_CREDENTIALS')
              .having(
                (e) => e.message,
                'message',
                RestException.unauthorizedMessage,
              ),
        ),
      );
    });

    test('register sends snake_case names', () async {
      backend.reply('POST', '/auth/register', {'id': 9}, 201);

      final r = await backend.client().register(
            firstName: 'Ann',
            lastName: 'Lee',
            email: 'ann@example.com',
            password: 'Str0ng!',
          );

      expect(r['id'], 9);
      expect(FakeBackend.bodyOf(backend.last), {
        'first_name': 'Ann',
        'last_name': 'Lee',
        'email': 'ann@example.com',
        'password': 'Str0ng!',
      });
    });

    test('sends the stored access token as a Bearer header', () async {
      final tokens = MemoryTokenStore();
      await tokens.save(accessToken: 'tok-1');
      backend.reply('GET', '/home', {'ok': true});

      await backend.client(tokens: tokens).getHome();

      expect(backend.last.headers['Authorization'], 'Bearer tok-1');
    });

    // The Go middleware's answer to an expired access token.
    const expired = FakeReply({'error': 'invalid or expired token'}, 401);

    test('refreshes an expired session once and retries the request', () async {
      final tokens = MemoryTokenStore();
      await tokens.save(accessToken: 'old-access', refreshToken: 'old-refresh');
      var homeCalls = 0;
      backend
        ..on('GET', '/home', (request) {
          homeCalls++;
          return request.headers['Authorization'] == 'Bearer old-access'
              ? expired
              : const FakeReply({'ok': true});
        })
        ..reply('POST', '/auth/refresh', {
          'access_token': 'new-access',
          'refresh_token': 'new-refresh',
        });

      expect(await backend.client(tokens: tokens).getHome(), {'ok': true});
      expect(homeCalls, 2);
      final refresh = backend.sent('POST', '/auth/refresh');
      expect(refresh, hasLength(1));
      expect(FakeBackend.bodyOf(refresh.single), {
        'refresh_token': 'old-refresh',
      });
      expect(await tokens.readAccessToken(), 'new-access');
      expect(await tokens.readRefreshToken(), 'new-refresh');
    });

    test('keeps "Remember me" off when it refreshes', () async {
      final tokens = _SessionOnlyStore();
      await tokens.save(accessToken: 'old', refreshToken: 'r', persist: false);
      backend
        ..on(
            'GET',
            '/home',
            (r) => r.headers['Authorization'] == 'Bearer old'
                ? expired
                : const FakeReply({'ok': true}))
        ..reply('POST', '/auth/refresh', {'access_token': 'new'});

      await backend.client(tokens: tokens).getHome();

      expect(tokens.savedPersist, [false, false]);
      expect(await tokens.readRefreshToken(), 'r');
    });

    test('does not refresh after a failed login', () async {
      final tokens = MemoryTokenStore();
      await tokens.save(accessToken: 'stale', refreshToken: 'refresh');
      backend.reply(
        'POST',
        '/auth/login',
        {'code': 'INVALID_CREDENTIALS', 'message': 'bad'},
        401,
      );

      await expectLater(
        backend.client(tokens: tokens).login(identifier: 'x', password: 'y'),
        throwsA(isA<RestException>()),
      );
      expect(backend.sent('POST', '/auth/refresh'), isEmpty);
    });

    test('does not refresh a request sent without a token', () async {
      backend.on('GET', '/home', (_) => expired);

      await expectLater(
        backend.client().getHome(),
        throwsA(isA<RestException>()),
      );
      expect(backend.sent('POST', '/auth/refresh'), isEmpty);
    });

    test('shares one refresh between concurrent expired requests', () async {
      final tokens = MemoryTokenStore();
      await tokens.save(accessToken: 'old-access', refreshToken: 'refresh');
      backend
        ..on(
            'GET',
            '/home',
            (r) => r.headers['Authorization'] == 'Bearer old-access'
                ? expired
                : const FakeReply({'ok': true}))
        ..reply('POST', '/auth/refresh', {
          'access_token': 'new-access',
          'refresh_token': 'new-refresh',
        });
      final api = backend.client(tokens: tokens);

      final responses = await Future.wait([api.getHome(), api.getHome()]);

      expect(responses, everyElement({'ok': true}));
      expect(backend.sent('POST', '/auth/refresh'), hasLength(1));
    });

    test('clears the session when the refresh token is rejected', () async {
      final tokens = MemoryTokenStore();
      await tokens.save(accessToken: 'old-access', refreshToken: 'expired');
      backend
        ..on('GET', '/home', (_) => expired)
        ..reply(
            'POST', '/auth/refresh', {'error': 'invalid refresh token'}, 401);

      await expectLater(
        backend.client(tokens: tokens).getHome(),
        throwsA(isA<RestException>()),
      );
      expect(await tokens.readAccessToken(), isNull);
      expect(await tokens.readRefreshToken(), isNull);
      expect(backend.sent('GET', '/home'), hasLength(1));
    });
  });

  group('dashboards', () {
    test('each role dashboard reads its own endpoint', () async {
      for (final path in [
        '/home',
        '/instructor/dashboard',
        '/corporate/dashboard',
        '/employer/dashboard',
        '/admin/dashboard',
        '/instructor/revenue',
      ]) {
        backend.reply('GET', path, {'path': path});
      }
      final api = backend.client();

      expect((await api.getHome())['path'], '/home');
      expect(
        (await api.getInstructorDashboard())['path'],
        '/instructor/dashboard',
      );
      expect(
        (await api.getCorporateDashboard())['path'],
        '/corporate/dashboard',
      );
      expect((await api.getEmployerDashboard())['path'], '/employer/dashboard');
      expect((await api.getAdminDashboard())['path'], '/admin/dashboard');
      expect((await api.getInstructorRevenue())['path'], '/instructor/revenue');
    });

    test('an empty body becomes an empty map or list, never null', () async {
      backend
        ..reply('GET', '/home', null)
        ..reply('GET', '/instructor/dashboard', null)
        ..reply('GET', '/corporate/dashboard', null)
        ..reply('GET', '/employer/dashboard', null)
        ..reply('GET', '/admin/dashboard', null)
        ..reply('GET', '/employer/top-applicants', null)
        ..reply('GET', '/admin/courses/pending', null)
        ..reply('GET', '/categories', null)
        ..reply('POST', '/auth/login', null)
        ..reply('POST', '/auth/register', null)
        ..reply('PUT', '/admin/users/1', null)
        ..reply('PUT', '/instructor/lessons/1/quiz', null)
        ..reply('POST', '/corporate/employees', null)
        ..reply('POST', '/instructor/uploads/video', null);
      final api = backend.client();

      expect(await api.getHome(), isEmpty);
      expect(await api.getInstructorDashboard(), isEmpty);
      expect(await api.getCorporateDashboard(), isEmpty);
      expect(await api.getEmployerDashboard(), isEmpty);
      expect(await api.getAdminDashboard(), isEmpty);
      expect(await api.getEmployerTopApplicants(), isEmpty);
      expect(await api.getAdminPendingCourses(), isEmpty);
      expect(await api.getCategories(), isEmpty);
      expect(await api.login(identifier: 'a', password: 'b'), isEmpty);
      expect(
        await api.register(
          firstName: 'a',
          lastName: 'b',
          email: 'c',
          password: 'd',
        ),
        isEmpty,
      );
      expect(await api.updateAdminUser(1, const {}), isEmpty);
      expect(await api.saveInstructorLessonQuiz(1, const {}), isEmpty);
      expect(await api.addCorporateEmployee(const {}), isEmpty);
      expect(
        await api.uploadInstructorVideo(bytes: const [1], filename: 'a.mp4'),
        isEmpty,
      );
    });
  });

  group('instructor', () {
    test('course list sends the status filter only when given', () async {
      backend.reply('GET', '/instructor/courses', [
        {'id': 1},
      ]);
      final api = backend.client();

      await api.getInstructorCourses();
      expect(backend.last.queryParameters, isEmpty);

      final rows = await api.getInstructorCourses(status: 'draft');
      expect(rows, hasLength(1));
      expect(backend.last.queryParameters, {'status': 'draft'});
    });

    test('course, section and lesson creation post the given body', () async {
      backend
        ..reply('POST', '/instructor/courses', {'id': 5}, 201)
        ..reply('GET', '/instructor/courses/5', {'id': 5, 'title': 'Go'})
        ..reply('POST', '/course-sections', {'id': 6}, 201)
        ..reply('POST', '/lessons', {'id': 7}, 201)
        ..reply('POST', '/instructor/courses/5/submit', {'status': 'pending'});
      final api = backend.client();

      expect((await api.createInstructorCourse({'title': 'Go'}))['id'], 5);
      expect(FakeBackend.bodyOf(backend.last), {'title': 'Go'});
      expect((await api.getInstructorCourse(5))['title'], 'Go');
      expect(
        (await api.createInstructorSection({'course_id': 5}))['id'],
        6,
      );
      expect((await api.createInstructorLesson({'section_id': 6}))['id'], 7);
      expect(
        (await api.submitInstructorCourse(5))['status'],
        'pending',
      );
      expect(FakeBackend.bodyOf(backend.last), isEmpty);
    });

    test('video upload is multipart with the original filename', () async {
      backend.reply(
        'POST',
        '/instructor/uploads/video',
        {'url': '/uploads/v.mp4'},
      );

      final r = await backend
          .client()
          .uploadInstructorVideo(bytes: const [1, 2, 3], filename: 'v.mp4');

      expect(r['url'], '/uploads/v.mp4');
      final data = backend.last.data as FormData;
      expect(data.files.single.key, 'file');
      expect(data.files.single.value.filename, 'v.mp4');
      expect(data.files.single.value.length, 3);
    });

    test('a lesson without a quiz (404) reads as null', () async {
      final api = backend.client();
      expect(await api.getInstructorLessonQuiz(3), isNull);
      expect(backend.last.path, '/instructor/lessons/3/quiz');
    });

    test('other quiz read errors are raised, not hidden as "no quiz"',
        () async {
      backend.reply(
        'GET',
        '/instructor/lessons/3/quiz',
        {'code': 'FORBIDDEN', 'message': 'not your course'},
        403,
      );

      await expectLater(
        backend.client().getInstructorLessonQuiz(3),
        throwsA(
          isA<RestException>()
              .having((e) => e.isForbidden, 'forbidden', isTrue)
              .having((e) => e.message, 'message', 'not your course'),
        ),
      );
    });

    test('quiz save is a PUT of the whole quiz', () async {
      backend
        ..reply('GET', '/instructor/lessons/3/quiz', {'id': 1})
        ..reply('PUT', '/instructor/lessons/3/quiz', {'id': 1, 'pass': 70});
      final api = backend.client();

      expect(await api.getInstructorLessonQuiz(3), {'id': 1});
      final saved = await api.saveInstructorLessonQuiz(3, {'pass': 70});
      expect(saved['pass'], 70);
      expect(backend.last.method, 'PUT');
      expect(FakeBackend.bodyOf(backend.last), {'pass': 70});
    });
  });

  group('catalog', () {
    test('courses send the search text and page', () async {
      backend
        ..reply('GET', '/courses', [
          {'id': 1},
        ])
        ..reply('GET', '/categories', [
          {'id': 2},
        ]);
      final api = backend.client();

      await api.getCourses();
      expect(backend.last.queryParameters, {'page': 1});
      await api.getCourses(query: 'flutter', page: 2);
      expect(backend.last.queryParameters, {'q': 'flutter', 'page': 2});
      expect(await api.getCategories(), [
        {'id': 2},
      ]);
    });
  });

  group('corporate', () {
    test('employee filters skip empty values', () async {
      backend.reply('GET', '/corporate/employees', <Object>[]);
      final api = backend.client();

      await api.getCorporateEmployees(query: '', department: '', status: '');
      expect(backend.last.queryParameters, isEmpty);

      await api.getCorporateEmployees(
        query: 'ann',
        department: 'HR',
        status: 'active',
      );
      expect(backend.last.queryParameters, {
        'q': 'ann',
        'department': 'HR',
        'status': 'active',
      });
    });

    test('employee and learning path writes', () async {
      backend
        ..reply('POST', '/corporate/employees', {'id': 3}, 201)
        ..reply('PUT', '/corporate/employees/3', null, 204)
        ..reply('GET', '/corporate/learning-paths', [
          {'id': 4},
        ])
        ..reply('POST', '/corporate/learning-paths', {'id': 5}, 201);
      final api = backend.client();

      expect((await api.addCorporateEmployee({'email': 'a@b.co'}))['id'], 3);
      await api.updateCorporateEmployee(3, {'status': 'inactive'});
      expect(backend.last.method, 'PUT');
      expect(FakeBackend.bodyOf(backend.last), {'status': 'inactive'});
      expect(await api.getCorporateLearningPaths(), hasLength(1));
      expect(
        (await api.createCorporateLearningPath({'name': 'P'}))['id'],
        5,
      );
    });
  });

  group('admin', () {
    test('users: search, update and suspend with a reason', () async {
      backend
        ..reply('GET', '/admin/users', [
          {'id': 1},
        ])
        ..reply('PUT', '/admin/users/1', {'id': 1, 'role': 'ADMIN'})
        ..reply('POST', '/admin/users/1/suspend', {'status': 'suspended'});
      final api = backend.client();

      await api.getAdminUsers();
      expect(backend.last.queryParameters, isEmpty);
      await api.getAdminUsers(query: 'ann');
      expect(backend.last.queryParameters, {'q': 'ann'});
      expect(
          (await api.updateAdminUser(1, {'role': 'ADMIN'}))['role'], 'ADMIN');
      expect(
        (await api.suspendAdminUser(1, reason: 'spam'))['status'],
        'suspended',
      );
      expect(FakeBackend.bodyOf(backend.last), {'reason': 'spam'});
    });

    test('course moderation approve and reject', () async {
      backend
        ..reply('GET', '/admin/courses/pending', [
          {'id': 8},
        ])
        ..reply('POST', '/admin/courses/8/approve', null, 204)
        ..reply('POST', '/admin/courses/8/reject', null, 204);
      final api = backend.client();

      expect(await api.getAdminPendingCourses(), hasLength(1));
      await api.approveCourse(8);
      await api.rejectCourse(8, reason: 'needs captions');
      expect(FakeBackend.bodyOf(backend.last), {'reason': 'needs captions'});
    });

    test('payments: status filter and refund', () async {
      backend
        ..reply('GET', '/admin/payments', <Object>[])
        ..reply('POST', '/admin/payments/2/refund', {'status': 'refunded'});
      final api = backend.client();

      await api.getAdminPayments();
      expect(backend.last.queryParameters, isEmpty);
      await api.getAdminPayments(status: 'paid');
      expect(backend.last.queryParameters, {'status': 'paid'});
      expect(
        (await api.refundAdminPayment(2, reason: 'dup'))['status'],
        'refunded',
      );
      expect(FakeBackend.bodyOf(backend.last), {'reason': 'dup'});
    });
  });

  group('employer', () {
    test('jobs, applications and top applicants', () async {
      backend
        ..reply('GET', '/employer/jobs', [
          {'id': 1},
        ])
        ..reply('POST', '/employer/jobs', {'id': 2}, 201)
        ..reply('GET', '/employer/applications', [
          {'id': 3},
        ])
        ..reply('PUT', '/employer/applications/3', null, 204)
        ..reply('GET', '/employer/top-applicants', [
          {'id': 4},
        ]);
      final api = backend.client();

      expect(await api.getEmployerJobs(), hasLength(1));
      expect((await api.createEmployerJob({'title': 'Dev'}))['id'], 2);
      expect(await api.getEmployerApplications(), hasLength(1));
      await api.updateEmployerApplication(3, status: 'shortlisted');
      expect(FakeBackend.bodyOf(backend.last), {'status': 'shortlisted'});
      expect(await api.getEmployerTopApplicants(), hasLength(1));
    });
  });

  group('errors', () {
    test('no connection maps to the Thai network message', () async {
      backend.offline = true;
      await expectLater(
        backend.client().getAdminDashboard(),
        throwsA(
          isA<RestException>()
              .having((e) => e.isNetworkError, 'network', isTrue)
              .having(
                  (e) => e.message, 'message', RestException.networkMessage),
        ),
      );
    });

    test('server errors keep the backend message and code', () async {
      backend.reply(
        'POST',
        '/admin/payments/2/refund',
        {'code': 'ALREADY_REFUNDED', 'message': 'คืนเงินไปแล้ว'},
        409,
      );
      await expectLater(
        backend.client().refundAdminPayment(2),
        throwsA(
          isA<RestException>()
              .having((e) => e.statusCode, 'status', 409)
              .having((e) => e.code, 'code', 'ALREADY_REFUNDED')
              .having((e) => e.toString(), 'toString', 'คืนเงินไปแล้ว'),
        ),
      );
    });

    test('every endpoint surfaces failures instead of swallowing them',
        () async {
      backend.offline = true;
      final api = backend.client();
      final calls = <Future<Object?> Function()>[
        () => api.register(
            firstName: 'a', lastName: 'b', email: 'c', password: 'd'),
        () => api.getHome(),
        () => api.getInstructorDashboard(),
        () => api.getCorporateDashboard(),
        () => api.getEmployerDashboard(),
        () => api.getEmployerTopApplicants(),
        () => api.getAdminPendingCourses(),
        () => api.approveCourse(1),
        () => api.rejectCourse(1, reason: 'r'),
        () => api.uploadInstructorVideo(bytes: const [1], filename: 'a.mp4'),
        () => api.saveInstructorLessonQuiz(1, const {}),
        () => api.getInstructorLessonQuiz(1),
        () => api.updateCorporateEmployee(1, const {}),
        () => api.updateAdminUser(1, const {}),
        () => api.updateEmployerApplication(1, status: 's'),
        () => api.getCategories(),
        () => api.createEmployerJob(const {}),
      ];
      for (final call in calls) {
        await expectLater(call(), throwsA(isA<RestException>()));
      }
      expect(backend.requests, hasLength(calls.length));
    });
  });
}

/// Records the "Remember me" choice of every save.
class _SessionOnlyStore extends MemoryTokenStore {
  final savedPersist = <bool>[];
  bool _persist = true;

  @override
  Future<void> save({
    required String accessToken,
    String? refreshToken,
    bool persist = true,
  }) {
    savedPersist.add(persist);
    _persist = persist;
    return super.save(
      accessToken: accessToken,
      refreshToken: refreshToken,
      persist: persist,
    );
  }

  @override
  Future<bool> persists() async => _persist;
}
