import 'package:ab_learning_app/core/navigation/role_menus.dart';
import 'package:ab_learning_app/core/widgets/role_account_action.dart';
import 'package:ab_learning_app/data/mock/current_user.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

GoRouter _router(Widget action) => GoRouter(
      initialLocation: '/admin',
      routes: [
        GoRoute(
          path: '/admin',
          builder: (context, state) =>
              Scaffold(appBar: AppBar(actions: [action])),
        ),
        GoRoute(
          path: '/login',
          builder: (context, state) => const Scaffold(body: Text('Login')),
        ),
      ],
    );

void main() {
  tearDown(CurrentUser.logout);

  testWidgets('a real API build offers logout, not a role switch',
      (tester) async {
    CurrentUser.loginAs(AppRole.admin);
    var logoutCalls = 0;
    final router = _router(
      RoleAccountAction(
        demoMode: false,
        onLogout: (context) async {
          logoutCalls++;
          context.go('/login');
        },
      ),
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    expect(find.byTooltip('สลับบทบาท'), findsNothing);
    await tester.tap(find.byTooltip('ออกจากระบบ'));
    await tester.pumpAndSettle();

    expect(logoutCalls, 1);
    expect(find.text('Login'), findsOneWidget);
  });

  testWidgets('a failed logout says so and stays put', (tester) async {
    final router = _router(
      RoleAccountAction(
        demoMode: false,
        onLogout: (_) async => throw Exception('offline'),
      ),
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.byTooltip('ออกจากระบบ'));
    await tester.pumpAndSettle();

    expect(find.text('ออกจากระบบไม่สำเร็จ กรุณาลองอีกครั้ง'), findsOneWidget);
    expect(find.text('Login'), findsNothing);
  });

  testWidgets('the offline demo keeps the role switcher', (tester) async {
    final router = _router(const RoleAccountAction(demoMode: true));
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));

    expect(find.byTooltip('สลับบทบาท'), findsOneWidget);
    expect(find.byIcon(Icons.swap_horiz), findsOneWidget);
    expect(find.byTooltip('ออกจากระบบ'), findsNothing);
  });
}
