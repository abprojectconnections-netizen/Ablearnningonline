package tutor

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/ablearning/api/internal/database"
)

// Store is what the Service needs from the database.
type Store interface {
	FirstName(ctx context.Context, userID int64) (string, error)
	InProgress(ctx context.Context, userID int64, limit int) ([]CourseProgress, error)
	SearchLessons(ctx context.Context, userID int64, terms []string, limit int) ([]LessonMatch, error)
	RandomQuestion(ctx context.Context, userID int64) (*QuizQuestion, error)
	Suggest(ctx context.Context, userID int64, limit int) ([]CourseSuggestion, error)
	CareerTitles(ctx context.Context, limit int) ([]string, error)
	SaveExchange(ctx context.Context, userID int64, message, reply string) (int64, error)
}

type Repository struct{ db *sql.DB }

func NewRepository(db *sql.DB) *Repository { return &Repository{db: db} }

func (r *Repository) FirstName(ctx context.Context, userID int64) (string, error) {
	var name sql.NullString
	err := r.db.QueryRowContext(ctx, `SELECT first_name FROM profiles WHERE user_id = ?`, userID).Scan(&name)
	if errors.Is(err, sql.ErrNoRows) {
		return "", nil
	}
	return name.String, err
}

// InProgress lists the learner's open courses with the first lesson (in
// curriculum order) they have not completed.
func (r *Repository) InProgress(ctx context.Context, userID int64, limit int) ([]CourseProgress, error) {
	rows, err := r.db.QueryContext(ctx, `
		SELECT c.title, e.progress_pct,
		       COALESCE((SELECT l.title FROM lessons l
		                 JOIN course_sections s ON s.id = l.section_id
		                 LEFT JOIN lesson_progress lp ON lp.lesson_id = l.id AND lp.enrollment_id = e.id
		                 WHERE s.course_id = c.id AND (lp.status IS NULL OR lp.status <> 'completed')
		                 ORDER BY s.sort_order, s.id, l.sort_order, l.id LIMIT 1), '')
		FROM enrollments e JOIN courses c ON c.id = e.course_id
		WHERE e.user_id = ? AND e.status = 'in_progress'
		ORDER BY e.enrolled_at DESC, e.id DESC LIMIT ?`, userID, limit)
	if err != nil {
		return nil, fmt.Errorf("in progress: %w", err)
	}
	defer rows.Close()
	var out []CourseProgress
	for rows.Next() {
		var c CourseProgress
		if err := rows.Scan(&c.CourseTitle, &c.ProgressPct, &c.NextLesson); err != nil {
			return nil, err
		}
		out = append(out, c)
	}
	return out, rows.Err()
}

// SearchLessons finds lessons of published courses whose lesson or course
// title contains a term; the learner's own courses come first.
func (r *Repository) SearchLessons(ctx context.Context, userID int64, terms []string, limit int) ([]LessonMatch, error) {
	if len(terms) == 0 {
		return nil, nil
	}
	var conds []string
	args := []any{userID}
	for _, t := range terms {
		conds = append(conds, "l.title LIKE ? OR c.title LIKE ?")
		args = append(args, database.Like(t), database.Like(t))
	}
	args = append(args, limit)
	// #nosec G202 -- only fixed condition text is joined; terms are bound parameters.
	q := `
		SELECT c.title, l.title, l.type, e.id IS NOT NULL AS enrolled
		FROM lessons l
		JOIN course_sections s ON s.id = l.section_id
		JOIN courses c ON c.id = s.course_id
		LEFT JOIN enrollments e ON e.course_id = c.id AND e.user_id = ? AND e.status <> 'dropped'
		WHERE c.status = 'published' AND (` + strings.Join(conds, " OR ") + `)
		ORDER BY enrolled DESC, c.student_count DESC, s.sort_order, l.sort_order, l.id
		LIMIT ?`
	rows, err := r.db.QueryContext(ctx, q, args...)
	if err != nil {
		return nil, fmt.Errorf("search lessons: %w", err)
	}
	defer rows.Close()
	var out []LessonMatch
	for rows.Next() {
		var m LessonMatch
		if err := rows.Scan(&m.CourseTitle, &m.Lesson, &m.LessonType, &m.Enrolled); err != nil {
			return nil, err
		}
		out = append(out, m)
	}
	return out, rows.Err()
}

