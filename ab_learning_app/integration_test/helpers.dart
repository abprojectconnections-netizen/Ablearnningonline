import 'package:ab_learning_app/app.dart';
import 'package:ab_learning_app/core/di/app_dependencies.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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

/// Starts the app and signs in through the login form with a seeded
/// account (password "Password123!", from SEED_DEV). Tokens saved by an
/// earlier run are cleared first: on desktop they stay in the OS keystore,
/// and the app would otherwise open signed in as that user.
Future<void> signIn(WidgetTester t, String email) async {
  await AppDependencies.apiClient.tokenStore.clear();
  await t.pumpWidget(const App());
  await tapWhenVisible(t, find.text('Skip'));
  await waitFor(t, find.text('Log in'));
  final fields = find.byType(TextField);
  await t.enterText(fields.at(0), email);
  await t.enterText(fields.at(1), 'Password123!');
  await tapWhenVisible(t, find.text('Log in'));
}

/// Runs [body] and fails once with every Flutter error it raised (layout
/// overflows, build errors...). Without this, `flutter drive` only prints
/// "Multiple exceptions (n) were detected" with no detail.
Future<void> failOnFlutterErrors(Future<void> Function() body) async {
  final previous = FlutterError.onError;
  final errors = <String>[];
  FlutterError.onError = (details) {
    final stack = (details.stack?.toString() ?? '')
        .split('\n')
        .where((l) => l.contains('ab_learning_app/'))
        .take(4)
        .join('\n    ');
    errors.add('${details.exceptionAsString()}\n    $stack');
  };
  try {
    await body();
  } finally {
    FlutterError.onError = previous;
  }
  if (errors.isNotEmpty) {
    fail('${errors.length} Flutter error(s):\n${errors.join('\n---\n')}');
  }
}

/// Pumps until [finder] matches nothing (e.g. a SnackBar covering a
/// floating action button has gone).
Future<void> waitForGone(
  WidgetTester t,
  Finder finder, {
  Duration timeout = const Duration(seconds: 15),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await t.pump(const Duration(milliseconds: 200));
    if (finder.evaluate().isEmpty) return;
  }
  throw TestFailure('Still on screen after $timeout: $finder');
}
