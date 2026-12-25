import 'package:ab_learning_app/core/di/app_dependencies.dart';
import 'package:ab_learning_app/core/events/learning_events.dart';
import 'package:ab_learning_app/features/catalog/data/catalog_models.dart';
import 'package:ab_learning_app/features/catalog/data/catalog_repository.dart';
import 'package:ab_learning_app/features/course/presentation/curriculum_screen.dart';
import 'package:ab_learning_app/features/course/presentation/hifi_course_detail_screen.dart';
import 'package:ab_learning_app/features/course/presentation/hifi_video_player_screen.dart';
import 'package:ab_learning_app/features/home/models/home_feed.dart';
import 'package:ab_learning_app/features/learn/data/learn_repository.dart';
import 'package:ab_learning_app/features/learn/presentation/learn_sample_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/test_helpers.dart';

/// A catalog that "has" course 7 / lessons 11 and 12, and records progress.
class _FakeCatalog implements CatalogRepository {
  final saved = <String>[];
  bool acceptProgress = true;

  /// When set, every read fails like a dropped connection.
  bool offline = false;

  /// When set, the second lesson is not a preview and has no video, the way
  /// the public curriculum sends a paid lesson.
  bool lockSecond = false;

  @override
  bool get bundledOnly => false;

  @override
  Future<HomeFeed?> homeFeed() async => null;

  @override
  Future<CatalogCourse?> course(String id) async {
    if (offline) throw Exception('offline');
    return _course(id);
  }

  CatalogCourse? _course(String id) => id == '7'
      ? const CatalogCourse(
          id: 7,
          title: 'Server Course',
          price: 1000,
          instructorName: 'Dr. Krit',
        )
      : null;

  @override
  Future<List<CatalogSection>?> curriculum(String courseId) async => [
        CatalogSection(
          id: 1,
          title: 'Intro',
          lessons: [
            const CatalogLesson(
              id: 11,
              title: 'Server Lesson One',
              durationSeconds: 90,
              isPreview: true,
            ),
            CatalogLesson(
              id: 12,
              title: 'Server Lesson Two',
              durationSeconds: 60,
              isPreview: !lockSecond,
            ),
          ],
        ),
      ];

  @override
  Future<LessonDetail?> lesson(String id) async {
    if (offline) throw Exception('offline');
    return _lesson(id);
  }

  LessonDetail? _lesson(String id) => switch (id) {
        '11' => const LessonDetail(
            id: 11,
            courseId: 7,
            title: 'Server Lesson One',
            durationSeconds: 90,
          ),
        '12' => const LessonDetail(
            id: 12,
            courseId: 7,
            title: 'Server Lesson Two',
            durationSeconds: 60,
          ),
        _ => null,
      };

  @override
  Future<bool> saveProgress(
    String lessonId, {
    required int watchedSeconds,
    required String status,
  }) async {
    saved.add('$lessonId:$status:$watchedSeconds');
    return acceptProgress;
  }
}

Widget _app(String initial) => MaterialApp.router(
      routerConfig: GoRouter(
        initialLocation: initial,
        routes: [
          GoRoute(
            path: '/course/:id',
            builder: (_, s) =>
                HifiCourseDetailScreen(courseId: s.pathParameters['id']!),
            routes: [
              GoRoute(
                path: 'curriculum',
                builder: (_, s) =>
                    CurriculumScreen(courseId: s.pathParameters['id']!),
              ),
            ],
          ),
          GoRoute(
            path: '/player/:id',
            builder: (_, s) =>
                HifiVideoPlayerScreen(lessonId: s.pathParameters['id']!),
          ),
        ],
      ),
    );

