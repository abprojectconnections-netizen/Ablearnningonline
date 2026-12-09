// End-to-end: an instructor creates a draft course from the sidebar's
// Course Builder (the path whose save used to be reported as failed),
// adds a section, writes a quiz for a new quiz lesson, finds the draft
// under My Courses, and opens Revenue. Video lessons need a file picker,
// so submitting for review is covered by the API journey tests
// (cmd/api/instructor_flow_integration_test.go, quiz_authoring_...).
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

      // Quiz lesson: create it, write one question, save.
      await tapWhenVisible(t, find.text('เพิ่มแบบทดสอบ'));
      await waitFor(t, find.byKey(const Key('quiz-lesson-title')));
      await t.enterText(
          find.byKey(const Key('quiz-lesson-title')), 'แบบทดสอบท้ายบท E2E');
      await tapWhenVisible(t, find.text('สร้างและเขียนคำถาม'));
      await waitFor(t, find.byKey(const Key('quiz-save')));
      await t.enterText(find.widgetWithText(TextFormField, 'คำถาม'),
          'ข้อใดคือภาษาของ Flutter');
      await t.enterText(
          find.widgetWithText(TextFormField, 'ตัวเลือก a'), 'Kotlin');
      await t.enterText(
          find.widgetWithText(TextFormField, 'ตัวเลือก b'), 'Dart');
      await tapWhenVisible(t, find.byKey(const ValueKey('quiz-q-0-correct-1')));
      await tapWhenVisible(t, find.byKey(const Key('quiz-save')));
      // Back in the builder, the lesson shows its saved question.
      await waitFor(t, find.text('1 คำถาม'));
      expect(find.textContaining('บันทึกแบบทดสอบไม่สำเร็จ'), findsNothing);
      await waitForGone(t, find.byType(SnackBar));

      await tapWhenVisible(t, find.text('My Courses'));
      await tapWhenVisible(t, find.text('Draft'));
      await waitFor(t, find.text(title));

      await tapWhenVisible(t, find.text('Revenue'));
      await waitFor(t, find.text('Payout History'));
    });
  });
}
