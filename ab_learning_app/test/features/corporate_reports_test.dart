import 'package:ab_learning_app/features/corporate/application/corporate_controller.dart';
import 'package:ab_learning_app/features/corporate/models/corporate_dashboard.dart';
import 'package:ab_learning_app/features/corporate/presentation/corporate_workflows.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_helpers.dart';

void main() {
  test('parses the real API response, including older servers', () {
    final d = CorporateDashboard.fromJson({
      'organization': 'Acme',
      'organization_name': 'Acme Co., Ltd.',
      'kpis': <dynamic>[],
      'employee_count': 4,
      'registered_employees': 3,
      'training_budget': 1250.5,
      'active_learners': 2,
      'completion_rate_pct': 33.3,
      'training_hours': 7.5,
      'enrollments': 6,
    });
    expect(d.organizationName, 'Acme Co., Ltd.');
    expect(d.trainingBudget, 1250.5);
    expect(d.enrollments, 6);

    // A server from before these fields existed: no crash, zeros.
    final old = CorporateDashboard.fromJson({
      'organization': 'Acme',
      'kpis': <dynamic>[],
    });
    expect(old.organizationName, 'Acme');
    expect(old.registeredEmployees, 0);
  });

  testWidgets('reports show live figures', (t) async {
    useViewport(t, mobileSize);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          corporateDashboardProvider.overrideWith(
            (ref) async => const CorporateDashboard(
              organizationName: 'Acme',
              employeeCount: 4,
              registeredEmployees: 3,
              trainingBudget: 300,
              activeLearners: 2,
              completionRatePct: 33.3,
              trainingHours: 7.5,
              enrollments: 6,
            ),
          ),
        ],
        child: const MaterialApp(home: CorporateReportsScreen()),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('33%'), findsOneWidget);
    expect(find.text('จากพนักงานที่ลงทะเบียน 3 คน'), findsOneWidget);
    expect(find.text('7.5 ชม.'), findsOneWidget);
    expect(find.text('฿300'), findsOneWidget);
    expect(find.textContaining('ตัวอย่าง'), findsNothing);
  });
}
