package main

import (
	"fmt"
	"net/http"
	"testing"
	"time"
)

// TestMinimumWatchRuleAgainstMySQL: with video_min_watch_pct set, a video
// lesson opened a moment ago cannot be completed (the answer says how long
// to keep watching); once enough server time has passed it can. With the
// setting at 0 (default) nothing changes.
func TestMinimumWatchRuleAgainstMySQL(t *testing.T) {
	a := newHarness(t)
	admin := a.tokenFor("admin@ablearning.co", "ADMIN")
	learner := a.tokenFor("learner@ablearning.co", "LEARNER")

	inst := a.tokenFor("instructor@ablearning.co", "INSTRUCTOR")
	// A fresh free course with one 2-minute video lesson; the learner enrolls.
	var category int64
	if err := a.db.QueryRow(`SELECT id FROM categories ORDER BY id LIMIT 1`).Scan(&category); err != nil {
		t.Fatal(err)
	}
	var course, section, lesson struct {
		ID int64 `json:"id"`
	}
	a.must(http.StatusCreated, "POST", "/api/v1/instructor/courses", inst, map[string]any{
		"title": fmt.Sprintf("Watch rule %d", time.Now().UnixNano()), "description": "d", "category_id": category, "price": 0,
	}, &course)
	a.must(http.StatusCreated, "POST", "/api/v1/course-sections", inst, map[string]any{"course_id": course.ID, "title": "S"}, &section)
	a.must(http.StatusCreated, "POST", "/api/v1/lessons", inst, map[string]any{
		"section_id": section.ID, "title": "Video", "type": "video", "video_url": "https://example.test/v.mp4", "duration_seconds": 120,
	}, &lesson)
	a.must(http.StatusOK, "POST", fmt.Sprintf("/api/v1/instructor/courses/%d/submit", course.ID), inst, nil, nil)
	a.must(http.StatusOK, "POST", fmt.Sprintf("/api/v1/admin/courses/%d/approve", course.ID), admin, nil, nil)
	a.ok("POST", "/api/v1/enrollments", learner, map[string]any{"course_id": course.ID})
	lessonID, duration := lesson.ID, 120
	var enrollmentID int64
	if err := a.db.QueryRow(`SELECT e.id FROM enrollments e JOIN users u ON u.id = e.user_id
		WHERE u.email = 'learner@ablearning.co' AND e.course_id = ?`, course.ID).Scan(&enrollmentID); err != nil {
		t.Fatal(err)
	}

	a.ok("PUT", "/api/v1/admin/settings", admin, map[string]any{"video_min_watch_pct": 50})
	t.Cleanup(func() { a.ok("PUT", "/api/v1/admin/settings", admin, map[string]any{"video_min_watch_pct": 0}) })

	a.must(http.StatusOK, "GET", fmt.Sprintf("/api/v1/lessons/%d", lessonID), learner, nil, nil)
	path := fmt.Sprintf("/api/v1/lessons/%d/progress", lessonID)
	type result struct {
		Lesson struct {
			Status string `json:"status"`
		} `json:"lesson"`
		WatchMore int `json:"watch_more_seconds"`
	}
	var r result
	a.must(http.StatusOK, "POST", path, learner, map[string]any{"watched_seconds": duration, "status": "completed"}, &r)
	if r.Lesson.Status == "completed" || r.WatchMore <= 0 || r.WatchMore > (duration+1)/2 {
		t.Fatalf("completed right after opening: %+v (duration %d)", r, duration)
	}

	// Enough server time has passed (simulated by moving started_at back).
	if _, err := a.db.Exec(`UPDATE lesson_progress SET started_at = UTC_TIMESTAMP() - INTERVAL ? SECOND
		WHERE enrollment_id = ? AND lesson_id = ?`, duration/2+1, enrollmentID, lessonID); err != nil {
		t.Fatal(err)
	}
	r = result{}
	a.must(http.StatusOK, "POST", path, learner, map[string]any{"watched_seconds": duration, "status": "completed"}, &r)
	if r.Lesson.Status != "completed" || r.WatchMore != 0 {
		t.Fatalf("not completed after half the duration: %+v", r)
	}
}
