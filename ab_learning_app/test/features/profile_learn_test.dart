import 'dart:typed_data';

import 'package:ab_learning_app/core/di/app_dependencies.dart';
import 'package:ab_learning_app/core/widgets/kpi_card.dart';
import 'package:ab_learning_app/features/certificates/data/certificates_repository.dart';
import 'package:ab_learning_app/features/learn/data/learn_repository.dart';
import 'package:ab_learning_app/features/learn/presentation/learn_sample_data.dart';
import 'package:ab_learning_app/features/learn/presentation/learn_screen.dart';
import 'package:ab_learning_app/features/profile/presentation/profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/test_helpers.dart';

Widget _router(String initial) {
  return MaterialApp.router(
    routerConfig: GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(path: '/profile', builder: (_, __) => const ProfileScreen()),
        GoRoute(path: '/learn', builder: (_, __) => const LearnScreen()),
        GoRoute(
          path: '/login',
          builder: (_, __) => const Scaffold(body: Text('LOGIN PAGE')),
        ),
        GoRoute(
          path: '/home',
          builder: (_, __) => const Scaffold(body: Text('HOME PAGE')),
        ),
        GoRoute(
          path: '/explore',
          builder: (_, __) => const Scaffold(body: Text('EXPLORE PAGE')),
        ),
        GoRoute(
          path: '/player/:id',
          builder: (_, s) =>
              Scaffold(body: Text('PLAYER ${s.pathParameters['id']}')),
        ),
      ],
    ),
  );
}

void main() {
  installMockAuth();

  testWidgets('profile shows no demo person before it has loaded',
      (tester) async {
    useViewport(tester, mobileSize);

    await tester.pumpWidget(_router('/profile'));
    await tester.pumpAndSettle();
    expect(find.text('ผู้เรียน'), findsOneWidget);
    expect(find.text('Anan Suksawat'), findsNothing);
    expect(find.text('learner@ablearning.com'), findsNothing);
  });

  group('profile figures come from the learner\'s own data', () {
    testWidgets('courses, completed, certificates and progress',
        (tester) async {
      useViewport(tester, desktopSize);
      AppDependencies.learnRepository = _Learn([1.0, 0.5, 0.0]);
      AppDependencies.certificatesRepository = _Certs(1);

      await tester.pumpWidget(_router('/profile'));
      await tester.pumpAndSettle();
      expect(_kpi(tester, 'Courses'), '3');
      expect(_kpi(tester, 'Completed'), '1');
      expect(_kpi(tester, 'Certificates'), '1');
      expect(find.text('50% Learning Progress'), findsOneWidget);
      expect(find.text('18 🔥'), findsNothing);
    });

    testWidgets('a new learner sees zeros', (tester) async {
      useViewport(tester, desktopSize);
      AppDependencies.learnRepository = _Learn(const []);
      AppDependencies.certificatesRepository = _Certs(0);

      await tester.pumpWidget(_router('/profile'));
      await tester.pumpAndSettle();
      expect(_kpi(tester, 'Courses'), '0');
      expect(find.text('0% Learning Progress'), findsOneWidget);
    });

    testWidgets('figures stay blank when they fail to load', (tester) async {
      useViewport(tester, desktopSize);
      AppDependencies.learnRepository = _Learn(null);
      AppDependencies.certificatesRepository = _Certs(2);

      await tester.pumpWidget(_router('/profile'));
      await tester.pumpAndSettle();
      expect(_kpi(tester, 'Courses'), '–');
      expect(find.text('Learning Progress'), findsOneWidget);
    });
  });

  test('ProfileStats averages progress and counts completed courses', () {
    final s = ProfileStats.from([1, 1, 0.25, 0.75], 2);
    expect(s.courses, 4);
    expect(s.completed, 2);
    expect(s.certificates, 2);
    expect(s.progress, closeTo(0.75, 1e-9));
  });

  testWidgets('profile shows the signed-in user', (tester) async {
    useViewport(tester, mobileSize);
    await AppDependencies.authRepository
        .login(identifier: 'real@user.test', password: 'pw');

    await tester.pumpWidget(_router('/profile'));
    await tester.pumpAndSettle();
    // The e-mail shows in both the header and the account details.
    expect(find.text('real@user.test'), findsWidgets);
  });

  testWidgets('logout clears the session and opens login', (tester) async {
    useViewport(tester, mobileSize);
    await AppDependencies.authRepository
        .login(identifier: 'real@user.test', password: 'pw');

    await tester.pumpWidget(_router('/profile'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Logout'));
    await tester.tap(find.text('Logout'));
    await tester.pumpAndSettle();

    expect(find.text('LOGIN PAGE'), findsOneWidget);
    expect(await AppDependencies.authRepository.hasSession(), isFalse);
  });

  testWidgets('profile "My Courses" opens the learning list', (tester) async {
    useViewport(tester, mobileSize);

    await tester.pumpWidget(_router('/profile'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('My Courses'));
    await tester.tap(find.text('My Courses'));
    await tester.pumpAndSettle();
    expect(find.text('My Learning'), findsOneWidget);
  });

  testWidgets('learn lists enrolled courses and resumes a lesson',
      (tester) async {
    useViewport(tester, mobileSize);

    await tester.pumpWidget(_router('/learn'));
    await tester.pumpAndSettle();
    expect(find.text('My Learning'), findsOneWidget);
    expect(find.text('Go Backend Masterclass'), findsOneWidget);
    expect(find.text('68% เสร็จแล้ว'), findsOneWidget);

    await tester.tap(find.text('Go Backend Masterclass'));
    await tester.pumpAndSettle();
    expect(find.text('PLAYER lesson1'), findsOneWidget);
  });

  testWidgets('bottom navigation moves between tabs', (tester) async {
    useViewport(tester, mobileSize);

    await tester.pumpWidget(_router('/learn'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Explore'));
    await tester.pumpAndSettle();
    expect(find.text('EXPLORE PAGE'), findsOneWidget);
  });
}

String? _kpi(WidgetTester tester, String label) {
  final card =
      find.ancestor(of: find.text(label), matching: find.byType(KpiCard));
  final texts = find
      .descendant(of: card.first, matching: find.byType(Text))
      .evaluate()
      .map((e) => (e.widget as Text).data)
      .where((t) => t != label);
  return texts.isEmpty ? null : texts.first;
}

class _Learn implements LearnRepository {
  _Learn(this.progress);
  final List<double>? progress;

  @override
  bool get bundledOnly => false;

  @override
  Future<List<EnrolledCourse>> enrolled() async {
    final p = progress;
    if (p == null) throw Exception('offline');
    return [
      for (var i = 0; i < p.length; i++)
        enrolledFromJson(
            {'id': i + 1, 'title': 'C$i', 'progress': p[i] * 100}, i),
    ];
  }
}

class _Certs implements CertificatesRepository {
  _Certs(this.count);
  final int count;

  @override
  bool get bundledOnly => false;

  @override
  Future<List<CertificateEntry>> list() async => [
        for (var i = 0; i < count; i++)
          CertificateEntry(course: 'C$i', issued: '1 ม.ค. 2569', code: 'X$i'),
      ];

  @override
  Future<Uint8List?> downloadPdf(int id) async => null;
}
