// Package corporate implements screens 36-38: the corporate dashboard,
// employee management and learning paths, scoped to the caller's organization.
package corporate

import (
	"fmt"
	"time"
)

type KPI struct {
	Label string `json:"label"`
	Value string `json:"value"`
}

type DeptPerformance struct {
	Department  string  `json:"department"`
	Employees   int     `json:"employees"`
	AvgProgress float64 `json:"avg_progress"` // 0..100
}

type Dashboard struct {
	Organization string            `json:"organization"`
	KPIs         []KPI             `json:"kpis"`
	Departments  []DeptPerformance `json:"departments"`
	// Raw figures for the app's dashboard and reports screens.
	OrganizationName    string  `json:"organization_name"`
	EmployeeCount       int     `json:"employee_count"`       // headcount the organization declared
	RegisteredEmployees int     `json:"registered_employees"` // active members on the platform
	TrainingBudget      float64 `json:"training_budget"`      // left to spend
	ActiveLearners      int     `json:"active_learners"`
	CompletionRatePct   float64 `json:"completion_rate_pct"`
	TrainingHours       float64 `json:"training_hours"`
	Enrollments         int     `json:"enrollments"`
}

type Employee struct {
	ID              int64   `json:"id"` // organization_users.id
	UserID          int64   `json:"user_id"`
	Name            string  `json:"name"`
	Email           string  `json:"email"`
	Department      string  `json:"department"`
	RoleInOrg       string  `json:"role_in_org"`
	Status          string  `json:"status"`
	CoursesEnrolled int     `json:"courses_enrolled"`
	AvgProgress     float64 `json:"avg_progress"`
}

type EmployeeFilter struct {
	Query, Department, Status string
	Limit, Offset             int
}

type AddEmployeeInput struct {
	Email      string `json:"email"`
	Department string `json:"department"`
	RoleInOrg  string `json:"role_in_org"`
}

type UpdateEmployeeInput struct {
	Department *string `json:"department"`
	Status     *string `json:"status"`
}

type PathCourse struct {
	ID    int64  `json:"id"`
	Title string `json:"title"`
}

type LearningPath struct {
	ID        int64        `json:"id"`
	Name      string       `json:"name"`
	Goal      string       `json:"goal"`
	Deadline  *string      `json:"deadline"`
	Courses   []PathCourse `json:"courses"`
	CreatedAt time.Time    `json:"created_at"`
}

type CreatePathInput struct {
	Name      string  `json:"name"`
	Goal      string  `json:"goal"`
	Deadline  *string `json:"deadline"` // YYYY-MM-DD
	CourseIDs []int64 `json:"course_ids"`
}

// AssignInput assigns a learning path to employees (organization_users ids).
type AssignInput struct {
	OrgUserIDs []int64 `json:"organization_user_ids"`
}

// AssignResult reports what an assignment did and cost.
type AssignResult struct {
	Assigned        int     `json:"assigned"`         // newly assigned employees
	AlreadyAssigned int     `json:"already_assigned"` // skipped, nothing charged
	NewEnrollments  int     `json:"new_enrollments"`
	Charged         float64 `json:"charged"`     // taken from the training budget
	BudgetLeft      float64 `json:"budget_left"` // after this assignment
}

// Assignment is one employee's progress on a learning path.
type Assignment struct {
	OrgUserID        int64     `json:"organization_user_id"`
	Name             string    `json:"name"`
	Email            string    `json:"email"`
	Department       string    `json:"department"`
	ProgressPct      float64   `json:"progress_pct"` // average over the path's courses
	CoursesCompleted int       `json:"courses_completed"`
	CoursesTotal     int       `json:"courses_total"`
	AssignedAt       time.Time `json:"assigned_at"`
}

// MyPath is a learning path assigned to the signed-in learner.
type MyPath struct {
	ID           int64          `json:"id"`
	Name         string         `json:"name"`
	Goal         string         `json:"goal"`
	Deadline     *string        `json:"deadline"`
	Organization string         `json:"organization"`
	ProgressPct  float64        `json:"progress_pct"`
	Courses      []MyPathCourse `json:"courses"`
}

type MyPathCourse struct {
	ID          int64   `json:"id"`
	Title       string  `json:"title"`
	ProgressPct float64 `json:"progress_pct"`
	Completed   bool    `json:"completed"`
}

// BudgetError says how much an assignment needs versus what is left.
type BudgetError struct{ Needed, Available float64 }

func (e BudgetError) Error() string {
	return fmt.Sprintf("training budget too low: needs %.2f, %.2f available", e.Needed, e.Available)
}
