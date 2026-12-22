import 'package:ab_learning_app/core/di/providers.dart';
import 'package:ab_learning_app/core/navigation/role_menus.dart';
import 'package:ab_learning_app/data/mock/current_user.dart';
import 'package:ab_learning_app/features/corporate/presentation/corporate_workflows.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/fake_backend.dart';
import '../helpers/test_helpers.dart';

/// Corporate employees and learning paths screens driven end to end through
/// the real DioApiClient against a fake Go API.
Future<void> _pump(WidgetTester t, FakeBackend backend, Widget screen) async {
  useViewport(t, mobileSize);
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, __) => screen),
      GoRoute(
        path: '/corporate/learning-paths/:id',
        builder: (_, state) => Scaffold(
          body: Text('path ${state.pathParameters['id']}: ${state.extra}'),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await t.pumpWidget(
    ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(backend.client())],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  tearDown(CurrentUser.logout);

  group('CorporateEmployeesScreen', () {
    late FakeBackend backend;
    late List<Map<String, Object?>> employees;

    setUp(() {
      CurrentUser.loginAs(AppRole.corpAdmin);
      backend = FakeBackend();
      employees = [
        {
          'id': 11,
          'name': 'Narin',
          'email': 'narin@abc.co',
          'department': 'Engineering',
          'status': 'active',
        },
        {
          'id': 12,
          'name': 'Pim',
          'email': 'pim@abc.co',
          'department': 'Design',
          'status': 'inactive',
        },
      ];
      backend
        ..on('GET', '/corporate/employees', (r) {
          final q = (r.queryParameters['q'] as String? ?? '').toLowerCase();
          final dept = r.queryParameters['department'] as String?;
          return FakeReply(
            employees
                .where((e) => '${e['name']}'.toLowerCase().contains(q))
                .where((e) => dept == null || e['department'] == dept)
                .toList(),
          );
        })
        ..on('POST', '/corporate/employees', (r) {
          final body = FakeBackend.bodyOf(r)! as Map;
          employees.add({
            'id': 13,
            'name': null,
            'email': body['email'],
            'department': body['department'],
            'status': 'active',
          });
          return const FakeReply({'id': 13}, 201);
        })
        ..on('PUT', '/corporate/employees/12', (r) {
          employees[1] = {
            ...employees[1],
            ...FakeBackend.bodyOf(r)! as Map<String, Object?>,
          };
          return const FakeReply(null, 204);
        });
    });

    testWidgets('lists, searches and filters by department', (t) async {
      await _pump(t, backend, const CorporateEmployeesScreen());

      expect(find.text('2 คน · สิทธิ์ จัดการ'), findsOneWidget);
      expect(find.text('narin@abc.co · Engineering'), findsOneWidget);
      // The first load sends no empty filters.
      expect(backend.requests.first.queryParameters, isEmpty);

      final designChip = find.widgetWithText(ChoiceChip, 'Design');
      await t.scrollUntilVisible(
        designChip,
        100,
        scrollable: find
            .descendant(
              of: find.byType(ListView).last,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await t.tap(designChip);
      await t.pumpAndSettle();
      expect(backend.last.queryParameters, {'department': 'Design'});
      expect(find.text('Narin'), findsNothing);
      expect(find.text('Pim'), findsOneWidget);

      await t.enterText(find.byType(TextField), 'zz');
      await t.pumpAndSettle();
      expect(backend.last.queryParameters, {'q': 'zz', 'department': 'Design'});
      expect(find.text('ไม่พบพนักงาน'), findsOneWidget);
    });

    testWidgets('admin toggles an employee active', (t) async {
      await _pump(t, backend, const CorporateEmployeesScreen());

      final pimSwitch = find.byType(Switch).at(1);
      expect(t.widget<Switch>(pimSwitch).value, isFalse);
      await t.tap(pimSwitch);
      await t.pumpAndSettle();

      expect(
        FakeBackend.bodyOf(
            backend.sent('PUT', '/corporate/employees/12').single),
        {'status': 'active'},
      );
      expect(t.widget<Switch>(find.byType(Switch).at(1)).value, isTrue);
    });

    testWidgets('a refused status change is reported', (t) async {
      backend.reply(
        'PUT',
        '/corporate/employees/11',
        {'message': 'seat limit reached'},
        409,
      );
      await _pump(t, backend, const CorporateEmployeesScreen());

      await t.tap(find.byType(Switch).first);
      await t.pumpAndSettle();

      expect(
        find.text('เปลี่ยนสถานะไม่สำเร็จ: seat limit reached'),
        findsOneWidget,
      );
    });

    testWidgets('add employee validates the e-mail and sends the department',
        (t) async {
      await _pump(t, backend, const CorporateEmployeesScreen());

      await t.tap(find.text('เพิ่มพนักงาน'));
      await t.pumpAndSettle();
      final field = find.widgetWithText(TextField, 'อีเมลบริษัท');
      await t.enterText(field, 'not-an-email');
      await t.tap(find.widgetWithText(FilledButton, 'เพิ่มพนักงาน'));
      await t.pumpAndSettle();
      // Still open: an invalid address is never sent.
      expect(find.text('อีเมลบริษัท'), findsOneWidget);
      expect(backend.sent('POST', '/corporate/employees'), isEmpty);

      await t.enterText(field, ' new@abc.co ');
      await t.tap(find.text('Engineering').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Sales').last);
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'เพิ่มพนักงาน'));
      await t.pumpAndSettle();

      expect(
        FakeBackend.bodyOf(backend.sent('POST', '/corporate/employees').single),
        {
          'email': 'new@abc.co',
          'department': 'Sales',
          'role_in_org': 'employee'
        },
      );
      expect(find.text('3 คน · สิทธิ์ จัดการ'), findsOneWidget);
      // No name yet: the tile falls back to a generic label.
      expect(find.text('ผู้เรียน'), findsOneWidget);
    });

    testWidgets('cancelling add sends nothing; a server refusal is reported',
        (t) async {
      backend.reply(
        'POST',
        '/corporate/employees',
        {'code': 'DUPLICATE', 'message': 'already a member'},
        409,
      );
      await _pump(t, backend, const CorporateEmployeesScreen());

      await t.tap(find.text('เพิ่มพนักงาน'));
      await t.pumpAndSettle();
      await t.tap(find.text('ยกเลิก'));
      await t.pumpAndSettle();
      expect(backend.sent('POST', '/corporate/employees'), isEmpty);

      await t.tap(find.text('เพิ่มพนักงาน'));
      await t.pumpAndSettle();
      await t.enterText(
        find.widgetWithText(TextField, 'อีเมลบริษัท'),
        'narin@abc.co',
      );
      await t.tap(find.widgetWithText(FilledButton, 'เพิ่มพนักงาน'));
      await t.pumpAndSettle();

      expect(
        find.text('เพิ่มพนักงานไม่สำเร็จ: already a member'),
        findsOneWidget,
      );
    });

    testWidgets('a manager sees status read-only and cannot add', (t) async {
      CurrentUser.loginAs(AppRole.corpManager);
      await _pump(t, backend, const CorporateEmployeesScreen());

      expect(find.text('2 คน · สิทธิ์ ดูอย่างเดียว'), findsOneWidget);
      expect(find.byType(Switch), findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.text('ใช้งานอยู่'), findsOneWidget);
      expect(find.text('ปิดใช้งาน'), findsOneWidget);
    });

    testWidgets('load failure offers retry', (t) async {
      backend.offline = true;
      await _pump(t, backend, const CorporateEmployeesScreen());
      expect(find.textContaining('โหลดพนักงานไม่สำเร็จ'), findsOneWidget);

      backend.offline = false;
      await t.tap(find.text('ลองอีกครั้ง'));
      await t.pumpAndSettle();
      expect(find.text('Narin'), findsOneWidget);
    });
  });

  group('CorporateLearningPathsScreen', () {
    late FakeBackend backend;
    late List<Map<String, Object?>> paths;

    setUp(() {
      CurrentUser.loginAs(AppRole.corpAdmin);
      backend = FakeBackend();
      paths = [
        {
          'id': 4,
          'name': 'Cloud Foundations',
          'goal': 'AWS ready',
          'courses': [
            {'id': 1},
            {'id': 2},
          ],
        },
      ];
      backend
        ..on('GET', '/corporate/learning-paths', (_) => FakeReply(paths))
        ..reply('GET', '/courses', [
          {'id': 1, 'title': 'Go Basics'},
          {'id': 2, 'title': 'Cloud 101'},
        ])
        ..on('POST', '/corporate/learning-paths', (r) {
          final body = FakeBackend.bodyOf(r)! as Map;
          paths.add({
            'id': 5,
            'name': body['name'],
            'goal': body['goal'],
            'courses': [
              for (final id in body['course_ids'] as List) {'id': id},
            ],
          });
          return const FakeReply({'id': 5}, 201);
        });
    });

    testWidgets('lists paths and opens the assignees page', (t) async {
      await _pump(t, backend, const CorporateLearningPathsScreen());

      expect(find.text('Cloud Foundations'), findsOneWidget);
      expect(find.text('2 คอร์ส · AWS ready'), findsOneWidget);

      await t.tap(find.byTooltip('ผู้ได้รับมอบหมาย'));
      await t.pumpAndSettle();
      expect(find.text('path 4: Cloud Foundations'), findsOneWidget);
    });

    testWidgets('create path needs a name and sends the chosen course',
        (t) async {
      await _pump(t, backend, const CorporateLearningPathsScreen());

      await t.tap(find.text('สร้างเส้นทาง'));
      await t.pumpAndSettle();
      expect(find.text('สร้าง Learning Path'), findsOneWidget);

      // Empty name: stays open, nothing sent.
      await t.tap(find.widgetWithText(FilledButton, 'สร้างเส้นทาง'));
      await t.pumpAndSettle();
      expect(backend.sent('POST', '/corporate/learning-paths'), isEmpty);

      await t.enterText(
        find.widgetWithText(TextField, 'ชื่อเส้นทางการเรียน'),
        'Onboarding',
      );
      await t.tap(find.text('Go Basics').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Cloud 101').last);
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'สร้างเส้นทาง'));
      await t.pumpAndSettle();

      expect(
        FakeBackend.bodyOf(
          backend.sent('POST', '/corporate/learning-paths').single,
        ),
        {
          'name': 'Onboarding',
          'goal': '',
          'course_ids': [2],
        },
      );
      expect(find.text('Onboarding'), findsOneWidget);
    });

    testWidgets('no published courses: explains instead of opening a form',
        (t) async {
      backend.reply('GET', '/courses', <Object>[]);
      await _pump(t, backend, const CorporateLearningPathsScreen());

      await t.tap(find.text('สร้างเส้นทาง'));
      await t.pumpAndSettle();

      expect(
        find.text('ยังไม่มีคอร์สที่เผยแพร่ให้เพิ่มในเส้นทาง'),
        findsOneWidget,
      );
      expect(find.text('สร้าง Learning Path'), findsNothing);
    });

    testWidgets('course list and create failures are reported', (t) async {
      backend.reply('GET', '/courses', {'message': 'catalog down'}, 503);
      await _pump(t, backend, const CorporateLearningPathsScreen());

      await t.tap(find.text('สร้างเส้นทาง'));
      await t.pumpAndSettle();
      expect(
        find.text('โหลดรายการคอร์สไม่สำเร็จ: catalog down'),
        findsOneWidget,
      );
      // Let that SnackBar time out so the next one is shown.
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();

      backend
        ..reply('GET', '/courses', [
          {'id': 1, 'title': 'Go Basics'},
        ])
        ..reply(
          'POST',
          '/corporate/learning-paths',
          {'message': 'name taken'},
          409,
        );
      await t.tap(find.text('สร้างเส้นทาง'));
      await t.pumpAndSettle();
      await t.enterText(
        find.widgetWithText(TextField, 'ชื่อเส้นทางการเรียน'),
        'Dup',
      );
      await t.tap(find.widgetWithText(FilledButton, 'สร้างเส้นทาง'));
      await t.pumpAndSettle();
      expect(find.text('สร้างเส้นทางไม่สำเร็จ: name taken'), findsOneWidget);
    });

    testWidgets('only a corporate admin can create; empty and error states',
        (t) async {
      CurrentUser.loginAs(AppRole.corpManager);
      paths.clear();
      backend.offline = true;
      await _pump(t, backend, const CorporateLearningPathsScreen());

      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.textContaining('โหลดเส้นทางไม่สำเร็จ'), findsOneWidget);

      backend.offline = false;
      await t.tap(find.text('ลองอีกครั้ง'));
      await t.pumpAndSettle();
      expect(find.text('ยังไม่มี Learning Path'), findsOneWidget);
    });
  });
}
