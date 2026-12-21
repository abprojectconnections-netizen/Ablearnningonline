// End-to-end: a corporate admin builds a learning path in the web app,
// assigns an employee to it (charged to the training budget), and reads
// the live report. Runs in the "E2E" CI job against the Docker stack
// (see learner_journey_test.dart). The budget rule itself (owned courses
// free, short budget refused) is covered by the API tests in
// internal/corporate.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'helpers.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('corporate admin creates a path and assigns an employee',
      (t) async {
    await failOnFlutterErrors(() async {
      final name = 'เส้นทาง E2E ${DateTime.now().millisecondsSinceEpoch}';
      await signIn(t, 'corpadmin@ablearning.co');

      // Employees: the seeded organization's staff, with manage rights.
      await tapWhenVisible(t, find.text('Employees'));
      await waitFor(t, find.textContaining('สิทธิ์ จัดการ'));
      expect(find.textContaining('โหลดพนักงานไม่สำเร็จ'), findsNothing);

      // Create a path with one published course.
      await tapWhenVisible(t, find.text('Learning Paths'));
      await waitFor(t, find.text('Mobile Onboarding'));
      await tapWhenVisible(t, find.text('สร้างเส้นทาง'));
      await waitFor(t, find.text('สร้าง Learning Path'));
      await t.enterText(
          find.widgetWithText(TextField, 'ชื่อเส้นทางการเรียน'), name);
      await tapWhenVisible(
          t, find.widgetWithText(FilledButton, 'สร้างเส้นทาง'));
      await waitFor(t, find.text(name));
      expect(find.textContaining('สร้างเส้นทางไม่สำเร็จ'), findsNothing);

      // Open it and assign the first employee offered.
      final card =
          find.ancestor(of: find.text(name), matching: find.byType(ListTile));
      await tapWhenVisible(
          t,
          find.descendant(
              of: card, matching: find.byTooltip('ผู้ได้รับมอบหมาย')));
      await waitFor(t, find.text('ผู้ได้รับมอบหมาย 0 คน'));
      await tapWhenVisible(t, find.text('มอบหมายพนักงาน'));
      await waitFor(t, find.text('เลือกพนักงาน'));
      await tapWhenVisible(t, find.byType(CheckboxListTile));
      await tapWhenVisible(t, find.text('มอบหมาย 1 คน'));
      await waitFor(t, find.textContaining('งบคงเหลือ'));
      await waitFor(t, find.text('ผู้ได้รับมอบหมาย 1 คน'));
      expect(find.textContaining('มอบหมายไม่สำเร็จ'), findsNothing);

      // Back to the sidebar pages: the report reads the live budget.
      await t.pageBack();
      await tapWhenVisible(t, find.text('Reports'));
      await waitFor(t, find.text('งบฝึกอบรมคงเหลือ'));
      expect(find.text('โหลดรายงานไม่สำเร็จ'), findsNothing);
    });
  });
}
