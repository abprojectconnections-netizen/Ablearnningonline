import 'package:flutter/foundation.dart';

import '../../../core/di/app_dependencies.dart';

/// Where "continue" goes for a course the learner has started.
///
/// The app saves a lesson only when it is completed, so the server's
/// `last_lesson_id` (here [resumeRoute], `/player/<id>`) is a lesson that is
/// already done. Continue with the lesson after it in the curriculum, or
/// that lesson again when it was the last one. Any other route, a bundled
/// demo course, or a curriculum that can't be read keeps [resumeRoute].
Future<String> continueRoute(String courseId, String resumeRoute) async {
  const prefix = '/player/';
  final repo = AppDependencies.catalogRepository;
  if (!resumeRoute.startsWith(prefix) || repo.bundledOnly) return resumeRoute;
  final lastId = resumeRoute.substring(prefix.length);
  try {
    final sections = await repo.curriculum(courseId);
    final lessons = [for (final s in sections ?? const []) ...s.lessons];
    final i = lessons.indexWhere((l) => '${l.id}' == lastId);
    if (i >= 0 && i + 1 < lessons.length) {
      final next = lessons[i + 1];
      return next.type == 'quiz' ? '/quiz/${next.id}' : '/player/${next.id}';
    }
  } on Object catch (e) {
    debugPrint('curriculum failed to load for continue: $e');
  }
  return resumeRoute;
}
