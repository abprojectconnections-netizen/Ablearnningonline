// End-to-end: an instructor creates a draft course from the sidebar's
// Course Builder (the path whose save used to be reported as failed),
// adds a section, finds the draft under My Courses, and opens Revenue.
// Lessons need a video file picker, so submitting for review is covered
// by the API journey test (cmd/api/instructor_flow_integration_test.go).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'helpers.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('instructor creates a draft course and adds a section',
      (t) async {
    await failOnFlutterErrors(() async {
      final title = 'คอร์ส E2E ${DateTime.now().millisecondsSinceEpoch}';
      await signIn(t, 'instructor@ablearning.co');

      await tapWhenVisible(t, find.text('Course Builder'));
      await waitFor(t, find.text('รายละเอียดคอร์ส'));
      await t.enterText(find.widgetWithText(TextFormField, 'ชื่อคอร์ส'), title);
      await t.enterText(find.widgetWithText(TextFormField, 'คำอธิบายคอร์ส'),
          'คอร์สทดสอบอัตโนมัติสำหรับตรวจขั้นตอนของผู้สอนตั้งแต่ต้นจนจบ');
      await tapWhenVisible(t, find.text('บันทึกฉบับร่าง'));

      // Saved: the builder opens instead of an error.
      await waitFor(t, find.text('สถานะ: draft'));
      expect(find.textContaining('บันทึกไม่สำเร็จ'), findsNothing);

      // The "draft saved" SnackBar sits over the add-section button.
      await waitForGone(t, find.byType(SnackBar));
      await tapWhenVisible(t, find.text('เพิ่มบท'));
      await waitFor(t, find.widgetWithText(TextField, 'ชื่อบท'));
      await t.enterText(find.widgetWithText(TextField, 'ชื่อบท'), 'บทนำ E2E');
      await tapWhenVisible(t, find.text('เพิ่ม'));
      await waitFor(t, find.text('บทนำ E2E'));

      await tapWhenVisible(t, find.text('My Courses'));
      await tapWhenVisible(t, find.text('Draft'));
      await waitFor(t, find.text(title));

      await tapWhenVisible(t, find.text('Revenue'));
      await waitFor(t, find.text('Payout History'));
    });
  });
}
