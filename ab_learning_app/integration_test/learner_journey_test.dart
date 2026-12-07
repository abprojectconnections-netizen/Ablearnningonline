// End-to-end: the real app (web build) against the real API and MySQL
// started by docker compose with SEED_DEV. Run in CI by the "E2E" job:
//   flutter drive --driver=test_driver/integration_test.dart \
//     --target=integration_test/learner_journey_test.dart -d web-server
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'helpers.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('seeded learner signs in, finds, buys and starts a course',
      (t) async {
    await signIn(t, 'learner@ablearning.co');

    // Home shows recommendations from the API (not the built-in sample).
    await waitFor(t, find.text('Data Storytelling with SQL'));

    // Explore → search → open a course the learner does not own yet.
    await tapWhenVisible(t, find.text('Explore'));
    await tapWhenVisible(t, find.byType(TextField));
    await waitFor(t, find.byType(TextField));
    await t.enterText(find.byType(TextField).last, 'Go Backend');
    await tapWhenVisible(t, find.text('Go Backend Essentials'));

    // Buy it in the sandbox and start learning.
    await tapWhenVisible(t, find.textContaining('ซื้อคอร์สนี้เลย'));
    await tapWhenVisible(t, find.textContaining('ชำระเงิน ฿'));
    await waitFor(t, find.text('ชำระเงินสำเร็จ'));
    await tapWhenVisible(t, find.text('เริ่มเรียนเลย'));
    // The bought course's real lessons, not the bundled demo course.
    await waitFor(t, find.text('Project layout'));
    expect(find.textContaining('lessons completed'), findsNothing);
  });
}
