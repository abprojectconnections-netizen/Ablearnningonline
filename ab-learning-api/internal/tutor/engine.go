// Package tutor is the AI Tutor endpoint. Owner decision (8 Dec 2026): a
// rule-based assistant until an AI provider is chosen. It does not
// generate text; it answers from the platform's own data (the learner's
// courses and progress, lesson titles, quiz questions, the catalog) and
// says plainly when it cannot help. The Engine is pure: the Service
// gathers the facts, the Engine turns them into a reply.
package tutor

import (
	"fmt"
	"strings"
	"unicode"
)

// Intent is what the learner asked for.
type Intent string

const (
	IntentHelp     Intent = "help"
	IntentProgress Intent = "progress"
	IntentExplain  Intent = "explain"
	IntentExample  Intent = "example"
	IntentQuiz     Intent = "quiz_me"
	IntentCareer   Intent = "career_advice"
)

// Actions the app's quick buttons send; anything else is refused.
var actions = map[string]Intent{
	"explain": IntentExplain, "example": IntentExample,
	"quiz_me": IntentQuiz, "career_advice": IntentCareer,
	"progress": IntentProgress, "help": IntentHelp,
}

// keywords map free text to an intent (Thai and English). Checked in
// order; the first list with a hit wins.
var keywords = []struct {
	intent Intent
	words  []string
}{
	{IntentQuiz, []string{"ทดสอบ", "แบบทดสอบ", "ควิซ", "ถามฉัน", "quiz", "test me"}},
	{IntentCareer, []string{"อาชีพ", "สายงาน", "หางาน", "career", "job"}},
	{IntentProgress, []string{"เรียนต่อ", "ต่อไป", "ความคืบหน้า", "ถึงไหน", "progress", "continue", "next lesson"}},
	{IntentExample, []string{"ตัวอย่าง", "example"}},
	{IntentHelp, []string{"ช่วยอะไร", "ทำอะไรได้", "สวัสดี", "hello", "help"}},
}

// DetectIntent picks the intent from the quick action or the text.
// Free text without a keyword is treated as a question to look up.
func DetectIntent(action, message string) (Intent, bool) {
	if action != "" {
		in, ok := actions[action]
		return in, ok
	}
	lower := strings.ToLower(message)
	for _, k := range keywords {
		for _, w := range k.words {
			if strings.Contains(lower, w) {
				return k.intent, true
			}
		}
	}
	if strings.TrimSpace(lower) == "hi" {
		return IntentHelp, true
	}
	return IntentExplain, true
}

// englishStop are whole words dropped from search terms.
var englishStop = map[string]bool{
	"what": true, "is": true, "are": true, "the": true, "a": true, "an": true, "how": true, "to": true,
	"why": true, "explain": true, "example": true, "please": true, "of": true, "in": true, "and": true,
	"me": true, "or": true, "do": true, "does": true, "can": true, "you": true, "i": true,
}

// thaiFillers are question words cut out of a Thai run (Thai has no
// spaces). Longest first, and only words that do not occur inside
// technical terms (so not "ขอ", which is inside "ขอบเขต").
var thaiFillers = []string{
	"คืออะไร", "อย่างไร", "ตัวอย่าง", "อธิบาย", "หน่อย", "ยังไง", "ทำไม", "เรื่อง", "อะไร", "ช่วย", "ครับ", "ค่ะ", "คะ",
}

// SearchTerms extracts up to five words worth looking up.
func SearchTerms(message string) []string {
	fields := strings.FieldsFunc(strings.ToLower(message), func(r rune) bool {
		return unicode.IsSpace(r) || (unicode.IsPunct(r) && r != '+' && r != '#')
	})
	var out []string
	seen := map[string]bool{}
	for _, f := range fields {
		if !isASCII(f) {
			for _, w := range thaiFillers {
				f = strings.ReplaceAll(f, w, " ")
			}
		}
		for _, part := range strings.Fields(f) {
			if englishStop[part] || len([]rune(part)) < 2 || seen[part] {
				continue
			}
			seen[part] = true
			out = append(out, part)
			if len(out) == 5 {
				return out
			}
		}
	}
	return out
}

func isASCII(s string) bool {
	for _, r := range s {
		if r > unicode.MaxASCII {
			return false
		}
	}
	return true
}

// Facts are what the Service found for this learner and question.
type Facts struct {
	FirstName  string
	InProgress []CourseProgress
	Matches    []LessonMatch
	Question   *QuizQuestion
	Suggested  []CourseSuggestion
	Careers    []string
}

type CourseProgress struct {
	CourseTitle string
	ProgressPct float64
	NextLesson  string // empty when every lesson is done
}

type LessonMatch struct {
	CourseTitle string
	Lesson      string
	LessonType  string
	Enrolled    bool
}

type QuizQuestion struct {
	CourseTitle string
	QuizTitle   string
	Question    string
	Choices     []Choice
}

type Choice struct {
	ID   string `json:"id"`
	Text string `json:"text"`
}

type CourseSuggestion struct {
	Title  string
	Level  string
	Rating float64
}

