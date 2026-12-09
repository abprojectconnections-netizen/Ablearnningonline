package instructor

import (
	"errors"
	"fmt"
	"strings"
)

// Quiz authoring: an instructor writes the questions for a lesson of type
// "quiz" while the course is editable (draft or rejected). The learner side
// (internal/quiz) reads the same `quizzes` / `quiz_questions` rows, so a
// saved quiz is what learners take once the course is published.
//
// Unlike the learner API, these responses include correct_choice: only the
// owning instructor can read them.

const (
	maxQuizQuestions = 50
	minChoices       = 2
	maxChoices       = 6
	defaultPassPct   = 70
)

// ErrNotQuizLesson is returned for quiz writes on a lesson of another type.
var ErrNotQuizLesson = errors.New("lesson is not a quiz lesson")

// ErrQuizHasAttempts blocks deleting a quiz that learners already took.
var ErrQuizHasAttempts = errors.New("learners have already taken this quiz")

type QuizChoice struct {
	ID   string `json:"id"`
	Text string `json:"text"`
}

type QuizQuestion struct {
	ID            int64        `json:"id,omitempty"`
	Question      string       `json:"question"`
	Choices       []QuizChoice `json:"choices"`
	CorrectChoice string       `json:"correct_choice"`
	SkillTag      string       `json:"skill_tag"`
}

// QuizInput is the PUT body; it replaces the lesson's quiz as a whole.
type QuizInput struct {
	Title        string         `json:"title"`
	PassScorePct float64        `json:"pass_score_pct"`
	Questions    []QuizQuestion `json:"questions"`
}

type AuthoredQuiz struct {
	ID           int64          `json:"id"`
	LessonID     int64          `json:"lesson_id"`
	CourseID     int64          `json:"course_id"`
	Title        string         `json:"title"`
	PassScorePct float64        `json:"pass_score_pct"`
	Questions    []QuizQuestion `json:"questions"`
}

func runeLen(s string) int { return len([]rune(s)) }

// validateQuiz trims and checks the input in place. Choice ids default to
// a, b, c… so the app can send text only.
func validateQuiz(in *QuizInput) error {
	in.Title = strings.TrimSpace(in.Title)
	if in.Title == "" || runeLen(in.Title) > 200 {
		return invalid("quiz title is required (max 200 characters)")
	}
	if in.PassScorePct == 0 {
		in.PassScorePct = defaultPassPct
	}
	if in.PassScorePct < 1 || in.PassScorePct > 100 {
		return invalid("pass_score_pct must be between 1 and 100")
	}
	if len(in.Questions) == 0 || len(in.Questions) > maxQuizQuestions {
		return invalid(fmt.Sprintf("a quiz needs 1-%d questions", maxQuizQuestions))
	}
	for i := range in.Questions {
		q := &in.Questions[i]
		n := i + 1
		q.ID = 0
		q.Question = strings.TrimSpace(q.Question)
		q.SkillTag = strings.TrimSpace(q.SkillTag)
		q.CorrectChoice = strings.TrimSpace(q.CorrectChoice)
		if q.Question == "" || runeLen(q.Question) > 2000 {
			return invalid(fmt.Sprintf("question %d: text is required (max 2000 characters)", n))
		}
		if runeLen(q.SkillTag) > 100 {
			return invalid(fmt.Sprintf("question %d: skill_tag is too long (max 100)", n))
		}
		if len(q.Choices) < minChoices || len(q.Choices) > maxChoices {
			return invalid(fmt.Sprintf("question %d: needs %d-%d choices", n, minChoices, maxChoices))
		}
		seen := map[string]bool{}
		for j := range q.Choices {
			c := &q.Choices[j]
			c.ID = strings.TrimSpace(c.ID)
			c.Text = strings.TrimSpace(c.Text)
			if c.ID == "" {
				c.ID = string(rune('a' + j))
			}
			if len(c.ID) > 10 {
				return invalid(fmt.Sprintf("question %d: choice id too long (max 10)", n))
			}
			if seen[c.ID] {
				return invalid(fmt.Sprintf("question %d: duplicate choice id %q", n, c.ID))
			}
			seen[c.ID] = true
			if c.Text == "" || runeLen(c.Text) > 500 {
				return invalid(fmt.Sprintf("question %d: every choice needs text (max 500 characters)", n))
			}
		}
		if !seen[q.CorrectChoice] {
			return invalid(fmt.Sprintf("question %d: correct_choice must be one of the choice ids", n))
		}
	}
	return nil
}

// quizLesson checks ownership, editability (for writes) and lesson type.
func (s *Service) quizLesson(userID, lessonID int64, write bool) (CourseMeta, error) {
	id, err := s.instructorID(userID)
	if err != nil {
		return CourseMeta{}, err
	}
	m, err := s.repo.CourseMetaByLesson(lessonID)
	if err != nil {
		return m, err
	}
	if m.InstructorID != id {
		return m, ErrForbidden
	}
	if write && !editable(m.Status) {
		return m, fmt.Errorf("%w (status: %s)", ErrLocked, m.Status)
	}
	typ, err := s.repo.LessonType(lessonID)
	if err != nil {
		return m, err
	}
	if typ != "quiz" {
		return m, fmt.Errorf("%w: %w", ErrValidation, ErrNotQuizLesson)
	}
	return m, nil
}

// GetLessonQuiz returns the lesson's quiz with answers. ErrNotFound when the
// lesson has no quiz yet.
func (s *Service) GetLessonQuiz(userID, lessonID int64) (AuthoredQuiz, error) {
	if _, err := s.quizLesson(userID, lessonID, false); err != nil {
		return AuthoredQuiz{}, err
	}
	return s.repo.LessonQuiz(lessonID)
}

// SaveLessonQuiz creates or replaces the lesson's quiz in one transaction.
func (s *Service) SaveLessonQuiz(userID, lessonID int64, in QuizInput) (AuthoredQuiz, error) {
	if err := validateQuiz(&in); err != nil {
		return AuthoredQuiz{}, err
	}
	m, err := s.quizLesson(userID, lessonID, true)
	if err != nil {
		return AuthoredQuiz{}, err
	}
	if err := s.repo.SaveLessonQuiz(m.ID, lessonID, in); err != nil {
		return AuthoredQuiz{}, err
	}
	return s.repo.LessonQuiz(lessonID)
}

// DeleteLessonQuiz removes the lesson's quiz and its questions.
func (s *Service) DeleteLessonQuiz(userID, lessonID int64) error {
	if _, err := s.quizLesson(userID, lessonID, true); err != nil {
		return err
	}
	return s.repo.DeleteLessonQuizzes(lessonID)
}