void main() {
  installMockAuth();

  late _FakeCatalog catalog;
  setUp(() {
    catalog = _FakeCatalog();
    AppDependencies.catalogRepository = catalog;
    AppDependencies.learnRepository = _FakeLearn(owned: false);
  });

  group('Course detail', () {
    testWidgets('a numeric id shows the server course', (tester) async {
      useViewport(tester, mobileSize);
      await tester.pumpWidget(_app('/course/7'));
      await tester.pumpAndSettle();

      expect(find.text('Server Course'), findsOneWidget);
      expect(find.text('Go Backend Professional'), findsNothing);
      expect(find.textContaining('Server Lesson One'), findsOneWidget);
      expect(find.textContaining('฿1,000'), findsWidgets);
    });

    testWidgets(
        'a server course that fails to load shows a retry, not the demo',
        (tester) async {
      catalog.offline = true;
      useViewport(tester, mobileSize);
      await tester.pumpWidget(_app('/course/7'));
      await tester.pumpAndSettle();

      expect(find.text('โหลดข้อมูลคอร์สไม่สำเร็จ'), findsOneWidget);
      expect(find.text('Go Backend Professional'), findsNothing);

      catalog.offline = false;
      await tester.tap(find.text('ลองอีกครั้ง'));
      await tester.pumpAndSettle();
      expect(find.text('Server Course'), findsWidgets);
    });

    testWidgets('a numeric id the server does not have is an error',
        (tester) async {
      useViewport(tester, mobileSize);
      await tester.pumpWidget(_app('/course/999'));
      await tester.pumpAndSettle();

      expect(find.text('โหลดข้อมูลคอร์สไม่สำเร็จ'), findsOneWidget);
      expect(find.text('Go Backend Professional'), findsNothing);
    });

    testWidgets('a text id keeps the bundled demo course', (tester) async {
      useViewport(tester, mobileSize);
      await tester.pumpWidget(_app('/course/go-backend'));
      await tester.pumpAndSettle();

      expect(find.text('Go Backend Professional'), findsOneWidget);
    });
  });

  group('Course detail for a course already bought', () {
    testWidgets('a guest or non-owner still sees the buy button and locks',
        (tester) async {
      catalog.lockSecond = true;
      useViewport(tester, mobileSize);
      await tester.pumpWidget(_app('/course/7'));
      await tester.pumpAndSettle();

      expect(find.textContaining('ซื้อคอร์สนี้เลย'), findsOneWidget);
      expect(find.textContaining('🔒'), findsOneWidget);
      expect(find.textContaining('คุณซื้อคอร์สนี้แล้ว'), findsNothing);
    });

    testWidgets('mobile: an owner who has not started gets เริ่มเรียน',
        (tester) async {
      catalog.lockSecond = true;
      AppDependencies.learnRepository = _FakeLearn(
        resumeRoute: '/course/7',
      );
      useViewport(tester, mobileSize);
      await tester.pumpWidget(_app('/course/7'));
      await tester.pumpAndSettle();

      expect(find.textContaining('ซื้อคอร์สนี้เลย'), findsNothing);
      expect(find.textContaining('฿1,000'), findsNothing);
      expect(find.textContaining('🔒'), findsNothing);
      expect(find.text('คุณซื้อคอร์สนี้แล้ว · เรียนไป 0%'), findsOneWidget);

      await tester.tap(find.text('เริ่มเรียน'));
      await tester.pumpAndSettle();
      final player = tester.widget<HifiVideoPlayerScreen>(
        find.byType(HifiVideoPlayerScreen),
      );
      expect(player.lessonId, '11');
    });

    testWidgets('desktop: an owner part-way through gets เรียนต่อ',
        (tester) async {
      catalog.lockSecond = true;
      AppDependencies.learnRepository = _FakeLearn(
        progress: 0.5,
        resumeRoute: '/player/12',
      );
      useViewport(tester, desktopSize);
      await tester.pumpWidget(_app('/course/7'));
      await tester.pumpAndSettle();

      expect(find.textContaining('ซื้อคอร์สนี้เลย'), findsNothing);
      expect(find.textContaining('🔒'), findsNothing);
      expect(find.text('คุณซื้อคอร์สนี้แล้ว · เรียนไป 50%'), findsOneWidget);

      await tester.tap(find.text('เรียนต่อ'));
      await tester.pumpAndSettle();
      final player = tester.widget<HifiVideoPlayerScreen>(
        find.byType(HifiVideoPlayerScreen),
      );
      expect(player.lessonId, '12');
    });

    testWidgets('continue opens the lesson after the last one completed',
        (tester) async {
      AppDependencies.learnRepository = _FakeLearn(
        progress: 0.5,
        resumeRoute: '/player/11',
      );
      useViewport(tester, mobileSize);
      await tester.pumpWidget(_app('/course/7'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('เรียนต่อ'));
      await tester.pumpAndSettle();
      final player = tester.widget<HifiVideoPlayerScreen>(
        find.byType(HifiVideoPlayerScreen),
      );
      expect(player.lessonId, '12');
    });

    testWidgets('coming back from a lesson shows the new progress',
        (tester) async {
      final learn = _FakeLearn(progress: 0.5, resumeRoute: '/player/12');
      AppDependencies.learnRepository = learn;
      useViewport(tester, desktopSize);
      await tester.pumpWidget(_app('/course/7'));
      await tester.pumpAndSettle();
      expect(find.text('คุณซื้อคอร์สนี้แล้ว · เรียนไป 50%'), findsOneWidget);

      await tester.tap(find.text('เรียนต่อ'));
      await tester.pumpAndSettle();
      learn.progress = 1;
      GoRouter.of(tester.element(find.byType(HifiVideoPlayerScreen))).pop();
      await tester.pumpAndSettle();

      expect(find.text('คุณซื้อคอร์สนี้แล้ว · เรียนไป 100%'), findsOneWidget);
    });

    testWidgets('my courses failing to load leaves the course to buy',
        (tester) async {
      AppDependencies.learnRepository = _FakeLearn(fail: true);
      useViewport(tester, mobileSize);
      await tester.pumpWidget(_app('/course/7'));
      await tester.pumpAndSettle();

      expect(find.text('Server Course'), findsWidgets);
      expect(find.textContaining('ซื้อคอร์สนี้เลย'), findsOneWidget);
    });
  });

  group('Video player', () {
    // These lessons belong to a course the learner owns.
    setUp(() => AppDependencies.learnRepository = _FakeLearn());

    testWidgets('a numeric id shows the server lesson', (tester) async {
      useViewport(tester, mobileSize);
      await tester.pumpWidget(_app('/player/11'));
      await tester.pumpAndSettle();

      expect(find.text('Server Lesson One'), findsWidgets);
      expect(find.textContaining('Server Lesson Two'), findsWidgets);
    });

    testWidgets(
        'a server lesson that fails to load shows a retry, not the demo',
        (tester) async {
      catalog.offline = true;
      useViewport(tester, mobileSize);
      await tester.pumpWidget(_app('/player/11'));
      await tester.pumpAndSettle();

      expect(find.text('โหลดบทเรียนไม่สำเร็จ'), findsOneWidget);
      expect(find.textContaining('REST API with Go'), findsNothing);
      expect(find.textContaining('JWT Authentication'), findsNothing);

      catalog.offline = false;
      await tester.tap(find.text('ลองอีกครั้ง'));
      await tester.pumpAndSettle();
      expect(find.text('Server Lesson One'), findsWidgets);
      expect(catalog.saved, isEmpty);
    });

    testWidgets('next saves progress, then opens the next lesson',
        (tester) async {
      useViewport(tester, mobileSize);
      await tester.pumpWidget(_app('/player/11'));
      await tester.pumpAndSettle();

      var events = 0;
      void count() => events++;
      LearningEvents.changed.addListener(count);
      addTearDown(() => LearningEvents.changed.removeListener(count));

      await tester.tap(find.textContaining('บทเรียนถัดไป'));
      await tester.pumpAndSettle();

      expect(catalog.saved, ['11:completed:90']);
      expect(find.text('Server Lesson Two'), findsWidgets);
      expect(events, 1, reason: 'Home and My Learning must hear about it');
    });

    testWidgets('desktop: next saves progress too, then opens the next lesson',
        (tester) async {
      useViewport(tester, desktopSize);
      await tester.pumpWidget(_app('/player/11'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('บทเรียนถัดไป: Server Lesson Two →'));
      await tester.pumpAndSettle();

      expect(catalog.saved, ['11:completed:90']);
      expect(find.text('▶ Server Lesson Two'), findsOneWidget);
    });

    testWidgets('the last lesson completes the course', (tester) async {
      useViewport(tester, mobileSize);
      await tester.pumpWidget(_app('/player/12'));
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('บทเรียนถัดไป'));
      await tester.pumpAndSettle();

      expect(catalog.saved, ['12:completed:60']);
      expect(find.text('เรียนครบทุกบทแล้ว!'), findsOneWidget);
    });

    testWidgets('a rejected save warns but still moves on', (tester) async {
      catalog.acceptProgress = false;
      useViewport(tester, mobileSize);
      await tester.pumpWidget(_app('/player/11'));
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('บทเรียนถัดไป'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('บันทึกความคืบหน้าไม่สำเร็จ'), findsOneWidget);
    });
  });

  group('Free preview for someone who has not bought the course', () {
    setUp(() => catalog.lockSecond = true);

    testWidgets('desktop: paid lessons show a lock and lead to buying',
        (tester) async {
      useViewport(tester, desktopSize);
      await tester.pumpWidget(_app('/player/11'));
      await tester.pumpAndSettle();

      expect(find.text('🔒 Server Lesson Two'), findsOneWidget);
      expect(find.text('ซื้อคอร์สเพื่อเรียนบทนี้'), findsOneWidget);

      await tester.tap(find.text('🔒 Server Lesson Two'));
      await tester.pumpAndSettle();
      final page = tester.widget<HifiCourseDetailScreen>(
        find.byType(HifiCourseDetailScreen),
      );
      expect(page.courseId, '7');
      expect(find.text('โหลดบทเรียนไม่สำเร็จ'), findsNothing);
    });

    testWidgets('mobile: next goes to the course page and saves nothing',
        (tester) async {
      useViewport(tester, mobileSize);
      await tester.pumpWidget(_app('/player/11'));
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('บทเรียนถัดไป'));
      await tester.pumpAndSettle();
      expect(find.byType(HifiCourseDetailScreen), findsOneWidget);
      expect(catalog.saved, isEmpty);
    });

    testWidgets('an owner sees no lock on the same lessons', (tester) async {
      AppDependencies.learnRepository = _FakeLearn();
      useViewport(tester, desktopSize);
      await tester.pumpWidget(_app('/player/11'));
      await tester.pumpAndSettle();

      expect(find.textContaining('🔒'), findsNothing);
      expect(find.text('Server Lesson Two'), findsOneWidget);
    });
  });

  group('Lesson error page', () {
    testWidgets('has a back arrow that can be seen', (tester) async {
      useViewport(tester, mobileSize);
      await tester.pumpWidget(_app('/course/7'));
      await tester.pumpAndSettle();
      GoRouter.of(tester.element(find.byType(HifiCourseDetailScreen)))
          .push('/player/999');
      await tester.pumpAndSettle();

      expect(find.text('โหลดบทเรียนไม่สำเร็จ'), findsOneWidget);
      expect(find.byType(BackButton), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Server Course'), findsWidgets);
    });
  });

  group('Curriculum', () {
    // After buying a server course the app opens its curriculum; it used to
    // show the bundled sample course instead.
    testWidgets('a numeric id lists the server lessons', (tester) async {
      useViewport(tester, mobileSize);
      await tester.pumpWidget(_app('/course/7/curriculum'));
      await tester.pumpAndSettle();

      expect(find.text('Server Course'), findsOneWidget);
      expect(find.text('Server Lesson One'), findsOneWidget);
      expect(find.text('1:30'), findsOneWidget);
      expect(find.textContaining('บทเรียนที่เรียนจบ'), findsNothing);

      await tester.tap(find.text('Server Lesson One'));
      await tester.pumpAndSettle();
      expect(find.byType(HifiVideoPlayerScreen), findsOneWidget);
    });

    testWidgets('a text id keeps the bundled demo course', (tester) async {
      useViewport(tester, mobileSize);
      await tester.pumpWidget(_app('/course/c1/curriculum'));
      await tester.pumpAndSettle();
      expect(find.textContaining('บทเรียนที่เรียนจบ'), findsOneWidget);
    });
  });

  group('Player sidebar on desktop', () {
    testWidgets('shows the real course, progress and lessons', (tester) async {
      AppDependencies.learnRepository = _FakeLearn(progress: 0.25);
      useViewport(tester, desktopSize);
      await tester.pumpWidget(_app('/player/11'));
      await tester.pumpAndSettle();

      expect(find.text('Server Course'), findsOneWidget);
      expect(find.text('25% เสร็จแล้ว'), findsOneWidget);
      expect(find.text('▶ Server Lesson One'), findsOneWidget);
      expect(find.text('Server Lesson Two'), findsWidgets);
      expect(find.text('1:00'), findsOneWidget);
      // None of the mockup's sidebar or its dead tabs.
      expect(find.text('Go Backend Professional'), findsNothing);
      expect(find.text('68% เสร็จแล้ว'), findsNothing);
      expect(find.text('🔒 Production Deployment'), findsNothing);
      expect(find.text('18:02'), findsNothing);
      expect(find.text('Transcript'), findsNothing);

      await tester.tap(find.text('Server Lesson Two').last);
      await tester.pumpAndSettle();
      expect(find.text('▶ Server Lesson Two'), findsOneWidget);
    });

    testWidgets('leaves progress out when it cannot be read', (tester) async {
      AppDependencies.learnRepository = _FakeLearn(fail: true);
      useViewport(tester, desktopSize);
      await tester.pumpWidget(_app('/player/11'));
      await tester.pumpAndSettle();

      expect(find.text('Server Course'), findsOneWidget);
      expect(find.textContaining('เสร็จแล้ว'), findsNothing);
      expect(find.text('▶ Server Lesson One'), findsOneWidget);
    });
  });
}

class _FakeLearn implements LearnRepository {
  _FakeLearn({
    this.progress = 0,
    this.fail = false,
    this.owned = true,
    this.resumeRoute,
  });
  double progress;
  final bool fail;

  /// False: the learner owns no course.
  final bool owned;
  final String? resumeRoute;

  @override
  bool get bundledOnly => false;

  @override
  Future<List<EnrolledCourse>> enrolled() async {
    if (fail) throw Exception('offline');
    if (!owned) return const [];
    return [
      EnrolledCourse(
        id: '7',
        title: 'Server Course',
        progress: progress,
        resumeRoute: resumeRoute,
        gradient: const LinearGradient(colors: [Colors.blue, Colors.indigo]),
      ),
    ];
  }
}
