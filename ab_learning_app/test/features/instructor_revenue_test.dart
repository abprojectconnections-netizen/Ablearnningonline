import 'package:ab_learning_app/core/di/providers.dart';
import 'package:ab_learning_app/core/network/mock_api_client.dart';
import 'package:ab_learning_app/features/instructor/presentation/instructor_revenue_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_helpers.dart';

class _FakeApi extends MockApiClient {
  _FakeApi(this.result);

  Object result;

  @override
  Future<Map<String, dynamic>> getInstructorRevenue() async {
    final r = result;
    if (r is Map<String, dynamic>) return r;
    throw Exception('down');
  }
}

Future<void> _pump(WidgetTester t, _FakeApi api) async {
  useViewport(t, const Size(1280, 900));
  await t.pumpWidget(
    ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(api)],
      child: const MaterialApp(home: InstructorRevenueScreen()),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets('shows totals and payouts from the API', (t) async {
    await _pump(
      t,
      _FakeApi(<String, dynamic>{
        'gross': 12500,
        'platform_fee': 1250,
        'net': 11250,
        'pending': 4000.5,
        'paid_out': 7249.5,
        'payouts': [
          {
            'period_start': '2026-11-01',
            'period_end': '2026-11-30',
            'net_amount': 4000.5,
            'status': 'pending',
          },
        ],
      }),
    );
    expect(find.text('฿12,500'), findsOneWidget);
    expect(find.text('฿4,000.50'), findsNWidgets(2));
    expect(find.text('รอจ่าย'), findsNWidgets(2));
    expect(find.text('2026-11-01 – 2026-11-30'), findsOneWidget);
  });

  testWidgets('no payouts yet, and an error with retry', (t) async {
    final api = _FakeApi('fail');
    await _pump(t, api);
    expect(find.text('โหลดข้อมูลรายได้ไม่สำเร็จ'), findsOneWidget);

    api.result = <String, dynamic>{'gross': 0, 'payouts': <dynamic>[]};
    await t.tap(find.text('ลองอีกครั้ง'));
    await t.pumpAndSettle();
    expect(find.text('ยังไม่มีรอบการจ่ายเงิน'), findsOneWidget);
  });
}
