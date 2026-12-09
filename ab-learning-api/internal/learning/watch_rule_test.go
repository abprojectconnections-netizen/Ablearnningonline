package learning

import (
	"context"
	"errors"
	"testing"
	"time"
)

type fakeClock struct {
	opened time.Time
	ok     bool
	err    error
}

func (f *fakeClock) MarkLessonOpened(context.Context, int64, int64) error { return nil }
func (f *fakeClock) LessonOpenedAt(context.Context, int64, int64) (time.Time, bool, error) {
	return f.opened, f.ok, f.err
}

func TestWatchMoreSeconds(t *testing.T) {
	now := time.Date(2026, 12, 9, 12, 0, 0, 0, time.UTC)
	video := Lesson{ID: 1, Type: "video", DurationSeconds: 100}
	cases := []struct {
		name   string
		pct    int
		lesson Lesson
		clock  *fakeClock
		want   int
	}{
		{"rule off", 0, video, &fakeClock{}, 0},
		{"article", 50, Lesson{Type: "article", DurationSeconds: 100}, &fakeClock{}, 0},
		{"no duration", 50, Lesson{Type: "video"}, &fakeClock{}, 0},
		{"never opened", 50, video, &fakeClock{}, 50},
		{"opened 10s ago", 50, video, &fakeClock{opened: now.Add(-10 * time.Second), ok: true}, 40},
		{"opened long ago", 50, video, &fakeClock{opened: now.Add(-time.Hour), ok: true}, 0},
		{"over 100 is capped", 150, video, &fakeClock{opened: now.Add(-99 * time.Second), ok: true}, 1},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			pct := c.pct
			s := (&Service{}).WithWatchRule(c.clock, func(context.Context) int { return pct })
			s.now = func() time.Time { return now }
			got, err := s.watchMoreSeconds(context.Background(), 9, c.lesson)
			if err != nil || got != c.want {
				t.Fatalf("got %d, %v; want %d", got, err, c.want)
			}
		})
	}

	s := (&Service{}).WithWatchRule(&fakeClock{err: errors.New("db")}, func(context.Context) int { return 50 })
	if _, err := s.watchMoreSeconds(context.Background(), 9, video); err == nil {
		t.Fatal("clock error swallowed")
	}
	if got, _ := (&Service{}).watchMoreSeconds(context.Background(), 9, video); got != 0 {
		t.Fatal("no rule configured must not block")
	}
}
