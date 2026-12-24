import 'package:ab_learning_app/core/di/app_dependencies.dart';
import 'package:ab_learning_app/core/events/learning_events.dart';
import 'package:ab_learning_app/features/catalog/data/catalog_models.dart';
import 'package:ab_learning_app/features/catalog/data/catalog_repository.dart';
import 'package:ab_learning_app/features/home/models/home_feed.dart';
import 'package:ab_learning_app/features/home/presentation/hifi_home_screen.dart';
import 'package:ab_learning_app/features/home/presentation/home_sample_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/test_helpers.dart';

/// Counts how often Home asks the server for its feed.
class _CountingCatalog implements CatalogRepository {
  int homeCalls = 0;

  /// What the feed returns; null is "the server could not be read".
  HomeFeed? feed;

  @override
  bool get bundledOnly => false;

  @override
  Future<HomeFeed?> homeFeed() async {
    homeCalls++;
    return feed;
  }

  @override
  Future<CatalogCourse?> course(String id) async => null;

  @override
  Future<List<CatalogSection>?> curriculum(String courseId) async => null;

  @override
  Future<LessonDetail?> lesson(String id) async => null;

  @override
  Future<bool> saveProgress(
    String lessonId, {
    required int watchedSeconds,
    required String status,
  }) async =>
      false;
}

void main() {
  installMockAuth();

  testWidgets('switching tabs keeps Home alive and does not refetch',
      (tester) async {
    final catalog = _CountingCatalog();
    AppDependencies.catalogRepository = catalog;
    useViewport(tester, mobileSize);

    // Same structure as the learner tabs in AppRouter.
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => shell,
          branches: [
            StatefulShellBranch(routes: [
              GoRoute(
                path: '/home',
                builder: (_, __) => const HifiHomeScreen(),
              ),
            ]),
            StatefulShellBranch(routes: [
              GoRoute(
                path: '/explore',
                builder: (_, __) => const Scaffold(body: Text('EXPLORE TAB')),
              ),
            ]),
          ],
        ),
      ],
    );

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(catalog.homeCalls, 1);

    router.go('/explore');
    await tester.pumpAndSettle();
    expect(find.text('EXPLORE TAB'), findsOneWidget);

    router.go('/home');
    await tester.pumpAndSettle();
    expect(find.text('EXPLORE TAB'), findsNothing);
    expect(catalog.homeCalls, 1, reason: 'Home must not reload on tab switch');
  });

  testWidgets('Home reloads after a lesson is completed or a course bought',
      (tester) async {
    final catalog = _CountingCatalog()
      ..feed = const HomeFeed(
        greetingName: 'Before',
        continueLearning: [],
        recommended: [],
        live: [],
        careerPathProgressPct: 10,
      );
    AppDependencies.catalogRepository = catalog;
    useViewport(tester, desktopSize);
    await tester.pumpWidget(const MaterialApp(home: HifiHomeScreen()));
    await tester.pumpAndSettle();
    expect(find.text('10%'), findsOneWidget);

    catalog.feed = const HomeFeed(
      greetingName: 'After',
      continueLearning: [],
      recommended: [],
      live: [],
      careerPathProgressPct: 50,
    );
    LearningEvents.notifyChanged();
    await tester.pumpAndSettle();
    expect(catalog.homeCalls, 2);
    expect(find.text('50%'), findsOneWidget);

    // A reload that fails keeps what Home shows.
    catalog.feed = null;
    LearningEvents.notifyChanged();
    await tester.pumpAndSettle();
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('โหลดหน้าแรกไม่สำเร็จ'), findsNothing);
  });

  group('Home without its feed', () {
    testWidgets('shows a retry, not the demo lessons', (tester) async {
      final catalog = _CountingCatalog();
      AppDependencies.catalogRepository = catalog;
      useViewport(tester, mobileSize);
      await tester.pumpWidget(const MaterialApp(home: HifiHomeScreen()));
      await tester.pumpAndSettle();

      expect(find.text('โหลดหน้าแรกไม่สำเร็จ'), findsOneWidget);
      expect(find.textContaining(HomeSampleData.continueTitle), findsNothing);

      catalog.feed = const HomeFeed(
        greetingName: 'Real',
        continueLearning: [],
        recommended: [],
        live: [],
        careerPathProgressPct: 10,
      );
      await tester.tap(find.text('ลองอีกครั้ง'));
      await tester.pumpAndSettle();
      expect(find.text('โหลดหน้าแรกไม่สำเร็จ'), findsNothing);
      expect(catalog.homeCalls, 2);
    });

    testWidgets('shows no made-up coin balance', (tester) async {
      final catalog = _CountingCatalog()
        ..feed = const HomeFeed(
          greetingName: 'Real',
          continueLearning: [],
          recommended: [],
          live: [],
          careerPathProgressPct: 0,
        );
      AppDependencies.catalogRepository = catalog;
      useViewport(tester, mobileSize);
      await tester.pumpWidget(const MaterialApp(home: HifiHomeScreen()));
      await tester.pumpAndSettle();
      expect(find.textContaining('🪙'), findsNothing);
      expect(find.textContaining('2,450'), findsNothing);
    });

    testWidgets('desktop shows the learner\'s courses in progress',
        (tester) async {
      final catalog = _CountingCatalog()
        ..feed = const HomeFeed(
          greetingName: 'Real',
          continueLearning: [
            CourseSummary(
              id: 12,
              title: 'UX Research',
              instructorName: 'A',
              progressPct: 20,
            ),
            CourseSummary(
              id: 13,
              title: 'Flutter',
              instructorName: 'B',
              progressPct: 62,
            ),
          ],
          recommended: [],
          live: [],
          careerPathProgressPct: 41,
        );
      AppDependencies.catalogRepository = catalog;
      useViewport(tester, desktopSize);
      await tester.pumpWidget(const MaterialApp(home: HifiHomeScreen()));
      await tester.pumpAndSettle();

      expect(find.text('UX Research'), findsOneWidget);
      expect(find.text('Flutter'), findsOneWidget);
      expect(find.text('62% เสร็จแล้ว'), findsOneWidget);
      // The figure is the average of the learner's courses, labelled so.
      expect(find.text('ความคืบหน้าการเรียนเฉลี่ย'), findsOneWidget);
      expect(find.text('41%'), findsOneWidget);
      expect(find.text('Career Path Progress'), findsNothing);
    });
  });
}
