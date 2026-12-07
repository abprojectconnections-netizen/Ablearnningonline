package main

import (
	"fmt"
	"net/http"
	"testing"
	"time"
)

// TestEmployerHiringJourneyAgainstMySQL: an employer posts a job, a
// learner (with a portfolio project) finds it and applies once, the
// employer moves the application through review to hire, and both sides'
// views and the dashboard reflect it.
func TestEmployerHiringJourneyAgainstMySQL(t *testing.T) {
	a := newHarness(t)
	employer := a.tokenFor("employer@ablearning.co", "EMPLOYER")
	learner := a.tokenFor("learner@ablearning.co", "LEARNER")
	title := fmt.Sprintf("Go Backend Developer %d", time.Now().UnixNano())

	if got, _ := a.call("POST", "/api/v1/employer/jobs", employer, map[string]string{"title": ""}); got < 400 || got >= 500 {
		t.Fatalf("job without a title: %d", got)
	}
	var job struct {
		ID     int64  `json:"id"`
		Status string `json:"status"`
	}
	a.must(http.StatusCreated, "POST", "/api/v1/employer/jobs", employer, map[string]string{
		"title": title, "description": "Build Go services.", "location": "Bangkok",
	}, &job)
	var jobs []struct {
		ID int64 `json:"id"`
	}
	a.must(http.StatusOK, "GET", "/api/v1/employer/jobs", employer, nil, &jobs)
	if !containsID(jobs, job.ID) {
		t.Fatal("new job missing from the employer's list")
	}

	// The learner finds it; applying needs a portfolio project.
	a.must(http.StatusOK, "GET", "/api/v1/jobs?q="+urlQuery(title), learner, nil, nil)
	a.must(http.StatusOK, "GET", fmt.Sprintf("/api/v1/jobs/%d", job.ID), learner, nil, nil)
	a.ok("PUT", "/api/v1/me/portfolio", learner, map[string]any{"headline": "Backend developer", "summary": "Go and SQL"})
	a.ok("POST", "/api/v1/me/portfolio/projects", learner, map[string]any{
		"title": "Booking API", "description": "REST API in Go", "skill_tags": []string{"Go", "MySQL"},
	})
	a.must(http.StatusCreated, "POST", fmt.Sprintf("/api/v1/jobs/%d/apply", job.ID), learner, nil, nil)
	if got, _ := a.call("POST", fmt.Sprintf("/api/v1/jobs/%d/apply", job.ID), learner, nil); got != http.StatusConflict {
		t.Fatalf("applying twice: %d, want 409", got)
	}
	a.must(http.StatusOK, "GET", "/api/v1/me/applications", learner, nil, nil)

	// The employer reviews, shortlists and hires.
	var apps []struct {
		ID       int64  `json:"id"`
		JobTitle string `json:"job_title"`
		Status   string `json:"status"`
	}
	a.must(http.StatusOK, "GET", "/api/v1/employer/applications", employer, nil, &apps)
	var appID int64
	for _, app := range apps {
		if app.JobTitle == title {
			appID = app.ID
		}
	}
	if appID == 0 {
		t.Fatalf("application missing for %q", title)
	}
	path := fmt.Sprintf("/api/v1/employer/applications/%d", appID)
	if got, _ := a.call("PUT", path, employer, map[string]string{"status": "promoted"}); got < 400 || got >= 500 {
		t.Fatalf("unknown status: %d", got)
	}
	for _, status := range []string{"reviewed", "shortlisted", "hired"} {
		a.must(http.StatusOK, "PUT", path, employer, map[string]string{"status": status}, nil)
	}
	a.must(http.StatusOK, "GET", "/api/v1/employer/applications?status=hired", employer, nil, &apps)

	var dash struct {
		OpenJobs   int `json:"open_jobs"`
		HiredCount int `json:"hired_count"`
	}
	a.must(http.StatusOK, "GET", "/api/v1/employer/dashboard", employer, nil, &dash)
	if dash.OpenJobs < 1 || dash.HiredCount < 1 {
		t.Fatalf("dashboard: %+v", dash)
	}
	a.must(http.StatusOK, "GET", "/api/v1/employer/top-applicants", employer, nil, nil)

	// Another employer's application id cannot be changed.
	if got, _ := a.call("PUT", "/api/v1/employer/applications/999999", employer, map[string]string{"status": "hired"}); got != http.StatusNotFound && got != http.StatusForbidden {
		t.Fatalf("unknown application: %d", got)
	}
}

func containsID(items []struct {
	ID int64 `json:"id"`
}, id int64) bool {
	for _, it := range items {
		if it.ID == id {
			return true
		}
	}
	return false
}
