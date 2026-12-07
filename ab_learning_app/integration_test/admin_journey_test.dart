// End-to-end: an admin changes a system setting in the web app and finds
// the change in the Audit Log; the Payouts page loads. Runs in the "E2E"
// CI job against the Docker stack (see learner_journey_test.dart).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'helpers.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('admin changes a setting and sees it in the audit log',
      (t) async {
    await signIn(t, 'admin@ablearning.co');

    await tapWhenVisible(t, find.text('Settings'));
    await tapWhenVisible(t, find.text('ชื่อแพลตฟอร์ม'));
    await waitFor(t, find.text('บันทึก'));
    await t.enterText(find.byType(TextField).last, 'AB LEARNING E2E');
    await tapWhenVisible(t, find.text('บันทึก'));
    await waitFor(t, find.textContaining('AB LEARNING E2E'));
    await waitFor(t, find.textContaining('แก้ไขโดย'));

    await tapWhenVisible(t, find.text('Audit Log'));
    await waitFor(t, find.textContaining('settings.update'));

    await tapWhenVisible(t, find.text('Payouts'));
    await waitFor(t, find.text('คำนวณรอบใหม่'));
  });
}
