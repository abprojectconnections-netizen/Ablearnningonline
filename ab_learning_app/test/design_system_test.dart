// The app has one design system and one menu: every role gets the same
// chrome, every menu entry opens its page, and logout really signs out.
import 'package:ab_learning_app/core/di/app_dependencies.dart';
import 'package:ab_learning_app/core/di/providers.dart';
import 'package:ab_learning_app/core/navigation/role_menus.dart';
import 'package:ab_learning_app/core/router/app_router.dart';
import 'package:ab_learning_app/core/theme/colors.dart';
import 'package:ab_learning_app/core/theme/hifi_theme.dart';
import 'package:ab_learning_app/core/widgets/app_bottom_nav.dart';
import 'package:ab_learning_app/core/widgets/app_sidebar.dart';
import 'package:ab_learning_app/core/widgets/app_state_view.dart';
import 'package:ab_learning_app/core/widgets/hifi_button.dart';
import 'package:ab_learning_app/core/widgets/role_scaffold.dart';
import 'package:ab_learning_app/core/widgets/status_labels.dart';
import 'package:ab_learning_app/core/widgets/status_pill.dart';
import 'package:ab_learning_app/data/mock/current_user.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers/fake_backend.dart';
import 'helpers/test_helpers.dart';

const _roles = [
  AppRole.learner,
  AppRole.instructor,
  AppRole.corpAdmin,
  AppRole.corpManager,
  AppRole.employer,
  AppRole.admin,
];

/// Every menu page of [role] as a stub inside the real shell.
Widget _shell(AppRole role) {
  final router = GoRouter(
    initialLocation: homeRouteForRole(role),
    routes: [
      GoRoute(path: '/login', builder: (_, __) => const Text('LOGIN PAGE')),
      for (final item in sidebarFor(role))
        GoRoute(
          path: item.route,
          builder: (_, __) => RoleScaffold(
            role: role,
            activeRoute: item.route,
            child: Text('Screen ${item.route}'),
          ),
        ),
    ],
  );
  addTearDown(router.dispose);
  return MaterialApp.router(theme: HifiTheme.light, routerConfig: router);
}

void main() {
  installMockAuth();
  tearDown(CurrentUser.logout);

  for (final role in _roles) {
    testWidgets('${role.name}: the desktop sidebar opens every module',
        (tester) async {
      useViewport(tester, desktopSize);
      await tester.pumpWidget(_shell(role));
      await tester.pumpAndSettle();
      for (final item in sidebarFor(role)) {
        await tester.tap(find.widgetWithText(AppMenuEntry, item.label));
        await tester.pumpAndSettle();
        expect(find.text('Screen ${item.route}'), findsOneWidget);
        final entry = tester.widget<AppMenuEntry>(
          find.widgetWithText(AppMenuEntry, item.label),
        );
        expect(entry.active, isTrue, reason: '${item.label} not highlighted');
      }
    });

    testWidgets('${role.name}: the mobile bar has five tabs', (tester) async {
      useViewport(tester, mobileSize);
      await tester.pumpWidget(_shell(role));
      await tester.pumpAndSettle();
      final bar = tester.widget<AppBottomNav>(find.byType(AppBottomNav));
      expect(bar.items, hasLength(5));
      expect(tester.takeException(), isNull);
    });
  }

  for (final role in _roles) {
    testWidgets('${role.name}: the app router has a page for every entry',
        (tester) async {
      useViewport(tester, desktopSize);
      CurrentUser.loginAs(role);
      // No API: pages show their error or offline state inside the shell.
      final backend = FakeBackend()..offline = true;
      final router = AppRouter().router;
      addTearDown(router.dispose);
      router.go(homeRouteForRole(role));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiClientProvider.overrideWithValue(backend.client())],
          child: MaterialApp.router(
            theme: HifiTheme.light,
            routerConfig: router,
          ),
        ),
      );
      for (final item in sidebarFor(role)) {
        router.go(item.route);
        await tester.pumpAndSettle();
        final active = tester
            .widgetList<AppMenuEntry>(find.byType(AppMenuEntry))
            .where((e) => e.active)
            .map((e) => e.item.route);
        expect(active, [item.route]);
        expect(tester.takeException(), isNull, reason: item.route);
      }
    });
  }

  testWidgets('logout in a business shell ends the session', (tester) async {
    useViewport(tester, mobileSize);
    await AppDependencies.authRepository
        .login(identifier: 'admin@user.test', password: 'pw');
    CurrentUser.loginAs(AppRole.admin);
    await tester.pumpWidget(_shell(AppRole.admin));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('ออกจากระบบ'));
    await tester.pumpAndSettle();

    expect(find.text('LOGIN PAGE'), findsOneWidget);
    expect(await AppDependencies.authRepository.hasSession(), isFalse);
    expect(CurrentUser.role, AppRole.learner);
  });

  testWidgets('AppButton and Material buttons share height and colour',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: HifiTheme.light,
        home: Scaffold(
          body: Column(
            children: [
              AppButton.primary(label: 'A', onPressed: () {}),
              FilledButton(onPressed: () {}, child: const Text('B')),
              ElevatedButton(onPressed: () {}, child: const Text('C')),
              AppButton.secondary(label: 'D', onPressed: () {}),
              OutlinedButton(onPressed: () {}, child: const Text('E')),
            ],
          ),
        ),
      ),
    );
    Material surface(String label) => tester.widget<Material>(
          find
              .ancestor(of: find.text(label), matching: find.byType(Material))
              .first,
        );
    double height(String label) => tester
        .getSize(find
            .ancestor(of: find.text(label), matching: find.byType(Material))
            .first)
        .height;
    for (final label in ['A', 'B', 'C']) {
      expect(surface(label).color, AppColors.primary, reason: label);
    }
    expect({for (final l in 'ABCDE'.split('')) height(l)}, {44.0});
    final shapes = {for (final l in 'ABC'.split('')) surface(l).shape};
    expect(shapes, hasLength(1));
  });

  testWidgets('AppStateView: error retries, empty offers an action',
      (tester) async {
    var retries = 0;
    var actions = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              AppStateView.error(message: 'E', onRetry: () => retries++),
              AppStateView.empty(
                message: 'N',
                actionLabel: 'เพิ่ม',
                onAction: () => actions++,
              ),
              const AppStateView.empty(message: 'plain'),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('ลองอีกครั้ง'));
    await tester.tap(find.text('เพิ่ม'));
    expect((retries, actions), (1, 1));
    expect(find.byType(AppButton), findsNWidgets(2));
  });

  test('statuses read the same in every module', () {
    expect(courseStatusPill('pending_review').label, 'รอตรวจ');
    expect(courseStatusPill('rejected').variant, StatusPillVariant.error);
    expect(courseStatusPill('published').label, 'เผยแพร่แล้ว');
    expect(courseStatusPill('draft').label, 'ฉบับร่าง');
    expect(courseStatusPill('archived').label, 'เก็บถาวร');
    expect(courseStatusPill('new_state').label, 'new_state');
    expect(jobStatusPill('open').label, 'เปิดรับสมัคร');
    expect(jobStatusPill('closed').label, 'ปิดรับสมัคร');
    expect(jobStatusPill('new_state').label, 'new_state');
    expect(
      [
        for (final s in ['paid', 'pending', 'failed', 'cancelled', 'refunded'])
          paymentStatusLabel(s),
      ],
      ['ชำระแล้ว', 'รอชำระ', 'ไม่สำเร็จ', 'ยกเลิก', 'คืนเงินแล้ว'],
    );
    expect(paymentStatusLabel('new_state'), 'new_state');
  });
}
