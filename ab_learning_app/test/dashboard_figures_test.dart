// The figure cards of every business dashboard follow one rule: Thai labels
// and baht amounts with thousands separators.
import 'package:ab_learning_app/core/di/providers.dart';
import 'package:ab_learning_app/core/format/baht.dart';
import 'package:ab_learning_app/core/network/mock_api_client.dart';
import 'package:ab_learning_app/core/theme/hifi_theme.dart';
import 'package:ab_learning_app/core/widgets/kpi_card.dart';
import 'package:ab_learning_app/features/admin/presentation/admin_dashboard_screen.dart';
import 'package:ab_learning_app/features/corporate/presentation/corporate_dashboard_screen.dart';
import 'package:ab_learning_app/features/employer/presentation/employer_dashboard_screen.dart';
import 'package:ab_learning_app/features/instructor/presentation/instructor_dashboard_screen.dart';
import 'package:ab_learning_app/features/instructor/presentation/instructor_revenue_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/test_helpers.dart';

class _FakeApi extends MockApiClient {
  @override
  Future<Map<String, dynamic>> getAdminDashboard() async =>
      {'users_total': 6, 'revenue': 12500, 'gmv': 1234567.5};

  @override
  Future<Map<String, dynamic>> getInstructorDashboard() async =>
      {'revenue_total': 12500, 'top_courses': <dynamic>[]};

  @override
  Future<Map<String, dynamic>> getCorporateDashboard() async => {
        'registered_employees': 2,
        'completion_rate_pct': 68.0,
        'training_budget': 12500,
        'departments': <dynamic>[
          {'department': 'Unassigned', 'avg_progress': 40},
        ],
      };

  @override
  Future<Map<String, dynamic>> getInstructorRevenue() async =>
      {'gross': 12500, 'payouts': <dynamic>[]};
}

Future<Map<String, String>> _figures(WidgetTester t, Widget screen) async {
  useViewport(t, const Size(1280, 1200));
  await t.pumpWidget(ProviderScope(
    overrides: [apiClientProvider.overrideWithValue(_FakeApi())],
    child: MaterialApp(theme: HifiTheme.light, home: screen),
  ));
  await t.pumpAndSettle();
  return {
    for (final card in t.widgetList<KpiCard>(find.byType(KpiCard)))
      card.stat.label: card.stat.value,
  };
}

void main() {
  const screens = <String, (Widget, String?)>{
    'admin': (AdminDashboardScreen(), 'ยอดรับชำระสุทธิ'),
    'instructor': (InstructorDashboardScreen(), 'รายได้'),
    'instructor revenue': (InstructorRevenueScreen(), 'ยอดขายรวม'),
    'corporate': (CorporateDashboardScreen(), 'งบฝึกอบรมคงเหลือ'),
    'employer': (EmployerDashboardScreen(), null),
  };

  for (final MapEntry(key: name, value: (screen, money)) in screens.entries) {
    testWidgets('$name: Thai labels and grouped baht', (t) async {
      final figures = await _figures(t, screen);
      expect(figures, isNotEmpty);
      for (final label in figures.keys) {
        expect(label, isNot(matches(RegExp('[A-Za-z]'))));
      }
      if (money != null) expect(figures[money], '฿12,500');
    });
  }

  testWidgets('admin: total sales are grouped too', (t) async {
    await _figures(t, const AdminDashboardScreen());
    expect(find.text('มูลค่าการขายรวม: ฿1,234,567.50'), findsOneWidget);
  });

  testWidgets('corporate: staff without a department read in Thai', (t) async {
    await _figures(t, const CorporateDashboardScreen());
    expect(find.text('ไม่ระบุแผนก'), findsOneWidget);
  });

  test('formatBahtJson accepts what the API may send', () {
    expect(formatBahtJson(1250), '฿1,250');
    expect(formatBahtJson('1250.50'), '฿1,250.50');
    expect(formatBahtJson(null), '฿0');
  });
}
