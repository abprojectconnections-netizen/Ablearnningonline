package main

import (
	"net/http"
	"strings"
	"testing"
)

// TestTutorAgainstMySQL: the rule-based tutor answers from real data,
// keeps one conversation per learner per day, stores both sides, and
// treats quotes in a question as plain text (terms are bound parameters).
func TestTutorAgainstMySQL(t *testing.T) {
	a := newHarness(t)
	learner := a.tokenFor("learner@ablearning.co", "LEARNER")
	instructor := a.tokenFor("instructor@ablearning.co", "INSTRUCTOR")

	type answer struct {
		Reply          string `json:"reply"`
		ConversationID int64  `json:"conversation_id"`
		Intent         string `json:"intent"`
	}
	ask := func(token, message, action string) answer {
		t.Helper()
		var out answer
		body := map[string]string{"message": message}
		if action != "" {
			body["action"] = action
		}
		a.must(http.StatusOK, "POST", "/api/v1/ai/tutor", token, body, &out)
		return out
	}

	help := ask(learner, "สวัสดี", "")
	if help.Intent != "help" || !strings.Contains(help.Reply, "ฉันช่วยได้ดังนี้") {
		t.Fatalf("help = %+v", help)
	}
	search := ask(learner, "SQL คืออะไร", "explain")
	if !strings.Contains(search.Reply, "Data Storytelling with SQL") {
		t.Fatalf("search did not find the seeded SQL course: %s", search.Reply)
	}
	progress := ask(learner, "เรียนต่อ", "")
	if progress.Intent != "progress" {
		t.Fatalf("progress = %+v", progress)
	}
	quiz := ask(learner, "ทดสอบฉัน", "quiz_me")
	if !strings.Contains(quiz.Reply, "คำถามจาก") && !strings.Contains(quiz.Reply, "ยังไม่มีแบบทดสอบ") {
		t.Fatalf("quiz = %s", quiz.Reply)
	}
	career := ask(learner, "แนะนำอาชีพ", "career_advice")
	if career.Intent != "career_advice" || career.Reply == "" {
		t.Fatalf("career = %+v", career)
	}
	odd := ask(learner, `zzqq' OR 'x'='x`, "")
	if !strings.Contains(odd.Reply, "ยังไม่พบบทเรียน") {
		t.Fatalf("wildcards matched lessons: %s", odd.Reply)
	}

	conv := help.ConversationID
	for _, x := range []answer{search, progress, quiz, career, odd} {
		if x.ConversationID != conv {
			t.Fatalf("conversation changed: %d then %d", conv, x.ConversationID)
		}
	}
	var users, assistants int
	if err := a.db.QueryRow(`SELECT SUM(role = 'user'), SUM(role = 'assistant') FROM ai_messages WHERE conversation_id = ?`, conv).
		Scan(&users, &assistants); err != nil {
		t.Fatal(err)
	}
	if users < 6 || users != assistants {
		t.Fatalf("stored messages: %d user, %d assistant", users, assistants)
	}

	other := ask(instructor, "help", "")
	if other.ConversationID == conv {
		t.Fatal("two users share a conversation")
	}
	if got, _ := a.call("POST", "/api/v1/ai/tutor", learner, map[string]string{"message": strings.Repeat("x", 1001)}); got != http.StatusBadRequest {
		t.Fatalf("1001-character message = %d, want 400", got)
	}
}
