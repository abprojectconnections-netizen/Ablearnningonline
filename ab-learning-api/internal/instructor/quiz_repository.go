package instructor

import (
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
)

func (r *Repository) LessonType(lessonID int64) (string, error) {
	var t string
	err := r.db.QueryRow(`SELECT type FROM lessons WHERE id = ?`, lessonID).Scan(&t)
	if errors.Is(err, sql.ErrNoRows) {
		return "", ErrNotFound
	}
	return t, err
}

// LessonQuiz loads the lesson's quiz (the first, as the learner API does)
// with its questions and answers.
func (r *Repository) LessonQuiz(lessonID int64) (AuthoredQuiz, error) {
	q := AuthoredQuiz{LessonID: lessonID, Questions: []QuizQuestion{}}
	err := r.db.QueryRow(`SELECT id, course_id, title, pass_score_pct FROM quizzes
		WHERE lesson_id = ? ORDER BY id LIMIT 1`, lessonID).Scan(&q.ID, &q.CourseID, &q.Title, &q.PassScorePct)
	if errors.Is(err, sql.ErrNoRows) {
		return AuthoredQuiz{}, ErrNotFound
	}
	if err != nil {
		return AuthoredQuiz{}, err
	}
	rows, err := r.db.Query(`SELECT id, question, choices, correct_choice, COALESCE(skill_tag,'')
		FROM quiz_questions WHERE quiz_id = ? ORDER BY sort_order, id`, q.ID)
	if err != nil {
		return AuthoredQuiz{}, err
	}
	defer rows.Close()
	for rows.Next() {
		var qq QuizQuestion
		var raw []byte
		if err := rows.Scan(&qq.ID, &qq.Question, &raw, &qq.CorrectChoice, &qq.SkillTag); err != nil {
			return AuthoredQuiz{}, err
		}
		if err := json.Unmarshal(raw, &qq.Choices); err != nil {
			return AuthoredQuiz{}, fmt.Errorf("question %d choices: %w", qq.ID, err)
		}
		q.Questions = append(q.Questions, qq)
	}
	return q, rows.Err()
}

// SaveLessonQuiz upserts the quiz row and replaces its questions atomically.
// Old attempts keep pointing at the quiz row, which is updated in place.
func (r *Repository) SaveLessonQuiz(courseID, lessonID int64, in QuizInput) (err error) {
	tx, err := r.db.Begin()
	if err != nil {
		return err
	}
	defer func() {
		if err != nil {
			_ = tx.Rollback()
		}
	}()
	var quizID int64
	err = tx.QueryRow(`SELECT id FROM quizzes WHERE lesson_id = ? ORDER BY id LIMIT 1 FOR UPDATE`, lessonID).Scan(&quizID)
	switch {
	case errors.Is(err, sql.ErrNoRows):
		res, e := tx.Exec(`INSERT INTO quizzes (course_id, lesson_id, title, pass_score_pct) VALUES (?,?,?,?)`,
			courseID, lessonID, in.Title, in.PassScorePct)
		if e != nil {
			return e
		}
		quizID, _ = res.LastInsertId()
	case err != nil:
		return err
	default:
		if _, err = tx.Exec(`UPDATE quizzes SET title = ?, pass_score_pct = ? WHERE id = ?`,
			in.Title, in.PassScorePct, quizID); err != nil {
			return err
		}
	}
	if _, err = tx.Exec(`DELETE FROM quiz_questions WHERE quiz_id = ?`, quizID); err != nil {
		return err
	}
	for i, q := range in.Questions {
		choices, e := json.Marshal(q.Choices)
		if e != nil {
			return e
		}
		if _, err = tx.Exec(`INSERT INTO quiz_questions (quiz_id, question, choices, correct_choice, skill_tag, sort_order)
			VALUES (?,?,?,?,?,?)`, quizID, q.Question, choices, q.CorrectChoice, nullStr(q.SkillTag), i+1); err != nil {
			return err
		}
	}
	return tx.Commit()
}

// execer is the part of *sql.DB / *sql.Tx the quiz cleanup needs.
type execer interface {
	Exec(query string, args ...any) (sql.Result, error)
	QueryRow(query string, args ...any) *sql.Row
}

// deleteQuizzesWhere removes quizzes (questions cascade) matching the
// condition, refusing when any learner attempt references them: attempts
// are records of what a learner did and are never deleted here.
func deleteQuizzesWhere(x execer, cond string, arg int64) error {
	var attempts int
	if err := x.QueryRow(`SELECT COUNT(*) FROM quiz_attempts a JOIN quizzes q ON q.id = a.quiz_id WHERE `+cond, arg).Scan(&attempts); err != nil {
		return err
	}
	if attempts > 0 {
		return fmt.Errorf("%w: %w", ErrLocked, ErrQuizHasAttempts)
	}
	_, err := x.Exec(`DELETE q FROM quizzes q WHERE `+cond, arg)
	return err
}

const (
	quizzesOfLesson  = `q.lesson_id = ?`
	quizzesOfSection = `q.lesson_id IN (SELECT id FROM lessons WHERE section_id = ?)`
	quizzesOfCourse  = `q.course_id = ?`
)

func (r *Repository) DeleteLessonQuizzes(lessonID int64) error {
	return r.inTx(func(tx *sql.Tx) error { return deleteQuizzesWhere(tx, quizzesOfLesson, lessonID) })
}

func (r *Repository) inTx(fn func(*sql.Tx) error) error {
	tx, err := r.db.Begin()
	if err != nil {
		return err
	}
	if err := fn(tx); err != nil {
		_ = tx.Rollback()
		return err
	}
	return tx.Commit()
}

// QuizzesMissingQuestions counts quiz lessons of the course with no question.
func (r *Repository) QuizzesMissingQuestions(courseID int64) (int, error) {
	var n int
	err := r.db.QueryRow(`SELECT COUNT(*) FROM lessons l JOIN course_sections s ON s.id = l.section_id
		WHERE s.course_id = ? AND l.type = 'quiz' AND NOT EXISTS (
			SELECT 1 FROM quizzes q JOIN quiz_questions qq ON qq.quiz_id = q.id WHERE q.lesson_id = l.id)`, courseID).Scan(&n)
	return n, err
}
