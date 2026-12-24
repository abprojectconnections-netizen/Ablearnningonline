import 'package:flutter/foundation.dart';

/// Tells the screens that show the learner's own courses (Home, My
/// Learning, Profile) that those changed on the server: a lesson was
/// completed or a course was bought.
///
/// The learner tabs live in one indexed stack and stay alive, so without
/// this they would keep the figures they loaded at sign-in.
class LearningEvents {
  LearningEvents._();

  /// Its value changes on every event; listen to it, ignore the number.
  static final ValueNotifier<int> changed = ValueNotifier<int>(0);

  static void notifyChanged() => changed.value++;
}
