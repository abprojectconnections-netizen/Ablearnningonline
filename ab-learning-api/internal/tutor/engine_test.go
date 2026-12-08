package tutor

import (
	"strings"
	"testing"
)

func TestDetectIntent(t *testing.T) {
	cases := []struct {
		action, msg string
		want        Intent
		ok          bool
	}{
		{"quiz_me", "ทดสอบฉัน", IntentQuiz, true},
		{"career_advice", "แนะนำอาชีพ", IntentCareer, true},
		{"explain", "อธิบายให้หน่อย", IntentExplain, true},
		{"example", "ขอตัวอย่าง", IntentExample, true},
		{"drop_tables", "x", "", false},
		{"", "อยากเรียนต่อ บทต่อไปคืออะไร", IntentProgress, true},
		{"", "Quiz me on SQL", IntentQuiz, true},
		{"", "สายงาน data ต้องเรียนอะไร", IntentCareer, true},
		{"", "สวัสดีครับ", IntentHelp, true},
		{"", "hi", IntentHelp, true},
		{"", "ขอตัวอย่าง JOIN", IntentExample, true},
		{"", "SQL join คืออะไร", IntentExplain, true},
	}
	for _, c := range cases {
		got, ok := DetectIntent(c.action, c.msg)
		if got != c.want || ok != c.ok {
			t.Errorf("DetectIntent(%q, %q) = %q,%v; want %q,%v", c.action, c.msg, got, ok, c.want, c.ok)
		}
	}
}

func TestSearchTerms(t *testing.T) {
	cases := map[string][]string{
		"SQL join คืออะไร":        {"sql", "join"},
		"What is a Go interface?": {"go", "interface"},
		"อธิบายเรื่องขอบเขตตัวแปรหน่อย": {"ขอบเขตตัวแปร"},
		"C++ and C#":                  {"c++", "c#"},
		"a b c d e f g h":             nil,
		"one two three four five six": {"one", "two", "three", "four", "five"},
		"SQL sql SQL":                 {"sql"},
	}
	for in, want := range cases {
		got := SearchTerms(in)
		if strings.Join(got, "|") != strings.Join(want, "|") {
			t.Errorf("SearchTerms(%q) = %q, want %q", in, got, want)
		}
	}
}

func TestReplyNamesOnlyGivenFacts(t *testing.T) {
	help := Reply(IntentHelp, Facts{FirstName: "Ploy"})
	if !strings.Contains(help, "Ploy") || !strings.Contains(help, "ผู้ช่วยแบบพื้นฐาน") {
		t.Errorf("help = %q", help)
	}
	if got := Reply(IntentHelp, Facts{}); !strings.Contains(got, "สวัสดี คุณ") {
		t.Errorf("anonymous help = %q", got)
	}

	progress := Reply(IntentProgress, Facts{InProgress: []CourseProgress{
		{CourseTitle: "Go Backend", ProgressPct: 42.4, NextLesson: "Interfaces"},
		{CourseTitle: "SQL", ProgressPct: 100},
	}})
	for _, want := range []string{"Go Backend — 42%", "บทต่อไป: Interfaces", "SQL — 100%"} {
		if !strings.Contains(progress, want) {
			t.Errorf("progress lacks %q: %s", want, progress)
		}
	}
	if strings.Contains(progress, "SQL — 100% · บทต่อไป") {
		t.Errorf("finished course shows a next lesson: %s", progress)
	}
	empty := Reply(IntentProgress, Facts{Suggested: []CourseSuggestion{{Title: "Data 101", Level: "beginner", Rating: 4.7}}})
	if !strings.Contains(empty, "ยังไม่มีคอร์สที่กำลังเรียน") || !strings.Contains(empty, "Data 101 (beginner) ★4.7") {
		t.Errorf("no courses = %q", empty)
	}

	quiz := Reply(IntentQuiz, Facts{Question: &QuizQuestion{
		CourseTitle: "SQL", QuizTitle: "Joins", Question: "Which join keeps all left rows?",
		Choices: []Choice{{"a", "INNER"}, {"b", "LEFT"}},
	}})
	for _, want := range []string{"Which join keeps all left rows?", "a) INNER", "b) LEFT", "ทำแบบทดสอบในบทเรียน"} {
		if !strings.Contains(quiz, want) {
			t.Errorf("quiz lacks %q: %s", want, quiz)
		}
	}
	if got := Reply(IntentQuiz, Facts{}); !strings.Contains(got, "ยังไม่มีแบบทดสอบ") {
		t.Errorf("no quiz = %q", got)
	}

	career := Reply(IntentCareer, Facts{Careers: []string{"Backend Developer"}})
	if !strings.Contains(career, "Backend Developer") || !strings.Contains(career, "สำรวจ") {
		t.Errorf("career = %q", career)
	}

	explain := Reply(IntentExplain, Facts{Matches: []LessonMatch{
		{CourseTitle: "SQL", Lesson: "Joins", LessonType: "video", Enrolled: true},
		{CourseTitle: "Data", Lesson: "Join practice", LessonType: "project"},
	}})
	for _, want := range []string{"SQL — Joins [วิดีโอ]", "Data — Join practice [โปรเจกต์] (ยังไม่ได้ลงทะเบียน)", "ยังอธิบายเนื้อหาเองไม่ได้"} {
		if !strings.Contains(explain, want) {
			t.Errorf("explain lacks %q: %s", want, explain)
		}
	}
	example := Reply(IntentExample, Facts{Matches: []LessonMatch{{CourseTitle: "X", Lesson: "Y", LessonType: "odd"}}})
	if !strings.Contains(example, "ตัวอย่าง") || !strings.Contains(example, "[odd]") {
		t.Errorf("example = %q", example)
	}
	if got := Reply(IntentExplain, Facts{}); !strings.Contains(got, "ยังไม่พบบทเรียน") || !strings.Contains(got, "ฉันช่วยได้ดังนี้") {
		t.Errorf("no match = %q", got)
	}
}
