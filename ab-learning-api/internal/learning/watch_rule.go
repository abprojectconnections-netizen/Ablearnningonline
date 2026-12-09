package learning

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"math"
	"time"
)

// Minimum watch rule (optional). With the admin setting
// video_min_watch_pct > 0, a video lesson counts as completed only when at
// least that share of its duration has passed, by the server's clock, since
// the learner first opened it. The client's watched_seconds is not trusted
// for this. 0 (the default) keeps the old behaviour.

// WatchClock records and reads when a learner first opened a lesson.
type WatchClock interface {
	MarkLessonOpened(ctx context.Context, enrollmentID, lessonID int64) error
	LessonOpenedAt(ctx context.Context, enrollmentID, lessonID int64) (time.Time, bool, error)
}

// WithWatchRule enables recording lesson opens and, when minPct returns
// more than 0, the minimum watch check.
func (s *Service) WithWatchRule(clock WatchClock, minPct func(context.Context) int) *Service {
	s.clock, s.minWatchPct = clock, minPct
	if s.now == nil {
		s.now = time.Now
	}
	return s
}

// watchMoreSeconds is how long the learner still has to watch before the
// lesson can be completed; 0 when it can be completed now.
func (s *Service) watchMoreSeconds(ctx context.Context, enrollmentID int64, lesson Lesson) (int, error) {
	if s.clock == nil || s.minWatchPct == nil || lesson.Type != "video" || lesson.DurationSeconds <= 0 {
		return 0, nil
	}
	pct := s.minWatchPct(ctx)
	if pct <= 0 {
		return 0, nil
	}
	need := int(math.Ceil(float64(lesson.DurationSeconds) * float64(min(pct, 100)) / 100))
	opened, ok, err := s.clock.LessonOpenedAt(ctx, enrollmentID, lesson.ID)
	if err != nil {
		return 0, err
	}
	if !ok {
		return need, nil
	}
	elapsed := int(s.now().Sub(opened).Seconds())
	if elapsed >= need {
		return 0, nil
	}
	return need - elapsed, nil
}

func (r *Repository) MarkLessonOpened(ctx context.Context, enrollmentID, lessonID int64) error {
	_, err := r.db.ExecContext(ctx, `
		INSERT INTO lesson_progress (enrollment_id, lesson_id, status, watched_seconds, started_at)
		VALUES (?, ?, 'not_started', 0, UTC_TIMESTAMP())
		ON DUPLICATE KEY UPDATE started_at = COALESCE(started_at, UTC_TIMESTAMP())`, enrollmentID, lessonID)
	if err != nil {
		return fmt.Errorf("mark lesson opened: %w", err)
	}
	return nil
}

func (r *Repository) LessonOpenedAt(ctx context.Context, enrollmentID, lessonID int64) (time.Time, bool, error) {
	var t sql.NullTime
	err := r.db.QueryRowContext(ctx, `SELECT started_at FROM lesson_progress WHERE enrollment_id = ? AND lesson_id = ?`,
		enrollmentID, lessonID).Scan(&t)
	if errors.Is(err, sql.ErrNoRows) || (err == nil && !t.Valid) {
		return time.Time{}, false, nil
	}
	if err != nil {
		return time.Time{}, false, err
	}
	return t.Time, true, nil
}
