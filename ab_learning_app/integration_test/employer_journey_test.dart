// End-to-end: an employer posts a job in the web app (the form refuses a
// too-short title), moves a seeded application to a new status, and opens
// Talent Search. Runs in the "E2E" CI job against the Docker stack (see
// learner_journey_test.dart). Opt-in visibility and the shortlist rules
// are covered by the API tests in internal/employer.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'helpers.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('employer posts a job and reviews an application', (t) async {
    await failOnFlutterErrors(() async {
      final title = 'Go Developer E2E ${DateTime.now().millisecondsSinceEpoch}';
      await signIn(t, 'employer@ablearning.co');

      await tapWhenVisible(t, find.text('Jobs'));
      await waitFor(t, find.text('Flutter Developer'));

      // A two-letter title is refused in the form, not sent.
      await tapWhenVisible(t, find.text('เพิ่มตำแหน่ง'));
      await waitFor(t, find.byKey(const Key('job-title')));
      await t.enterText(find.byKey(const Key('job-title')), 'Go');
      await tapWhenVisible(t, find.widgetWithText(FilledButton, 'สร้าง'));
      await waitFor(t, find.text('ชื่อตำแหน่งอย่างน้อย 3 ตัวอักษร'));

      // The other fields first: re-entering the field that still has focus
      // does not reach its text input connection on the web.
      await t.enterText(find.byKey(const Key('job-description')),
          'Build the AB LEARNING API in Go');
      await t.enterText(find.byKey(const Key('job-location')), 'Bangkok');
      await t.enterText(find.byKey(const Key('job-title')), title);
      await tapWhenVisible(t, find.widgetWithText(FilledButton, 'สร้าง'));
      await waitFor(t, find.text(title));
      expect(find.textContaining('สร้างตำแหน่งไม่สำเร็จ'), findsNothing);
      await waitForGone(t, find.byType(SnackBar));

      // Applications: move the newest one to another outcome. Leaving and
      // coming back reloads the list, so the status shown is the saved one.
      String firstStatus() =>
          (find.byType(DropdownButton<String>).evaluate().first.widget
                  as DropdownButton<String>)
              .value!;
      await tapWhenVisible(t, find.text('Applications'));
      await waitFor(t, find.textContaining('Flutter Developer ·'));
      final (target, label) = firstStatus() == 'hired'
          ? ('rejected', 'ปฏิเสธ')
          : ('hired', 'รับเข้าทำงาน');
      await tapWhenVisible(t, find.byType(DropdownButton<String>));
      await tapWhenVisible(t, find.text(label).last);
      await t.pump(const Duration(seconds: 1));
      expect(find.textContaining('ปรับสถานะไม่สำเร็จ'), findsNothing);
      await tapWhenVisible(t, find.text('Jobs'));
      await waitFor(t, find.text(title));
      await tapWhenVisible(t, find.text('Applications'));
      await waitFor(t, find.textContaining('Flutter Developer ·'));
      expect(firstStatus(), target);

      // Talent Search loads (only opted-in learners are listed).
      await tapWhenVisible(t, find.text('Talent Search'));
      await waitFor(t, find.textContaining('Open to work'));
      await waitForGone(t, find.byType(CircularProgressIndicator));
      expect(find.text('โหลดรายชื่อไม่สำเร็จ'), findsNothing);
    });
  });
}