// RandomQuestion picks a question from a quiz in one of the learner's
// courses. The correct choice is never selected.
func (r *Repository) RandomQuestion(ctx context.Context, userID int64) (*QuizQuestion, error) {
	var q QuizQuestion
	var choices []byte
	err := r.db.QueryRowContext(ctx, `
		SELECT c.title, qz.title, qq.question, qq.choices
		FROM quiz_questions qq
		JOIN quizzes qz ON qz.id = qq.quiz_id
		JOIN courses c ON c.id = qz.course_id
		JOIN enrollments e ON e.course_id = c.id AND e.user_id = ? AND e.status <> 'dropped'
		ORDER BY RAND() LIMIT 1`, userID).Scan(&q.CourseTitle, &q.QuizTitle, &q.Question, &choices)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, fmt.Errorf("random question: %w", err)
	}
	if err := json.Unmarshal(choices, &q.Choices); err != nil {
		return nil, fmt.Errorf("question choices: %w", err)
	}
	return &q, nil
}

// Suggest returns well-rated published courses the learner does not have.
func (r *Repository) Suggest(ctx context.Context, userID int64, limit int) ([]CourseSuggestion, error) {
	rows, err := r.db.QueryContext(ctx, `
		SELECT c.title, COALESCE(c.level, ''), COALESCE(c.rating_avg, 0)
		FROM courses c
		WHERE c.status = 'published'
		  AND NOT EXISTS (SELECT 1 FROM enrollments e WHERE e.course_id = c.id AND e.user_id = ?)
		ORDER BY c.rating_avg DESC, c.student_count DESC, c.id
		LIMIT ?`, userID, limit)
	if err != nil {
		return nil, fmt.Errorf("suggest: %w", err)
	}
	defer rows.Close()
	var out []CourseSuggestion
	for rows.Next() {
		var c CourseSuggestion
		if err := rows.Scan(&c.Title, &c.Level, &c.Rating); err != nil {
			return nil, err
		}
		out = append(out, c)
	}
	return out, rows.Err()
}

func (r *Repository) CareerTitles(ctx context.Context, limit int) ([]string, error) {
	rows, err := r.db.QueryContext(ctx, `SELECT title FROM career_paths ORDER BY id LIMIT ?`, limit)
	if err != nil {
		return nil, fmt.Errorf("career paths: %w", err)
	}
	defer rows.Close()
	var out []string
	for rows.Next() {
		var t string
		if err := rows.Scan(&t); err != nil {
			return nil, err
		}
		out = append(out, t)
	}
	return out, rows.Err()
}

// conversationWindow: messages within a day continue one conversation.
const conversationWindow = 24 * time.Hour

// SaveExchange stores the question and the reply in the learner's current
// conversation (or a new one) in one transaction.
func (r *Repository) SaveExchange(ctx context.Context, userID int64, message, reply string) (int64, error) {
	tx, err := r.db.BeginTx(ctx, nil)
	if err != nil {
		return 0, err
	}
	defer func() { _ = tx.Rollback() }()

	var convID int64
	err = tx.QueryRowContext(ctx, `
		SELECT id FROM ai_conversations
		WHERE user_id = ? AND created_at >= ?
		ORDER BY id DESC LIMIT 1 FOR UPDATE`, userID, time.Now().UTC().Add(-conversationWindow)).Scan(&convID)
	if errors.Is(err, sql.ErrNoRows) {
		res, err := tx.ExecContext(ctx, `INSERT INTO ai_conversations (user_id) VALUES (?)`, userID)
		if err != nil {
			return 0, fmt.Errorf("new conversation: %w", err)
		}
		if convID, err = res.LastInsertId(); err != nil {
			return 0, err
		}
	} else if err != nil {
		return 0, fmt.Errorf("find conversation: %w", err)
	}
	if _, err := tx.ExecContext(ctx,
		`INSERT INTO ai_messages (conversation_id, role, content) VALUES (?, 'user', ?), (?, 'assistant', ?)`,
		convID, message, convID, reply); err != nil {
		return 0, fmt.Errorf("save messages: %w", err)
	}
	return convID, tx.Commit()
}
