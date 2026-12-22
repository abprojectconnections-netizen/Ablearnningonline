import 'package:ab_learning_app/core/di/providers.dart';
import 'package:ab_learning_app/core/network/mock_api_client.dart';
import 'package:ab_learning_app/features/instructor/presentation/instructor_workflows.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_helpers.dart';

class _FakeApi extends MockApiClient {
  _FakeApi(this.result);

  Object result;
  int calls = 0;

  @override
  Future<List<dynamic>> getInstructorCourses({String? status}) async {
    calls++;
    final r = result;
    if (r is List<dynamic>) return r;
    throw Exception('down');
  }
}

Future<void> _pump(WidgetTester t, _FakeApi api) async {
  useViewport(t, mobileSize);
  await t.pumpWidget(
    ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(api)],
      child: const MaterialApp(home: InstructorAnalyticsScreen()),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets('lists courses from the API, most students first', (t) async {
    final api = _FakeApi(<dynamic>[
      {
        'id': 1,
        'title': 'Go Basics',
        'status': 'draft',
        'student_count': 3,
        'rating_avg': 0,
        'lesson_count': 4,
      },
      {
        'id': 2,
        'title': 'Flutter Pro',
        'status': 'published',
        'student_count': 120,
        'rating_avg': 4.56,
        'lesson_count': 12,
      },
    ]);
    await _pump(t, api);

    expect(find.text('120 ผู้เรียน · คะแนน 4.6 · 12 บทเรียน'), findsOneWidget);
    expect(find.text('3 ผู้เรียน · ยังไม่มีคะแนน · 4 บทเรียน'), findsOneWidget);
    expect(find.text('เผยแพร่แล้ว'), findsOneWidget);
    final first = t.getTopLeft(find.text('Flutter Pro')).dy;
    final second = t.getTopLeft(find.text('Go Basics')).dy;
    expect(first, lessThan(second));
  });

  testWidgets('empty and error states', (t) async {
    final api = _FakeApi('fail');
    await _pump(t, api);
    expect(find.text('โหลดข้อมูลคอร์สไม่สำเร็จ'), findsOneWidget);

    api.result = <dynamic>[];
    await t.tap(find.text('ลองอีกครั้ง'));
    await t.pumpAndSettle();
    expect(api.calls, 2);
    expect(find.textContaining('ยังไม่มีคอร์ส'), findsOneWidget);
  });
}
