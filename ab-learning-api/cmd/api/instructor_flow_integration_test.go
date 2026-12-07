package main

import (
	"bytes"
	"fmt"
	"mime/multipart"
	"net/http"
	"testing"
	"time"
)

func multipartFile(t *testing.T, name string, data []byte) (*bytes.Buffer, string) {
	t.Helper()
	var body bytes.Buffer
	mw := multipart.NewWriter(&body)
	part, err := mw.CreateFormFile("file", name)
	if err != nil {
		t.Fatal(err)
	}
	_, _ = part.Write(data)
	_ = mw.Close()
	return &body, mw.FormDataContentType()
}

// TestInstructorPublishingJourneyAgainstMySQL: an instructor builds a
// course (details, section, video and article lessons, uploads), the
// readiness checks hold it back until it is complete, it goes to review,
// an admin rejects then approves it, and it appears in the public catalog.
func TestInstructorPublishingJourneyAgainstMySQL(t *testing.T) {
	a := newHarness(t)
	inst := a.tokenFor("instructor@ablearning.co", "INSTRUCTOR")
	admin := a.tokenFor("admin@ablearning.co", "ADMIN")
	learner := a.tokenFor("learner@ablearning.co", "LEARNER")

	var category int64
	if err := a.db.QueryRow(`SELECT id FROM categories ORDER BY id LIMIT 1`).Scan(&category); err != nil {
		t.Fatal(err)
	}
	title := fmt.Sprintf("Journey Course %d", time.Now().UnixNano())

	// Validation: no title.
	if got, _ := a.call("POST", "/api/v1/instructor/courses", inst, map[string]any{"category_id": category}); got != http.StatusBadRequest && got != http.StatusUnprocessableEntity {
		t.Fatalf("course without a title: %d", got)
	}

	var course struct {
		ID     int64  `json:"id"`
		Status string `json:"status"`
		Title  string `json:"title"`
	}
	a.must(http.StatusCreated, "POST", "/api/v1/instructor/courses", inst, map[string]any{
		"title": title, "category_id": category, "level": "beginner", "language": "th", "price": 990,
	}, &course)
	if course.Status != "draft" {
		t.Fatalf("new course: %+v", course)
	}
	cpath := fmt.Sprintf("/api/v1/instructor/courses/%d", course.ID)

	// Not ready: no description, no lessons.
	if got, raw := a.call("POST", cpath+"/submit", inst, nil); got != http.StatusBadRequest && got != http.StatusUnprocessableEntity {
		t.Fatalf("submitting an empty course: %d %s", got, raw)
	}

	// Thumbnail upload, then details.
	png := append([]byte("\x89PNG\r\n\x1a\n"), make([]byte, 64)...)
	body, ctype := multipartFile(t, "thumb.png", png)
	var upload struct {
		URL string `json:"url"`
	}
	got, raw := a.raw("POST", "/api/v1/instructor/uploads/image", inst, ctype, body)
	if got != http.StatusCreated && got != http.StatusOK {
		t.Fatalf("image upload: %d %s", got, raw)
	}
	_ = jsonInto(raw, &upload)
	discount := 790.0
	a.must(http.StatusOK, "PUT", cpath, inst, map[string]any{
		"title": title, "description": "Build APIs step by step.", "category_id": category,
		"level": "beginner", "language": "th", "price": 990, "discount_price": discount,
		"thumbnail_url": upload.URL,
	}, &course)

	var section struct {
		ID int64 `json:"id"`
	}
	a.must(http.StatusCreated, "POST", "/api/v1/course-sections", inst, map[string]any{
		"course_id": course.ID, "title": "Getting started", "sort_order": 1,
	}, &section)
	a.ok("PUT", fmt.Sprintf("/api/v1/course-sections/%d", section.ID), inst, map[string]any{
		"course_id": course.ID, "title": "Getting started (updated)", "sort_order": 1,
	})

	var video, article struct {
		ID int64 `json:"id"`
	}
	a.must(http.StatusCreated, "POST", "/api/v1/lessons", inst, map[string]any{
		"section_id": section.ID, "title": "Intro video", "type": "video", "duration_seconds": 120, "sort_order": 1,
	}, &video)
	a.must(http.StatusCreated, "POST", "/api/v1/lessons", inst, map[string]any{
		"section_id": section.ID, "title": "Reading", "type": "article", "sort_order": 2,
	}, &article)
	if got, _ := a.call("POST", "/api/v1/lessons", inst, map[string]any{
		"section_id": section.ID, "title": "Bad", "type": "podcast",
	}); got != http.StatusBadRequest && got != http.StatusUnprocessableEntity {
		t.Fatalf("unknown lesson type: %d", got)
	}

	// The video lesson has no video yet: still not ready.
	if got, raw := a.call("POST", cpath+"/submit", inst, nil); got != http.StatusBadRequest && got != http.StatusUnprocessableEntity {
		t.Fatalf("submitting with a missing video: %d %s", got, raw)
	}

	// Upload a video and attach it.
	mp4 := append([]byte("\x00\x00\x00\x18ftypmp42\x00\x00\x00\x00mp42isom"), make([]byte, 256)...)
	body, ctype = multipartFile(t, "intro.mp4", mp4)
	got, raw = a.raw("POST", "/api/v1/instructor/uploads/video", inst, ctype, body)
	if got != http.StatusCreated && got != http.StatusOK {
		t.Fatalf("video upload: %d %s", got, raw)
	}
	_ = jsonInto(raw, &upload)
	a.ok("PUT", fmt.Sprintf("/api/v1/lessons/%d", video.ID), inst, map[string]any{
		"section_id": section.ID, "title": "Intro video", "type": "video", "video_url": upload.URL,
		"duration_seconds": 120, "is_preview": true, "sort_order": 1,
	})

	// Another instructor's course cannot be touched.
	var other int64
	_ = a.db.QueryRow(`SELECT c.id FROM courses c JOIN instructors i ON i.id = c.instructor_id
		JOIN users u ON u.id = i.user_id WHERE u.email <> 'instructor@ablearning.co' LIMIT 1`).Scan(&other)
	if other > 0 {
		if got, _ := a.call("DELETE", fmt.Sprintf("/api/v1/instructor/courses/%d", other), inst, nil); got < 400 || got == 500 {
			t.Fatalf("deleting someone else's course: %d", got)
		}
	}

	// Submit → review → reject → fix → resubmit → approve.
	a.must(http.StatusOK, "POST", cpath+"/submit", inst, nil, &course)
	if course.Status != "pending_review" {
		t.Fatalf("after submit: %+v", course)
	}
	if got, _ := a.call("PUT", cpath, inst, map[string]any{"title": title, "category_id": category}); got != http.StatusConflict && got != http.StatusLocked && got != http.StatusBadRequest {
		t.Fatalf("editing a course under review: %d", got)
	}
	var pending []struct {
		ID int64 `json:"id"`
	}
	a.must(http.StatusOK, "GET", "/api/v1/admin/courses/pending", admin, nil, &pending)
	found := false
	for _, p := range pending {
		found = found || p.ID == course.ID
	}
	if !found {
		t.Fatal("submitted course missing from the review queue")
	}
	a.must(http.StatusOK, "POST", fmt.Sprintf("/api/v1/admin/courses/%d/reject", course.ID), admin, map[string]string{"reason": "Add more detail to the description."}, nil)
	a.must(http.StatusOK, "GET", cpath, inst, nil, &course)
	if course.Status != "rejected" {
		t.Fatalf("after reject: %+v", course)
	}
	a.must(http.StatusOK, "PUT", cpath, inst, map[string]any{
		"title": title, "description": "Build REST APIs step by step, with tests.", "category_id": category,
		"level": "beginner", "language": "th", "price": 990, "discount_price": discount, "thumbnail_url": upload.URL,
	}, nil)
	a.must(http.StatusOK, "POST", cpath+"/submit", inst, nil, nil)
	a.must(http.StatusOK, "POST", fmt.Sprintf("/api/v1/admin/courses/%d/approve", course.ID), admin, nil, nil)

	// Public catalog and curriculum show it; the preview lesson is open.
	a.must(http.StatusOK, "GET", fmt.Sprintf("/api/v1/courses/%d", course.ID), learner, nil, nil)
	var sections []struct {
		Lessons []struct {
			ID int64 `json:"id"`
		} `json:"lessons"`
	}
	a.must(http.StatusOK, "GET", fmt.Sprintf("/api/v1/courses/%d/curriculum", course.ID), learner, nil, &sections)
	if len(sections) != 1 || len(sections[0].Lessons) != 2 {
		t.Fatalf("curriculum: %+v", sections)
	}
	a.must(http.StatusOK, "GET", "/api/v1/search?q="+urlQuery(title), learner, nil, nil)

	// Instructor views.
	a.must(http.StatusOK, "GET", "/api/v1/instructor/dashboard", inst, nil, nil)
	a.must(http.StatusOK, "GET", "/api/v1/instructor/revenue", inst, nil, nil)
	a.must(http.StatusOK, "GET", "/api/v1/instructor/courses?status=published", inst, nil, nil)

	// A published course cannot be deleted; a fresh draft can, with its parts.
	if got, _ := a.call("DELETE", cpath, inst, nil); got < 400 || got >= 500 {
		t.Fatalf("deleting a published course: %d", got)
	}
	var draft struct {
		ID int64 `json:"id"`
	}
	a.must(http.StatusCreated, "POST", "/api/v1/instructor/courses", inst, map[string]any{
		"title": title + " draft", "category_id": category, "price": 0,
	}, &draft)
	var s2 struct {
		ID int64 `json:"id"`
	}
	a.must(http.StatusCreated, "POST", "/api/v1/course-sections", inst, map[string]any{"course_id": draft.ID, "title": "S"}, &s2)
	var l2 struct {
		ID int64 `json:"id"`
	}
	a.must(http.StatusCreated, "POST", "/api/v1/lessons", inst, map[string]any{"section_id": s2.ID, "title": "L", "type": "article"}, &l2)
	if got, _ := a.call("DELETE", fmt.Sprintf("/api/v1/lessons/%d", l2.ID), inst, nil); got != http.StatusOK && got != http.StatusNoContent {
		t.Fatalf("delete lesson: %d", got)
	}
	if got, _ := a.call("DELETE", fmt.Sprintf("/api/v1/course-sections/%d", s2.ID), inst, nil); got != http.StatusOK && got != http.StatusNoContent {
		t.Fatalf("delete section: %d", got)
	}
	if got, _ := a.call("DELETE", fmt.Sprintf("/api/v1/instructor/courses/%d", draft.ID), inst, nil); got != http.StatusOK && got != http.StatusNoContent {
		t.Fatalf("delete draft: %d", got)
	}
}
