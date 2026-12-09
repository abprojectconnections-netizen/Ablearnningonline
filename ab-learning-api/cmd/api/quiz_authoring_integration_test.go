package main

import (
	"bytes"
	"fmt"
	"net/http"
	"testing"
	"time"
)

// TestInstructorQuizAuthoringAgainstMySQL: an instructor writes a quiz for a
// quiz lesson, the course cannot be submitted until it has questions, the
// answers stay with the instructor, a learner takes the published quiz and
// is graded against what the instructor wrote, and a published quiz is
// locked. Deleting a draft with a quiz works (quizzes.lesson_id does not
// cascade from lessons).
func TestInstructorQuizAuthoringAgainstMySQL(t *testing.T) {
	a := newHarness(t)
	inst := a.tokenFor("instructor@ablearning.co", "INSTRUCTOR")
	admin := a.tokenFor("admin@ablearning.co", "ADMIN")
	learner := a.tokenFor("learner@ablearning.co", "LEARNER")

	var category int64
	if err := a.db.QueryRow(`SELECT id FROM categories ORDER BY id LIMIT 1`).Scan(&category); err != nil {
		t.Fatal(err)
	}
	title := fmt.Sprintf("Quiz Authoring %d", time.Now().UnixNano())
	var course struct {
		ID int64 `json:"id"`
	}
	a.must(http.StatusCreated, "POST", "/api/v1/instructor/courses", inst, map[string]any{
		"title": title, "description": "A free course with a quiz.", "category_id": category, "price": 0,
	}, &course)
	cpath := fmt.Sprintf("/api/v1/instructor/courses/%d", course.ID)
	var section, quizLesson, article struct {
		ID int64 `json:"id"`
	}
	a.must(http.StatusCreated, "POST", "/api/v1/course-sections", inst, map[string]any{"course_id": course.ID, "title": "S1"}, &section)
	a.must(http.StatusCreated, "POST", "/api/v1/lessons", inst, map[string]any{
		"section_id": section.ID, "title": "Reading", "type": "article",
	}, &article)
	a.must(http.StatusCreated, "POST", "/api/v1/lessons", inst, map[string]any{
		"section_id": section.ID, "title": "Check yourself", "type": "quiz",
	}, &quizLesson)
	qpath := fmt.Sprintf("/api/v1/instructor/lessons/%d/quiz", quizLesson.ID)

	// No quiz yet: 404, and the course cannot be submitted.
	if got, raw := a.call("GET", qpath, inst, nil); got != http.StatusNotFound {
		t.Fatalf("quiz before authoring: %d %s", got, raw)
	}
	if got, raw := a.call("POST", cpath+"/submit", inst, nil); got != http.StatusUnprocessableEntity || !bytes.Contains(raw, []byte("quiz lesson")) {
		t.Fatalf("submit with an empty quiz lesson: %d %s", got, raw)
	}

	// Validation: correct answer not among the choices; quiz on an article.
	bad := map[string]any{"title": "Q", "questions": []map[string]any{{
		"question": "2+2?", "choices": []map[string]string{{"text": "3"}, {"text": "4"}}, "correct_choice": "z",
	}}}
	if got, raw := a.call("PUT", qpath, inst, bad); got != http.StatusUnprocessableEntity {
		t.Fatalf("invalid correct_choice: %d %s", got, raw)
	}
	good := map[string]any{"title": "แบบทดสอบท้ายบท", "pass_score_pct": 50, "questions": []map[string]any{
		{"question": "2+2 เท่ากับเท่าไร", "choices": []map[string]string{{"text": "3"}, {"text": "4"}, {"text": "5"}}, "correct_choice": "b", "skill_tag": "คณิต"},
		{"question": "Go ใช้คำสั่งใดคอมไพล์", "choices": []map[string]string{{"text": "go build"}, {"text": "go fly"}}, "correct_choice": "a"},
	}}
	if got, raw := a.call("PUT", fmt.Sprintf("/api/v1/instructor/lessons/%d/quiz", article.ID), inst, good); got != http.StatusUnprocessableEntity {
		t.Fatalf("quiz on an article lesson: %d %s", got, raw)
	}

	// Learners cannot author.
	if got, _ := a.call("PUT", qpath, learner, good); got != http.StatusForbidden {
		t.Fatalf("learner writing a quiz: %d", got)
	}

	// Save, then replace with a smaller set: the quiz row stays, questions are replaced.
	type authored struct {
		ID        int64 `json:"id"`
		Title     string
		Questions []struct {
			ID            int64  `json:"id"`
			Question      string `json:"question"`
			CorrectChoice string `json:"correct_choice"`
			Choices       []struct {
				ID string `json:"id"`
			} `json:"choices"`
		} `json:"questions"`
	}
	var q1, q2 authored
	a.must(http.StatusOK, "PUT", qpath, inst, good, &q1)
	if len(q1.Questions) != 2 || q1.Questions[0].CorrectChoice != "b" || len(q1.Questions[0].Choices) != 3 || q1.Questions[0].Choices[2].ID != "c" {
		t.Fatalf("saved quiz: %+v", q1)
	}
	a.must(http.StatusOK, "PUT", qpath, inst, good, &q2)
	if q2.ID != q1.ID {
		t.Fatalf("re-saving created a second quiz: %d vs %d", q2.ID, q1.ID)
	}
	var quizzes, questions int
	_ = a.db.QueryRow(`SELECT COUNT(*) FROM quizzes WHERE lesson_id = ?`, quizLesson.ID).Scan(&quizzes)
	_ = a.db.QueryRow(`SELECT COUNT(*) FROM quiz_questions WHERE quiz_id = ?`, q1.ID).Scan(&questions)
	if quizzes != 1 || questions != 2 {
		t.Fatalf("after two saves: %d quizzes, %d questions", quizzes, questions)
	}

	// The builder view shows how many questions each quiz lesson has.
	var built struct {
		Sections []struct {
			Lessons []struct {
				ID            int64 `json:"id"`
				QuestionCount int   `json:"question_count"`
			} `json:"lessons"`
		} `json:"sections"`
	}
	a.must(http.StatusOK, "GET", cpath, inst, nil, &built)
	counted := false
	for _, l := range built.Sections[0].Lessons {
		if l.ID == quizLesson.ID {
			counted = l.QuestionCount == 2
		}
	}
	if !counted {
		t.Fatalf("question_count missing from the builder view: %+v", built)
	}

	// Submit → approve → learner enrolls (free) and takes the quiz.
	a.must(http.StatusOK, "POST", cpath+"/submit", inst, nil, nil)
	a.must(http.StatusOK, "POST", fmt.Sprintf("/api/v1/admin/courses/%d/approve", course.ID), admin, nil, nil)
	if got, raw := a.call("POST", "/api/v1/enrollments", learner, map[string]any{"course_id": course.ID}); got != http.StatusOK && got != http.StatusCreated {
		t.Fatalf("enroll: %d %s", got, raw)
	}
	got, raw := a.call("GET", fmt.Sprintf("/api/v1/lessons/%d/quiz", quizLesson.ID), learner, nil)
	if got != http.StatusOK || bytes.Contains(raw, []byte("correct_choice")) {
		t.Fatalf("learner quiz: %d %s", got, raw)
	}
	var taken struct {
		ID        int64 `json:"id"`
		Questions []struct {
			ID int64 `json:"id"`
		} `json:"questions"`
	}
	_ = jsonInto(raw, &taken)
	if taken.ID != q2.ID || len(taken.Questions) != 2 {
		t.Fatalf("learner sees another quiz: %+v", taken)
	}
	// One right (b), one wrong (b instead of a): 50% meets the 50% bar.
	answers := map[string]string{fmt.Sprint(taken.Questions[0].ID): "b", fmt.Sprint(taken.Questions[1].ID): "b"}
	var result struct {
		ScorePct float64 `json:"score_pct"`
		Passed   bool    `json:"passed"`
	}
	a.must(http.StatusOK, "POST", fmt.Sprintf("/api/v1/quizzes/%d/submit", taken.ID), learner, map[string]any{"answers": answers}, &result)
	if result.ScorePct != 50 || !result.Passed {
		t.Fatalf("graded against the authored answers: %+v", result)
	}

	// Published: the quiz is read-only.
	a.must(http.StatusOK, "GET", qpath, inst, nil, nil)
	if got, _ := a.call("PUT", qpath, inst, good); got != http.StatusConflict {
		t.Fatalf("editing a published quiz: %d", got)
	}
	if got, _ := a.call("DELETE", qpath, inst, nil); got != http.StatusConflict {
		t.Fatalf("deleting a published quiz: %d", got)
	}

	// A draft with a quiz can be cleaned up: quiz delete, lesson type change,
	// lesson delete and course delete all remove the quiz rows.
	var draft, s2, l2 struct {
		ID int64 `json:"id"`
	}
	a.must(http.StatusCreated, "POST", "/api/v1/instructor/courses", inst, map[string]any{"title": title + " draft", "category_id": category}, &draft)
	a.must(http.StatusCreated, "POST", "/api/v1/course-sections", inst, map[string]any{"course_id": draft.ID, "title": "S"}, &s2)
	a.must(http.StatusCreated, "POST", "/api/v1/lessons", inst, map[string]any{"section_id": s2.ID, "title": "Q", "type": "quiz"}, &l2)
	l2path := fmt.Sprintf("/api/v1/instructor/lessons/%d/quiz", l2.ID)
	a.must(http.StatusOK, "PUT", l2path, inst, good, nil)
	if got, _ := a.call("DELETE", l2path, inst, nil); got != http.StatusNoContent {
		t.Fatalf("delete quiz: %d", got)
	}
	if got, _ := a.call("GET", l2path, inst, nil); got != http.StatusNotFound {
		t.Fatalf("quiz after delete: %d", got)
	}
	a.must(http.StatusOK, "PUT", l2path, inst, good, nil)
	a.ok("PUT", fmt.Sprintf("/api/v1/lessons/%d", l2.ID), inst, map[string]any{"section_id": s2.ID, "title": "Now reading", "type": "article"})
	_ = a.db.QueryRow(`SELECT COUNT(*) FROM quizzes WHERE lesson_id = ?`, l2.ID).Scan(&quizzes)
	if quizzes != 0 {
		t.Fatalf("lesson changed to article kept %d quiz(zes)", quizzes)
	}
	a.ok("PUT", fmt.Sprintf("/api/v1/lessons/%d", l2.ID), inst, map[string]any{"section_id": s2.ID, "title": "Q", "type": "quiz"})
	a.must(http.StatusOK, "PUT", l2path, inst, good, nil)
	if got, raw := a.call("DELETE", fmt.Sprintf("/api/v1/instructor/courses/%d", draft.ID), inst, nil); got != http.StatusNoContent {
		t.Fatalf("delete draft with a quiz: %d %s", got, raw)
	}
	_ = a.db.QueryRow(`SELECT COUNT(*) FROM quizzes WHERE course_id = ?`, draft.ID).Scan(&quizzes)
	if quizzes != 0 {
		t.Fatalf("deleted draft left %d quiz(zes)", quizzes)
	}
}
