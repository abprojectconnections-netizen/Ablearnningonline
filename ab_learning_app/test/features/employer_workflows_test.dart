import 'package:ab_learning_app/core/di/providers.dart';
import 'package:ab_learning_app/features/employer/presentation/employer_workflows.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_backend.dart';
import '../helpers/test_helpers.dart';

/// Employer jobs and applications screens driven through the real
/// DioApiClient against a fake Go API.
Future<void> _pump(WidgetTester t, FakeBackend backend, Widget screen) async {
  useViewport(t, mobileSize);
  await t.pumpWidget(
    ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(backend.client())],
      child: MaterialApp(home: screen),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  group('EmployerJobsScreen', () {
    late FakeBackend backend;
    late List<Map<String, Object?>> jobs;

    setUp(() {
      backend = FakeBackend();
      jobs = [
        {
          'id': 1,
          'title': 'Flutter Developer',
          'location': 'Bangkok',
          'status': 'open'
        },
      ];
      backend
        ..on('GET', '/employer/jobs', (_) => FakeReply(jobs))
        ..on('POST', '/employer/jobs', (r) {
          final body = FakeBackend.bodyOf(r)! as Map;
          final job = <String, Object?>{
            'id': 2,
            ...body.cast<String, Object?>(),
            'status': 'open',
          };
          jobs.insert(0, job);
          return FakeReply(job, 201);
        });
    });

    testWidgets('refuses a short title in the form, then posts the job',
        (t) async {
      await _pump(t, backend, const EmployerJobsScreen());
      expect(find.text('Flutter Developer'), findsOneWidget);

      await t.tap(find.text('เพิ่มตำแหน่ง'));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('job-title')), 'Go');
      await t.tap(find.widgetWithText(FilledButton, 'สร้าง'));
      await t.pumpAndSettle();
      expect(find.text('ชื่อตำแหน่งอย่างน้อย 3 ตัวอักษร'), findsOneWidget);
      expect(backend.sent('POST', '/employer/jobs'), isEmpty);

      await t.enterText(find.byKey(const Key('job-title')), ' Go Developer ');
      await t.enterText(find.byKey(const Key('job-location')), 'Remote');
      await t.tap(find.widgetWithText(FilledButton, 'สร้าง'));
      await t.pumpAndSettle();

      final sent = backend.sent('POST', '/employer/jobs');
      expect(sent, hasLength(1));
      expect(FakeBackend.bodyOf(sent.single), {
        'title': 'Go Developer',
        'description': '',
        'location': 'Remote',
      });
      expect(find.text('Go Developer'), findsWidgets);
      expect(find.text('สร้างตำแหน่ง Go Developer แล้ว'), findsOneWidget);
      // Closing the dialog disposed its own controllers without errors.
      expect(t.takeException(), isNull);
    });

    testWidgets('cancel sends nothing', (t) async {
      await _pump(t, backend, const EmployerJobsScreen());
      await t.tap(find.text('เพิ่มตำแหน่ง'));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('job-title')), 'Designer');
      await t.tap(find.text('ยกเลิก'));
      await t.pumpAndSettle();
      expect(backend.sent('POST', '/employer/jobs'), isEmpty);
      expect(t.takeException(), isNull);
    });

    testWidgets('shows the API error when posting fails', (t) async {
      backend.reply(
          'POST',
          '/employer/jobs',
          {'code': 'VALIDATION', 'message': 'title must be 3-200 characters'},
          400);
      await _pump(t, backend, const EmployerJobsScreen());
      await t.tap(find.text('เพิ่มตำแหน่ง'));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('job-title')), 'Designer');
      await t.tap(find.widgetWithText(FilledButton, 'สร้าง'));
      await t.pumpAndSettle();
      expect(find.textContaining('สร้างตำแหน่งไม่สำเร็จ'), findsOneWidget);
    });
  });

  group('EmployerApplicationsScreen', () {
    late FakeBackend backend;
    late List<Map<String, Object?>> apps;

    setUp(() {
      backend = FakeBackend();
      apps = [
        {
          'id': 7,
          'name': 'Lina',
          'email': 'lina@example.com',
          'job_title': 'Flutter Developer',
          'status': 'submitted',
        },
      ];
      backend
        ..on('GET', '/employer/applications', (_) => FakeReply(apps))
        ..on('PUT', '/employer/applications/7', (r) {
          apps.first['status'] = (FakeBackend.bodyOf(r)! as Map)['status'];
          return const FakeReply(null, 204);
        });
    });

    testWidgets('a new application reads as new, not as reviewed', (t) async {
      await _pump(t, backend, const EmployerApplicationsScreen());
      expect(find.text('ใบสมัครใหม่'), findsOneWidget);
      expect(find.text('ตรวจแล้ว'), findsNothing);
    });

    testWidgets('choosing an outcome saves it and reloads', (t) async {
      await _pump(t, backend, const EmployerApplicationsScreen());
      await t.tap(find.byType(DropdownButton<String>));
      await t.pumpAndSettle();
      await t.tap(find.text('รับเข้าทำงาน').last);
      await t.pumpAndSettle();

      final sent = backend.sent('PUT', '/employer/applications/7');
      expect(FakeBackend.bodyOf(sent.single), {'status': 'hired'});
      expect(backend.sent('GET', '/employer/applications'), hasLength(2));
      expect(find.text('รับเข้าทำงาน'), findsOneWidget);
    });

    testWidgets('"new" cannot be chosen as an outcome', (t) async {
      apps.first['status'] = 'reviewed';
      await _pump(t, backend, const EmployerApplicationsScreen());
      await t.tap(find.byType(DropdownButton<String>));
      await t.pumpAndSettle();
      await t.tap(find.text('ใบสมัครใหม่').last, warnIfMissed: false);
      await t.pumpAndSettle();
      expect(backend.sent('PUT', '/employer/applications/7'), isEmpty);
    });
  });
}