const capabilities = "ฉันช่วยได้ดังนี้:\n" +
	"• ค้นหาบทเรียนที่เกี่ยวกับเรื่องที่ถาม (พิมพ์หัวข้อ เช่น \"SQL join\")\n" +
	"• บอกว่าเรียนถึงไหนและบทต่อไปคืออะไร (\"เรียนต่อ\")\n" +
	"• สุ่มคำถามจากแบบทดสอบในคอร์สของคุณ (\"ทดสอบฉัน\")\n" +
	"• แนะนำคอร์สและเส้นทางอาชีพ (\"แนะนำอาชีพ\")\n" +
	"หมายเหตุ: ตอนนี้เป็นผู้ช่วยแบบพื้นฐาน ตอบจากข้อมูลบทเรียนในระบบ ยังไม่ใช่ AI ที่อธิบายเนื้อหาเองได้"

var typeLabel = map[string]string{"video": "วิดีโอ", "article": "บทความ", "quiz": "แบบทดสอบ", "project": "โปรเจกต์"}

// Reply builds the answer. It never invents content: every course, lesson
// and question it names comes from Facts.
func Reply(intent Intent, f Facts) string {
	var b strings.Builder
	switch intent {
	case IntentHelp:
		name := f.FirstName
		if name == "" {
			name = "คุณ"
		}
		fmt.Fprintf(&b, "สวัสดี %s! %s", name, capabilities)

	case IntentProgress:
		if len(f.InProgress) == 0 {
			b.WriteString("ตอนนี้ยังไม่มีคอร์สที่กำลังเรียนอยู่ ")
			writeSuggestions(&b, f.Suggested)
			break
		}
		b.WriteString("ความคืบหน้าของคุณ:\n")
		for _, c := range f.InProgress {
			fmt.Fprintf(&b, "• %s — %.0f%%", c.CourseTitle, c.ProgressPct)
			if c.NextLesson != "" {
				fmt.Fprintf(&b, " · บทต่อไป: %s", c.NextLesson)
			}
			b.WriteString("\n")
		}
		b.WriteString("เปิดคอร์สจากแท็บ \"การเรียนของฉัน\" เพื่อเรียนต่อได้เลย")

	case IntentQuiz:
		if f.Question == nil {
			b.WriteString("ยังไม่มีแบบทดสอบในคอร์สที่คุณลงทะเบียนไว้ ลองลงทะเบียนคอร์สที่มีแบบทดสอบ หรือพิมพ์หัวข้อที่อยากทบทวน")
			break
		}
		q := f.Question
		fmt.Fprintf(&b, "คำถามจาก \"%s\" (%s):\n%s\n", q.QuizTitle, q.CourseTitle, q.Question)
		for _, c := range q.Choices {
			fmt.Fprintf(&b, "%s) %s\n", c.ID, c.Text)
		}
		b.WriteString("ลองคิดคำตอบไว้ แล้วทำแบบทดสอบในบทเรียนเพื่อดูเฉลยและบันทึกคะแนน")

	case IntentCareer:
		if len(f.Careers) > 0 {
			b.WriteString("เส้นทางอาชีพในระบบ: " + strings.Join(f.Careers, ", ") + "\nดูทักษะที่ต้องใช้และความคืบหน้าได้ที่เมนู \"เส้นทางอาชีพ\"\n")
		}
		writeSuggestions(&b, f.Suggested)

	default: // explain / example: point to the lessons that cover it
		if len(f.Matches) == 0 {
			b.WriteString("ยังไม่พบบทเรียนที่ตรงกับคำถามนี้ ลองพิมพ์คำสำคัญสั้น ๆ เช่น ชื่อหัวข้อหรือคำศัพท์\n\n")
			b.WriteString(capabilities)
			break
		}
		if intent == IntentExample {
			b.WriteString("บทเรียนที่มีตัวอย่างหรือแบบฝึกเกี่ยวกับเรื่องนี้:\n")
		} else {
			b.WriteString("เรื่องนี้มีสอนในบทเรียนเหล่านี้:\n")
		}
		for _, m := range f.Matches {
			note := ""
			if !m.Enrolled {
				note = " (ยังไม่ได้ลงทะเบียน)"
			}
			fmt.Fprintf(&b, "• %s — %s [%s]%s\n", m.CourseTitle, m.Lesson, labelOf(m.LessonType), note)
		}
		b.WriteString("ตอนนี้ฉันยังอธิบายเนื้อหาเองไม่ได้ แต่บทเรียนข้างต้นอธิบายเรื่องนี้ไว้")
	}
	return strings.TrimSpace(b.String())
}

func writeSuggestions(b *strings.Builder, s []CourseSuggestion) {
	if len(s) == 0 {
		b.WriteString("ดูคอร์สทั้งหมดได้ที่หน้า \"สำรวจ\"")
		return
	}
	b.WriteString("คอร์สที่แนะนำ:\n")
	for _, c := range s {
		fmt.Fprintf(b, "• %s", c.Title)
		if c.Level != "" {
			fmt.Fprintf(b, " (%s)", c.Level)
		}
		if c.Rating > 0 {
			fmt.Fprintf(b, " ★%.1f", c.Rating)
		}
		b.WriteString("\n")
	}
}

func labelOf(t string) string {
	if l, ok := typeLabel[t]; ok {
		return l
	}
	return t
}
