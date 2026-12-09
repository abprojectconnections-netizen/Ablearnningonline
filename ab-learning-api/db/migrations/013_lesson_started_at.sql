-- When the learner first opened the lesson (server time). Used by the
-- optional minimum-watch rule (system setting video_min_watch_pct).
ALTER TABLE lesson_progress
  ADD COLUMN started_at DATETIME NULL AFTER watched_seconds;
