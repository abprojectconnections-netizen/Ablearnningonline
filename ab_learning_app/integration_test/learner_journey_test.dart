// End-to-end: the real app (web build) against the real API and MySQL
// started by docker compose with SEED_DEV. Run in CI by the "E2E" job:
//   flutter drive --driver=test_driver/integration_test.dart \
//     --target=integration_test/learner_journey_test.dart -d web-server
import 'package:ab_learning_app/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Pumps frames until [finder] matches, without waiting for every
/// animation or request to settle (spinners never settle).
Future<void> waitFor(
  WidgetTester t,
  Finder finder, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await t.pump(const Duration(milliseconds: 200));
    if (finder.evaluate().isNotEmpty) return;
  }
  // Show what was on screen, so a failure in CI can be diagnosed.
  final texts = find
      .byType(Text)
      .evaluate()
      .map((e) => (e.widget as Text).data ?? '')
      .where((s) => s.trim().isNotEmpty)
      .toSet()
      .join(' | ');
  throw TestFailure('Timed out waiting for $finder. On screen: $texts');
}

Future<void> tapWhenVisible(WidgetTester t, Finder finder) async {
  await waitFor(t, finder);
  await t.ensureVisible(finder.first);
  await t.pump();
  await t.tap(finder.first);
  await t.pump(const Duration(milliseconds: 300));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('seeded learner signs in, finds, buys and starts a course',
      (t) async {
    await t.pumpWidget(const App());

    // Splash → onboarding → sign in with the seeded learner.
    await tapWhenVisible(t, find.text('Skip'));
    await waitFor(t, find.text('Log in'));
    final fields = find.byType(TextField);
    await t.enterText(fields.at(0), 'learner@ablearning.co');
    await t.enterText(fields.at(1), 'Password123!');
    await tapWhenVisible(t, find.text('Log in'));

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
