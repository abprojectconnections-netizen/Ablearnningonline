package instructor

import (
	"errors"
	"strings"
	"testing"
)

func validQuiz() QuizInput {
	return QuizInput{
		Title: "  Quiz  ",
		Questions: []QuizQuestion{{
			ID:            99,
			Question:      " 2+2? ",
			Choices:       []QuizChoice{{Text: " 3 "}, {Text: "4"}},
			CorrectChoice: " b ",
		}},
	}
}

func TestValidateQuizNormalises(t *testing.T) {
	in := validQuiz()
	if err := validateQuiz(&in); err != nil {
		t.Fatal(err)
	}
	q := in.Questions[0]
	if in.Title != "Quiz" || in.PassScorePct != defaultPassPct || q.ID != 0 || q.Question != "2+2?" ||
		q.Choices[0].ID != "a" || q.Choices[1].ID != "b" || q.Choices[0].Text != "3" || q.CorrectChoice != "b" {
		t.Fatalf("not normalised: %+v", in)
	}
}

func TestValidateQuizRejects(t *testing.T) {
	cases := map[string]func(*QuizInput){
		"no title":          func(in *QuizInput) { in.Title = " " },
		"long title":        func(in *QuizInput) { in.Title = strings.Repeat("ก", 201) },
		"pass too high":     func(in *QuizInput) { in.PassScorePct = 101 },
		"pass negative":     func(in *QuizInput) { in.PassScorePct = -1 },
		"no questions":      func(in *QuizInput) { in.Questions = nil },
		"too many":          func(in *QuizInput) { in.Questions = make([]QuizQuestion, maxQuizQuestions+1) },
		"empty question":    func(in *QuizInput) { in.Questions[0].Question = "" },
		"long skill":        func(in *QuizInput) { in.Questions[0].SkillTag = strings.Repeat("x", 101) },
		"one choice":        func(in *QuizInput) { in.Questions[0].Choices = in.Questions[0].Choices[:1] },
		"seven choices":     func(in *QuizInput) { in.Questions[0].Choices = make([]QuizChoice, 7) },
		"empty choice text": func(in *QuizInput) { in.Questions[0].Choices[1].Text = " " },
		"duplicate ids": func(in *QuizInput) {
			in.Questions[0].Choices = []QuizChoice{{ID: "x", Text: "1"}, {ID: "x", Text: "2"}}
		},
		"long choice id":   func(in *QuizInput) { in.Questions[0].Choices[0].ID = strings.Repeat("a", 11) },
		"answer not found": func(in *QuizInput) { in.Questions[0].CorrectChoice = "c" },
	}
	for name, mutate := range cases {
		t.Run(name, func(t *testing.T) {
			in := validQuiz()
			mutate(&in)
			if err := validateQuiz(&in); !errors.Is(err, ErrValidation) {
				t.Fatalf("want validation error, got %v", err)
			}
		})
	}
}

func TestValidateQuizThaiLengthsCountCharacters(t *testing.T) {
	in := validQuiz()
	in.Title = strings.Repeat("ก", 200) // 600 bytes, 200 characters
	if err := validateQuiz(&in); err != nil {
		t.Fatalf("200 Thai characters should be allowed: %v", err)
	}
}
