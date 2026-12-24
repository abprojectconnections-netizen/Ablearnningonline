import 'package:ab_learning_app/core/di/providers.dart';
import 'package:ab_learning_app/core/navigation/role_menus.dart';
import 'package:ab_learning_app/data/mock/current_user.dart';
import 'package:ab_learning_app/features/corporate/presentation/corporate_dashboard_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(CurrentUser.logout);

  for (final role in [AppRole.corpAdmin, AppRole.corpManager]) {
    testWidgets('${labelFor(role)} sees only the actions the API allows',
        (tester) async {
      CurrentUser.loginAs(role);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            corporateDashboardProvider.overrideWith(
              (ref) async => {'kpis': <dynamic>[], 'departments': <dynamic>[]},
            ),
          ],
          child: const MaterialApp(home: CorporateDashboardScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('สร้างเส้นทางการเรียน'),
        role == AppRole.corpAdmin ? findsOneWidget : findsNothing,
      );
    });
  }
}
