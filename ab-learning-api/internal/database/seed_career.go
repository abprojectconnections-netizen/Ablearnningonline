package database

import (
	"database/sql"
	"fmt"
	"log"
)

type demoPathSkill struct{ name, category, level string }

var demoCareerPaths = []struct {
	title, description string
	skills             []demoPathSkill
}{
	{
		"Backend Developer",
		"สร้าง API และระบบหลังบ้านที่เชื่อถือได้ ด้วย Go และฐานข้อมูล",
		[]demoPathSkill{
			{"Go", "Backend", "intermediate"},
			{"MySQL", "Database", "intermediate"},
			{"REST API", "Backend", "intermediate"},
			{"Docker", "DevOps", "beginner"},
		},
	},
	{
		"Mobile Developer (Flutter)",
		"พัฒนาแอปมือถือและเว็บจากโค้ดชุดเดียวด้วย Flutter",
		[]demoPathSkill{
			{"Flutter", "Mobile", "intermediate"},
			{"Dart", "Mobile", "intermediate"},
			{"Layout", "Mobile", "beginner"},
			{"State", "Mobile", "intermediate"},
		},
	},
	{
		"Data Analyst",
		"เปลี่ยนข้อมูลเป็นข้อสรุปทางธุรกิจด้วย SQL และการทำ Visualization",
		[]demoPathSkill{
			{"SQL", "Data", "intermediate"},
			{"Python", "Data", "beginner"},
			{"Excel", "Data", "beginner"},
			{"Data Visualization", "Data", "intermediate"},
		},
	},
}

// SeedDevCareerPaths adds demo career paths and their skills when the
// career_paths table is empty. It only inserts, and like SeedDev it must
// only run with SEED_DEV=true.
func SeedDevCareerPaths(db *sql.DB) error {
	var n int
	if err := db.QueryRow(`SELECT COUNT(*) FROM career_paths`).Scan(&n); err != nil {
		return fmt.Errorf("count career paths: %w", err)
	}
	if n > 0 {
		return nil
	}
	tx, err := db.Begin()
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback() }()
	for _, p := range demoCareerPaths {
		res, err := tx.Exec(`INSERT INTO career_paths (title, description) VALUES (?, ?)`, p.title, p.description)
		if err != nil {
			return fmt.Errorf("insert career path: %w", err)
		}
		pathID, _ := res.LastInsertId()
		for _, s := range p.skills {
			if _, err := tx.Exec(`INSERT IGNORE INTO skills (name, category) VALUES (?, ?)`, s.name, s.category); err != nil {
				return fmt.Errorf("insert skill: %w", err)
			}
			if _, err := tx.Exec(`INSERT INTO career_path_skills (career_path_id, skill_id, required_level)
				SELECT ?, id, ? FROM skills WHERE name = ?`, pathID, s.level, s.name); err != nil {
				return fmt.Errorf("link skill: %w", err)
			}
		}
	}
	if err := tx.Commit(); err != nil {
		return err
	}
	log.Printf("dev seed: added %d demo career paths", len(demoCareerPaths))
	return nil
}
